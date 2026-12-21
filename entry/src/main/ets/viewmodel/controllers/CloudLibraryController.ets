import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { MS_PER_SECOND } from '../../common/Constants';
import { Logger } from '../../common/Logger';
import { noteFailure, settleBackground } from '../../common/BackgroundFailure';
import { I18n } from '../../common/I18n';
import { SongKey } from '../../common/SongKey';
import { CLOUD_MEDIA_SETTLE_MS, FOREGROUND_CLOUD_SYNC_MIN_MS, PLAYLIST_SYNC_WAIT_MS } from '../../common/CloudSyncTiming';
import { TOAST_DEFAULT_MS } from '../../common/UiTiming';
import { Song } from '../../model/Song';
import { AccountProfile } from '../../model/AccountProfile';
import { Playlist, FAVORITE_PLAYLIST_ID } from '../../model/Playlist';
import { PlaylistMemberRow } from '../../model/PlaylistMemberRow';
import { SongMetaRow } from '../../model/SongMetaRow';
import { SongFileRow } from '../../model/SongFileRow';
import { CoverFileRow } from '../../model/CoverFileRow';
import { CloudBadgeUiState } from '../../model/CloudBadgeUiState';
import { CloudSyncPhase } from '../../model/CloudSyncState';
import { PlayStat } from '../../model/PlayStat';
import { SettingsAccess } from '../../common/SettingsAccess';
import { AccountService } from '../../service/AccountService';
import { generateSongId } from '../../common/IdUtil';
import { CoverCacheAccess } from '../../service/storage/CoverCacheAccess';
import { PlaylistStore } from '../../service/storage/PlaylistStore';
import { SongLibraryStore } from '../../service/storage/SongLibraryStore';
import { cloudTableSyncService } from '../../service/CloudTableSyncService';
import {
  TABLE_BLOCKED_STATES, TABLE_NAS_CONNECTIONS, TABLE_PLAYLISTS, TABLE_PLAYLIST_MEMBERS,
  TABLE_SONG_COVERS, TABLE_SONG_FILES, TABLE_SONG_LYRICS, TABLE_SONG_META
} from '../../service/cloud/CloudTableDefinitions';
import { buildCloudOnlySong, playlistNeedsPush } from '../../service/cloud/CloudLibraryMerge';
import { isDeletedSongMeta } from '../../service/cloud/CloudSongTombstone';
import { applySongLoudnessToMetaRow } from '../../service/cloud/LoudnessCloudRules';
import { PlayStatsController } from './PlayStatsController';
import { PlaylistController } from './PlaylistController';
import { CloudAudioController } from './CloudAudioController';
import { CloudCoverController } from './CloudCoverController';
import { BlocklistController } from './BlocklistController';
import { CoverController } from './CoverController';
import { LyricsController } from './LyricsController';
import { LibraryMutationController } from './LibraryMutationController';
import { CloudLibraryHost } from './CloudLibraryHost';
import { CloudBadgeController } from './CloudBadgeController';
import { CloudLibraryReconciler } from './CloudLibraryReconciler';
import { CloudPlaylistMerger } from './CloudPlaylistMerger';
import { CloudContinuationLoader } from './CloudContinuationLoader';

const SONG_META_PUSH_DEBOUNCE_MS: number = 5000;
const CLOUD_SYNC_RELOAD_DEBOUNCE_MS: number = 250;

/** 云同步编排：账号事件、同步通知、云曲库重载、歌单拉取合并、删除对齐。 */
export class CloudLibraryController {
  private songs: SongLibraryStore;
  private cover: CoverCacheAccess;
  private settings: SettingsAccess;
  private host: CloudLibraryHost;
  private playStats: PlayStatsController;
  private playlists: PlaylistController;
  private cloudAudio: CloudAudioController;
  private cloudCovers: CloudCoverController;
  private blocklist: BlocklistController;
  private covers: CoverController;
  private lyrics: LyricsController;
  /** 云角标快照读写（写入宿主同一个 CloudBadgeUiState）。 */
  private badges: CloudBadgeController;
  /** 云端删除/音频对齐。 */
  private reconciler: CloudLibraryReconciler;
  /** 云端歌单合并落地（与本类共享 pendingPlaylistIds）。 */
  private playlistMerger: CloudPlaylistMerger;
  /** 接续回退候选。 */
  private continuationLoader: CloudContinuationLoader;
  private songMetaPushToken: number = 0;
  private songMetaPushTimer: number = -1;
  private pendingMetaSongIds: Set<string> = new Set<string>();
  private songMetaPartialTimer: number = -1;
  private cloudSyncReloadTimer: number = -1;
  /** 同步结束后等待系统自动同步/并发拉取落库，再复查媒体修订号。 */
  private mediaSettleTimer: number = -1;
  /** 最近一次 reloadCloudLibrary 看到的本地媒体表修订号。 */
  private lastCloudMediaRevision: string = '';
  private restoringCloudLibrary: boolean = false;
  private pullingCloudAudio: boolean = false;
  private pullRefreshRunning: boolean = false;
  private pullCoverRefreshPending: boolean = false;
  private lastForegroundSyncAttemptAt: number = 0;
  /** 已写本地但尚未确认上云的歌单；下次前台/歌单页按 ID 强制重推。 */
  private pendingPlaylistIds: Set<string> = new Set<string>();
  /** 歌单页主动拉取节流。 */
  private lastPlaylistRefreshAt: number = 0;

  constructor(songs: SongLibraryStore, playlistStore: PlaylistStore, cover: CoverCacheAccess,
    settings: SettingsAccess, host: CloudLibraryHost, playStats: PlayStatsController,
    playlists: PlaylistController, cloudAudio: CloudAudioController, cloudCovers: CloudCoverController,
    blocklist: BlocklistController, covers: CoverController, lyrics: LyricsController,
    libraryMutation: LibraryMutationController) {
    this.songs = songs;
    this.cover = cover;
    this.settings = settings;
    this.host = host;
    this.playStats = playStats;
    this.playlists = playlists;
    this.cloudAudio = cloudAudio;
    this.cloudCovers = cloudCovers;
    this.blocklist = blocklist;
    this.covers = covers;
    this.lyrics = lyrics;
    this.badges = new CloudBadgeController(host, cloudAudio);
    this.reconciler = new CloudLibraryReconciler(songs, host, cloudAudio, libraryMutation);
    this.playlistMerger = new CloudPlaylistMerger(playlistStore, host, this.badges, this.pendingPlaylistIds);
    this.continuationLoader = new CloudContinuationLoader(songs, host);
  }

  private badge(): CloudBadgeUiState {
    return this.badges.badge();
  }

  private patchBadge(mutator: (next: CloudBadgeUiState) => void): void {
    this.badges.patchBadge(mutator);
  }

  /** 账号/同步状态变化时强制替换一次快照，触发角标重算。 */
  private touchBadge(): void {
    this.badges.touchBadge();
  }

  refreshSourceFilterAvailable(): void {
    // 登录、退出或开关云同步后登录态/开关可能刚变化：先让 PlayerViewModel 的账号缓存失效，
    // 否则会继续使用登录前的 false，导致来源切换、歌单/曲库/云端音频刷新全部被拦截。
    this.host.invalidateAccountCache();
    const available: boolean = this.host.cloudAccountLoggedIn();
    if (available === this.host.getCloudLibraryAvailable()) {
      return;
    }
    this.host.setCloudLibraryAvailable(available);
    // 云端可用性变化会同时影响歌曲/歌单云角标；替换快照让列表行立即重算。
    this.touchBadge();
  }

  /** 封面右下角云端角标状态；未开启音频同步或未登录时隐藏。 */
  cloudSyncBadgeState(song: Song, badge: CloudBadgeUiState): number {
    return this.badges.cloudSyncBadgeState(song, badge);
  }

  /** NAS 连接行云同步状态：只从快照派生；按连接 ID 独立反映待上传/已上传。 */
  nasConnectionCloudBadgeState(connectionId: string, badge: CloudBadgeUiState): number {
    return this.badges.nasConnectionCloudBadgeState(connectionId, badge);
  }

  /** 本地 NAS 连接变更（保存/强制上传）后进入待同步；含 nasconnections 的成功同步后清除。 */
  markNasConnectionsPending(ids: string[]): void {
    this.badges.markNasConnectionsPending(ids);
  }

  /** 连接删除后立即从待上传与已上传集合中移除对应 ID。 */
  onNasConnectionRemoved(connectionId: string): void {
    this.badges.onNasConnectionRemoved(connectionId);
  }

  /** 歌单封面右下角云同步状态：只反映歌单行与成员关系；歌曲上传状态由歌曲行/卡片单独展示。 */
  playlistCloudState(playlist: Playlist, badge: CloudBadgeUiState): number {
    return this.badges.playlistCloudState(playlist, badge);
  }

  /** 歌单成员变更后进入待同步；playlistmembers 表同步成功后清除。 */
  markPlaylistMembershipPending(playlistId: string): void {
    this.badges.markPlaylistMembershipPending(playlistId);
  }

  isCloudSongDownloading(songId: string): boolean {
    return this.cloudAudio.isDownloading(songId);
  }

  isRestoringLibrary(): boolean {
    return this.restoringCloudLibrary;
  }

  markCloudUploading(rows: SongFileRow[]): void {
    this.badges.markCloudUploading(rows);
  }

  clearCloudStatusForKeys(keys: string[]): void {
    this.badges.clearCloudStatusForKeys(keys);
  }

  clearCloudUploadingForSongs(songs: Song[]): void {
    this.badges.clearCloudUploadingForSongs(songs);
  }

  refreshCloudFileStatusFromDb(): Promise<void> {
    return this.badges.refreshCloudFileStatusFromDb();
  }

  refreshCloudAudioUsage(): Promise<void> {
    return this.badges.refreshCloudAudioUsage();
  }

  /**
   * 下拉刷新：立即返回，本地云表重载与云端完整同步转后台。
   * 刷新头由调用方按最短显示时间收起，不再等待同步；同步完成后由 sync listener 自动刷新。
   */
  refreshLibraryFromCloudForPull(): void {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn() ||
      !cloudTableSyncService.isEnabled() || this.pullRefreshRunning) {
      return;
    }
    this.updateSyncBadge();
    this.pullRefreshRunning = true;
    Logger.info('CloudSync', `pull refresh: requested phase=${cloudTableSyncService.phase}`);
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
    if (!this.host.cloudAccountLoggedIn() || !cloudTableSyncService.isEnabled()) {
      return;
    }
    this.pullCoverRefreshPending = true;
    if (cloudTableSyncService.syncing) {
      Logger.info('CloudSync', 'pull refresh: sync already running, listener will reload');
      return;
    }
    const previousSyncAt: number = cloudTableSyncService.lastSyncAt;
    cloudTableSyncService.recoverIfStalled();
    Logger.info('CloudSync', 'pull refresh: background sync started');
    cloudTableSyncService.syncNow(context)
      .then((): void => {
        // 已有其他同步在跑时交给其 listener 处理，避免误报“未完成”。
        if (cloudTableSyncService.phase !== CloudSyncPhase.SYNCING &&
          cloudTableSyncService.lastSyncAt === previousSyncAt &&
          cloudTableSyncService.phase !== CloudSyncPhase.SUCCESS) {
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
      !cloudTableSyncService.isEnabled() || this.pullRefreshRunning) {
      return;
    }
    if (cloudTableSyncService.syncing) {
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
        return cloudTableSyncService.syncNow(context, relationalStore.SyncMode.SYNC_MODE_CLOUD_FIRST);
      })
      .catch((err: BusinessError) => {
        noteFailure('CloudLibrary', 'foreground cloud pull', err);
      });
  }

  /** 主动拉取 songfiles；不依赖 autoSync 通知，避免其他设备手动上传后本机不刷新。 */
  async syncCloudAudioAndReconcile(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn() ||
      this.cloudAudio.isBusy() || this.pullingCloudAudio) {
      return;
    }
    this.pullingCloudAudio = true;
    try {
      const ok: boolean = await cloudTableSyncService.syncSongFilesNow(context);
      if (!ok) {
        return;
      }
      await this.reconciler.reconcileCloudAudioEntriesFromCloud();
      await this.reloadCloudLibrary();
      await this.refreshCloudAudioUsage();
      // songfiles 已是刚同步的最新结果，此时才安全地恢复中断上传并清理历史孤儿。
      await this.cloudAudio.cleanupAbandonedUploads();
      await this.cloudAudio.deleteOrphanCloudArtifactsOnce();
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
  async syncAndReloadCloudAudioManagement(): Promise<boolean> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn() || !cloudTableSyncService.isEnabled()) {
      return false;
    }
    if (this.cloudAudio.isBusy()) {
      return false;
    }
    const tables: string[] = [TABLE_SONG_META, TABLE_SONG_FILES, TABLE_SONG_COVERS];
    const synced: boolean = await cloudTableSyncService.syncTablesNowAndWait(context, tables,
      PLAYLIST_SYNC_WAIT_MS, relationalStore.SyncMode.SYNC_MODE_CLOUD_FIRST);
    if (!synced || cloudTableSyncService.phase !== CloudSyncPhase.SUCCESS) {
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
  async syncAndReloadPlaylistsNow(): Promise<boolean> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn() ||
      !cloudTableSyncService.isEnabled() || cloudTableSyncService.syncing) {
      return false;
    }
    const now: number = Date.now();
    if (now - this.lastPlaylistRefreshAt < 2000) {
      return true;
    }
    this.lastPlaylistRefreshAt = now;
    try {
      await this.prepareLocalPlaylistsForSync();
      const synced: boolean = await cloudTableSyncService.syncTablesNowAndWait(context,
        [TABLE_PLAYLISTS, TABLE_PLAYLIST_MEMBERS], PLAYLIST_SYNC_WAIT_MS,
        relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST);
      if (!synced || cloudTableSyncService.phase !== CloudSyncPhase.SUCCESS) {
        Logger.warn('CloudSync', 'playlist refresh incomplete');
        this.host.showToast(I18n.t('cloud_sync_incomplete'), TOAST_DEFAULT_MS);
        return false;
      }
      await this.reloadPlaylistsFromCloud();
      Logger.info('CloudSync', 'playlist refresh completed');
      return true;
    } catch (error) {
      const err = error as BusinessError;
      noteFailure('CloudLibrary', 'syncAndReloadPlaylistsNow', err);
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
      const written: boolean = await cloudTableSyncService.tables.upsertPlaylists(context, [playlist], false);
      if (!written) {
        Logger.warn('CloudSync', `playlist local write failed: ${playlist.id}`);
        return;
      }
      const synced: boolean = await cloudTableSyncService.syncTablesNowAndWait(context,
        [TABLE_PLAYLISTS], PLAYLIST_SYNC_WAIT_MS,
        relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST);
      if (!synced || cloudTableSyncService.phase !== CloudSyncPhase.SUCCESS) {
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
    const removed: boolean = await cloudTableSyncService.tables.deletePlaylistRow(context, id);
    await cloudTableSyncService.tables.deletePlaylistMembers(context, id);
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
      const accountChanged: boolean = await cloudTableSyncService.bindSyncAccount(context, accountId);
      if (accountChanged) {
        await this.resetLocalStateForAccountSwitch();
      } else {
        // 同一账号：只恢复上次中断的登录，不在这里重复 sync；下面统一 sync。
        await cloudTableSyncService.restoreAfterLogin(context, false);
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
    if (context !== undefined && cloudTableSyncService.isEnabled()) {
      this.prepareLocalPlaylistsForSync().then(() => {
        return cloudTableSyncService.syncNow(context);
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
      this.songs.saveSongs(songs);
      this.host.rebuildSongIndex();
      this.host.bumpLibraryVersion();
    }
    this.cloudAudio.resetAccountState();
    this.cloudCovers.resetQueueAndPendingUpdates();
    this.lyrics.resetCloudMergeState();
    this.pendingPlaylistIds.clear();
    this.lastPlaylistRefreshAt = 0;
    this.clearMediaSettleCheck();
    this.lastCloudMediaRevision = '';
    this.settings.putBoolean('playlistCloudMigratedV2', false);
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
    this.cloudCovers.resetQueueAndPendingUpdates();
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
    this.cover.flushCoverSources();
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
    this.cloudCovers.resetQueueAndPendingUpdates();
    this.clearMediaSettleCheck();
    this.lastCloudMediaRevision = '';
    if (this.cloudSyncReloadTimer >= 0) {
      clearTimeout(this.cloudSyncReloadTimer);
      this.cloudSyncReloadTimer = -1;
    }
    this.cancelPendingPartialMetaPush();
    this.cover.flushCoverSources();
  }

  /** 取消尚未触发的增量元数据推送并清空待推送集合。 */
  private cancelPendingPartialMetaPush(): void {
    this.pendingMetaSongIds.clear();
    if (this.songMetaPartialTimer >= 0) {
      clearTimeout(this.songMetaPartialTimer);
      this.songMetaPartialTimer = -1;
    }
  }

  /** 单曲播放统计变化：只把该歌曲的 songmeta 增量合并进云表。 */
  pushSongMetaForSong(songId: string): void {
    if (songId.length === 0) {
      return;
    }
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn() || this.songs.didSongsLoadFail()) {
      return;
    }
    this.pendingMetaSongIds.add(songId);
    if (this.songMetaPartialTimer >= 0) {
      return;
    }
    this.songMetaPartialTimer = setTimeout(() => {
      this.songMetaPartialTimer = -1;
      const ids: string[] = [];
      this.pendingMetaSongIds.forEach((id: string) => {
        ids.push(id);
      });
      this.pendingMetaSongIds.clear();
      if (ids.length === 0) {
        return;
      }
      const token: number = ++this.songMetaPushToken;
      this.pushSongMetaForSongsAsync(context, token, ids).catch((err: BusinessError) => {
        noteFailure('CloudLibrary', 'pushSongMeta partial', err);
      });
    }, SONG_META_PUSH_DEBOUNCE_MS);
  }

  /** 组装本机全部歌曲元数据并交给云同步服务：immediate 立即推送，否则防抖合并。 */
  pushSongMeta(immediate: boolean = false): void {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn() || this.songs.didSongsLoadFail()) {
      return;
    }
    // 全量/合并推送覆盖全部本地歌曲，无需再单独发增量批次。
    this.cancelPendingPartialMetaPush();
    const token: number = ++this.songMetaPushToken;
    if (immediate) {
      if (this.songMetaPushTimer >= 0) {
        clearTimeout(this.songMetaPushTimer);
        this.songMetaPushTimer = -1;
      }
      this.pushSongMetaAsync(context, token).catch((err: BusinessError) => {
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
      this.pushSongMetaAsync(context, flushToken).catch((err: BusinessError) => {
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
      applySongLoudnessToMetaRow(row, song);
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
        : await cloudTableSyncService.tables.queryMediaRevision();
      const metas: SongMetaRow[] = await cloudTableSyncService.tables.querySongMeta();
      const liveMetas: SongMetaRow[] = metas.filter((meta: SongMetaRow): boolean =>
        !isDeletedSongMeta(meta));
      const deletedKeys: Set<string> = new Set<string>();
      for (const meta of metas) {
        if (isDeletedSongMeta(meta) && meta.songKey.length > 0) {
          deletedKeys.add(meta.songKey);
        }
      }
      this.host.mergeCloudPlayCounts(liveMetas);
      this.host.mergeCloudLoudness(liveMetas);
      const files: SongFileRow[] = await cloudTableSyncService.tables.querySongFiles();
      const coverRows: CoverFileRow[] = await cloudTableSyncService.tables.queryCoverFiles();
      this.badges.refreshCloudFileKeys(files, coverRows, deletedKeys);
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
        song.id = generateSongId();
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
      this.songs.saveSongs(this.host.getSongs());
      this.playlists.rebuildAndPersistPlaylistSongIds();
      if (wasEmpty) {
        // 首次从云端拉回曲库：选中当前高亮（列表首行）歌曲，迷你播放器随 hasCurrent 出现。
        this.host.selectFirstVisibleSongIfNeeded();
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
  loadContinuationCandidates(): Promise<Song[]> {
    return this.continuationLoader.loadContinuationCandidates();
  }

  /** 把接续匹配到的云端候选落为本地 cloudOnly 条目，按 SongKey 去重。 */
  getOrInsertContinuationSongEntry(candidate: Song): Song {
    return this.continuationLoader.getOrInsertContinuationSongEntry(candidate);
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
    const previousSyncAt: number = cloudTableSyncService.lastPlaylistSyncAt;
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
    const ok: boolean = await cloudTableSyncService.tables.upsertPlaylists(context, candidates, false);
    Logger.info('CloudSync', `local playlists queued before sync: ${candidates.length} ok=${ok}`);
    return ok;
  }

  async prepareLocalPlaylistsForSync(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !AccountService.load().isLoggedIn()) {
      return;
    }
    await cloudTableSyncService.tables.flushPendingPlaylistDeletes(context);
    await this.pushLocalPlaylistsBeforeSync();
  }

  async pullPlaylistsFromCloud(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn()) {
      return;
    }
    await this.prepareLocalPlaylistsForSync();
    const firstSync: boolean = !this.settings.getBoolean('playlistCloudMigratedV2', false);
    if (firstSync) {
      const locals: Playlist[] = this.localCloudPlaylists();
      if (locals.length > 0) {
        const pushed: boolean = await cloudTableSyncService.tables.upsertPlaylists(context, locals);
        if (!pushed) {
          return;
        }
      }
      await this.playlists.pushAllPlaylistMemberships();
    }
    const previousSyncAt: number = cloudTableSyncService.lastPlaylistSyncAt;
    let rows: Playlist[] | undefined = await cloudTableSyncService.syncAndQueryPlaylists(context);
    if (rows === undefined) {
      return;
    }
    if (firstSync) {
      this.settings.putBoolean('playlistCloudMigratedV2', true);
    }
    if (rows.length === 0 && !firstSync) {
      const locals: Playlist[] = this.localCloudPlaylists();
      if (locals.length > 0) {
        const pushed: boolean = await cloudTableSyncService.tables.upsertPlaylists(context, locals);
        if (!pushed) {
          return;
        }
        await this.playlists.pushAllPlaylistMemberships();
        const recovered: Playlist[] = await cloudTableSyncService.tables.queryPlaylists();
        if (recovered.length === 0) {
          return;
        }
        rows = recovered;
        Logger.info('CloudSync', `restored empty cloud playlists: ${locals.length}`);
      }
    }
    this.playlistMerger.applyCloudPlaylistMerge(rows, previousSyncAt);
    const memberships: PlaylistMemberRow[] = await cloudTableSyncService.tables.queryPlaylistMemberships();
    await this.playlists.mergePlaylistMemberships(memberships);
    this.patchBadge((next: CloudBadgeUiState) => {
      next.playlistMemberStatusReady = true;
    });
  }

  async reloadPlaylistsFromCloud(): Promise<void> {
    // 同步空闲时即可读取本地云表；部分失败/超时也允许按下拉刷新语义做一次 best-effort 合并。
    if (!this.host.cloudAccountLoggedIn() || cloudTableSyncService.syncing ||
      cloudTableSyncService.phase === CloudSyncPhase.SYNCING) {
      return;
    }
    // 只有最近一轮成功且包含 playlists 的同步才允许把“云端缺失”当成删除；
    // 失败/部分同步时只做增量合并，避免误删本地歌单。
    const canApplyRemoteDelete: boolean = cloudTableSyncService.phase === CloudSyncPhase.SUCCESS &&
      cloudTableSyncService.lastPlaylistSyncAt >= cloudTableSyncService.lastSyncAt;
    const rows: Playlist[] = await cloudTableSyncService.tables.queryPlaylists();
    this.playlistMerger.applyCloudPlaylistMerge(rows,
      canApplyRemoteDelete ? cloudTableSyncService.previousPlaylistSyncAt : 0);
    const memberships: PlaylistMemberRow[] = await cloudTableSyncService.tables.queryPlaylistMemberships();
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
    this.cancelPendingPartialMetaPush();
    if (this.cloudSyncReloadTimer >= 0) {
      clearTimeout(this.cloudSyncReloadTimer);
      this.cloudSyncReloadTimer = -1;
    }
    this.clearMediaSettleCheck();
  }

  /** 同步开始/结束时更新快照中的 syncing。 */
  updateSyncBadge(): void {
    this.badges.updateSyncBadge();
  }

  private async pushSongMetaAsync(context: common.UIAbilityContext, token: number): Promise<void> {
    const cloudMetas: SongMetaRow[] = await cloudTableSyncService.tables.querySongMeta();
    if (token !== this.songMetaPushToken) {
      return;
    }
    const liveCloudMetas: SongMetaRow[] = cloudMetas.filter((meta: SongMetaRow): boolean =>
      !isDeletedSongMeta(meta));
    this.host.mergeCloudPlayCounts(liveCloudMetas);
    this.host.mergeCloudLoudness(liveCloudMetas);
    const songs: Song[] = this.host.getSongs();
    const fileRows: SongFileRow[] = await cloudTableSyncService.tables.querySongFiles();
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
    // 只同步已发布音频的歌曲；不删除本地 songfiles 缺失的历史行（历史孤儿由云端管理打开时的 reconcile 单独清理）。
    cloudTableSyncService.queueSongMetaUpload(context, rows, false);
  }

  private async pushSongMetaForSongsAsync(context: common.UIAbilityContext, token: number,
    songIds: string[]): Promise<void> {
    const seen: Set<string> = new Set<string>();
    const songs: Song[] = [];
    for (let i = 0; i < songIds.length; i++) {
      const id: string = songIds[i];
      if (id.length === 0 || seen.has(id)) {
        continue;
      }
      seen.add(id);
      const song: Song | undefined = this.host.songById(id);
      if (song !== undefined) {
        songs.push(song);
      }
    }
    if (songs.length === 0) {
      return;
    }
    const fileRows: SongFileRow[] = await cloudTableSyncService.tables.querySongFiles();
    if (token !== this.songMetaPushToken) {
      return;
    }
    const audioKeys: Set<string> = new Set<string>();
    for (let i = 0; i < fileRows.length; i++) {
      if (fileRows[i].songKey.length > 0) {
        audioKeys.add(fileRows[i].songKey);
      }
    }
    // 云端音频是 songmeta 的存在前提；只同步已发布音频的歌曲。
    const rows: SongMetaRow[] = this.buildSongMetaRows(songs).filter((row: SongMetaRow): boolean =>
      audioKeys.has(row.songKey));
    if (rows.length === 0) {
      return;
    }
    cloudTableSyncService.queueSongMetaUpload(context, rows, true);
  }

  async reloadAfterCloudSync(): Promise<void> {
    const playlistsChanged: boolean = cloudTableSyncService.didLastSyncInclude(TABLE_PLAYLISTS) ||
      cloudTableSyncService.didLastSyncInclude(TABLE_PLAYLIST_MEMBERS);
    const blocklistChanged: boolean = cloudTableSyncService.didLastSyncInclude(TABLE_BLOCKED_STATES);
    const metaChanged: boolean = cloudTableSyncService.didLastSyncInclude(TABLE_SONG_META);
    const filesChanged: boolean = cloudTableSyncService.didLastSyncInclude(TABLE_SONG_FILES);
    const coversChanged: boolean = cloudTableSyncService.didLastSyncInclude(TABLE_SONG_COVERS);
    const lyricsChanged: boolean = cloudTableSyncService.didLastSyncInclude(TABLE_SONG_LYRICS);
    const songsChanged: boolean = metaChanged || filesChanged || coversChanged || lyricsChanged;
    // 表信息缺失时按全量处理，避免初始化/旧路径漏刷新。
    const noTableInfo: boolean = !playlistsChanged && !blocklistChanged && !songsChanged;
    if (noTableInfo || playlistsChanged) {
      await settleBackground('CloudLibrary', 'reloadPlaylistsFromCloud',
        this.reloadPlaylistsFromCloud());
    }
    if (cloudTableSyncService.didLastSyncInclude(TABLE_PLAYLIST_MEMBERS)) {
      this.patchBadge((next: CloudBadgeUiState) => {
        next.pendingPlaylistMemberKeys = new Set<string>();
        next.playlistMemberStatusReady = true;
      });
    }
    if (noTableInfo || blocklistChanged) {
      await settleBackground('CloudLibrary', 'syncBlocklistStatesWithCloud',
        this.blocklist.syncBlocklistStatesWithCloud());
    }
    if (noTableInfo || metaChanged || filesChanged) {
      await settleBackground('CloudLibrary', 'reconcileDeletedSongsFromCloud',
        this.reconciler.reconcileDeletedSongsFromCloud());
    }
    if (noTableInfo || filesChanged) {
      await settleBackground('CloudLibrary', 'reconcileCloudAudioEntriesFromCloud',
        this.reconciler.reconcileCloudAudioEntriesFromCloud());
    }
    const mediaChanged: boolean = metaChanged || filesChanged || coversChanged;
    let shouldReloadLibrary: boolean = noTableInfo || mediaChanged;
    let revision: string = '';
    if (!shouldReloadLibrary) {
      // 触发本轮同步的表不含媒体表，但系统 autoSync/并发拉取可能已把新歌写入本地云表；
      // 此时“云端管理”能读到新行，而内存曲库仍停留在旧数据，需要按修订号兜底重载。
      revision = await cloudTableSyncService.tables.queryMediaRevision();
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

  /** nasconnections 同步失败时解除初始 LOADING，避免 NAS 角标长期显示“同步中”。 */
  onCloudSyncFailed(failedTables: string[]): void {
    if (failedTables.indexOf(TABLE_NAS_CONNECTIONS) < 0) {
      return;
    }
    this.patchBadge((next: CloudBadgeUiState) => {
      next.nasConnectionStatusReady = true;
      next.nasConnectionKeys = new Set<string>();
      next.pendingNasConnectionKeys = new Set<string>();
    });
    Logger.warn('CloudSync', 'nasconnections sync failed, mark NAS badge not uploaded');
  }

  private async handleCloudSyncChanged(): Promise<void> {
    await this.reloadAfterCloudSync();
    this.scheduleMediaSettleCheck();
  }

  /** 含 nasconnections 的同步成功后，用同步监听已刷新的连接列表重建云端 keys。 */
  private reloadNasConnectionStatusFromCloud(): void {
    if (!this.host.cloudAccountLoggedIn() || !cloudTableSyncService.hasNasConnectionTable()) {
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
    const revision: string = await cloudTableSyncService.tables.queryMediaRevision();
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
}
