import { common } from '@kit.AbilityKit';
import { Logger } from '../../common/Logger';
import { SongKey } from '../../common/SongKey';
import { Song } from '../../model/Song';
import { SongFileRow } from '../../model/SongFileRow';
import { AudioService } from '../../service/AudioService';
import { CacheService } from '../../service/CacheService';
import { cloudFileSyncService } from '../../service/CloudFileSyncService';
import { cloudSyncService } from '../../service/CloudSyncService';
import { SongInfoService } from '../../service/SongInfoService';

/** 曲库变更控制器需要宿主提供的观察状态读写口。 */
export interface LibraryMutationHost {
  getSongs: () => Song[];
  setSongs: (songs: Song[]) => void;
  getCurrentIndex: () => number;
  setCurrentIndex: (index: number) => void;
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
  getContext: () => common.UIAbilityContext | undefined;
}

/** 导入发布与歌曲删除：集中处理 songs/currentIndex/队列/歌词的跨域联动。 */
export class LibraryMutationController {
  private cache: CacheService;
  private audio: AudioService;
  private host: LibraryMutationHost;

  constructor(cache: CacheService, audio: AudioService, host: LibraryMutationHost) {
    this.cache = cache;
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
    if (ids.length === 0) {
      return;
    }
    this.host.setPlayQueueIds(this.host.getPlayQueueIds().filter((id: string) => ids.indexOf(id) < 0));
    this.host.bumpQueueVersion();
    const oldIndex: number = this.host.getCurrentIndex();
    const songsBefore: Song[] = this.host.getSongs();
    const currentId: string = oldIndex >= 0 && oldIndex < songsBefore.length
      ? songsBefore[oldIndex].id : '';
    let removingCurrent: boolean = false;
    if (currentId.length > 0) {
      for (let i = 0; i < ids.length; i++) {
        if (ids[i] === currentId) {
          removingCurrent = true;
          break;
        }
      }
    }

    const remaining: Song[] = [];
    const removed: Song[] = [];
    for (let i = 0; i < songsBefore.length; i++) {
      const song: Song = songsBefore[i];
      if (ids.indexOf(song.id) >= 0) {
        removed.push(song);
      } else {
        remaining.push(song);
      }
    }
    if (removed.length === 0) {
      return;
    }

    const removedKeys: string[] = [];
    for (const song of removed) {
      removedKeys.push(SongKey.of(song));
    }
    this.host.clearCloudStatusForKeys(removedKeys);
    const fileRows: SongFileRow[] = await cloudSyncService.querySongFiles();
    const fileByKey: Map<string, SongFileRow> = new Map<string, SongFileRow>();
    for (const row of fileRows) {
      fileByKey.set(row.songKey, row);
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
      if (remaining.length > 0) {
        const nextIndex: number = Math.max(0, Math.min(oldIndex, remaining.length - 1));
        this.host.setCurrentIndex(nextIndex);
        this.host.setDurationMs(remaining[nextIndex].durationMs);
        this.host.loadLyricsFromCache(remaining[nextIndex]);
        this.audio.setDisplaySong(remaining[nextIndex], this.host.isFavorite(remaining[nextIndex].id));
        this.host.saveProgress();
      } else {
        this.host.setCurrentIndex(-1);
        this.cache.putString('lastSongId', '');
        this.cache.putNumber('lastPosition', 0);
      }
    } else if (currentId.length > 0) {
      this.host.setCurrentIndex(this.host.indexOfId(currentId));
    }

    this.cache.saveSongs(remaining);
    this.host.removeIdsFromPlaylists(ids);
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context !== undefined) {
      await cloudSyncService.deleteSongMetaRows(context, removedKeys);
      await cloudSyncService.deleteCoverFiles(context, removedKeys);
      await cloudSyncService.deleteSongFiles(context, removedKeys);
      let fileDeleted: boolean = false;
      for (const key of removedKeys) {
        const row: SongFileRow | undefined = fileByKey.get(key);
        if (row !== undefined && row.cloudPath.length > 0) {
          this.cache.removeCloudFile(context, row.cloudPath);
          fileDeleted = true;
        }
      }
      if (fileDeleted) {
        cloudFileSyncService.start().catch(() => {
        });
      }
    }
    for (let i = 0; i < removed.length; i++) {
      const song: Song = removed[i];
      SongInfoService.invalidate(song.filePath);
      this.cache.deleteSong(song, remaining);
      this.cache.removeCloudAudioCopy(song);
      if (context !== undefined) {
        const row: SongFileRow | undefined = fileByKey.get(SongKey.of(song));
        const fileName: string = row !== undefined && row.fileName.length > 0
          ? row.fileName : (song.cloudPath.length > 0 ? song.cloudPath : song.filePath);
        this.cache.removeCloudLibraryAudioCopy(context, song.id, fileName);
        this.cache.removeLegacyCloudAudioCopy(context, song);
      }
    }
    this.host.rebuildShuffleOrder();
  }
}
