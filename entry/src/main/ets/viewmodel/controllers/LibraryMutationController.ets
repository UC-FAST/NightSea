import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { noteFailure } from '../../common/BackgroundFailure';
import { isMassMissing } from '../../common/MissingSongPolicy';
import { SongKey } from '../../common/SongKey';
import {
  isRemovingCurrent, splitSongsByIds, SongRemovalSplit
} from '../../common/SongRemovalMath';
import { SongRemovalOptions, SongRemovalReason, songRemovalOptions } from '../../common/SongRemovalOptions';
import { Song } from '../../model/Song';
import { SongFileRow } from '../../model/SongFileRow';
import { SettingsAccess } from '../../common/SettingsAccess';
import { AudioService } from '../../service/AudioService';
import { CloudAudioFileAccess } from '../../service/storage/CloudAudioFileAccess';
import { SongLibraryStore } from '../../service/storage/SongLibraryStore';
import {
  cleanupCloudRemovedSongs, cleanupLocalRemovedSongs, SongCleanupCloudResult
} from '../../service/SongCleanupService';

const MASS_MISSING_MIN_COUNT: number = 5;
const MASS_MISSING_RATIO: number = 0.9;

/** 曲库变更控制器需要宿主提供的观察状态读写口。 */
export interface LibraryMutationHost {
  getSongs: () => Song[];
  setSongs: (songs: Song[]) => void;
  getCurrentIndex: () => number;
  setCurrentIndex: (index: number) => void;
  /** 剩余歌曲中离 startIndex 最近的可见歌曲下标（跳过屏蔽与云端隐藏）。 */
  nextVisibleIndexIn: (songs: Song[], startIndex: number) => number;
  isCloudSyncEnabled: () => boolean;
  indexOfId: (id: string) => number;
  setSongIndexEntry: (id: string, index: number) => void;
  rebuildSongIndex: () => void;
  bumpLibraryVersion: () => void;
  getPlayQueueIds: () => string[];
  setPlayQueueIds: (ids: string[]) => void;
  bumpQueueVersion: () => void;
  setPlaying: (playing: boolean) => void;
  setSeeking: (seeking: boolean) => void;
  setPositionMs: (positionMs: number) => void;
  setDurationMs: (durationMs: number) => void;
  resetLyrics: () => void;
  loadLyricsFromCache: (song: Song) => void;
  isFavorite: (id: string) => boolean;
  saveProgress: () => void;
  removeIdsFromPlaylists: (ids: string[]) => void;
  clearCloudStatusForKeys: (keys: string[]) => void;
  rebuildShuffleOrder: () => void;
  notifyMissingSongs: (count: number) => void;
  getContext: () => common.UIAbilityContext | undefined;
}

/** 导入发布与歌曲删除：集中处理 songs/currentIndex/队列/歌词的跨域联动。 */
export class LibraryMutationController {
  private songs: SongLibraryStore;
  private cloudFiles: CloudAudioFileAccess;
  private settings: SettingsAccess;
  private audio: AudioService;
  private host: LibraryMutationHost;

  constructor(songs: SongLibraryStore, cloudFiles: CloudAudioFileAccess, settings: SettingsAccess,
    audio: AudioService, host: LibraryMutationHost) {
    this.songs = songs;
    this.cloudFiles = cloudFiles;
    this.settings = settings;
    this.audio = audio;
    this.host = host;
  }

  publishImportedSong(song: Song): void {
    if (this.host.indexOfId(song.id) >= 0) {
      return;
    }
    const songs: Song[] = this.host.getSongs().concat([song]);
    this.host.setSongs(songs);
    this.host.setSongIndexEntry(song.id, songs.length - 1);
    this.host.bumpLibraryVersion();
  }

  /** 从曲库删除歌曲；删除当前曲目时停止播放并选中相邻歌曲。 */
  async removeSongs(ids: string[]): Promise<void> {
    await this.removeSongsInternal(ids, SongRemovalReason.USER);
  }

  /** 文件夹扫描发现缺失文件时的本机移除：不写墓碑、不删除云端记录。 */
  async removeSongsForMusicFolderSync(ids: string[]): Promise<void> {
    await this.removeSongsInternal(ids, SongRemovalReason.FOLDER_SYNC);
  }

  /** 其他设备已删除歌曲时的本机清理：不写云端行/墓碑，只清理本地副本与引用。 */
  async removeRemoteSongs(ids: string[]): Promise<void> {
    await this.removeSongsInternal(ids, SongRemovalReason.REMOTE_DELETE);
  }

  private async removeSongsInternal(ids: string[], reason: SongRemovalReason): Promise<void> {
    if (ids.length === 0) {
      return;
    }
    const removeSet: Set<string> = new Set<string>(ids);
    this.host.setPlayQueueIds(this.host.getPlayQueueIds().filter((id: string) => !removeSet.has(id)));
    this.host.bumpQueueVersion();
    const oldIndex: number = this.host.getCurrentIndex();
    const songsBefore: Song[] = this.host.getSongs();
    const currentId: string = oldIndex >= 0 && oldIndex < songsBefore.length
      ? songsBefore[oldIndex].id : '';
    const removingCurrent: boolean = isRemovingCurrent(currentId, ids);
    const split: SongRemovalSplit = splitSongsByIds(songsBefore, ids);
    const remaining: Song[] = split.remaining;
    const removed: Song[] = split.removed;
    if (removed.length === 0) {
      return;
    }

    const options: SongRemovalOptions = songRemovalOptions(reason, this.host.isCloudSyncEnabled());
    const removedKeys: string[] = [];
    for (const song of removed) {
      removedKeys.push(SongKey.of(song));
    }
    this.host.clearCloudStatusForKeys(removedKeys);

    if (removingCurrent) {
      await this.audio.stop();
      this.host.setPlaying(false);
      this.host.setSeeking(false);
      this.host.setPositionMs(0);
      this.host.setDurationMs(0);
      this.host.resetLyrics();
    }

    this.host.setSongs(remaining);
    this.host.bumpLibraryVersion();
    this.host.rebuildSongIndex();
    if (removingCurrent) {
      const nextIndex: number = this.host.nextVisibleIndexIn(remaining, oldIndex);
      if (nextIndex >= 0) {
        this.host.setCurrentIndex(nextIndex);
        this.host.setDurationMs(remaining[nextIndex].durationMs);
        this.host.loadLyricsFromCache(remaining[nextIndex]);
        this.audio.setDisplaySong(remaining[nextIndex], this.host.isFavorite(remaining[nextIndex].id));
        this.host.saveProgress();
      } else {
        this.host.setCurrentIndex(-1);
        this.settings.putString('lastSongId', '');
        this.settings.putNumber('lastPosition', 0);
      }
    } else if (currentId.length > 0) {
      this.host.setCurrentIndex(this.host.indexOfId(currentId));
    }

    this.songs.saveSongs(remaining);
    if (options.removePlaylistRefs) {
      this.host.removeIdsFromPlaylists(ids);
    }
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    const cloudResult: SongCleanupCloudResult =
      await cleanupCloudRemovedSongs(this.cloudFiles, context, removed, options);
    cleanupLocalRemovedSongs(this.songs, this.cloudFiles, context, removed, remaining, options, cloudResult.fileRowsByKey);
    this.host.rebuildShuffleOrder();
  }

  async removeCloudOnlyEntries(ids: string[]): Promise<void> {
    if (ids.length === 0) {
      return;
    }
    const removeSet: Set<string> = new Set<string>(ids);
    this.host.setPlayQueueIds(this.host.getPlayQueueIds().filter((id: string) => !removeSet.has(id)));
    this.host.bumpQueueVersion();
    const oldIndex: number = this.host.getCurrentIndex();
    const songs: Song[] = this.host.getSongs();
    const currentId: string = oldIndex >= 0 && oldIndex < songs.length ? songs[oldIndex].id : '';
    const removingCurrent: boolean = isRemovingCurrent(currentId, ids);
    const split: SongRemovalSplit = splitSongsByIds(songs, ids);
    const remaining: Song[] = split.remaining;
    const removed: Song[] = split.removed;
    if (removed.length === 0) {
      return;
    }
    if (removingCurrent) {
      await this.audio.stop();
      this.host.setPlaying(false);
      this.host.setSeeking(false);
      this.host.setPositionMs(0);
      this.host.setDurationMs(0);
      this.host.resetLyrics();
    }
    this.host.setSongs(remaining);
    this.host.bumpLibraryVersion();
    this.host.rebuildSongIndex();
    if (removingCurrent) {
      const nextIndex: number = this.host.nextVisibleIndexIn(remaining, oldIndex);
      if (nextIndex >= 0) {
        this.host.setCurrentIndex(nextIndex);
        this.host.setDurationMs(remaining[nextIndex].durationMs);
        this.host.loadLyricsFromCache(remaining[nextIndex]);
        this.audio.setDisplaySong(remaining[nextIndex], this.host.isFavorite(remaining[nextIndex].id));
        this.host.saveProgress();
      } else {
        this.host.setCurrentIndex(-1);
        this.settings.putString('lastSongId', '');
        this.settings.putNumber('lastPosition', 0);
      }
    } else if (currentId.length > 0) {
      this.host.setCurrentIndex(this.host.indexOfId(currentId));
    }
    this.songs.saveSongs(remaining);
    const options: SongRemovalOptions =
      songRemovalOptions(SongRemovalReason.CLOUD_ONLY, this.host.isCloudSyncEnabled());
    cleanupLocalRemovedSongs(this.songs, this.cloudFiles, this.host.getContext(), removed, remaining, options,
      new Map<string, SongFileRow>());
    this.host.rebuildShuffleOrder();
  }

  async pruneMissingSongs(): Promise<void> {
    const songsNow: Song[] = this.host.getSongs();
    if (songsNow.length === 0) {
      return;
    }
    const snapshot: Song[] = songsNow.slice();
    const paths: string[] = [];
    for (let i = 0; i < snapshot.length; i++) {
      const song: Song = snapshot[i];
      if (song.cloudOnly) {
        continue;
      }
      paths.push(song.filePath);
    }
    const flags: boolean[] = [];
    for (let i = 0; i < paths.length; i += 32) {
      const end: number = Math.min(i + 32, paths.length);
      const tasks: Promise<boolean>[] = [];
      for (let j = i; j < end; j++) {
        const path: string = paths[j];
        if (path.length === 0) {
          tasks.push(Promise.resolve<boolean>(false));
        } else {
          tasks.push(this.fileExistsAsync(path));
        }
      }
      const results: boolean[] = await Promise.all(tasks);
      for (let k = 0; k < results.length; k++) {
        flags.push(results[k]);
      }
    }
    const missingIds: Set<string> = new Set<string>();
    let cursor: number = 0;
    for (let i = 0; i < snapshot.length; i++) {
      const song: Song = snapshot[i];
      if (song.cloudOnly) {
        continue;
      }
      const exists: boolean = flags[cursor];
      cursor++;
      if (!exists) {
        missingIds.add(song.id);
      }
    }
    const removed: number = missingIds.size;
    if (removed === 0) {
      return;
    }
    const total: number = snapshot.length;
    if (isMassMissing(removed, total, MASS_MISSING_MIN_COUNT, MASS_MISSING_RATIO)) {
      Logger.warn('LibraryStartup',
        `mass missing blocked removed=${removed}/${total}, database kept unchanged`);
      this.host.notifyMissingSongs(removed);
      return;
    }
    Logger.info('LibraryStartup',
      `async prune removed=${removed} remaining=${total - removed} total=${total}`);
    const removedSongs: Song[] = [];
    const alive: Song[] = [];
    for (let i = 0; i < snapshot.length; i++) {
      const song: Song = snapshot[i];
      if (missingIds.has(song.id)) {
        removedSongs.push(song);
      }
    }
    const liveSongs: Song[] = this.host.getSongs();
    for (let i = 0; i < liveSongs.length; i++) {
      const song: Song = liveSongs[i];
      if (!missingIds.has(song.id)) {
        alive.push(song);
      }
    }
    const currentIndex: number = this.host.getCurrentIndex();
    const currentId: string = currentIndex >= 0 && currentIndex < liveSongs.length
      ? liveSongs[currentIndex].id : '';
    this.host.setSongs(alive);
    this.host.bumpLibraryVersion();
    this.songs.saveSongs(alive);
    this.host.rebuildSongIndex();
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    const options: SongRemovalOptions =
      songRemovalOptions(SongRemovalReason.MISSING_FILE, this.host.isCloudSyncEnabled());
    cleanupCloudRemovedSongs(this.cloudFiles, context, removedSongs, options).catch((err: BusinessError) => {
      noteFailure('LibraryMutation', 'cleanupCloudRemovedSongs', err);
    });
    cleanupLocalRemovedSongs(this.songs, this.cloudFiles, context, removedSongs, alive, options,
      new Map<string, SongFileRow>());
    let removedCurrent: boolean = false;
    for (let i = 0; i < removedSongs.length; i++) {
      if (currentId.length > 0 && removedSongs[i].id === currentId) {
        removedCurrent = true;
        break;
      }
    }
    if (removedCurrent) {
      try {
        await this.audio.stop();
      } catch (err) {
        const error: BusinessError = err as BusinessError;
        noteFailure('LibraryMutation', 'stopAudioAfterRemove', error);
      }
      this.host.setPlaying(false);
      this.host.setSeeking(false);
      this.host.setPositionMs(0);
      this.host.setDurationMs(0);
      this.host.setCurrentIndex(-1);
      this.host.resetLyrics();
      this.settings.putString('lastSongId', '');
      this.settings.putNumber('lastPosition', 0);
    } else if (currentId.length > 0) {
      this.host.setCurrentIndex(this.host.indexOfId(currentId));
    }
    this.host.notifyMissingSongs(removed);
    Logger.warn('Library', `removed ${removed} missing file(s)`);
  }

  private async fileExistsAsync(path: string): Promise<boolean> {
    try {
      return await fileIo.access(path);
    } catch (err) {
      return false;
    }
  }
}
