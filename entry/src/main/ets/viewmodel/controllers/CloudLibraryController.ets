import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { MS_PER_SECOND } from '../../common/Constants';
import { Logger } from '../../common/Logger';
import { noteFailure, settleBackground } from '../../common/SafeTask';
import { I18n } from '../../common/I18n';
import { SongKey } from '../../common/SongKey';
import { TOAST_DEFAULT_MS } from '../../common/Timing';
import { Song } from '../../model/Song';
import { Playlist, FAVORITE_PLAYLIST_ID } from '../../model/Playlist';
import { PlaylistMemberRow } from '../../model/PlaylistMemberRow';
import { SongMetaRow } from '../../model/SongMetaRow';
import { SongFileRow } from '../../model/SongFileRow';
import { CoverFileRow } from '../../model/CoverFileRow';
import { CloudBadgeUiState } from '../../model/CloudBadgeUiState';
import { CloudSyncBadgeState } from '../../model/CloudSyncBadgeState';
import { CloudSyncPhase } from '../../model/CloudSyncState';
import { PlayStat } from '../../model/PlayStat';
import { AccountService } from '../../service/AccountService';
import { CacheService } from '../../service/CacheService';
import { cloudSyncService } from '../../service/CloudSyncService';
import {
  buildCloudOnlySong, mergeCloudPlaylists, PlaylistMergeResult
} from '../../service/cloud/CloudLibraryMerge';
import { PlayStatsController } from './PlayStatsController';
import { PlaylistController } from './PlaylistController';
import { CloudAudioController } from './CloudAudioController';
import { CloudCoverController } from './CloudCoverController';
import { BlocklistController } from './BlocklistController';
import { CoverController } from './CoverController';
import { LyricsController } from './LyricsController';
import { LibraryMutationController } from './LibraryMutationController';

const SONG_META_PUSH_DEBOUNCE_MS: number = 5000;
const CLOUD_SYNC_RELOAD_DEBOUNCE_MS: number = 250;
/** 接续查找云端歌曲时最多等待一次云端同步的时间。 */
const CONTINUATION_CLOUD_SYNC_TIMEOUT_MS: number = 8000;

/** 云同步编排/状态控制器需要宿主提供的观察状态与曲库联动口。 */
export interface CloudLibraryHost {
  getContext: () => common.UIAbilityContext | undefined;
  cloudAccountLoggedIn: () => boolean;
  getSongs: () => Song[];
  setSongs: (songs: Song[]) => void;
  getPlaylists: () => Playlist[];
  setPlaylists: (playlists: Playlist[]) => void;
  getCurrentIndex: () => number;
  setCurrentIndex: (index: number) => void;
  setPlaying: (playing: boolean) => void;
  setSeeking: (seeking: boolean) => void;
  setPositionMs: (positionMs: number) => void;
  setDurationMs: (durationMs: number) => void;
  getPlayQueueIds: () => string[];
  setPlayQueueIds: (ids: string[]) => void;
  bumpQueueVersion: () => void;
  getCloudSourceFilterAvailable: () => boolean;
  setCloudSourceFilterAvailable: (available: boolean) => void;
  getCloudBadge: () => CloudBadgeUiState;
  setCloudBadge: (state: CloudBadgeUiState) => void;
  getCloudAudioCount: () => number;
  setCloudAudioCount: (count: number) => void;
  getCloudAudioBytes: () => number;
  setCloudAudioBytes: (bytes: number) => void;
  bumpLibraryVersion: () => void;
  selectHighlightedSongIfNeeded: () => void;
  bumpPlaylistVersion: () => void;
  songById: (id: string) => Song | undefined;
  currentSong: () => Song | undefined;
  indexOfId: (id: string) => number;
  isFavorite: (id: string) => boolean;
  saveProgress: () => void;
  rebuildSongIndex: () => void;
  playIndex: (index: number) => void;
  mergeCloudPlayCounts: (metas: SongMetaRow[]) => boolean;
  removeCloudOnlyEntries: (ids: string[]) => Promise<void>;
  invalidateAccountCache: () => void;
  showToast: (message: string, durationMs?: number) => void;
}

/** 云同步编排：账号事件、同步通知、云曲库重载、歌单拉取合并、删除对齐。 */
export class CloudLibraryController {
  private cache: CacheService;
  private host: CloudLibraryHost;
  private playStats: PlayStatsController;
  private playlists: PlaylistController;
  private cloudAudio: CloudAudioController;
  private cloudCovers: CloudCoverController;
  private blocklist: BlocklistController;
  private covers: CoverController;
  private lyrics: LyricsController;
  private libraryOps: LibraryMutationController;
  private songMetaPushToken: number = 0;
  private songMetaPushTimer: number = -1;
  private cloudSyncReloadTimer: number = -1;
  private restoringCloudLibrary: boolean = false;
  private reconcilingDeletedSongs: boolean = false;
  private pullingCloudAudio: boolean = false;

  constructor(cache: CacheService, host: CloudLibraryHost, playStats: PlayStatsController,
    playlists: PlaylistController, cloudAudio: CloudAudioController, cloudCovers: CloudCoverController,
    blocklist: BlocklistController, covers: CoverController, lyrics: LyricsController,
    libraryOps: LibraryMutationController) {
    this.cache = cache;
    this.host = host;
    this.playStats = playStats;
    this.playlists = playlists;
    this.cloudAudio = cloudAudio;
    this.cloudCovers = cloudCovers;
    this.blocklist = blocklist;
    this.covers = covers;
    this.lyrics = lyrics;
    this.libraryOps = libraryOps;
  }

  private badge(): CloudBadgeUiState {
    return this.host.getCloudBadge();
  }

  private copyBadge(): CloudBadgeUiState {
    const current: CloudBadgeUiState = this.badge();
    const next: CloudBadgeUiState = new CloudBadgeUiState();
    // 未变化的 Set 复用引用；只有修改字段时才创建新 Set。
    next.songFileKeys = current.songFileKeys;
    next.songUploadingKeys = current.songUploadingKeys;
    next.songStatusReady = current.songStatusReady;
    next.playlistKeys = current.playlistKeys;
    next.pendingPlaylistKeys = current.pendingPlaylistKeys;
    next.playlistStatusReady = current.playlistStatusReady;
    next.syncing = current.syncing;
    return next;
  }

  private patchBadge(mutator: (next: CloudBadgeUiState) => void): void {
    const next: CloudBadgeUiState = this.copyBadge();
    mutator(next);
    this.host.setCloudBadge(next);
  }

  /** 账号/同步状态变化时强制替换一次快照，触发角标重算。 */
  private touchBadge(): void {
    this.host.setCloudBadge(this.copyBadge());
  }

  refreshSourceFilterAvailable(): void {
    // 登录、退出或开关云同步后登录态/开关可能刚变化：先让 PlayerViewModel 的账号缓存失效，
    // 否则会继续使用登录前的 false，导致来源切换、歌单/曲库/云端音频刷新全部被拦截。
    this.host.invalidateAccountCache();
    const available: boolean = this.host.cloudAccountLoggedIn();
    if (available === this.host.getCloudSourceFilterAvailable()) {
      return;
    }
    this.host.setCloudSourceFilterAvailable(available);
    // 云端可用性变化会同时影响歌曲/歌单云角标；替换快照让列表行立即重算。
    this.touchBadge();
  }

  /** 封面右下角云端角标状态；未开启音频同步或未登录时隐藏。 */
  cloudSyncBadgeState(song: Song, badge: CloudBadgeUiState): number {
    if (!this.host.cloudAccountLoggedIn()) {
      return CloudSyncBadgeState.HIDDEN;
    }
    if (this.cloudAudio.isDownloading(song.id)) {
      return CloudSyncBadgeState.DOWNLOADING;
    }
    const key: string = SongKey.of(song);
    if (key.length > 0 && badge.songUploadingKeys.has(key)) {
      return CloudSyncBadgeState.UPLOADING;
    }
    if (!badge.songStatusReady) {
      return CloudSyncBadgeState.LOADING;
    }
    if (key.length === 0) {
      return CloudSyncBadgeState.NOT_UPLOADED;
    }
    if (song.cloudOnly) {
      return CloudSyncBadgeState.UPLOADED;
    }
    if (badge.songFileKeys.has(key)) {
      return CloudSyncBadgeState.CLOUD_AND_LOCAL;
    }
    return CloudSyncBadgeState.NOT_UPLOADED;
  }

  /** 歌单封面右下角云同步状态；未登录与收藏歌单隐藏。 */
  playlistCloudState(playlist: Playlist, badge: CloudBadgeUiState): number {
    if (playlist.id === FAVORITE_PLAYLIST_ID || !this.host.cloudAccountLoggedIn()) {
      return CloudSyncBadgeState.HIDDEN;
    }
    if (badge.pendingPlaylistKeys.has(playlist.id)) {
      return CloudSyncBadgeState.UPLOADING;
    }
    if (badge.syncing) {
      return CloudSyncBadgeState.LOADING;
    }
    if (!badge.playlistStatusReady) {
      return CloudSyncBadgeState.LOADING;
    }
    if (badge.playlistKeys.has(playlist.id)) {
      return CloudSyncBadgeState.UPLOADED;
    }
    return CloudSyncBadgeState.NOT_UPLOADED;
  }

  isCloudSongDownloading(songId: string): boolean {
    return this.cloudAudio.isDownloading(songId);
  }

  isRestoringLibrary(): boolean {
    return this.restoringCloudLibrary;
  }

  markCloudUploading(rows: SongFileRow[]): void {
    const badge: CloudBadgeUiState = this.badge();
    const uploading: Set<string> = new Set<string>(badge.songUploadingKeys);
    let changed: boolean = false;
    for (const row of rows) {
      if (row.songKey.length > 0 && !badge.songFileKeys.has(row.songKey) &&
        !uploading.has(row.songKey)) {
        uploading.add(row.songKey);
        changed = true;
      }
    }
    if (changed) {
      this.patchBadge((next: CloudBadgeUiState) => {
        next.songUploadingKeys = uploading;
      });
    }
  }

  clearCloudStatusForKeys(keys: string[]): void {
    const badge: CloudBadgeUiState = this.badge();
    const files: Set<string> = new Set<string>(badge.songFileKeys);
    const uploading: Set<string> = new Set<string>(badge.songUploadingKeys);
    let changed: boolean = false;
    for (const key of keys) {
      if (files.delete(key)) {
        changed = true;
      }
      if (uploading.delete(key)) {
        changed = true;
      }
    }
    if (changed) {
      this.patchBadge((next: CloudBadgeUiState) => {
        next.songFileKeys = files;
        next.songUploadingKeys = uploading;
      });
    }
  }

  clearCloudUploadingForSongs(songs: Song[]): void {
    const badge: CloudBadgeUiState = this.badge();
    const uploading: Set<string> = new Set<string>(badge.songUploadingKeys);
    let changed: boolean = false;
    for (const song of songs) {
      const key: string = SongKey.of(song);
      if (key.length > 0 && uploading.delete(key)) {
        changed = true;
      }
    }
    if (changed) {
      this.patchBadge((next: CloudBadgeUiState) => {
        next.songUploadingKeys = uploading;
      });
    }
  }

  async refreshCloudFileStatusFromDb(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return;
    }
    const ready: boolean = await cloudSyncService.init(context);
    if (!ready) {
      return;
    }
    const rows: SongFileRow[] = await cloudSyncService.querySongFiles();
    const coverRows: CoverFileRow[] = await cloudSyncService.queryCoverFiles();
    this.refreshCloudFileKeys(rows, coverRows);
  }

  async refreshCloudAudioUsage(): Promise<void> {
    await this.refreshCloudFileStatusFromDb();
  }

  /** 主动拉取 songfiles；不依赖 autoSync 通知，避免其他设备手动上传后本机不刷新。 */
  async pullCloudAudioFromCloud(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn() ||
      this.cloudAudio.isBusy() || this.pullingCloudAudio) {
      return;
    }
    this.pullingCloudAudio = true;
    try {
      const ok: boolean = await cloudSyncService.syncSongFilesNow(context,
        relationalStore.SyncMode.SYNC_MODE_CLOUD_FIRST);
      if (!ok) {
        return;
      }
      await this.reconcileCloudAudioEntriesFromCloud();
      await this.reloadCloudLibrary();
      await this.refreshCloudAudioUsage();
      // songfiles 已是刚同步的最新结果，此时才安全地恢复中断上传并清理历史孤儿。
      await this.cloudAudio.recoverPendingUploads();
      await this.cloudAudio.reconcileOrphanArtifacts();
      // 按“已发布音频”筛选补齐 songmeta/封面。
      this.pushSongMeta();
      this.cloudCovers.pushSongCovers();
    } finally {
      this.pullingCloudAudio = false;
    }
  }

  async pushPlaylistToCloud(playlist: Playlist): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || playlist.id.length === 0 ||
      playlist.id === FAVORITE_PLAYLIST_ID || !this.host.cloudAccountLoggedIn()) {
      return;
    }
    const pending: Set<string> = new Set<string>(this.badge().pendingPlaylistKeys);
    pending.add(playlist.id);
    this.patchBadge((next: CloudBadgeUiState) => {
      next.pendingPlaylistKeys = pending;
    });
    try {
      const ok: boolean = await cloudSyncService.upsertPlaylists(context, [playlist]);
      if (ok) {
        const current: CloudBadgeUiState = this.badge();
        if (!current.playlistKeys.has(playlist.id)) {
          const nextKeys: Set<string> = new Set<string>(current.playlistKeys);
          nextKeys.add(playlist.id);
          this.patchBadge((next: CloudBadgeUiState) => {
            next.playlistKeys = nextKeys;
          });
        }
      }
    } finally {
      const current: CloudBadgeUiState = this.badge();
      const nextPending: Set<string> = new Set<string>(current.pendingPlaylistKeys);
      nextPending.delete(playlist.id);
      this.patchBadge((next: CloudBadgeUiState) => {
        next.pendingPlaylistKeys = nextPending;
      });
    }
  }

  async removePlaylistFromCloud(id: string): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || id === FAVORITE_PLAYLIST_ID || !this.host.cloudAccountLoggedIn()) {
      return;
    }
    const removed: boolean = await cloudSyncService.deletePlaylistRow(context, id);
    await cloudSyncService.deletePlaylistMembers(context, id);
    if (removed) {
      const current: CloudBadgeUiState = this.badge();
      const nextPlaylistKeys: Set<string> = new Set<string>(current.playlistKeys);
      nextPlaylistKeys.delete(id);
      const nextPending: Set<string> = new Set<string>(current.pendingPlaylistKeys);
      nextPending.delete(id);
      this.patchBadge((next: CloudBadgeUiState) => {
        next.playlistKeys = nextPlaylistKeys;
        next.pendingPlaylistKeys = nextPending;
      });
    }
  }

  async onAccountLoggedIn(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context !== undefined) {
      await cloudSyncService.restoreAfterLogin(context);
    }
    this.refreshSourceFilterAvailable();
    this.patchBadge((next: CloudBadgeUiState) => {
      next.songStatusReady = false;
      next.playlistStatusReady = false;
      next.playlistKeys = new Set<string>();
      next.pendingPlaylistKeys = new Set<string>();
    });
    this.pushSongMeta(true);
    this.cloudCovers.pushSongCovers(true);
    if (context !== undefined) {
      this.prepareLocalPlaylistsForSync().then(() => {
        return cloudSyncService.syncNow(context);
      }).then(() => {
        this.scheduleCloudSyncChanged();
        return this.refreshCloudFileStatusFromDb();
      }).catch((err: BusinessError) => {
        noteFailure('CloudLibrary', 'enable sync chain', err);
        this.refreshCloudFileStatusFromDb().catch((refreshErr: BusinessError) => {
          noteFailure('CloudLibrary', 'refreshCloudFileStatusFromDb after failure', refreshErr);
        });
      });
    }
  }

  onAccountLoggedOut(): void {
    this.cloudAudio.resetAccountState();
    this.cloudCovers.clear();
    this.patchBadge((next: CloudBadgeUiState) => {
      next.songFileKeys = new Set<string>();
      next.songUploadingKeys = new Set<string>();
      next.songStatusReady = false;
      next.playlistKeys = new Set<string>();
      next.pendingPlaylistKeys = new Set<string>();
      next.playlistStatusReady = false;
    });
    if (this.cloudSyncReloadTimer >= 0) {
      clearTimeout(this.cloudSyncReloadTimer);
      this.cloudSyncReloadTimer = -1;
    }
    this.cache.flushCoverSources();
    this.refreshSourceFilterAvailable();
  }

  async purgeCloudOnlySongsForLogout(): Promise<void> {
    const ids: string[] = [];
    const songs: Song[] = this.host.getSongs();
    for (const song of songs) {
      if (song.cloudOnly) {
        ids.push(song.id);
      }
    }
    if (ids.length === 0) {
      return;
    }
    await this.host.removeCloudOnlyEntries(ids);
  }

  onCloudSyncDisabled(): void {
    this.host.invalidateAccountCache();
    this.cloudCovers.clear();
    if (this.cloudSyncReloadTimer >= 0) {
      clearTimeout(this.cloudSyncReloadTimer);
      this.cloudSyncReloadTimer = -1;
    }
    this.cache.flushCoverSources();
  }

  /** 组装本机全部歌曲元数据并交给云同步服务防抖上传。 */
  pushSongMeta(fullUpload: boolean = false): void {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn() || this.cache.didSongsLoadFail()) {
      return;
    }
    const token: number = ++this.songMetaPushToken;
    if (fullUpload) {
      if (this.songMetaPushTimer >= 0) {
        clearTimeout(this.songMetaPushTimer);
        this.songMetaPushTimer = -1;
      }
      this.pushSongMetaAsync(context, token, true).catch((err: BusinessError) => {
        noteFailure('CloudLibrary', 'pushSongMeta full', err);
      });
      return;
    }
    if (this.songMetaPushTimer >= 0) {
      return;
    }
    this.songMetaPushTimer = setTimeout(() => {
      this.songMetaPushTimer = -1;
      const flushToken: number = ++this.songMetaPushToken;
      this.pushSongMetaAsync(context, flushToken, false).catch((err: BusinessError) => {
        noteFailure('CloudLibrary', 'pushSongMeta debounced', err);
      });
    }, SONG_META_PUSH_DEBOUNCE_MS);
  }

  buildSongMetaRows(songs?: Song[]): SongMetaRow[] {
    const rows: SongMetaRow[] = [];
    const source: Song[] = songs !== undefined ? songs : this.host.getSongs();
    for (let i = 0; i < source.length; i++) {
      const song: Song = source[i];
      const songKey: string = SongKey.of(song);
      if (songKey.length === 0) {
        continue;
      }
      const stat: PlayStat | undefined = this.playStats.statForKey(songKey);
      const row: SongMetaRow = new SongMetaRow();
      row.songKey = songKey;
      row.title = song.title;
      row.artist = song.artist;
      row.album = song.album;
      row.durationSec = Math.round(song.durationMs / MS_PER_SECOND);
      row.sizeBytes = Math.max(0, Math.round(song.size));
      row.playCount = stat !== undefined ? stat.count : 0;
      row.contentHash = song.contentHash;
      row.folder = song.folder;
      row.updatedAt = Math.max(song.addedAt, song.modifiedAt,
        stat !== undefined ? stat.lastPlayedAt : 0);
      rows.push(row);
    }
    return rows;
  }

  /** 合并首轮同步的多条通知，避免连续重载曲库与封面扫描。 */
  scheduleCloudSyncChanged(): void {
    if (this.cloudSyncReloadTimer >= 0) {
      clearTimeout(this.cloudSyncReloadTimer);
    }
    this.cloudSyncReloadTimer = setTimeout(() => {
      this.cloudSyncReloadTimer = -1;
      this.handleCloudSyncChanged().catch((err: BusinessError) => {
        noteFailure('CloudLibrary', 'handleCloudSyncChanged', err);
      });
    }, CLOUD_SYNC_RELOAD_DEBOUNCE_MS);
  }

  async reloadCloudLibrary(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn() || this.restoringCloudLibrary) {
      return;
    }
    this.restoringCloudLibrary = true;
    try {
      const metas: SongMetaRow[] = await cloudSyncService.querySongMeta();
      this.host.mergeCloudPlayCounts(metas);
      const files: SongFileRow[] = await cloudSyncService.querySongFiles();
      const coverRows: CoverFileRow[] = await cloudSyncService.queryCoverFiles();
      this.refreshCloudFileKeys(files, coverRows);
      Logger.info('CloudSync',
        `reload cloud library metas=${metas.length} files=${files.length} covers=${coverRows.length}`);
      this.cloudCovers.setRows(coverRows);
      const metaByKey: Map<string, SongMetaRow> = new Map<string, SongMetaRow>();
      for (const meta of metas) {
        metaByKey.set(meta.songKey, meta);
      }
      const existingKeys: Set<string> = new Set<string>();
      const songs: Song[] = this.host.getSongs();
      const wasEmpty: boolean = songs.length === 0;
      for (const song of songs) {
        existingKeys.add(SongKey.of(song));
      }
      const added: Song[] = [];
      const addedWithoutCloudCover: Song[] = [];
      for (const row of files) {
        if (existingKeys.has(row.songKey)) {
          continue;
        }
        const meta: SongMetaRow | undefined = metaByKey.get(row.songKey);
        if (meta === undefined) {
          continue;
        }
        const song: Song = buildCloudOnlySong(meta, row, Date.now());
        song.id = CacheService.newSongId();
        if (!this.cloudCovers.hasCoverForSongKey(row.songKey)) {
          addedWithoutCloudCover.push(song);
        }
        existingKeys.add(row.songKey);
        added.push(song);
      }
      if (added.length === 0) {
        this.cloudCovers.enqueue(songs);
        return;
      }
      this.host.setSongs(songs.concat(added));
      this.host.bumpLibraryVersion();
      this.cache.saveSongs(this.host.getSongs());
      this.playlists.rebuildPlaylistSongIds();
      if (wasEmpty) {
        // 首次从云端拉回曲库：选中当前高亮（列表首行）歌曲，迷你播放器随 hasCurrent 出现。
        this.host.selectHighlightedSongIfNeeded();
      }
      Logger.info('CloudSync', `added ${added.length} cloud-only song(s)`);
      this.cloudCovers.enqueue(this.host.getSongs());
      if (addedWithoutCloudCover.length > 0) {
        this.covers.fetchMissingCovers(addedWithoutCloudCover).catch((err: BusinessError) => {
          noteFailure('CloudLibrary', 'fetchMissingCloudCovers', err);
        });
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `restore cloud library failed: ${err.code} ${err.message}`);
    } finally {
      this.restoringCloudLibrary = false;
    }
  }

  /** 接续回退：账号已登录时读取云端候选；云同步开启才先刷新云端表。 */
  async loadContinuationCandidates(): Promise<Song[]> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !AccountService.load().isLoggedIn() || !cloudSyncService.isEnabled()) {
      return [];
    }
    try {
      const ready: boolean = await cloudSyncService.init(context);
      if (!ready) {
        return [];
      }
      if (cloudSyncService.isEnabled()) {
        try {
          await cloudSyncService.syncNowAndWait(context, CONTINUATION_CLOUD_SYNC_TIMEOUT_MS);
        } catch (error) {
          const err = error as BusinessError;
          Logger.warn('Continue', `cloud sync before continuation failed: ${err.code} ${err.message}`);
        }
      }
      const metas: SongMetaRow[] = await cloudSyncService.querySongMeta();
      const files: SongFileRow[] = await cloudSyncService.querySongFiles();
      const metaByKey: Map<string, SongMetaRow> = new Map<string, SongMetaRow>();
      for (const meta of metas) {
        metaByKey.set(meta.songKey, meta);
      }
      const candidates: Song[] = [];
      for (const row of files) {
        if (row.songKey.length === 0 || row.cloudPath.length === 0) {
          continue;
        }
        const meta: SongMetaRow | undefined = metaByKey.get(row.songKey);
        if (meta === undefined) {
          continue;
        }
        candidates.push(buildCloudOnlySong(meta, row, Date.now()));
      }
      Logger.info('Continue', `cloud continuation candidates=${candidates.length}`);
      return candidates;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Continue', `load cloud candidates failed: ${err.code} ${err.message}`);
      return [];
    }
  }

  /** 把接续匹配到的云端候选落为本地 cloudOnly 条目，按 SongKey 去重。 */
  ensureContinuationSongEntry(candidate: Song): Song {
    const candidateKey: string = SongKey.of(candidate);
    const songs: Song[] = this.host.getSongs();
    for (let i = 0; i < songs.length; i++) {
      const song: Song = songs[i];
      if (SongKey.of(song) !== candidateKey) {
        continue;
      }
      if (song.cloudOnly && song.cloudPath.length === 0 && candidate.cloudPath.length > 0) {
        song.cloudPath = candidate.cloudPath;
        this.cache.saveSongs(songs);
        this.host.rebuildSongIndex();
        this.host.bumpLibraryVersion();
      }
      return song;
    }
    candidate.id = CacheService.newSongId();
    this.host.setSongs(songs.concat([candidate]));
    this.cache.saveSongs(this.host.getSongs());
    this.host.bumpLibraryVersion();
    this.host.rebuildSongIndex();
    Logger.info('Continue', `cloud candidate inserted: ${candidate.id} ${candidate.title}`);
    return candidate;
  }

  /** 可写入云端 playlists 表的本地歌单；收藏固定歌单只保存在本机。 */
  localCloudPlaylists(): Playlist[] {
    const locals: Playlist[] = [];
    const playlists: Playlist[] = this.host.getPlaylists();
    for (const playlist of playlists) {
      if (playlist.id.length > 0 && playlist.id !== FAVORITE_PLAYLIST_ID) {
        locals.push(playlist);
      }
    }
    return locals;
  }

  async pushLocalPlaylistsBeforeSync(): Promise<boolean> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !AccountService.load().isLoggedIn()) {
      return false;
    }
    const previousSyncAt: number = cloudSyncService.lastPlaylistSyncAt;
    const candidates: Playlist[] = [];
    const locals: Playlist[] = this.localCloudPlaylists();
    for (const playlist of locals) {
      if (previousSyncAt <= 0 || playlist.updatedAt >= previousSyncAt) {
        candidates.push(playlist);
      }
    }
    if (candidates.length === 0) {
      return true;
    }
    const ok: boolean = await cloudSyncService.upsertPlaylists(context, candidates, false);
    Logger.info('CloudSync', `local playlists queued before sync: ${candidates.length} ok=${ok}`);
    return ok;
  }

  async prepareLocalPlaylistsForSync(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !AccountService.load().isLoggedIn()) {
      return;
    }
    await cloudSyncService.flushPendingPlaylistDeletes(context);
    await this.pushLocalPlaylistsBeforeSync();
  }

  async pullPlaylistsFromCloud(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn()) {
      return;
    }
    await this.prepareLocalPlaylistsForSync();
    const firstSync: boolean = !this.cache.getBoolean('playlistCloudMigratedV2', false);
    if (firstSync) {
      const locals: Playlist[] = this.localCloudPlaylists();
      if (locals.length > 0) {
        const pushed: boolean = await cloudSyncService.upsertPlaylists(context, locals);
        if (!pushed) {
          return;
        }
      }
      await this.playlists.pushAllPlaylistMemberships();
    }
    const previousSyncAt: number = cloudSyncService.lastPlaylistSyncAt;
    let rows: Playlist[] | undefined = await cloudSyncService.syncAndQueryPlaylists(context);
    if (rows === undefined) {
      return;
    }
    if (firstSync) {
      this.cache.putBoolean('playlistCloudMigratedV2', true);
    }
    if (rows.length === 0 && !firstSync) {
      const locals: Playlist[] = this.localCloudPlaylists();
      if (locals.length > 0) {
        const pushed: boolean = await cloudSyncService.upsertPlaylists(context, locals);
        if (!pushed) {
          return;
        }
        await this.playlists.pushAllPlaylistMemberships();
        const recovered: Playlist[] = await cloudSyncService.queryPlaylists();
        if (recovered.length === 0) {
          return;
        }
        rows = recovered;
        Logger.info('CloudSync', `restored empty cloud playlists: ${locals.length}`);
      }
    }
    this.applyCloudPlaylistMerge(rows, previousSyncAt);
    const memberships: PlaylistMemberRow[] = await cloudSyncService.queryPlaylistMemberships();
    await this.playlists.mergePlaylistMemberships(memberships);
  }

  async reloadPlaylistsFromCloud(): Promise<void> {
    if (!this.host.cloudAccountLoggedIn() || cloudSyncService.phase !== CloudSyncPhase.SUCCESS ||
      cloudSyncService.lastPlaylistSyncAt < cloudSyncService.lastSyncAt) {
      return;
    }
    const rows: Playlist[] = await cloudSyncService.queryPlaylists();
    this.applyCloudPlaylistMerge(rows, cloudSyncService.previousPlaylistSyncAt);
    const memberships: PlaylistMemberRow[] = await cloudSyncService.queryPlaylistMemberships();
    await this.playlists.mergePlaylistMemberships(memberships);
  }

  dispose(): void {
    if (this.songMetaPushTimer >= 0) {
      clearTimeout(this.songMetaPushTimer);
      this.songMetaPushTimer = -1;
    }
    if (this.cloudSyncReloadTimer >= 0) {
      clearTimeout(this.cloudSyncReloadTimer);
      this.cloudSyncReloadTimer = -1;
    }
  }

  /** 同步开始/结束时更新快照中的 syncing。 */
  updateSyncBadge(): void {
    const syncing: boolean = cloudSyncService.phase === CloudSyncPhase.SYNCING;
    if (this.badge().syncing === syncing) {
      return;
    }
    this.patchBadge((next: CloudBadgeUiState) => {
      next.syncing = syncing;
    });
  }

  private refreshCloudFileKeys(rows: SongFileRow[], coverRows: CoverFileRow[] = []): void {
    const nextFiles: Set<string> = new Set<string>();
    const coverSizes: Map<string, number> = new Map<string, number>();
    for (const cover of coverRows) {
      if (cover.songKey.length > 0) {
        coverSizes.set(cover.songKey, Math.max(0, cover.sizeBytes));
      }
    }
    let count: number = 0;
    let bytes: number = 0;
    for (const row of rows) {
      if (row.songKey.length > 0) {
        nextFiles.add(row.songKey);
        count++;
        bytes += Math.max(0, row.sizeBytes);
        const coverSize: number | undefined = coverSizes.get(row.songKey);
        if (coverSize !== undefined) {
          bytes += coverSize;
        }
      }
    }
    this.host.setCloudAudioCount(count);
    this.host.setCloudAudioBytes(bytes);
    const badge: CloudBadgeUiState = this.badge();
    const uploading: Set<string> = new Set<string>();
    badge.songUploadingKeys.forEach((key: string) => {
      if (!nextFiles.has(key)) {
        uploading.add(key);
      }
    });
    this.patchBadge((next: CloudBadgeUiState) => {
      next.songFileKeys = nextFiles;
      next.songUploadingKeys = uploading;
      next.songStatusReady = true;
    });
  }

  private async pushSongMetaAsync(context: common.UIAbilityContext, token: number,
    fullUpload: boolean): Promise<void> {
    const cloudMetas: SongMetaRow[] = await cloudSyncService.querySongMeta();
    if (token !== this.songMetaPushToken) {
      return;
    }
    this.host.mergeCloudPlayCounts(cloudMetas);
    const songs: Song[] = this.host.getSongs();
    const fileRows: SongFileRow[] = await cloudSyncService.querySongFiles();
    const audioKeys: Set<string> = new Set<string>();
    for (let i = 0; i < fileRows.length; i++) {
      if (fileRows[i].songKey.length > 0) {
        audioKeys.add(fileRows[i].songKey);
      }
    }
    // 云端音频是 songmeta 的存在前提；只同步已发布音频的歌曲。
    const rows: SongMetaRow[] = this.buildSongMetaRows(songs).filter((row: SongMetaRow): boolean =>
      audioKeys.has(row.songKey));
    if (token !== this.songMetaPushToken) {
      return;
    }
    // 过滤后使用 fullUpload，避免删除尚未出现在本地 songfiles 表中的历史行；
    // 历史孤儿由云端管理打开时的 reconcile 单独清理。
    cloudSyncService.queueSongMetaUpload(context, rows, true);
  }

  private async handleCloudSyncChanged(): Promise<void> {
    await settleBackground('CloudLibrary', 'reloadPlaylistsFromCloud', this.reloadPlaylistsFromCloud());
    await settleBackground('CloudLibrary', 'reloadBlockedStatesFromCloud',
      this.blocklist.reloadBlockedStatesFromCloud());
    await settleBackground('CloudLibrary', 'reconcileDeletedSongsFromCloud',
      this.reconcileDeletedSongsFromCloud());
    await settleBackground('CloudLibrary', 'reconcileCloudAudioEntriesFromCloud',
      this.reconcileCloudAudioEntriesFromCloud());
    await settleBackground('CloudLibrary', 'reloadCloudLibrary', this.reloadCloudLibrary());
  }

  private async reconcileDeletedSongsFromCloud(): Promise<void> {
    if (this.reconcilingDeletedSongs) {
      return;
    }
    if (!this.host.cloudAccountLoggedIn() || !cloudSyncService.hasTables()) {
      return;
    }
    if (cloudSyncService.phase !== CloudSyncPhase.SUCCESS || cloudSyncService.lastSyncAt <= 0) {
      return;
    }
    this.reconcilingDeletedSongs = true;
    try {
      const metas: SongMetaRow[] = await cloudSyncService.querySongMeta();
      const cloudKeys: Set<string> = new Set<string>();
      for (const meta of metas) {
        if (meta.songKey.length > 0) {
          cloudKeys.add(meta.songKey);
        }
      }
      const staleIds: string[] = [];
      const songs: Song[] = this.host.getSongs();
      for (const song of songs) {
        if (song.cloudPath.length === 0) {
          continue;
        }
        const key: string = SongKey.of(song);
        if (key.length > 0 && !cloudKeys.has(key)) {
          staleIds.push(song.id);
        }
      }
      if (staleIds.length > 0) {
        Logger.info('CloudSync', `reconcile deleted songs: ${staleIds.length}`);
        await this.libraryOps.removeSongs(staleIds);
      }
    } finally {
      this.reconcilingDeletedSongs = false;
    }
  }

  /** 其他设备清理云端音频后，移除本机没有本地文件的 cloud-only 条目。 */
  private async reconcileCloudAudioEntriesFromCloud(): Promise<void> {
    if (this.cloudAudio.isBusy() || !this.host.cloudAccountLoggedIn() || !cloudSyncService.hasTables()) {
      return;
    }
    if (cloudSyncService.phase !== CloudSyncPhase.SUCCESS || cloudSyncService.lastSyncAt <= 0) {
      return;
    }
    const files: SongFileRow[] = await cloudSyncService.querySongFiles();
    const cloudKeys: Set<string> = new Set<string>();
    for (const row of files) {
      if (row.songKey.length > 0) {
        cloudKeys.add(row.songKey);
      }
    }
    const removeIds: string[] = [];
    let changed: boolean = false;
    const songs: Song[] = this.host.getSongs();
    for (const song of songs) {
      const key: string = SongKey.of(song);
      if (key.length === 0 || cloudKeys.has(key)) {
        continue;
      }
      if (song.cloudOnly) {
        removeIds.push(song.id);
      } else if (song.cloudPath.length > 0) {
        song.cloudPath = '';
        changed = true;
      }
    }
    if (removeIds.length > 0) {
      Logger.info('CloudSync', `reconcile cloud audio entries: ${removeIds.length}`);
      await this.host.removeCloudOnlyEntries(removeIds);
    }
    if (changed) {
      this.cache.saveSongs(songs);
      this.host.rebuildSongIndex();
      this.host.bumpLibraryVersion();
    }
  }

  private applyCloudPlaylistMerge(rows: Playlist[], previousSyncAt: number): void {
    const result: PlaylistMergeResult =
      mergeCloudPlaylists(this.host.getPlaylists(), rows, previousSyncAt, FAVORITE_PLAYLIST_ID);
    this.patchBadge((next: CloudBadgeUiState) => {
      next.playlistKeys = new Set<string>(result.cloudKeys);
      next.playlistStatusReady = true;
    });
    this.host.setPlaylists(result.merged);
    this.host.bumpPlaylistVersion();
    this.cache.savePlaylists(result.merged);
  }
}
