import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { MS_PER_SECOND } from '../../common/Constants';
import { Logger } from '../../common/Logger';
import { noteFailure } from '../../common/SafeTask';
import { SongKey } from '../../common/SongKey';
import { Song } from '../../model/Song';
import { BlockedState } from '../../model/BlockedState';
import { SettingsAccess } from '../../common/SettingsAccess';
import { AudioService } from '../../service/AudioService';
import { BlockedSongsStore } from '../../service/storage/BlockedSongsStore';
import { LibraryStatusAccess } from '../../service/storage/LibraryDataAccess';
import { LibraryLoadStatus } from '../../service/storage/LibraryLoadStatus';
import { cloudTableSyncService } from '../../service/CloudTableSyncService';
import { collectNewBlockedIds } from './BlocklistBatchRules';

/** 屏蔽名单控制器需要宿主提供的观察状态与播放联动口。 */
export interface BlocklistHost {
  getSongs: () => Song[];
  getCurrentIndex: () => number;
  setCurrentIndex: (index: number) => void;
  getSongById: (id: string) => Song | undefined;
  getCurrentSong: () => Song | undefined;
  isFavorite: (id: string) => boolean;
  isPlaying: () => boolean;
  setPlaying: (playing: boolean) => void;
  setPositionMs: (positionMs: number) => void;
  setDurationMs: (durationMs: number) => void;
  getBlockedIds: () => string[];
  setBlockedIds: (ids: string[]) => void;
  loadLyricsFromCache: (song: Song) => void;
  saveProgress: () => void;
  nextTrack: () => void;
  nextPlayableIndex: (index: number, step: number) => number;
  getPlayQueueIds: () => string[];
  setPlayQueueIds: (ids: string[]) => void;
  setQueueRemovedAt: (index: number) => void;
  bumpQueueVersion: () => void;
  getContext: () => common.UIAbilityContext | undefined;
  cloudAccountLoggedIn: () => boolean;
}

/** 屏蔽名单：加载/落盘、云端合并、当前曲处理。 */
export class BlocklistController {
  private blocked: BlockedSongsStore;
  private status: LibraryStatusAccess;
  private settings: SettingsAccess;
  private audio: AudioService;
  private host: BlocklistHost;
  private blockedSet: Set<string> = new Set<string>();
  private blockedStates: Map<string, BlockedState> = new Map<string, BlockedState>();
  private blockedMetaStates: Map<string, BlockedState> = new Map<string, BlockedState>();

  constructor(blocked: BlockedSongsStore, status: LibraryStatusAccess, settings: SettingsAccess,
    audio: AudioService, host: BlocklistHost) {
    this.blocked = blocked;
    this.status = status;
    this.settings = settings;
    this.audio = audio;
    this.host = host;
  }

  /** 启动时读取本机名单并加载状态。 */
  initialize(): void {
    this.host.setBlockedIds(this.blocked.loadBlockedIds());
    this.rebuildSet();
    this.loadAndReconcileBlockedStates();
  }

  isBlocked(songId: string): boolean {
    return this.blockedSet.has(songId);
  }

  /** 启动时加载屏蔽状态；把旧版 blockedIds 补齐为状态记录并重建本机名单。 */
  loadAndReconcileBlockedStates(): void {
    const loaded: BlockedState[] = this.blocked.loadBlockedStates();
    const status: LibraryLoadStatus = this.status.getLoadStatus();
    const statesOk: boolean = !status.blockedStatesFailed;
    const idsOk: boolean = !status.blockedIdsFailed;
    if (!statesOk) {
      Logger.warn('Storage', 'blocked states load failed; keep current state');
      return;
    }
    this.blockedStates.clear();
    for (let i = 0; i < loaded.length; i++) {
      this.blockedStates.set(loaded[i].songKey, loaded[i]);
    }
    let changed: boolean = false;
    const blockedIds: string[] = this.host.getBlockedIds();
    for (let i = 0; i < blockedIds.length; i++) {
      const song: Song | undefined = this.host.getSongById(blockedIds[i]);
      if (song === undefined) {
        continue;
      }
      const key: string = SongKey.of(song);
      if (!this.blockedStates.has(key)) {
        const state: BlockedState = new BlockedState();
        state.songKey = key;
        state.title = song.title;
        state.artist = song.artist;
        state.album = song.album;
        state.durationSec = Math.round(song.durationMs / MS_PER_SECOND);
        state.blocked = true;
        state.updatedAt = Date.now();
        this.blockedStates.set(key, state);
        changed = true;
      }
    }
    this.rebuildBlockedStateIndex();
    if (!idsOk) {
      Logger.warn('Storage', 'blocked ids load failed; skip id rebuild');
      return;
    }
    const idsChanged: boolean = this.rebuildBlockedIdsFromStates();
    if (changed || idsChanged) {
      this.saveBlockedStates(false);
    }
    if (idsChanged) {
      this.saveBlockedIds();
    }
  }

  saveBlockedStates(syncCloud: boolean = true): void {
    const states: BlockedState[] = [];
    this.blockedStates.forEach((state: BlockedState) => {
      states.push(state);
    });
    this.blocked.saveBlockedStates(states);
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (!syncCloud || context === undefined || !this.host.cloudAccountLoggedIn()) {
      return;
    }
    cloudTableSyncService.tables.upsertBlockedStates(context, states).catch((err: BusinessError) => {
      noteFailure('Blocklist', 'upsertBlockedStates', err);
    });
  }

  /** 拉取云端屏蔽状态，按 updatedAt 合并，并把本机较新的记录回传。 */
  async syncBlockedStatesWithCloud(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn() ||
      !cloudTableSyncService.hasBlockedStateTable()) {
      return;
    }
    try {
      const cloudRows: BlockedState[] = await cloudTableSyncService.tables.queryBlockedStates();
      const current: Song | undefined = this.host.getCurrentSong();
      const wasBlocked: boolean = current !== undefined && this.isBlocked(current.id);
      let localChanged: boolean = false;
      const toPush: BlockedState[] = [];
      const cloudKeys: Set<string> = new Set<string>();
      for (const row of cloudRows) {
        cloudKeys.add(row.songKey);
        const local: BlockedState | undefined = this.blockedStates.get(row.songKey);
        if (local === undefined || row.updatedAt > local.updatedAt) {
          this.blockedStates.set(row.songKey, row);
          localChanged = true;
        } else if (local.updatedAt > row.updatedAt) {
          toPush.push(local);
        }
      }
      this.blockedStates.forEach((state: BlockedState, key: string) => {
        if (!cloudKeys.has(key)) {
          toPush.push(state);
        }
      });
      if (localChanged) {
        this.rebuildBlockedStateIndex();
        const idsChanged: boolean = this.rebuildBlockedIdsFromStates();
        this.saveBlockedStates(false);
        if (idsChanged) {
          this.saveBlockedIds();
        }
        if (!wasBlocked && current !== undefined && this.isBlocked(current.id)) {
          this.handleCurrentBlocked(current.id);
        }
        Logger.info('CloudSync', `blockedstates merged from cloud: ${cloudRows.length}`);
      }
      if (toPush.length > 0) {
        cloudTableSyncService.tables.upsertBlockedStates(context, toPush).catch((err: BusinessError) => {
          noteFailure('Blocklist', 'pushMergedBlockedStates', err);
        });
      }
    } catch (error) {
      const err = error as BusinessError;
      noteFailure('CloudSync', 'syncBlockedStatesWithCloud', err);
    }
  }

  /** 歌曲导入完成后，把已记录的屏蔽状态应用到新歌曲。 */
  applyBlockedStatesToNewSongs(): void {
    if (this.blockedStates.size === 0) {
      return;
    }
    const songs: Song[] = this.host.getSongs();
    const current: Song | undefined = songs[this.host.getCurrentIndex()];
    const wasBlocked: boolean = current !== undefined && this.isBlocked(current.id);
    const changed: boolean = this.rebuildBlockedIdsFromStates();
    if (!changed) {
      return;
    }
    this.saveBlockedIds();
    if (!wasBlocked && current !== undefined && this.isBlocked(current.id)) {
      this.handleCurrentBlocked(current.id);
    }
  }

  /** 屏蔽歌曲：从列表与队列中移除；若正在播放则自动跳到下一首。 */
  blockSong(songId: string): boolean {
    return this.blockSongs([songId]) > 0;
  }

  /** 批量屏蔽歌曲，返回实际新增数量；队列与当前曲处理只执行一次。 */
  blockSongs(songIds: string[]): number {
    const currentIds: string[] = this.host.getBlockedIds();
    const newly: string[] = collectNewBlockedIds(currentIds, songIds);
    if (newly.length === 0) {
      return 0;
    }
    const newlySet: Set<string> = new Set<string>(newly);
    for (let i = 0; i < newly.length; i++) {
      this.blockedSet.add(newly[i]);
    }
    this.host.setBlockedIds(currentIds.concat(newly));
    this.rebuildSet();
    this.saveBlockedIds();
    let statesChanged: boolean = false;
    for (let i = 0; i < newly.length; i++) {
      const song: Song | undefined = this.host.getSongById(newly[i]);
      if (song === undefined) {
        continue;
      }
      this.writeBlockedState(song, true);
      statesChanged = true;
    }
    if (statesChanged) {
      this.rebuildBlockedStateIndex();
      this.saveBlockedStates();
    }
    this.handleBlockedIds(newlySet);
    return newly.length;
  }

  unblockSong(songId: string): void {
    const index: number = this.host.getBlockedIds().indexOf(songId);
    if (index < 0) {
      return;
    }
    const song: Song | undefined = this.host.getSongById(songId);
    this.blockedSet.delete(songId);
    const next: string[] = this.host.getBlockedIds().slice();
    next.splice(index, 1);
    this.host.setBlockedIds(next);
    this.rebuildSet();
    this.saveBlockedIds();
    if (song !== undefined) {
      this.updateBlockedState(song, false);
    }
  }

  unblockAll(): void {
    const blockedIds: string[] = this.host.getBlockedIds();
    if (blockedIds.length === 0) {
      return;
    }
    for (let i = 0; i < blockedIds.length; i++) {
      const song: Song | undefined = this.host.getSongById(blockedIds[i]);
      if (song === undefined) {
        continue;
      }
      const key: string = SongKey.of(song);
      const existing: BlockedState | undefined = this.blockedStates.get(key);
      const state: BlockedState = existing !== undefined ? existing : new BlockedState();
      state.songKey = key;
      state.title = song.title;
      state.artist = song.artist;
      state.album = song.album;
      state.durationSec = Math.round(song.durationMs / MS_PER_SECOND);
      state.blocked = false;
      state.updatedAt = Date.now();
      this.blockedStates.set(key, state);
    }
    this.rebuildBlockedStateIndex();
    this.saveBlockedStates();
    this.blockedSet.clear();
    this.host.setBlockedIds([]);
    this.rebuildSet();
    this.saveBlockedIds();
  }

  /** 屏蔽名单中的歌曲（按音乐库顺序，已删除的自动忽略）。返回的数组只读。 */
  blockedSongs(): Song[] {
    const result: Song[] = [];
    const blockedIds: string[] = this.host.getBlockedIds();
    for (let i = 0; i < blockedIds.length; i++) {
      const song: Song | undefined = this.host.getSongById(blockedIds[i]);
      if (song !== undefined) {
        result.push(song);
      }
    }
    return result;
  }

  private rebuildSet(): void {
    this.blockedSet.clear();
    const blockedIds: string[] = this.host.getBlockedIds();
    for (let i = 0; i < blockedIds.length; i++) {
      this.blockedSet.add(blockedIds[i]);
    }
  }

  private rebuildBlockedStateIndex(): void {
    this.blockedMetaStates.clear();
    this.blockedStates.forEach((state: BlockedState) => {
      const meta: string = SongKey.metaSec(state.title, state.artist, state.album, state.durationSec);
      const existing: BlockedState | undefined = this.blockedMetaStates.get(meta);
      if (existing === undefined || state.updatedAt > existing.updatedAt) {
        this.blockedMetaStates.set(meta, state);
      }
    });
  }

  private songBlockedByState(song: Song): boolean {
    const key: string = SongKey.of(song);
    const exact: BlockedState | undefined = this.blockedStates.get(key);
    if (exact !== undefined) {
      return exact.blocked;
    }
    const meta: string = SongKey.meta(song.title, song.artist, song.album, song.durationMs);
    const fallback: BlockedState | undefined = this.blockedMetaStates.get(meta);
    return fallback !== undefined && fallback.blocked;
  }

  /** 根据已记录的屏蔽状态重建本机 blockedIds；返回列表是否变化。 */
  private rebuildBlockedIdsFromStates(): boolean {
    const songs: Song[] = this.host.getSongs();
    const ids: string[] = [];
    const set: Set<string> = new Set<string>();
    for (let i = 0; i < songs.length; i++) {
      const song: Song = songs[i];
      if (this.songBlockedByState(song)) {
        ids.push(song.id);
        set.add(song.id);
      }
    }
    const currentIds: string[] = this.host.getBlockedIds();
    let changed: boolean = ids.length !== currentIds.length;
    if (!changed) {
      for (let i = 0; i < ids.length; i++) {
        if (ids[i] !== currentIds[i]) {
          changed = true;
          break;
        }
      }
    }
    this.host.setBlockedIds(ids);
    this.blockedSet = set;
    return changed;
  }

  private updateBlockedState(song: Song, blocked: boolean): void {
    this.writeBlockedState(song, blocked);
    this.rebuildBlockedStateIndex();
    this.saveBlockedStates();
  }

  private writeBlockedState(song: Song, blocked: boolean): void {
    const key: string = SongKey.of(song);
    const existing: BlockedState | undefined = this.blockedStates.get(key);
    const state: BlockedState = existing !== undefined ? existing : new BlockedState();
    state.songKey = key;
    state.title = song.title;
    state.artist = song.artist;
    state.album = song.album;
    state.durationSec = Math.round(song.durationMs / MS_PER_SECOND);
    state.blocked = blocked;
    state.updatedAt = Date.now();
    this.blockedStates.set(key, state);
  }

  /** 当前歌曲被屏蔽后的处理：从队列移除并切到下一首或停止。 */
  private handleCurrentBlocked(songId: string): void {
    this.handleBlockedIds(new Set<string>([songId]));
  }

  private handleBlockedIds(blockedIds: Set<string>): void {
    const queueIds: string[] = this.host.getPlayQueueIds();
    let queueChanged: boolean = false;
    let currentQueueIndex: number = -1;
    for (let i = 0; i < queueIds.length; i++) {
      if (blockedIds.has(queueIds[i])) {
        queueChanged = true;
        break;
      }
    }
    if (queueChanged) {
      const queueCurrent: Song | undefined = this.host.getCurrentSong();
      if (queueCurrent !== undefined && blockedIds.has(queueCurrent.id)) {
        currentQueueIndex = queueIds.indexOf(queueCurrent.id);
      }
      if (currentQueueIndex >= 0) {
        this.host.setQueueRemovedAt(currentQueueIndex);
      }
      this.host.setPlayQueueIds(queueIds.filter((id: string) => !blockedIds.has(id)));
      this.host.bumpQueueVersion();
    }
    const songs: Song[] = this.host.getSongs();
    const current: Song | undefined = songs[this.host.getCurrentIndex()];
    if (current !== undefined && blockedIds.has(current.id)) {
      if (this.host.isPlaying()) {
        this.host.nextTrack();
      } else {
        const nextIndex: number = this.host.nextPlayableIndex(this.host.getCurrentIndex() + 1, 1);
        this.host.setPlaying(false);
        this.host.setPositionMs(0);
        if (nextIndex >= 0) {
          this.host.setCurrentIndex(nextIndex);
          this.host.setDurationMs(songs[nextIndex].durationMs);
          this.host.saveProgress();
        } else {
          this.host.setCurrentIndex(-1);
          this.host.setDurationMs(0);
          this.settings.putString('lastSongId', '');
          this.settings.putNumber('lastPosition', 0);
        }
        this.audio.stop().then(() => {
          if (nextIndex < 0) {
            return;
          }
          const nextSong: Song = songs[nextIndex];
          const currentSong: Song | undefined = this.host.getCurrentSong();
          if (this.host.getCurrentIndex() !== nextIndex || currentSong === undefined ||
            currentSong.id !== nextSong.id) {
            return;
          }
          // stop 会清空音频侧当前曲；先恢复展示歌，再把歌词写到新 assetId。
          this.audio.setDisplaySong(nextSong, this.host.isFavorite(nextSong.id));
          this.host.loadLyricsFromCache(nextSong);
        }).catch((err: BusinessError) => {
          Logger.warn('Player', `stop blocked song failed: ${err.message}`);
        });
      }
    }
  }

  private saveBlockedIds(): void {
    this.blocked.saveBlockedIds(this.host.getBlockedIds());
  }
}
