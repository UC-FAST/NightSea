import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { MS_PER_SECOND } from '../../common/Constants';
import { Logger } from '../../common/Logger';
import { noteFailure, settleBackground } from '../../common/SafeTask';
import { I18n } from '../../common/I18n';
import { SongKey } from '../../common/SongKey';
import { CLOUD_MEDIA_SETTLE_MS, FOREGROUND_CLOUD_SYNC_MIN_MS, PLAYLIST_SYNC_WAIT_MS, TOAST_DEFAULT_MS } from '../../common/Timing';
import { Song } from '../../model/Song';
import { AccountProfile } from '../../model/AccountProfile';
import { Playlist, FAVORITE_PLAYLIST_ID } from '../../model/Playlist';
import { PlaylistMemberRow } from '../../model/PlaylistMemberRow';
import { SongMetaRow } from '../../model/SongMetaRow';
import { SongFileRow } from '../../model/SongFileRow';
import { CoverFileRow } from '../../model/CoverFileRow';
import {
  CloudBadgeUiState, resolveFavoriteBadgeState, resolvePlaylistBadgeState
} from '../../model/CloudBadgeUiState';
import { CloudSyncBadgeState } from '../../model/CloudSyncBadgeState';
import { CloudSyncPhase } from '../../model/CloudSyncState';
import { PlayStat } from '../../model/PlayStat';
import { AccountService } from '../../service/AccountService';
import { CacheService } from '../../service/CacheService';
import { cloudSyncService } from '../../service/CloudSyncService';
import {
  TABLE_BLOCKED_STATES, TABLE_NAS_CONNECTIONS, TABLE_PLAYLISTS, TABLE_PLAYLIST_MEMBERS,
  TABLE_SONG_COVERS, TABLE_SONG_FILES, TABLE_SONG_LYRICS, TABLE_SONG_META
} from '../../service/cloud/CloudTableDefinitions';
import {
  buildCloudOnlySong, mergeCloudPlaylists, playlistNeedsPush, PlaylistMergeResult
} from '../../service/cloud/CloudLibraryMerge';
import { isDeletedSongMeta } from '../../service/cloud/CloudSongTombstone';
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
  getNasConnectionIds: () => string[];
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
  /** 同步结束后等待系统自动同步/并发拉取落库，再复查媒体修订号。 */
  private mediaSettleTimer: number = -1;
  /** 最近一次 reloadCloudLibrary 看到的本地媒体表修订号。 */
  private lastCloudMediaRevision: string = '';
  private restoringCloudLibrary: boolean = false;
  private reconcilingDeletedSongs: boolean = false;
  private pullingCloudAudio: boolean = false;
  private pullRefreshRunning: boolean = false;
  private pullCoverRefreshPending: boolean = false;
  private lastForegroundSyncAttemptAt: number = 0;
  /** 已写本地但尚未确认上云的歌单；下次前台/歌单页按 ID 强制重推。 */
  private pendingPlaylistIds: Set<string> = new Set<string>();
  /** 歌单页主动拉取节流。 */
  private lastPlaylistRefreshAt: number = 0;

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
    next.pendingPlaylistMemberKeys = current.pendingPlaylistMemberKeys;
    next.playlistStatusReady = current.playlistStatusReady;
    next.playlistMemberStatusReady = current.playlistMemberStatusReady;
    next.nasConnectionKeys = current.nasConnectionKeys;
    next.pendingNasConnectionKeys = current.pendingNasConnectionKeys;
    next.nasConnectionStatusReady = current.nasConnectionStatusReady;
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
    // NAS 在线条目不属于本地曲库，不参与云同步角标计算。
    if (song.onlineOnly) {
      return CloudSyncBadgeState.HIDDEN;
    }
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

  /** NAS 连接行云同步状态：只从快照派生；按连接 ID 独立反映待上传/已上传。 */
  nasConnectionCloudBadgeState(connectionId: string, badge: CloudBadgeUiState): number {
    if (!this.host.cloudAccountLoggedIn()) {
      return CloudSyncBadgeState.HIDDEN;
    }
    return resolvePlaylistBadgeState(badge.nasConnectionStatusReady,
      badge.pendingNasConnectionKeys.has(connectionId),
      false,
      badge.nasConnectionKeys.has(connectionId));
  }

  /** 本地 NAS 连接变更（保存/强制上传）后进入待同步；含 nasconnections 的成功同步后清除。 */
  markNasConnectionsPending(ids: string[]): void {
    if (ids.length === 0) {
      return;
    }
    const current: CloudBadgeUiState = this.badge();
    const next: Set<string> = new Set<string>(current.pendingNasConnectionKeys);
    let changed: boolean = false;
    for (const id of ids) {
      if (id.length > 0 && !next.has(id)) {
        next.add(id);
        changed = true;
      }
    }
    if (!changed) {
      return;
    }
    this.patchBadge((state: CloudBadgeUiState) => {
      state.pendingNasConnectionKeys = next;
    });
  }

  /** 连接删除后立即从待上传与已上传集合中移除对应 ID。 */
  onNasConnectionRemoved(connectionId: string): void {
    if (connectionId.length === 0) {
      return;
    }
    const current: CloudBadgeUiState = this.badge();
    const pending: Set<string> = new Set<string>(current.pendingNasConnectionKeys);
    const keys: Set<string> = new Set<string>(current.nasConnectionKeys);
    const pendingRemoved: boolean = pending.delete(connectionId);
    const keyRemoved: boolean = keys.delete(connectionId);
    if (!pendingRemoved && !keyRemoved) {
      return;
    }
    this.patchBadge((state: CloudBadgeUiState) => {
      state.pendingNasConnectionKeys = pending;
      state.nasConnectionKeys = keys;
    });
  }

  /** 歌单封面右下角云同步状态：只反映歌单行与成员关系；歌曲上传状态由歌曲行/卡片单独展示。 */
  playlistCloudState(playlist: Playlist, badge: CloudBadgeUiState): number {
    if (!this.host.cloudAccountLoggedIn()) {
      return CloudSyncBadgeState.HIDDEN;
    }
    const isFavorite: boolean = playlist.id === FAVORITE_PLAYLIST_ID;
    if (!badge.playlistMemberStatusReady || (!isFavorite && !badge.playlistStatusReady)) {
      return CloudSyncBadgeState.LOADING;
    }
    if (isFavorite) {
      return resolveFavoriteBadgeState(true, badge.pendingPlaylistMemberKeys.has(playlist.id));
    }
    return resolvePlaylistBadgeState(true,
      badge.pendingPlaylistKeys.has(playlist.id),
      badge.pendingPlaylistMemberKeys.has(playlist.id),
      badge.playlistKeys.has(playlist.id));
  }

  /** 歌单成员变更后进入待同步；playlistmembers 表同步成功后清除。 */
  markPlaylistMembershipPending(playlistId: string): void {
    if (playlistId.length === 0) {
      return;
    }
    const current: CloudBadgeUiState = this.badge();
    const next: Set<string> = new Set<string>(current.pendingPlaylistMemberKeys);
    next.add(playlistId);
    this.patchBadge((state: CloudBadgeUiState) => {
      state.pendingPlaylistMemberKeys = next;
    });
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
    const metas: SongMetaRow[] = await cloudSyncService.querySongMeta();
    const deletedKeys: Set<string> = new Set<string>();
    for (const meta of metas) {
      if (isDeletedSongMeta(meta) && meta.songKey.length > 0) {
        deletedKeys.add(meta.songKey);
      }
    }
    this.refreshCloudFileKeys(rows, coverRows, deletedKeys);
  }

  async refreshCloudAudioUsage(): Promise<void> {
    await this.refreshCloudFileStatusFromDb();
  }

  /**
   * 下拉刷新：立即返回，本地云表重载与云端完整同步转后台。
   * 刷新头由调用方按最短显示时间收起，不再等待同步；同步完成后由 sync listener 自动刷新。
   */
  refreshLibraryFromCloudForPull(): void {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn() ||
      !cloudSyncService.isEnabled() || this.pullRefreshRunning) {
      return;
    }
    this.updateSyncBadge();
    this.pullRefreshRunning = true;
    Logger.info('CloudSync', `pull refresh: requested phase=${cloudSyncService.phase}`);
    this.runPullRefresh(context).catch((err: BusinessError) => {
      noteFailure('CloudLibrary', 'runPullRefresh', err);
    });
  }

  private async runPullRefresh(context: common.UIAbilityContext): Promise<void> {
    this.pullCoverRefreshPending = false;
    try {
      await this.prepareLocalPlaylistsForSync();
      // 先用本地云表刷新一次，弱网/慢同步时下拉也能立即看到反馈。
      await this.reloadAfterCloudSync();
      await this.lyrics.pullCloudLyricsFromCloud(true);
      await this.refreshCloudAudioUsage();
    } catch (error) {
      const err = error as BusinessError;
      noteFailure('CloudLibrary', 'pull refresh local reload', err);
    } finally {
      this.pullRefreshRunning = false;
    }
    if (!this.host.cloudAccountLoggedIn() || !cloudSyncService.isEnabled()) {
      return;
    }
    this.pullCoverRefreshPending = true;
    if (cloudSyncService.syncing) {
      Logger.info('CloudSync', 'pull refresh: sync already running, listener will reload');
      return;
    }
    const previousSyncAt: number = cloudSyncService.lastSyncAt;
    cloudSyncService.recoverIfStalled();
    Logger.info('CloudSync', 'pull refresh: background sync started');
    cloudSyncService.syncNow(context)
      .then((): void => {
        // 已有其他同步在跑时交给其 listener 处理，避免误报“未完成”。
        if (cloudSyncService.phase !== CloudSyncPhase.SYNCING &&
          cloudSyncService.lastSyncAt === previousSyncAt &&
          cloudSyncService.phase !== CloudSyncPhase.SUCCESS) {
          this.host.showToast(I18n.t('cloud_sync_incomplete'), TOAST_DEFAULT_MS);
        }
      })
      .catch((err: BusinessError) => {
        noteFailure('CloudLibrary', 'pull refresh background sync', err);
      });
  }

  /**
   * App 回到前台：距上次成功同步/上次尝试超过阈值时静默 cloud-first 拉取。
   * 成功后的 sync listener 会重载曲库/歌单/歌词；失败只记日志，不弹 Toast。
   */
  refreshLibraryFromCloudOnForeground(): void {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn() ||
      !cloudSyncService.isEnabled() || this.pullRefreshRunning) {
      return;
    }
    if (cloudSyncService.syncing) {
      return;
    }
    const now: number = Date.now();
    if (this.pendingPlaylistIds.size === 0 &&
      now - this.lastForegroundSyncAttemptAt < FOREGROUND_CLOUD_SYNC_MIN_MS) {
      return;
    }
    this.lastForegroundSyncAttemptAt = now;
    Logger.info('CloudSync', 'foreground cloud pull');
    this.prepareLocalPlaylistsForSync()
      .then((): Promise<void> => {
        return cloudSyncService.syncNow(context, relationalStore.SyncMode.SYNC_MODE_CLOUD_FIRST);
      })
      .catch((err: BusinessError) => {
        noteFailure('CloudLibrary', 'foreground cloud pull', err);
      });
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

  /**
   * 云端管理面板打开时的强同步：先等待当前同步结束，再 cloud-first 拉取
   * songmeta/songfiles/songcovers，最后按最新云表重载曲库与删除对齐。
   */
  async refreshCloudAudioManagement(): Promise<boolean> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn() || !cloudSyncService.isEnabled()) {
      return false;
    }
    if (this.cloudAudio.isBusy()) {
      return false;
    }
    const tables: string[] = [TABLE_SONG_META, TABLE_SONG_FILES, TABLE_SONG_COVERS];
    const synced: boolean = await cloudSyncService.syncTablesNowAndWait(context, tables,
      PLAYLIST_SYNC_WAIT_MS, relationalStore.SyncMode.SYNC_MODE_CLOUD_FIRST);
    if (!synced || cloudSyncService.phase !== CloudSyncPhase.SUCCESS) {
      Logger.warn('CloudSync', 'cloud audio management sync incomplete');
      return false;
    }
    await this.reloadAfterCloudSync();
    Logger.info('CloudSync', 'cloud audio management refreshed');
    return true;
  }

  /**
   * 打开歌单页/回前台时的歌单强同步：先推送本地待同步歌单，再 cloud-first 拉取
   * playlists + playlistmembers，成功后重载歌单列表。
   */
  async refreshPlaylistsNow(): Promise<boolean> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn() ||
      !cloudSyncService.isEnabled() || cloudSyncService.syncing) {
      return false;
    }
    const now: number = Date.now();
    if (now - this.lastPlaylistRefreshAt < 2000) {
      return true;
    }
    this.lastPlaylistRefreshAt = now;
    try {
      await this.prepareLocalPlaylistsForSync();
      const synced: boolean = await cloudSyncService.syncTablesNowAndWait(context,
        [TABLE_PLAYLISTS, TABLE_PLAYLIST_MEMBERS], PLAYLIST_SYNC_WAIT_MS,
        relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST);
      if (!synced || cloudSyncService.phase !== CloudSyncPhase.SUCCESS) {
        Logger.warn('CloudSync', 'playlist refresh incomplete');
        this.host.showToast(I18n.t('cloud_sync_incomplete'), TOAST_DEFAULT_MS);
        return false;
      }
      await this.reloadPlaylistsFromCloud();
      Logger.info('CloudSync', 'playlist refresh completed');
      return true;
    } catch (error) {
      const err = error as BusinessError;
      noteFailure('CloudLibrary', 'refreshPlaylistsNow', err);
      return false;
    }
  }

  async pushPlaylistToCloud(playlist: Playlist): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || playlist.id.length === 0 ||
      playlist.id === FAVORITE_PLAYLIST_ID || !this.host.cloudAccountLoggedIn()) {
      return;
    }
    this.pendingPlaylistIds.add(playlist.id);
    const pending: Set<string> = new Set<string>(this.badge().pendingPlaylistKeys);
    pending.add(playlist.id);
    this.patchBadge((next: CloudBadgeUiState) => {
      next.pendingPlaylistKeys = pending;
    });
    try {
      const written: boolean = await cloudSyncService.upsertPlaylists(context, [playlist], false);
      if (!written) {
        Logger.warn('CloudSync', `playlist local write failed: ${playlist.id}`);
        return;
      }
      const synced: boolean = await cloudSyncService.syncTablesNowAndWait(context,
        [TABLE_PLAYLISTS], PLAYLIST_SYNC_WAIT_MS,
        relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST);
      if (!synced || cloudSyncService.phase !== CloudSyncPhase.SUCCESS) {
        Logger.warn('CloudSync', `playlist push incomplete: ${playlist.id}`);
        return;
      }
      this.pendingPlaylistIds.delete(playlist.id);
      const current: CloudBadgeUiState = this.badge();
      const nextKeys: Set<string> = new Set<string>(current.playlistKeys);
      nextKeys.add(playlist.id);
      this.patchBadge((next: CloudBadgeUiState) => {
        next.playlistKeys = nextKeys;
      });
      Logger.info('CloudSync', `playlist push verified: ${playlist.id}`);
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
      const profile: AccountProfile = AccountService.load();
      const accountId: string = profile.openID.length > 0 ? profile.openID : profile.unionID;
      const accountChanged: boolean = await cloudSyncService.bindSyncAccount(context, accountId);
      if (accountChanged) {
        await this.resetLocalStateForAccountSwitch();
      } else {
        // 同一账号：只恢复上次中断的登录，不在这里重复 sync；下面统一 sync。
        await cloudSyncService.restoreAfterLogin(context, false);
      }
    }
    this.refreshSourceFilterAvailable();
    this.patchBadge((next: CloudBadgeUiState) => {
      next.songStatusReady = false;
      next.playlistStatusReady = false;
      next.playlistMemberStatusReady = false;
      next.playlistKeys = new Set<string>();
      next.pendingPlaylistKeys = new Set<string>();
      next.pendingPlaylistMemberKeys = new Set<string>();
      next.nasConnectionStatusReady = false;
      next.nasConnectionKeys = new Set<string>();
      next.pendingNasConnectionKeys = new Set<string>();
    });
    this.pushSongMeta(true);
    this.cloudCovers.pushSongCovers(true);
    if (context !== undefined && cloudSyncService.isEnabled()) {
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

  /** 账号变化时清除旧账号留在本机的云外部状态；镜像表暂不删除，见方案 Risks。 */
  private async resetLocalStateForAccountSwitch(): Promise<void> {
    await this.purgeCloudOnlySongsForLogout();
    const songs: Song[] = this.host.getSongs();
    let changed: boolean = false;
    for (const song of songs) {
      if (!song.cloudOnly && song.cloudPath.length > 0) {
        song.cloudPath = '';
        changed = true;
      }
    }
    if (changed) {
      this.cache.saveSongs(songs);
      this.host.rebuildSongIndex();
      this.host.bumpLibraryVersion();
    }
    this.cloudAudio.resetAccountState();
    this.cloudCovers.clear();
    this.lyrics.resetCloudMergeState();
    this.pendingPlaylistIds.clear();
    this.lastPlaylistRefreshAt = 0;
    this.clearMediaSettleCheck();
    this.lastCloudMediaRevision = '';
    this.cache.putBoolean('playlistCloudMigratedV2', false);
    this.host.invalidateAccountCache();
    this.touchBadge();
    Logger.info('CloudSync', 'local cloud state reset after account switch');
  }

  onAccountLoggedOut(): void {
    this.pendingPlaylistIds.clear();
    this.lastPlaylistRefreshAt = 0;
    this.clearMediaSettleCheck();
    this.lastCloudMediaRevision = '';
    this.cloudAudio.resetAccountState();
    this.cloudCovers.clear();
    this.lyrics.resetCloudMergeState();
    this.patchBadge((next: CloudBadgeUiState) => {
      next.songFileKeys = new Set<string>();
      next.songUploadingKeys = new Set<string>();
      next.songStatusReady = false;
      next.playlistKeys = new Set<string>();
      next.pendingPlaylistKeys = new Set<string>();
      next.pendingPlaylistMemberKeys = new Set<string>();
      next.playlistStatusReady = false;
      next.playlistMemberStatusReady = false;
      next.nasConnectionStatusReady = false;
      next.nasConnectionKeys = new Set<string>();
      next.pendingNasConnectionKeys = new Set<string>();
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
    this.patchBadge((next: CloudBadgeUiState) => {
      next.nasConnectionStatusReady = false;
      next.nasConnectionKeys = new Set<string>();
      next.pendingNasConnectionKeys = new Set<string>();
    });
    this.cloudCovers.clear();
    this.clearMediaSettleCheck();
    this.lastCloudMediaRevision = '';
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

  async reloadCloudLibrary(revision?: string): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn() || this.restoringCloudLibrary) {
      return;
    }
    this.restoringCloudLibrary = true;
    try {
      const currentRevision: string = revision !== undefined ? revision
        : await cloudSyncService.queryMediaRevision();
      const metas: SongMetaRow[] = await cloudSyncService.querySongMeta();
      const liveMetas: SongMetaRow[] = metas.filter((meta: SongMetaRow): boolean =>
        !isDeletedSongMeta(meta));
      const deletedKeys: Set<string> = new Set<string>();
      for (const meta of metas) {
        if (isDeletedSongMeta(meta) && meta.songKey.length > 0) {
          deletedKeys.add(meta.songKey);
        }
      }
      this.host.mergeCloudPlayCounts(liveMetas);
      const files: SongFileRow[] = await cloudSyncService.querySongFiles();
      const coverRows: CoverFileRow[] = await cloudSyncService.queryCoverFiles();
      this.refreshCloudFileKeys(files, coverRows, deletedKeys);
      if (currentRevision.length > 0) {
        this.lastCloudMediaRevision = currentRevision;
      }
      Logger.info('CloudSync',
        `reload cloud library metas=${metas.length} files=${files.length} covers=${coverRows.length}`);
      this.cloudCovers.setRows(coverRows);
      const metaByKey: Map<string, SongMetaRow> = new Map<string, SongMetaRow>();
      for (const meta of liveMetas) {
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
        if (!isDeletedSongMeta(meta)) {
          metaByKey.set(meta.songKey, meta);
        }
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
    const badge: CloudBadgeUiState = this.badge();
    const knownKeys: Set<string> = badge.playlistKeys;
    const candidates: Playlist[] = [];
    const locals: Playlist[] = this.localCloudPlaylists();
    for (const playlist of locals) {
      // 云端歌单快照尚未加载时不能把“不在 knownKeys”当成新歌单，避免用旧本地行覆盖云端。
      const knownInCloud: boolean = !badge.playlistStatusReady || knownKeys.has(playlist.id);
      // 新建/被标记待同步的歌单即使时间戳落后也要重推，避免一次假成功后再也不上传。
      if (playlistNeedsPush(playlist.updatedAt, previousSyncAt, knownInCloud,
        this.pendingPlaylistIds.has(playlist.id))) {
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
    this.patchBadge((next: CloudBadgeUiState) => {
      next.playlistMemberStatusReady = true;
    });
  }

  async reloadPlaylistsFromCloud(): Promise<void> {
    // 同步空闲时即可读取本地云表；部分失败/超时也允许按下拉刷新语义做一次 best-effort 合并。
    if (!this.host.cloudAccountLoggedIn() || cloudSyncService.syncing ||
      cloudSyncService.phase === CloudSyncPhase.SYNCING) {
      return;
    }
    // 只有最近一轮成功且包含 playlists 的同步才允许把“云端缺失”当成删除；
    // 失败/部分同步时只做增量合并，避免误删本地歌单。
    const canApplyRemoteDelete: boolean = cloudSyncService.phase === CloudSyncPhase.SUCCESS &&
      cloudSyncService.lastPlaylistSyncAt >= cloudSyncService.lastSyncAt;
    const rows: Playlist[] = await cloudSyncService.queryPlaylists();
    this.applyCloudPlaylistMerge(rows,
      canApplyRemoteDelete ? cloudSyncService.previousPlaylistSyncAt : 0);
    const memberships: PlaylistMemberRow[] = await cloudSyncService.queryPlaylistMemberships();
    await this.playlists.mergePlaylistMemberships(memberships);
    this.patchBadge((next: CloudBadgeUiState) => {
      next.playlistMemberStatusReady = true;
    });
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
    this.clearMediaSettleCheck();
  }

  /** 同步开始/结束时更新快照中的 syncing。 */
  updateSyncBadge(): void {
    const syncing: boolean = cloudSyncService.syncing ||
      cloudSyncService.phase === CloudSyncPhase.SYNCING;
    if (this.badge().syncing === syncing) {
      return;
    }
    this.patchBadge((next: CloudBadgeUiState) => {
      next.syncing = syncing;
    });
  }

  private refreshCloudFileKeys(rows: SongFileRow[], coverRows: CoverFileRow[] = [],
    excludedKeys: Set<string> = new Set<string>()): void {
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
      if (row.songKey.length > 0 && !excludedKeys.has(row.songKey)) {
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
    this.host.mergeCloudPlayCounts(cloudMetas.filter((meta: SongMetaRow): boolean =>
      !isDeletedSongMeta(meta)));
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

  async reloadAfterCloudSync(): Promise<void> {
    const playlistsChanged: boolean = cloudSyncService.didLastSyncInclude(TABLE_PLAYLISTS) ||
      cloudSyncService.didLastSyncInclude(TABLE_PLAYLIST_MEMBERS);
    const blockedChanged: boolean = cloudSyncService.didLastSyncInclude(TABLE_BLOCKED_STATES);
    const metaChanged: boolean = cloudSyncService.didLastSyncInclude(TABLE_SONG_META);
    const filesChanged: boolean = cloudSyncService.didLastSyncInclude(TABLE_SONG_FILES);
    const coversChanged: boolean = cloudSyncService.didLastSyncInclude(TABLE_SONG_COVERS);
    const lyricsChanged: boolean = cloudSyncService.didLastSyncInclude(TABLE_SONG_LYRICS);
    const songsChanged: boolean = metaChanged || filesChanged || coversChanged || lyricsChanged;
    // 表信息缺失时按全量处理，避免初始化/旧路径漏刷新。
    const noTableInfo: boolean = !playlistsChanged && !blockedChanged && !songsChanged;
    if (noTableInfo || playlistsChanged) {
      await settleBackground('CloudLibrary', 'reloadPlaylistsFromCloud',
        this.reloadPlaylistsFromCloud());
    }
    if (cloudSyncService.didLastSyncInclude(TABLE_PLAYLIST_MEMBERS)) {
      this.patchBadge((next: CloudBadgeUiState) => {
        next.pendingPlaylistMemberKeys = new Set<string>();
        next.playlistMemberStatusReady = true;
      });
    }
    if (noTableInfo || blockedChanged) {
      await settleBackground('CloudLibrary', 'reloadBlockedStatesFromCloud',
        this.blocklist.reloadBlockedStatesFromCloud());
    }
    if (noTableInfo || metaChanged || filesChanged) {
      await settleBackground('CloudLibrary', 'reconcileDeletedSongsFromCloud',
        this.reconcileDeletedSongsFromCloud());
    }
    if (noTableInfo || filesChanged) {
      await settleBackground('CloudLibrary', 'reconcileCloudAudioEntriesFromCloud',
        this.reconcileCloudAudioEntriesFromCloud());
    }
    const mediaChanged: boolean = metaChanged || filesChanged || coversChanged;
    let shouldReloadLibrary: boolean = noTableInfo || mediaChanged;
    let revision: string = '';
    if (!shouldReloadLibrary) {
      // 触发本轮同步的表不含媒体表，但系统 autoSync/并发拉取可能已把新歌写入本地云表；
      // 此时“云端管理”能读到新行，而内存曲库仍停留在旧数据，需要按修订号兜底重载。
      revision = await cloudSyncService.queryMediaRevision();
      if (revision.length > 0 && revision !== this.lastCloudMediaRevision) {
        Logger.info('CloudSync', 'media tables changed without media sync, reload library');
        shouldReloadLibrary = true;
      }
    }
    if (shouldReloadLibrary) {
      await settleBackground('CloudLibrary', 'reloadCloudLibrary',
        this.reloadCloudLibrary(revision.length > 0 ? revision : undefined));
    }
    if (this.pullCoverRefreshPending) {
      this.pullCoverRefreshPending = false;
      this.covers.refreshMissingCovers();
    }
  }

  /** 同步完成监听内同步调用：本轮实际包含 nasconnections 时立即重建 NAS 连接角标快照。 */
  onCloudSyncSucceeded(syncedTables: string[]): void {
    if (syncedTables.indexOf(TABLE_NAS_CONNECTIONS) < 0) {
      return;
    }
    this.reloadNasConnectionStatusFromCloud();
  }

  private async handleCloudSyncChanged(): Promise<void> {
    await this.reloadAfterCloudSync();
    this.scheduleMediaSettleCheck();
  }

  /** 含 nasconnections 的同步成功后，用同步监听已刷新的连接列表重建云端 keys。 */
  private reloadNasConnectionStatusFromCloud(): void {
    if (!this.host.cloudAccountLoggedIn() || !cloudSyncService.hasNasConnectionTable()) {
      return;
    }
    const keys: Set<string> = new Set<string>(this.host.getNasConnectionIds());
    this.patchBadge((next: CloudBadgeUiState) => {
      next.nasConnectionKeys = keys;
      next.pendingNasConnectionKeys = new Set<string>();
      next.nasConnectionStatusReady = true;
    });
  }

  /**
   * 同步结束稍后再复查一次媒体表修订号：新行可能晚于本轮 reload 才由系统自动同步落库。
   * 复查只比较修订号，不发起新的 cloudSync，不会形成同步循环。
   */
  private scheduleMediaSettleCheck(): void {
    if (this.host.getContext() === undefined || !this.host.cloudAccountLoggedIn()) {
      return;
    }
    if (this.mediaSettleTimer >= 0) {
      clearTimeout(this.mediaSettleTimer);
    }
    this.mediaSettleTimer = setTimeout(() => {
      this.mediaSettleTimer = -1;
      this.reloadLibraryIfMediaRevisionChanged().catch((err: BusinessError) => {
        noteFailure('CloudLibrary', 'media settle reload', err);
      });
    }, CLOUD_MEDIA_SETTLE_MS);
  }

  private async reloadLibraryIfMediaRevisionChanged(): Promise<void> {
    if (!this.host.cloudAccountLoggedIn() || this.restoringCloudLibrary) {
      return;
    }
    const revision: string = await cloudSyncService.queryMediaRevision();
    if (revision.length === 0 || revision === this.lastCloudMediaRevision) {
      return;
    }
    Logger.info('CloudSync', 'media revision changed after sync settle, reload library');
    await this.reloadCloudLibrary(revision);
  }

  private clearMediaSettleCheck(): void {
    if (this.mediaSettleTimer >= 0) {
      clearTimeout(this.mediaSettleTimer);
      this.mediaSettleTimer = -1;
    }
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
    // 只有本次同步实际包含 songmeta + songfiles 时，缺失才代表云端确实没有该歌曲；
    // 表级同步（如 blockedstates）不能触发全库删除对齐。
    if (!cloudSyncService.didLastSyncInclude(TABLE_SONG_META) ||
      !cloudSyncService.didLastSyncInclude(TABLE_SONG_FILES)) {
      return;
    }
    this.reconcilingDeletedSongs = true;
    try {
      const metas: SongMetaRow[] = await cloudSyncService.querySongMeta();
      const cloudKeys: Set<string> = new Set<string>();
      const deletedKeys: Set<string> = new Set<string>();
      for (const meta of metas) {
        if (meta.songKey.length === 0) {
          continue;
        }
        if (isDeletedSongMeta(meta)) {
          deletedKeys.add(meta.songKey);
        } else {
          cloudKeys.add(meta.songKey);
        }
      }

      const staleIds: string[] = [];
      const staleKeys: string[] = [];
      let keptLocalCount: number = 0;
      let changed: boolean = false;
      const songs: Song[] = this.host.getSongs();
      for (const song of songs) {
        const key: string = SongKey.of(song);
        if (key.length === 0) {
          continue;
        }
        const tombstoned: boolean = deletedKeys.has(key);
        if (tombstoned) {
          if (song.cloudOnly) {
            // 没有本地文件可保留，移除纯云端条目。
            staleIds.push(song.id);
            staleKeys.push(key);
            continue;
          }
          // 已下载/独立本地副本保留在曲库；清空 cloudPath 后作为本地歌曲显示为“未上传”。
          if (song.cloudPath.length > 0) {
            song.cloudPath = '';
            changed = true;
          }
          keptLocalCount++;
          continue;
        }
        // 没有墓碑时只清理确实缺失的纯云端条目；本地条目一律不因云端缺失删除。
        if (song.cloudOnly && !cloudKeys.has(key)) {
          staleIds.push(song.id);
          staleKeys.push(key);
        }
      }
      if (staleIds.length > 0) {
        Logger.info('CloudSync',
          `reconcile deleted songs: tombstone=${deletedKeys.size} keptLocal=${keptLocalCount} ` +
            `removed=${staleIds.length}`);
        await this.libraryOps.removeRemoteSongs(staleIds);
      }
      if (changed) {
        this.cache.saveSongs(this.host.getSongs());
        this.host.rebuildSongIndex();
        this.host.bumpLibraryVersion();
      }
      const context: common.UIAbilityContext | undefined = this.host.getContext();
      if (context !== undefined) {
        const files: SongFileRow[] = await cloudSyncService.querySongFiles();
        const fileKeys: Set<string> = new Set<string>();
        for (const row of files) {
          if (row.songKey.length > 0) {
            fileKeys.add(row.songKey);
          }
        }
        const cleanupKeys: string[] = staleKeys.slice();
        deletedKeys.forEach((key: string) => {
          // 墓碑对应的独立本地文件保留，但残留的云端音频行/文件需要清理。
          if (fileKeys.has(key) && cleanupKeys.indexOf(key) < 0) {
            cleanupKeys.push(key);
          }
        });
        if (cleanupKeys.length > 0) {
          await cloudSyncService.deleteSongFiles(context, cleanupKeys);
        }
      }
    } finally {
      this.reconcilingDeletedSongs = false;
    }
  }

  /**
   * 其他设备清理云端音频/歌曲后的本机对齐：
   * - cloudOnly 条目失去音频行时移除；
   * - 已下载副本在 songmeta 也消失时移除（远端删除歌曲）；
   * - songmeta 仍存在但 songfiles 消失时只清 cloudPath（仅清理云端音频）；
   * - 本次未同步 songmeta 时保留 cloudPath，等待完整同步后再判断。
   */
  private async reconcileCloudAudioEntriesFromCloud(): Promise<void> {
    if (this.cloudAudio.isBusy() || !this.host.cloudAccountLoggedIn() || !cloudSyncService.hasTables()) {
      return;
    }
    if (cloudSyncService.phase !== CloudSyncPhase.SUCCESS || cloudSyncService.lastSyncAt <= 0) {
      return;
    }
    if (!cloudSyncService.didLastSyncInclude(TABLE_SONG_FILES)) {
      return;
    }
    const files: SongFileRow[] = await cloudSyncService.querySongFiles();
    const fileKeys: Set<string> = new Set<string>();
    for (const row of files) {
      if (row.songKey.length > 0) {
        fileKeys.add(row.songKey);
      }
    }
    const metaSynced: boolean = cloudSyncService.didLastSyncInclude(TABLE_SONG_META);
    const metaKeys: Set<string> = new Set<string>();
    const deletedKeys: Set<string> = new Set<string>();
    if (metaSynced) {
      const metas: SongMetaRow[] = await cloudSyncService.querySongMeta();
      for (const meta of metas) {
        if (meta.songKey.length === 0) {
          continue;
        }
        if (isDeletedSongMeta(meta)) {
          deletedKeys.add(meta.songKey);
        } else {
          metaKeys.add(meta.songKey);
        }
      }
    }
    const cloudOnlyRemoveIds: string[] = [];
    let changed: boolean = false;
    const songs: Song[] = this.host.getSongs();
    for (const song of songs) {
      const key: string = SongKey.of(song);
      if (key.length === 0 || fileKeys.has(key)) {
        continue;
      }
      if (song.cloudOnly) {
        cloudOnlyRemoveIds.push(song.id);
        continue;
      }
      // 墓碑命中的已下载/本地副本保留；只断开云端关联，等待用户手动再次上传。
      if (metaSynced && deletedKeys.has(key)) {
        if (song.cloudPath.length > 0) {
          song.cloudPath = '';
          changed = true;
        }
        continue;
      }
      if (song.cloudPath.length === 0 || !metaSynced) {
        continue;
      }
      // 没有墓碑时缺少 meta 不删除本地副本，等待完整同步/用户确认。
    }
    if (cloudOnlyRemoveIds.length > 0) {
      Logger.info('CloudSync', `reconcile cloud-only entries without audio: ${cloudOnlyRemoveIds.length}`);
      await this.host.removeCloudOnlyEntries(cloudOnlyRemoveIds);
    }
    if (metaSynced) {
      const remaining: Song[] = this.host.getSongs();
      for (const song of remaining) {
        const key: string = SongKey.of(song);
        if (key.length === 0 || fileKeys.has(key) || song.cloudOnly || song.cloudPath.length === 0) {
          continue;
        }
        if (metaKeys.has(key)) {
          song.cloudPath = '';
          changed = true;
        }
      }
    }
    if (changed) {
      this.cache.saveSongs(this.host.getSongs());
      this.host.rebuildSongIndex();
      this.host.bumpLibraryVersion();
    }
  }

  private applyCloudPlaylistMerge(rows: Playlist[], previousSyncAt: number): void {
    const result: PlaylistMergeResult =
      mergeCloudPlaylists(this.host.getPlaylists(), rows, previousSyncAt, FAVORITE_PLAYLIST_ID);
    result.cloudKeys.forEach((id: string) => {
      this.pendingPlaylistIds.delete(id);
    });
    this.patchBadge((next: CloudBadgeUiState) => {
      next.playlistKeys = new Set<string>(result.cloudKeys);
      next.playlistStatusReady = true;
    });
    this.host.setPlaylists(result.merged);
    this.host.bumpPlaylistVersion();
    this.cache.savePlaylists(result.merged);
  }
}
