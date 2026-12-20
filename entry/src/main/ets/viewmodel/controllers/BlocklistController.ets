import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { MS_PER_SECOND } from '../../common/Constants';
import { Logger } from '../../common/Logger';
import { noteFailure } from '../../common/BackgroundFailure';
import { SongKey } from '../../common/SongKey';
import { Song } from '../../model/Song';
import { BlocklistState } from '../../model/BlocklistState';
import { SettingsAccess } from '../../common/SettingsAccess';
import { AudioService } from '../../service/AudioService';
import { BlocklistSongsStore } from '../../service/storage/BlocklistSongsStore';
import { LibraryStatusAccess } from '../../service/storage/LibraryDataAccess';
import { LibraryLoadStatus } from '../../service/storage/LibraryLoadStatus';
import { cloudTableSyncService } from '../../service/CloudTableSyncService';
import { collectNewBlocklistIds } from './BlocklistBatchRules';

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
  getBlocklistIds: () => string[];
  setBlocklistIds: (ids: string[]) => void;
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
  private blocklistStore: BlocklistSongsStore;
  private status: LibraryStatusAccess;
  private settings: SettingsAccess;
  private audio: AudioService;
  private host: BlocklistHost;
  private blocklistSet: Set<string> = new Set<string>();
  private blocklistStates: Map<string, BlocklistState> = new Map<string, BlocklistState>();
  private blocklistMetaStates: Map<string, BlocklistState> = new Map<string, BlocklistState>();

  constructor(blocklistStore: BlocklistSongsStore, status: LibraryStatusAccess, settings: SettingsAccess,
    audio: AudioService, host: BlocklistHost) {
    this.blocklistStore = blocklistStore;
    this.status = status;
    this.settings = settings;
    this.audio = audio;
    this.host = host;
  }

  /** 启动时读取本机名单并加载状态。 */
  initialize(): void {
    this.host.setBlocklistIds(this.blocklistStore.loadBlocklistIds());
    this.rebuildSet();
    this.loadAndReconcileBlocklistStates();
  }

  isBlocklisted(songId: string): boolean {
    return this.blocklistSet.has(songId);
  }

  /** 启动时加载屏蔽状态；把旧版 blocklistIds 补齐为状态记录并重建本机名单。 */
  loadAndReconcileBlocklistStates(): void {
    const loaded: BlocklistState[] = this.blocklistStore.loadBlocklistStates();
    const status: LibraryLoadStatus = this.status.getLoadStatus();
    const statesOk: boolean = !status.blocklistStatesFailed;
    const idsOk: boolean = !status.blocklistIdsFailed;
    if (!statesOk) {
      Logger.warn('Storage', 'blocked states load failed; keep current state');
      return;
    }
    this.blocklistStates.clear();
    for (let i = 0; i < loaded.length; i++) {
      this.blocklistStates.set(loaded[i].songKey, loaded[i]);
    }
    let changed: boolean = false;
    const blocklistIds: string[] = this.host.getBlocklistIds();
    for (let i = 0; i < blocklistIds.length; i++) {
      const song: Song | undefined = this.host.getSongById(blocklistIds[i]);
      if (song === undefined) {
        continue;
      }
      const key: string = SongKey.of(song);
      if (!this.blocklistStates.has(key)) {
        const state: BlocklistState = new BlocklistState();
        state.songKey = key;
        state.title = song.title;
        state.artist = song.artist;
        state.album = song.album;
        state.durationSec = Math.round(song.durationMs / MS_PER_SECOND);
        state.blocked = true;
        state.updatedAt = Date.now();
        this.blocklistStates.set(key, state);
        changed = true;
      }
    }
    this.rebuildBlocklistStateIndex();
    if (!idsOk) {
      Logger.warn('Storage', 'blocked ids load failed; skip id rebuild');
      return;
    }
    const idsChanged: boolean = this.rebuildBlocklistIdsFromStates();
    if (changed || idsChanged) {
      this.saveBlocklistStates(false);
    }
    if (idsChanged) {
      this.saveBlocklistIds();
    }
  }

  saveBlocklistStates(syncCloud: boolean = true): void {
    const states: BlocklistState[] = [];
    this.blocklistStates.forEach((state: BlocklistState) => {
      states.push(state);
    });
    this.blocklistStore.saveBlocklistStates(states);
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (!syncCloud || context === undefined || !this.host.cloudAccountLoggedIn()) {
      return;
    }
    cloudTableSyncService.tables.upsertBlocklistStates(context, states).catch((err: BusinessError) => {
      noteFailure('Blocklist', 'upsertBlocklistStates', err);
    });
  }

  /** 拉取云端屏蔽状态，按 updatedAt 合并，并把本机较新的记录回传。 */
  async syncBlocklistStatesWithCloud(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn() ||
      !cloudTableSyncService.hasBlocklistStateTable()) {
      return;
    }
    try {
      const cloudRows: BlocklistState[] = await cloudTableSyncService.tables.queryBlocklistStates();
      const current: Song | undefined = this.host.getCurrentSong();
      const wasBlocklisted: boolean = current !== undefined && this.isBlocklisted(current.id);
      let localChanged: boolean = false;
      const toPush: BlocklistState[] = [];
      const cloudKeys: Set<string> = new Set<string>();
      for (const row of cloudRows) {
        cloudKeys.add(row.songKey);
        const local: BlocklistState | undefined = this.blocklistStates.get(row.songKey);
        if (local === undefined || row.updatedAt > local.updatedAt) {
          this.blocklistStates.set(row.songKey, row);
          localChanged = true;
        } else if (local.updatedAt > row.updatedAt) {
          toPush.push(local);
        }
      }
      this.blocklistStates.forEach((state: BlocklistState, key: string) => {
        if (!cloudKeys.has(key)) {
          toPush.push(state);
        }
      });
      if (localChanged) {
        this.rebuildBlocklistStateIndex();
        const idsChanged: boolean = this.rebuildBlocklistIdsFromStates();
        this.saveBlocklistStates(false);
        if (idsChanged) {
          this.saveBlocklistIds();
        }
        if (!wasBlocklisted && current !== undefined && this.isBlocklisted(current.id)) {
          this.handleCurrentBlocklisted(current.id);
        }
        Logger.info('CloudSync', `blockedstates merged from cloud: ${cloudRows.length}`);
      }
      if (toPush.length > 0) {
        cloudTableSyncService.tables.upsertBlocklistStates(context, toPush).catch((err: BusinessError) => {
          noteFailure('Blocklist', 'pushMergedBlocklistStates', err);
        });
      }
    } catch (error) {
      const err = error as BusinessError;
      noteFailure('CloudSync', 'syncBlocklistStatesWithCloud', err);
    }
  }

  /** 歌曲导入完成后，把已记录的屏蔽状态应用到新歌曲。 */
  applyBlocklistStatesToNewSongs(): void {
    if (this.blocklistStates.size === 0) {
      return;
    }
    const songs: Song[] = this.host.getSongs();
    const current: Song | undefined = songs[this.host.getCurrentIndex()];
    const wasBlocklisted: boolean = current !== undefined && this.isBlocklisted(current.id);
    const changed: boolean = this.rebuildBlocklistIdsFromStates();
    if (!changed) {
      return;
    }
    this.saveBlocklistIds();
    if (!wasBlocklisted && current !== undefined && this.isBlocklisted(current.id)) {
      this.handleCurrentBlocklisted(current.id);
    }
  }

  /** 屏蔽歌曲：从列表与队列中移除；若正在播放则自动跳到下一首。 */
  blockSong(songId: string): boolean {
    return this.blockSongs([songId]) > 0;
  }

  /** 批量屏蔽歌曲，返回实际新增数量；队列与当前曲处理只执行一次。 */
  blockSongs(songIds: string[]): number {
    const currentIds: string[] = this.host.getBlocklistIds();
    const newly: string[] = collectNewBlocklistIds(currentIds, songIds);
    if (newly.length === 0) {
      return 0;
    }
    const newlySet: Set<string> = new Set<string>(newly);
    for (let i = 0; i < newly.length; i++) {
      this.blocklistSet.add(newly[i]);
    }
    this.host.setBlocklistIds(currentIds.concat(newly));
    this.rebuildSet();
    this.saveBlocklistIds();
    let statesChanged: boolean = false;
    for (let i = 0; i < newly.length; i++) {
      const song: Song | undefined = this.host.getSongById(newly[i]);
      if (song === undefined) {
        continue;
      }
      this.writeBlocklistState(song, true);
      statesChanged = true;
    }
    if (statesChanged) {
      this.rebuildBlocklistStateIndex();
      this.saveBlocklistStates();
    }
    this.handleBlocklistIds(newlySet);
    return newly.length;
  }

  unblockSong(songId: string): void {
    const index: number = this.host.getBlocklistIds().indexOf(songId);
    if (index < 0) {
      return;
    }
    const song: Song | undefined = this.host.getSongById(songId);
    this.blocklistSet.delete(songId);
    const next: string[] = this.host.getBlocklistIds().slice();
    next.splice(index, 1);
    this.host.setBlocklistIds(next);
    this.rebuildSet();
    this.saveBlocklistIds();
    if (song !== undefined) {
      this.updateBlocklistState(song, false);
    }
  }

  unblockAll(): void {
    const blocklistIds: string[] = this.host.getBlocklistIds();
    if (blocklistIds.length === 0) {
      return;
    }
    for (let i = 0; i < blocklistIds.length; i++) {
      const song: Song | undefined = this.host.getSongById(blocklistIds[i]);
      if (song === undefined) {
        continue;
      }
      const key: string = SongKey.of(song);
      const existing: BlocklistState | undefined = this.blocklistStates.get(key);
      const state: BlocklistState = existing !== undefined ? existing : new BlocklistState();
      state.songKey = key;
      state.title = song.title;
      state.artist = song.artist;
      state.album = song.album;
      state.durationSec = Math.round(song.durationMs / MS_PER_SECOND);
      state.blocked = false;
      state.updatedAt = Date.now();
      this.blocklistStates.set(key, state);
    }
    this.rebuildBlocklistStateIndex();
    this.saveBlocklistStates();
    this.blocklistSet.clear();
    this.host.setBlocklistIds([]);
    this.rebuildSet();
    this.saveBlocklistIds();
  }

  /** 屏蔽名单中的歌曲（按音乐库顺序，已删除的自动忽略）。返回的数组只读。 */
  blocklistSongs(): Song[] {
    const result: Song[] = [];
    const blocklistIds: string[] = this.host.getBlocklistIds();
    for (let i = 0; i < blocklistIds.length; i++) {
      const song: Song | undefined = this.host.getSongById(blocklistIds[i]);
      if (song !== undefined) {
        result.push(song);
      }
    }
    return result;
  }

  private rebuildSet(): void {
    this.blocklistSet.clear();
    const blocklistIds: string[] = this.host.getBlocklistIds();
    for (let i = 0; i < blocklistIds.length; i++) {
      this.blocklistSet.add(blocklistIds[i]);
    }
  }

  private rebuildBlocklistStateIndex(): void {
    this.blocklistMetaStates.clear();
    this.blocklistStates.forEach((state: BlocklistState) => {
      const meta: string = SongKey.metaSec(state.title, state.artist, state.album, state.durationSec);
      const existing: BlocklistState | undefined = this.blocklistMetaStates.get(meta);
      if (existing === undefined || state.updatedAt > existing.updatedAt) {
        this.blocklistMetaStates.set(meta, state);
      }
    });
  }

  private songBlockedByState(song: Song): boolean {
    const key: string = SongKey.of(song);
    const exact: BlocklistState | undefined = this.blocklistStates.get(key);
    if (exact !== undefined) {
      return exact.blocked;
    }
    const meta: string = SongKey.meta(song.title, song.artist, song.album, song.durationMs);
    const fallback: BlocklistState | undefined = this.blocklistMetaStates.get(meta);
    return fallback !== undefined && fallback.blocked;
  }

  /** 根据已记录的屏蔽状态重建本机 blocklistIds；返回列表是否变化。 */
  private rebuildBlocklistIdsFromStates(): boolean {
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
    const currentIds: string[] = this.host.getBlocklistIds();
    let changed: boolean = ids.length !== currentIds.length;
    if (!changed) {
      for (let i = 0; i < ids.length; i++) {
        if (ids[i] !== currentIds[i]) {
          changed = true;
          break;
        }
      }
    }
    this.host.setBlocklistIds(ids);
    this.blocklistSet = set;
    return changed;
  }

  private updateBlocklistState(song: Song, blocked: boolean): void {
    this.writeBlocklistState(song, blocked);
    this.rebuildBlocklistStateIndex();
    this.saveBlocklistStates();
  }

  private writeBlocklistState(song: Song, blocked: boolean): void {
    const key: string = SongKey.of(song);
    const existing: BlocklistState | undefined = this.blocklistStates.get(key);
    const state: BlocklistState = existing !== undefined ? existing : new BlocklistState();
    state.songKey = key;
    state.title = song.title;
    state.artist = song.artist;
    state.album = song.album;
    state.durationSec = Math.round(song.durationMs / MS_PER_SECOND);
    state.blocked = blocked;
    state.updatedAt = Date.now();
    this.blocklistStates.set(key, state);
  }

  /** 当前歌曲被屏蔽后的处理：从队列移除并切到下一首或停止。 */
  private handleCurrentBlocklisted(songId: string): void {
    this.handleBlocklistIds(new Set<string>([songId]));
  }

  private handleBlocklistIds(blocklistIds: Set<string>): void {
    const queueIds: string[] = this.host.getPlayQueueIds();
    let queueChanged: boolean = false;
    let currentQueueIndex: number = -1;
    for (let i = 0; i < queueIds.length; i++) {
      if (blocklistIds.has(queueIds[i])) {
        queueChanged = true;
        break;
      }
    }
    if (queueChanged) {
      const queueCurrent: Song | undefined = this.host.getCurrentSong();
      if (queueCurrent !== undefined && blocklistIds.has(queueCurrent.id)) {
        currentQueueIndex = queueIds.indexOf(queueCurrent.id);
      }
      if (currentQueueIndex >= 0) {
        this.host.setQueueRemovedAt(currentQueueIndex);
      }
      this.host.setPlayQueueIds(queueIds.filter((id: string) => !blocklistIds.has(id)));
      this.host.bumpQueueVersion();
    }
    const songs: Song[] = this.host.getSongs();
    const current: Song | undefined = songs[this.host.getCurrentIndex()];
    if (current !== undefined && blocklistIds.has(current.id)) {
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

  private saveBlocklistIds(): void {
    this.blocklistStore.saveBlocklistIds(this.host.getBlocklistIds());
  }
}
