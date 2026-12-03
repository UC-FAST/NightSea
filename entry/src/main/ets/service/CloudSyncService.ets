import { appUiState } from '../viewmodel/AppUiState';
import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { noteFailure } from '../common/SafeTask';
import { delay } from '../common/Delay';
import {
  CLOUD_SYNC_RETRY_DELAYS_MS,
  PLAYLIST_SYNC_WAIT_MS,
  SYNC_DISABLE_WAIT_MS,
  SYNC_FINISH_TIMEOUT_MS,
  SYNC_IDLE_POLL_MS,
  SYNC_IDLE_SETTLE_MS
} from '../common/Timing';
import { nightSeaDatabase } from './NightSeaDatabase';
import {
  CLOUD_SYNC_CODE_DISABLED,
  CLOUD_SYNC_CODE_PLAYLIST_RETRY,
  CLOUD_SYNC_CODE_SUCCESS,
  CloudSyncPhase,
  CloudSyncSnapshot,
  CloudSyncTableResult
} from '../model/CloudSyncState';
import { Playlist } from '../model/Playlist';
import { PlaylistMemberRow } from '../model/PlaylistMemberRow';
import { SongMetaRow } from '../model/SongMetaRow';
import { SongFileRow } from '../model/SongFileRow';
import { SongLyricRow } from '../model/SongLyricRow';
import { CoverFileRow } from '../model/CoverFileRow';
import { BlockedState } from '../model/BlockedState';
import { cloudFileSyncService } from './CloudFileSyncService';
import { AccountService } from './AccountService';
import { CloudSyncCachedConfig, CloudSyncConfigStore } from './cloud/CloudSyncConfigStore';
import { CloudTableRegistry } from './cloud/CloudTableRegistry';
import { CloudTableSetup } from './cloud/CloudTableSetup';
import { CloudUploadQueue } from './cloud/CloudUploadQueue';
import { CloudChangeWatcher } from './cloud/CloudChangeWatcher';
import { CloudPlaylistDeleteQueue } from './cloud/CloudPlaylistDeleteQueue';
import {
  buildSyncSnapshot,
  CloudSyncTableProgress,
  CloudSyncTotals,
  mergeTableProgress,
  sumTableResults
} from './cloud/CloudSyncProgress';
import { CloudQueryStore } from './cloud/CloudQueryStore';
import { CloudDeleteStore } from './cloud/CloudDeleteStore';
import { CloudUploadStore } from './cloud/CloudUploadStore';
import { CloudSongFileStore } from './cloud/CloudSongFileStore';
import { CloudSongMetaStore, SongMetaDiffResult } from './cloud/CloudSongMetaStore';
import { CloudMemberCoverStore } from './cloud/CloudMemberCoverStore';
import { CloudLyricStore } from './cloud/CloudLyricStore';
import {
  PLAYLIST_SYNC_RETRY_COUNT,
  PLAYLIST_SYNC_RETRY_DELAY_MS,
  TABLE_BLOCKED_STATES,
  TABLE_PLAYLISTS,
  TABLE_SONG_FILES,
  TABLE_SONG_META
} from './cloud/CloudTableDefinitions';

const SYNC_DEBOUNCE_MS: number = 300;
/** 同步成功后抑制自身引起的云端变更通知，避免“拉取→再同步”振荡。 */
const SYNC_CHANGE_SUPPRESS_MS: number = 3000;
/** 同步多久没有进度视为卡死（长锁屏后 RDB 云同步可能不再回调）。 */
const SYNC_IDLE_TIMEOUT_MS: number = 20000;
/** 回到前台/手动同步前，超过该时长无进度就直接放弃上一轮同步。 */
const SYNC_RESUME_STALE_MS: number = 8000;
/** 看门狗检查间隔。 */
const SYNC_WATCHDOG_INTERVAL_MS: number = 2000;
/** 手动同步等待在跑/排队同步结束的最长时间。 */
const MANUAL_SYNC_WAIT_TIMEOUT_MS: number = 30000;
/** 云同步开关状态读取失败后的重试节奏；失败时不把读取错误当成“用户关闭”。 */
const CLOUD_STATE_LOAD_RETRY_DELAYS_MS: number[] = [200, 500, 1000];
/** 上次退出登录被中断时，启动后延迟恢复同步，避开首屏曲库初始化。 */
const CLOUD_STATE_RESTORE_DELAY_MS: number = 1500;

/** 音频/封面文件行使用普通数据表，不依赖 RDB Asset。 */

/**
 * 华为云空间端云同步服务（RDB 结构化数据）。
 *
 * 当前同步 playlists 表的歌单列表元数据；库为 nightsea.db，懒初始化。
 */
export class CloudSyncService {
  private static readonly instance: CloudSyncService = new CloudSyncService();

  static getInstance(): CloudSyncService {
    return CloudSyncService.instance;
  }

  /** 已注册到云同步的表名。 */
  tables: string[] = [];
  /** 最近一次同步中每张表的结果。 */
  tableResults: CloudSyncTableResult[] = [];
  phase: CloudSyncPhase = CloudSyncPhase.NOT_INITIALIZED;
  syncing: boolean = false;
  /** 同步代际：中止后旧回调凭此失效。 */
  private syncGeneration: number = 0;
  /** 本轮实际参与同步的表；用于判断歌词合并是否需要执行。 */
  private lastSyncTables: string[] = [];
  /** 最近一次同步活动（开始/进度/换表）时间。 */
  private lastSyncActivityAt: number = 0;
  /** 看门狗定时器 id；0 表示未运行。 */
  private syncWatchdogTimer: number = 0;
  total: number = 0;
  successful: number = 0;
  failed: number = 0;
  remained: number = 0;
  message: string = '';
  code: number = 0;
  lastSyncAt: number = 0;
  /** playlists 表最近一次成功同步时间；避免被 songfiles 等单表成功覆盖。 */
  lastPlaylistSyncAt: number = 0;
  /** 上一轮 playlists 同步成功时间；用于区分“他端删除”与“本地尚未上云”。 */
  previousPlaylistSyncAt: number = 0;
  /** 同步关闭/未登录期间删除、待下次同步前上报删除的歌单 id。 */
  private playlistDeleteQueue: CloudPlaylistDeleteQueue = new CloudPlaylistDeleteQueue({
    init: (context: common.UIAbilityContext): Promise<boolean> => this.init(context),
    getStore: () => this.store,
    save: (context: common.UIAbilityContext, ids: string[]): void => {
      this.configStore.savePendingPlaylistDeletes(context, ids);
    }
  });

  private store: relationalStore.RdbStore | undefined = undefined;
  private initializing: Promise<boolean> | undefined = undefined;
  /** 存储与同步表注册都完成后才为 true；避免并发 init 在注册表前提前返回。 */
  private ready: boolean = false;
  private configStore: CloudSyncConfigStore = new CloudSyncConfigStore();
  private tableSetup: CloudTableSetup = new CloudTableSetup({
    getStore: () => this.store,
    getTables: () => this.tables,
    setTables: (tables: string[]): void => {
      this.tables = tables;
    },
    addTable: (table: string): void => {
      if (this.tables.indexOf(table) < 0) {
        this.tables.push(table);
      }
    },
    getConfig: () => this.cloudSyncConfig(),
    getPlaylistTableVersion: (context: common.UIAbilityContext): number =>
      this.configStore.getPlaylistTableVersion(context),
    setPlaylistTableVersion: (context: common.UIAbilityContext, version: number): void =>
      this.configStore.setPlaylistTableVersion(context, version),
    onRegistered: (): void => this.cloudChangeWatcher.subscribe(),
    onCoreRegistered: (): void => {
      this.phase = CloudSyncPhase.IDLE;
      Logger.info('CloudSync', 'playlists/songmeta cloud tables registered');
    },
    onRegisterFailed: (message: string): void => {
      this.message = message;
    }
  });
  private deleteStore: CloudDeleteStore = new CloudDeleteStore(
    (context: common.UIAbilityContext) => this.init(context),
    () => this.store,
    () => this.hasCoverTable(),
    () => this.hasPlaylistMemberTable(),
    (context: common.UIAbilityContext, table: string) => {
      this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST, [table])
        .catch((err: BusinessError) => {
          noteFailure('CloudSync', 'syncNow from delete store', err);
        });
    },
    (context: common.UIAbilityContext, table: string) => this.scheduleSync(context, table));
  private uploadStore: CloudUploadStore = new CloudUploadStore(
    (context: common.UIAbilityContext) => this.init(context),
    () => this.store,
    (context: common.UIAbilityContext, table: string) => this.scheduleSync(context, table));
  private songFileStore: CloudSongFileStore = new CloudSongFileStore(
    (context: common.UIAbilityContext) => this.init(context),
    () => this.store);
  private songMetaStore: CloudSongMetaStore = new CloudSongMetaStore(
    (context: common.UIAbilityContext) => this.init(context),
    () => this.store,
    (context: common.UIAbilityContext) => this.loadOwnedSongKeys(context),
    (context: common.UIAbilityContext, keys: Set<string>) => this.saveOwnedSongKeys(context, keys));
  private memberCoverStore: CloudMemberCoverStore = new CloudMemberCoverStore(
    (context: common.UIAbilityContext) => this.init(context),
    () => this.store,
    () => this.hasPlaylistMemberTable(),
    (context: common.UIAbilityContext) => this.ensurePlaylistMemberTable(context),
    () => this.hasCoverTable(),
    (context: common.UIAbilityContext) => this.ensureCoverTable(context));
  private lyricStore: CloudLyricStore = new CloudLyricStore({
    init: (context: common.UIAbilityContext): Promise<boolean> => this.init(context),
    getStore: () => this.store,
    ensureTable: (context: common.UIAbilityContext): Promise<boolean> => this.ensureLyricTable(context),
    schedule: (context: common.UIAbilityContext, table: string): void => this.scheduleSync(context, table),
    syncNow: (context: common.UIAbilityContext, table: string): void => {
      this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST, [table])
        .catch((err: BusinessError) => {
          noteFailure('CloudSync', 'syncNow from lyric store', err);
        });
    }
  });
  private uploadQueue: CloudUploadQueue = new CloudUploadQueue({
    setContext: (context: common.UIAbilityContext): void => {
      this.context = context;
    },
    applySongMeta: (context: common.UIAbilityContext, rows: SongMetaRow[],
      fullUpload: boolean): Promise<boolean> =>
      this.songMetaStore.applySongMeta(context, rows, fullUpload)
        .then((diff: SongMetaDiffResult): boolean => diff.changed()),
    applyCoverFiles: (context: common.UIAbilityContext, rows: CoverFileRow[]): Promise<boolean> =>
      this.memberCoverStore.applyCoverUploads(context, rows),
    applyPlaylistMembers: (context: common.UIAbilityContext,
      rows: PlaylistMemberRow[]): Promise<boolean> =>
      this.memberCoverStore.applyPlaylistMembers(context, rows),
    requestSync: (context: common.UIAbilityContext, table: string): void => {
      this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST, [table])
        .catch((err: BusinessError) => {
          noteFailure('CloudSync', 'uploadQueue requestSync', err);
        });
    }
  });
  private context: common.UIAbilityContext | undefined = undefined;
  private pendingSync: boolean = false;
  private syncTimer: number = 0;
  private scheduledTables: Set<string> = new Set<string>();
  private scheduledFullSync: boolean = false;

  /** 仅 Wi-Fi 上传音频文件；关闭时允许移动网络上传。 */
  audioWifiOnlyEnabled: boolean = false;
  /** 导入新歌曲时自动上传到云端。 */
  autoUploadImportedEnabled: boolean = true;
  /** 应用级云同步总开关。 */
  cloudSyncEnabled: boolean = false;
  private syncFinished: Promise<void> | undefined = undefined;
  private syncFinishedResolve: (() => void) | undefined = undefined;
  private syncListener: (() => void) | undefined = undefined;
  private statusListener: (() => void) | undefined = undefined;
  private cloudChangeWatcher: CloudChangeWatcher = new CloudChangeWatcher({
    getStore: () => this.store,
    isSyncing: () => this.syncing,
    isEnabled: () => this.cloudSyncEnabled,
    getContext: () => this.context,
    autoPull: (context: common.UIAbilityContext): void => {
      Logger.info('CloudSync', 'auto pull from cloud');
      this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_CLOUD_FIRST).catch((err: BusinessError) => {
        noteFailure('CloudSync', 'autoPull', err);
      });
    }
  });
  private syncActivePublished: boolean = false;
  /** 云同步缓存状态是否成功加载；失败时保持 false 并重试，不把读取失败当成关闭。 */
  private stateLoaded: boolean = false;
  private stateLoadRetryTimer: number = -1;
  private stateLoadRetryCount: number = 0;
  /** 首轮读取是否失败过：失败后重试成功需要补跑启动云同步。 */
  private stateLoadDeferred: boolean = false;
  private restoreAfterLoginScheduled: boolean = false;
  private stateListener: ((recovered: boolean) => void) | undefined = undefined;

  /** 注册同步完成监听（单例全局，供播放页 ViewModel 合并云端数据）。 */
  setSyncListener(listener: (() => void) | undefined): void {
    this.syncListener = listener;
  }

  /** 注册同步进行中/结束状态监听（仅用于刷新云角标快照）。 */
  setSyncStatusListener(listener: (() => void) | undefined): void {
    this.statusListener = listener;
  }

  /** 注册云同步开关/缓存状态变化监听（供 UI 刷新账号缓存与来源筛选）。 */
  setStateListener(listener: ((recovered: boolean) => void) | undefined): void {
    this.stateListener = listener;
  }

  isStateLoaded(): boolean {
    return this.stateLoaded;
  }

  private notifyStateChanged(recovered: boolean): void {
    const listener: ((recovered: boolean) => void) | undefined = this.stateListener;
    if (listener !== undefined) {
      listener(recovered);
    }
  }

  /** 把手动/自动同步共用的进行中状态发布给设置页等 UI。 */
  private publishSyncActive(): void {
    const active: boolean = this.syncing || this.pendingSync;
    if (active === this.syncActivePublished) {
      return;
    }
    this.syncActivePublished = active;
    appUiState.cloudSyncActive = active;
    this.notifyStatusListener();
  }

  private notifyStatusListener(): void {
    const listener: (() => void) | undefined = this.statusListener;
    if (listener === undefined) {
      return;
    }
    try {
      listener();
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `status listener failed: ${err.code} ${err.message}`);
    }
  }

  /** 只读取上次同步时间等缓存状态，不打开同步库；读取失败时保留当前状态并重试。 */
  loadCachedState(context: common.UIAbilityContext): boolean {
    this.context = context;
    const previousAudit: string = this.configStore.readStateAudit(context);
    if (previousAudit.length > 0) {
      Logger.info('CloudSync', `previous state audit:\n${previousAudit}`);
    }
    const cached: CloudSyncCachedConfig = this.configStore.load(context);
    if (!cached.loaded) {
      this.stateLoadDeferred = true;
      Logger.warn('CloudSync',
        `cached state not loaded, keep enabled=${this.cloudSyncEnabled} stateLoaded=${this.stateLoaded}`);
      this.scheduleStateReload(context);
      return false;
    }
    this.cancelStateReload();
    this.stateLoadRetryCount = 0;
    this.applyCachedState(context, cached);
    this.restoreSyncAfterLoginIfNeeded(context);
    return true;
  }

  /** 设置页打开等时机可主动重试读取，成功后刷新 UI 依赖。 */
  ensureCachedStateLoaded(context: common.UIAbilityContext): boolean {
    if (this.stateLoaded) {
      return true;
    }
    this.cancelStateReload();
    this.stateLoadRetryCount = 0;
    return this.loadCachedState(context);
  }

  private applyCachedState(context: common.UIAbilityContext, cached: CloudSyncCachedConfig): void {
    const recovered: boolean = this.stateLoadDeferred;
    this.stateLoadDeferred = false;
    this.lastSyncAt = cached.lastSyncAt;
    this.lastPlaylistSyncAt = cached.lastPlaylistSyncAt;
    this.audioWifiOnlyEnabled = cached.audioWifiOnlyEnabled;
    this.autoUploadImportedEnabled = cached.autoUploadImportedEnabled;
    this.cloudSyncEnabled = cached.cloudSyncEnabled;
    this.playlistDeleteQueue.load(cached.pendingPlaylistDeletes);
    this.stateLoaded = true;
    appUiState.cloudSyncEnabled = this.cloudSyncEnabled;
    appUiState.cloudSyncStateLoaded = true;
    appUiState.cloudLastSyncAt = this.lastSyncAt;
    cloudFileSyncService.setEnabled(this.cloudSyncEnabled);
    const recoveredNote: string = cached.recovered ? ` recovered=${cached.recoveredFrom}` : '';
    this.configStore.appendStateAudit(context,
      `load enabled=${this.cloudSyncEnabled}${recoveredNote} lastSyncAt=${this.lastSyncAt}`);
    this.notifyStateChanged(recovered);
  }

  private scheduleStateReload(context: common.UIAbilityContext): void {
    if (this.stateLoaded || this.stateLoadRetryTimer >= 0) {
      return;
    }
    if (this.stateLoadRetryCount >= CLOUD_STATE_LOAD_RETRY_DELAYS_MS.length) {
      Logger.warn('CloudSync', 'cached state load retries exhausted, keep current state');
      return;
    }
    const delayMs: number = CLOUD_STATE_LOAD_RETRY_DELAYS_MS[this.stateLoadRetryCount];
    this.stateLoadRetryCount++;
    this.stateLoadRetryTimer = setTimeout(() => {
      this.stateLoadRetryTimer = -1;
      if (this.stateLoaded) {
        return;
      }
      this.loadCachedState(context);
    }, delayMs);
  }

  private cancelStateReload(): void {
    if (this.stateLoadRetryTimer >= 0) {
      clearTimeout(this.stateLoadRetryTimer);
      this.stateLoadRetryTimer = -1;
    }
  }

  /** 上次退出登录被中断时（仍登录但开关已被关闭），启动后自动恢复同步。 */
  private restoreSyncAfterLoginIfNeeded(context: common.UIAbilityContext): void {
    if (this.restoreAfterLoginScheduled) {
      return;
    }
    if (this.cloudSyncEnabled) {
      if (this.configStore.getResumeSyncOnLogin(context)) {
        this.configStore.setResumeSyncOnLogin(context, false);
      }
      return;
    }
    if (!this.configStore.getResumeSyncOnLogin(context)) {
      return;
    }
    if (!AccountService.load().isLoggedIn()) {
      return;
    }
    this.restoreAfterLoginScheduled = true;
    setTimeout(() => {
      this.restoreAfterLoginScheduled = false;
      if (this.cloudSyncEnabled || !this.configStore.getResumeSyncOnLogin(context)) {
        return;
      }
      this.restoreAfterLogin(context).then((restored: boolean) => {
        if (restored) {
          this.notifyStateChanged(true);
        }
      }).catch((err: BusinessError) => {
        Logger.warn('CloudSync', `restore sync after interrupted logout failed: ${err.message}`);
      });
    }, CLOUD_STATE_RESTORE_DELAY_MS);
  }

  hasTables(): boolean {
    return this.tables.length > 0;
  }

  isEnabled(): boolean {
    return this.cloudSyncEnabled;
  }

  private cloudSyncConfig(): relationalStore.DistributedConfig {
    return {
      autoSync: this.cloudSyncEnabled,
      enableCloud: true,
      tableType: relationalStore.DistributedTableType.SINGLE_VERSION
    };
  }

  private clearScheduledSyncWork(): void {
    if (this.syncTimer !== 0) {
      clearTimeout(this.syncTimer);
      this.syncTimer = 0;
    }
    this.uploadQueue.dispose();
    this.cloudChangeWatcher.dispose();
    this.scheduledTables.clear();
    this.scheduledFullSync = false;
    this.pendingSync = false;
    this.stopSyncWatchdog();
  }

  private touchSyncActivity(): void {
    this.lastSyncActivityAt = Date.now();
  }

  private startSyncWatchdog(): void {
    this.stopSyncWatchdog();
    this.syncWatchdogTimer = setInterval(() => {
      if (!this.syncing) {
        return;
      }
      if (Date.now() - this.lastSyncActivityAt < SYNC_IDLE_TIMEOUT_MS) {
        return;
      }
      Logger.warn('CloudSync', `sync stalled ${Date.now() - this.lastSyncActivityAt}ms, abort`);
      this.abortStaleSync('idle-timeout');
    }, SYNC_WATCHDOG_INTERVAL_MS);
  }

  private stopSyncWatchdog(): void {
    if (this.syncWatchdogTimer !== 0) {
      clearInterval(this.syncWatchdogTimer);
      this.syncWatchdogTimer = 0;
    }
  }

  /** 放弃卡死的一轮同步：递增代际让旧回调失效，并中止底层 cloudSync。 */
  private abortStaleSync(reason: string): void {
    if (!this.syncing && this.phase !== CloudSyncPhase.SYNCING) {
      return;
    }
    this.syncGeneration++;
    this.syncing = false;
    this.pendingSync = false;
    this.syncFinished = undefined;
    this.syncFinishedResolve = undefined;
    this.phase = CloudSyncPhase.FAILED;
    this.code = -1;
    this.message = `sync aborted: ${reason}`;
    this.stopSyncWatchdog();
    this.publishSyncActive();
    const store: relationalStore.RdbStore | undefined = this.store;
    if (store !== undefined) {
      store.stopCloudSync().catch((error: BusinessError) => {
        Logger.warn('CloudSync', `abort stopCloudSync failed: ${error.code} ${error.message}`);
      });
    }
    Logger.warn('CloudSync', `sync aborted: ${reason}`);
  }

  /** 前台恢复/手动同步前调用：无进展的旧同步直接放弃，返回是否中止过。 */
  recoverIfStalled(staleMs: number = SYNC_RESUME_STALE_MS): boolean {
    if (!this.syncing) {
      return false;
    }
    if (Date.now() - this.lastSyncActivityAt < staleMs) {
      return false;
    }
    this.abortStaleSync('resume');
    return true;
  }

  private persistLastSyncAt(): void {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined) {
      return;
    }
    this.configStore.saveLastSyncAt(context, this.lastSyncAt, this.lastPlaylistSyncAt);
  }

  /** 懒加载打开同步库；重复调用复用同一实例。 */
  async init(context: common.UIAbilityContext): Promise<boolean> {
    this.context = context;
    if (this.ready) {
      return true;
    }
    if (this.initializing !== undefined) {
      return this.initializing;
    }
    this.initializing = this.initialize(context);
    try {
      return await this.initializing;
    } finally {
      this.initializing = undefined;
    }
  }

  private async initialize(context: common.UIAbilityContext): Promise<boolean> {
    const ok: boolean = await this.openStore(context);
    if (ok) {
      await this.ensurePlaylistSetup(context);
      this.ready = true;
    }
    return ok;
  }

  private async openStore(context: common.UIAbilityContext): Promise<boolean> {
    try {
      const ready: boolean = nightSeaDatabase.init(context);
      this.store = ready ? nightSeaDatabase.getStore() : undefined;
      if (!ready || this.store === undefined) {
        this.phase = CloudSyncPhase.FAILED;
        this.message = 'open store failed';
        return false;
      }
      this.phase = CloudSyncPhase.IDLE;
      Logger.info('CloudSync', 'shared store ready');
      return true;
    } catch (error) {
      const err = error as BusinessError;
      this.phase = CloudSyncPhase.FAILED;
      this.message = `open store failed: ${err.code}`;
      Logger.warn('CloudSync', `open store failed: ${err.code} ${err.message}`);
      return false;
    }
  }


  /** 建表并注册歌单云同步表；本地建表成功即可读写，云注册失败只影响上云。 */
  private async ensurePlaylistSetup(context: common.UIAbilityContext): Promise<void> {
    await this.tableSetup.ensurePlaylistSetup(context);
  }

  /**
   * 注册需要上云的表（表必须已在 sync_schema.json 中声明）。
   * 空数组视为“当前没有数据需要同步”，只更新状态，不做任何同步。
   */
  async registerCloudTables(context: common.UIAbilityContext, tables: string[]): Promise<boolean> {
    if (tables.length === 0) {
      this.tables = [];
      this.phase = CloudSyncPhase.NO_TABLES;
      return false;
    }
    const ok: boolean = await this.init(context);
    const store: relationalStore.RdbStore | undefined = this.store;
    if (!ok || store === undefined) {
      return false;
    }
    try {
      await CloudTableRegistry.registerTables(store, tables, this.cloudSyncConfig());
      this.tables = tables.slice();
      this.cloudChangeWatcher.subscribe();
      this.phase = CloudSyncPhase.IDLE;
      this.message = '';
      Logger.info('CloudSync', `cloud tables registered: ${tables.length}`);
      return true;
    } catch (error) {
      const err = error as BusinessError;
      this.phase = CloudSyncPhase.FAILED;
      this.message = `register tables failed: ${err.code}`;
      Logger.warn('CloudSync', `register tables failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  /** 注册歌单成员表；失败只影响成员同步。 */
  private async ensurePlaylistMemberTable(context: common.UIAbilityContext): Promise<boolean> {
    return this.tableSetup.ensurePlaylistMemberTable(context);
  }

  hasPlaylistMemberTable(): boolean {
    return this.tableSetup.hasPlaylistMemberTable();
  }

  /** 注册封面表；失败只影响封面同步，不回滚其他表。 */
  private async ensureCoverTable(context: common.UIAbilityContext): Promise<boolean> {
    return this.tableSetup.ensureCoverTable(context);
  }

  hasCoverTable(): boolean {
    return this.tableSetup.hasCoverTable();
  }

  /** 注册屏蔽名单表；失败只影响屏蔽同步，不回滚其他表。 */
  private async ensureBlockedStateTable(context: common.UIAbilityContext): Promise<boolean> {
    return this.tableSetup.ensureBlockedStateTable(context);
  }

  hasBlockedStateTable(): boolean {
    return this.tableSetup.hasBlockedStateTable();
  }

  /** 注册音频表；autoSync=false，只有本应用显式调用时才同步。 */
  private async ensureSongFileTable(context: common.UIAbilityContext): Promise<boolean> {
    return this.tableSetup.ensureSongFileTable(context);
  }

  /** 注册歌词表；autoSync 跟随云同步总开关。 */
  private async ensureLyricTable(context: common.UIAbilityContext): Promise<boolean> {
    return this.tableSetup.ensureLyricTable(context);
  }

  hasLyricTable(): boolean {
    return this.tableSetup.hasLyricTable();
  }

  /** 最近一次同步是否实际包含指定表；用于同步完成后的歌词回填/合并。 */
  didLastSyncInclude(table: string): boolean {
    return this.lastSyncTables.indexOf(table) >= 0;
  }

  /** 保存“仅 Wi-Fi 上传”偏好。 */
  setAudioWifiOnlyEnabled(context: common.UIAbilityContext, enabled: boolean): void {
    this.audioWifiOnlyEnabled = enabled;
    this.configStore.setAudioWifiOnly(context, enabled);
  }

  /** 保存“导入新歌曲时自动上传”偏好。 */
  setAutoUploadImportedEnabled(context: common.UIAbilityContext, enabled: boolean): void {
    this.autoUploadImportedEnabled = enabled;
    this.configStore.setAutoUploadImported(context, enabled);
  }

  /** 应用级云同步开关：关闭后停止自动/手动同步并关闭 RDB 自动同步。 */
  /** 立即记录用户开关意图并落盘；实际初始化/停止由 setCloudSyncEnabled 完成。 */
  markCloudSyncEnabled(context: common.UIAbilityContext, enabled: boolean,
    source: string = 'unknown'): void {
    this.context = context;
    const changed: boolean = this.cloudSyncEnabled !== enabled;
    this.cloudSyncEnabled = enabled;
    this.stateLoaded = true;
    const persisted: boolean = this.configStore.setCloudSyncEnabled(context, enabled);
    this.configStore.appendStateAudit(context,
      `intent enabled=${enabled} persisted=${persisted} source=${source}`);
    cloudFileSyncService.setEnabled(enabled);
    appUiState.cloudSyncEnabled = enabled;
    appUiState.cloudSyncStateLoaded = true;
    if (changed) {
      this.notifyStateChanged(false);
    }
    Logger.info('CloudSync',
      `toggle intent: ${enabled ? 'on' : 'off'} source=${source} persisted=${persisted}`);
    if (!enabled) {
      Logger.warn('CloudSync',
        `disable requested source=${source} stateLoaded=${this.stateLoaded} loggedIn=${AccountService.load().isLoggedIn()}`);
    }
    if (!persisted) {
      Logger.error('CloudSync', 'cloud sync intent was not persisted, schedule retry');
      setTimeout(() => {
        if (this.cloudSyncEnabled !== enabled) {
          return;
        }
        const repaired: boolean = this.configStore.setCloudSyncEnabled(context, enabled);
        this.configStore.appendStateAudit(context,
          `intent retry enabled=${enabled} persisted=${repaired} source=${source}`);
      }, 1000);
    }
  }

  async setCloudSyncEnabled(context: common.UIAbilityContext, enabled: boolean,
    source: string = 'unknown'): Promise<boolean> {
    this.context = context;
    this.markCloudSyncEnabled(context, enabled, source);
    return await this.applyCloudSyncEnabled(context, enabled);
  }

  /** 用户意图已记录后执行实际启停；设置页先 mark 再 prepare，避免重复写盘。 */
  async applyCloudSyncEnabled(context: common.UIAbilityContext, enabled: boolean): Promise<boolean> {
    if (!enabled) {
      this.clearScheduledSyncWork();
      this.abortStaleSync('disabled');
      const store: relationalStore.RdbStore | undefined = this.store;
      if (store !== undefined) {
        try {
          await store.stopCloudSync();
        } catch (error) {
          const err = error as BusinessError;
          Logger.warn('CloudSync', `stop cloud sync failed: ${err.code} ${err.message}`);
        }
        await this.waitForSyncIdle(SYNC_DISABLE_WAIT_MS);
        if (this.tables.length > 0) {
          try {
            await store.setDistributedTables(this.tables, relationalStore.DistributedType.DISTRIBUTED_CLOUD,
              this.cloudSyncConfig());
          } catch (error) {
            const err = error as BusinessError;
            Logger.warn('CloudSync', `disable autoSync failed: ${err.code} ${err.message}`);
          }
        }
      }
      this.phase = CloudSyncPhase.STOPPED;
      this.message = 'cloud sync disabled';
      this.publishSyncActive();
      Logger.info('CloudSync', 'cloud sync disabled by user');
      return false;
    }
    const ok: boolean = await this.init(context);
    if (!ok) {
      return false;
    }
    if (this.tables.length > 0) {
      const registered: boolean = await this.registerCloudTables(context, this.tables.slice());
      if (!registered) {
        return false;
      }
    }
    await this.syncNow(context);
    cloudFileSyncService.start().catch((err: BusinessError) => {
      noteFailure('CloudSync', 'startCloudFileSync after enable', err);
    });
    return this.phase === CloudSyncPhase.SUCCESS;
  }

  async pauseForLogout(context: common.UIAbilityContext): Promise<void> {
    const resume: boolean = this.cloudSyncEnabled;
    const saved: boolean = this.configStore.setResumeSyncOnLogin(context, resume);
    this.configStore.appendStateAudit(context, `logout pause resume=${resume} saved=${saved}`);
    if (!saved) {
      Logger.warn('CloudSync', 'resumeSyncOnLogin was not persisted before logout');
    }
    await this.setCloudSyncEnabled(context, false, 'logout');
  }

  async restoreAfterLogin(context: common.UIAbilityContext): Promise<boolean> {
    const resume: boolean = this.configStore.getResumeSyncOnLogin(context);
    if (!resume) {
      return false;
    }
    if (this.cloudSyncEnabled) {
      this.configStore.setResumeSyncOnLogin(context, false);
      return false;
    }
    this.markCloudSyncEnabled(context, true, 'restore');
    const ok: boolean = await this.init(context);
    if (!ok) {
      this.markCloudSyncEnabled(context, false, 'restore');
      this.configStore.appendStateAudit(context, 'restore failed at init');
      return false;
    }
    if (this.tables.length > 0) {
      const registered: boolean = await this.registerCloudTables(context, this.tables.slice());
      if (!registered) {
        this.markCloudSyncEnabled(context, false, 'restore');
        this.configStore.appendStateAudit(context, 'restore failed at register');
        return false;
      }
    }
    this.configStore.setResumeSyncOnLogin(context, false);
    this.configStore.appendStateAudit(context, 'restore ok');
    cloudFileSyncService.start().catch((err: BusinessError) => {
      noteFailure('CloudSync', 'startCloudFileSync after restore', err);
    });
    return true;
  }

  private activeTables(): string[] {
    return this.tables.slice();
  }

  /** 记录一条待上报的歌单删除（同步关闭或未登录时调用）。 */
  queuePlaylistDelete(context: common.UIAbilityContext, id: string): void {
    this.context = context;
    this.playlistDeleteQueue.enqueue(context, id);
  }

  /**
   * 把待上报的歌单删除写入同步表（playlists + playlistmembers 行），
   * 靠 RDB 变更日志在下次同步时传播到云端。
   */
  async flushPendingPlaylistDeletes(context: common.UIAbilityContext): Promise<boolean> {
    return this.playlistDeleteQueue.flush(context);
  }

  /** 手动触发端云同步；默认按最新修改时间双向同步。 */
  async syncNow(context: common.UIAbilityContext,
    mode: relationalStore.SyncMode = relationalStore.SyncMode.SYNC_MODE_TIME_FIRST,
    tables?: string[]): Promise<void> {
    if (!this.cloudSyncEnabled) {
      this.phase = CloudSyncPhase.STOPPED;
      this.publishSyncActive();
      return;
    }
    if (!this.syncing && this.phase === CloudSyncPhase.SYNCING) {
      // 上一轮在收尾前异常退出，避免手动同步一直显示“同步中”
      this.phase = CloudSyncPhase.FAILED;
      this.code = -1;
      this.message = 'previous sync did not finish';
    }
    const ok: boolean = await this.init(context);
    const store: relationalStore.RdbStore | undefined = this.store;
    if (!ok || store === undefined) {
      this.publishSyncActive();
      return;
    }
    const selectedTables: string[] = tables !== undefined && tables.length > 0
      ? tables.filter((table: string) => this.tables.indexOf(table) >= 0)
      : this.activeTables();
    if (selectedTables.length === 0) {
      this.phase = CloudSyncPhase.NO_TABLES;
      this.publishSyncActive();
      return;
    }
    if (this.syncing) {
      this.pendingSync = true;
      this.publishSyncActive();
      return;
    }
    this.syncing = true;
    this.publishSyncActive();
    const generation: number = ++this.syncGeneration;
    this.touchSyncActivity();
    this.startSyncWatchdog();
    try {
      // 云同步开启后云端配置在启动后可能有短暂生效延迟，CLOUD_DISABLED(3) 时短暂重试。
      const retryDelays: number[] = CLOUD_SYNC_RETRY_DELAYS_MS;
      for (let attempt = 0; attempt < retryDelays.length; attempt++) {
        if (retryDelays[attempt] > 0) {
          await delay(retryDelays[attempt]);
        }
        await this.runCloudSync(store, mode, selectedTables, generation);
        if (this.code !== CLOUD_SYNC_CODE_DISABLED) {
          break;
        }
        Logger.info('CloudSync', `cloud disabled, retry ${attempt + 1}`);
      }
    } finally {
      if (generation === this.syncGeneration) {
        this.syncing = false;
        this.stopSyncWatchdog();
        this.publishSyncActive();
        if (this.pendingSync) {
          this.pendingSync = false;
          this.syncNow(context, mode).catch((err: BusinessError) => {
            noteFailure('CloudSync', 'pending sync retry', err);
          });
        }
      }
    }
    if (generation === this.syncGeneration && this.phase === CloudSyncPhase.SUCCESS) {
      // 本次同步自身导致的 dataChange 不再触发下一轮自动拉取。
      this.cloudChangeWatcher.suppressFor(SYNC_CHANGE_SUPPRESS_MS);
      this.notifySyncListener();
    }
  }

  /**
   * 手动/显式同步：中止无进展的旧同步；若已有同步在跑，排队一次后继同步，
   * 等本轮与排队同步都结束后才返回，避免调用方读到中间态。
   * @returns 是否在超时前等到同步空闲
   */
  async syncNowAndWait(context: common.UIAbilityContext,
    timeoutMs: number = MANUAL_SYNC_WAIT_TIMEOUT_MS): Promise<boolean> {
    this.recoverIfStalled();
    await this.syncNow(context);
    return this.waitForSyncIdle(timeoutMs);
  }

  private notifySyncListener(): void {
    const listener: (() => void) | undefined = this.syncListener;
    if (listener === undefined) {
      return;
    }
    try {
      listener();
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `sync listener failed: ${err.code} ${err.message}`);
    }
  }

  /** 只同步 songfiles，避免其他表失败阻断音频行拉取。 */
  async syncSongFilesNow(context: common.UIAbilityContext,
    mode: relationalStore.SyncMode = relationalStore.SyncMode.SYNC_MODE_CLOUD_FIRST): Promise<boolean> {
    const ok: boolean = await this.init(context);
    const store: relationalStore.RdbStore | undefined = this.store;
    if (!ok || store === undefined) {
      this.publishSyncActive();
      return false;
    }
    const registered: boolean = await this.ensureSongFileTable(context);
    if (!registered) {
      this.publishSyncActive();
      return false;
    }
    if (this.syncing) {
      this.publishSyncActive();
      return false;
    }
    this.syncing = true;
    this.publishSyncActive();
    const generation: number = ++this.syncGeneration;
    this.touchSyncActivity();
    this.startSyncWatchdog();
    try {
      await this.runCloudSync(store, mode, [TABLE_SONG_FILES], generation);
    } finally {
      if (generation === this.syncGeneration) {
        this.syncing = false;
        this.stopSyncWatchdog();
        this.publishSyncActive();
        if (this.pendingSync) {
          this.pendingSync = false;
          this.syncNow(context).catch((err: BusinessError) => {
            noteFailure('CloudSync', 'pending songfiles sync retry', err);
          });
        }
      }
    }
    if (generation === this.syncGeneration && this.phase === CloudSyncPhase.SUCCESS) {
      this.cloudChangeWatcher.suppressFor(SYNC_CHANGE_SUPPRESS_MS);
      return true;
    }
    return false;
  }

  private async runCloudSync(store: relationalStore.RdbStore,
    mode: relationalStore.SyncMode, tables: string[] = this.activeTables(),
    generation: number = this.syncGeneration): Promise<void> {
    if (generation !== this.syncGeneration) {
      return;
    }
    if (!this.cloudSyncEnabled) {
      this.phase = CloudSyncPhase.STOPPED;
      return;
    }
    this.lastSyncTables = tables.slice();
    this.phase = CloudSyncPhase.SYNCING;
    this.publishSyncActive();
    this.tableResults = [];
    this.total = 0;
    this.successful = 0;
    this.failed = 0;
    this.remained = 0;
    this.message = '';
    this.code = 0;
    appUiState.cloudSyncProgressTable = '';
    appUiState.cloudSyncProgressDone = 0;
    appUiState.cloudSyncProgressTotal = 0;
    let firstFailureCode: number = 0;
    let firstFailureMessage: string = '';
    // 单表失败不阻断后续表；保留首个失败信息用于整体状态。
    for (const table of tables) {
      if (generation !== this.syncGeneration) {
        return;
      }
      appUiState.cloudSyncProgressTable = table;
      appUiState.cloudSyncProgressDone = 0;
      appUiState.cloudSyncProgressTotal = 0;
      const maxAttempts: number = table === TABLE_PLAYLISTS ? PLAYLIST_SYNC_RETRY_COUNT : 1;
      let tableCode: number = 0;
      let tableMessage: string = '';
      for (let attempt = 0; attempt < maxAttempts; attempt++) {
        if (generation !== this.syncGeneration) {
          return;
        }
        this.syncFinishedResolve = undefined;
        this.syncFinished = new Promise<void>((resolve: () => void) => {
          this.syncFinishedResolve = resolve;
        });
        this.code = 0;
        this.message = '';
        tableCode = 0;
        tableMessage = '';
        try {
          await store.cloudSync(mode, [table],
            (details: relationalStore.ProgressDetails) => {
              if (generation !== this.syncGeneration) {
                return;
              }
              this.touchSyncActivity();
              this.handleProgress(details);
            });
          // cloudSync 的 Promise 可能早于 SYNC_FINISH 回调返回，等待完成回调（最多 5 秒）。
          const finished: Promise<void> | undefined = this.syncFinished;
          if (finished !== undefined) {
            await Promise.race([finished, delay(SYNC_FINISH_TIMEOUT_MS)]);
          }
          if (generation !== this.syncGeneration) {
            return;
          }
          tableCode = this.code;
          tableMessage = this.message;
        } catch (error) {
          const err = error as BusinessError;
          tableCode = err.code;
          tableMessage = `${table}: ${err.code}`;
          Logger.warn('CloudSync', `table ${table} sync failed: ${err.code} ${err.message}`);
        } finally {
          this.syncFinished = undefined;
          this.syncFinishedResolve = undefined;
        }
        if (generation !== this.syncGeneration) {
          return;
        }
        if (tableCode === CLOUD_SYNC_CODE_SUCCESS || tableCode === CLOUD_SYNC_CODE_DISABLED) {
          break;
        }
        if (attempt + 1 < maxAttempts) {
          if (table === TABLE_PLAYLISTS && tableCode === CLOUD_SYNC_CODE_PLAYLIST_RETRY) {
            await this.markPlaylistsDirtyForRetry(store);
          }
          Logger.info('CloudSync', `retry table ${table} after code ${tableCode}`);
          await delay(PLAYLIST_SYNC_RETRY_DELAY_MS);
        }
      }
      if (tableCode !== CLOUD_SYNC_CODE_SUCCESS) {
        if (firstFailureCode === 0) {
          firstFailureCode = tableCode;
          firstFailureMessage = tableMessage.length > 0 ? tableMessage : `${table}: ${tableCode}`;
        }
        Logger.warn('CloudSync', `table ${table} failed code=${tableCode}`);
        if (tableCode === CLOUD_SYNC_CODE_DISABLED) {
          break;
        }
      } else {
        Logger.info('CloudSync', `table ${table} synced`);
      }
      this.touchSyncActivity();
    }
    if (generation !== this.syncGeneration) {
      return;
    }
    if (!this.cloudSyncEnabled) {
      this.phase = CloudSyncPhase.STOPPED;
      return;
    }
    const hasFailure: boolean = firstFailureCode !== 0 || this.failed > 0;
    if (hasFailure) {
      this.phase = CloudSyncPhase.FAILED;
      this.code = firstFailureCode !== 0 ? firstFailureCode : 1;
      this.message = firstFailureMessage.length > 0 ? firstFailureMessage : `failed items: ${this.failed}`;
      Logger.warn('CloudSync',
        `cloud sync failed code=${this.code} message=${this.message} failed=${this.failed}`);
    } else {
      this.phase = CloudSyncPhase.SUCCESS;
      this.code = 0;
      this.lastSyncAt = Date.now();
      appUiState.cloudLastSyncAt = this.lastSyncAt;
      if (tables.indexOf(TABLE_PLAYLISTS) >= 0) {
        this.previousPlaylistSyncAt = this.lastPlaylistSyncAt;
        this.lastPlaylistSyncAt = this.lastSyncAt;
      }
      this.persistLastSyncAt();
      Logger.info('CloudSync', `cloud sync finished: ${this.successful}/${this.total}`);
    }
  }

  /** 歌单表同步异常时重新触发行更新，靠 RDB 触发器重建待上传日志。 */
  private async markPlaylistsDirtyForRetry(store: relationalStore.RdbStore): Promise<void> {
    try {
      const values: relationalStore.ValuesBucket = {
        'updatedAt': Date.now()
      };
      const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_PLAYLISTS);
      await store.update(values, predicates);
      Logger.info('CloudSync', 'playlists marked dirty for retry');
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `mark playlists dirty failed: ${err.code} ${err.message}`);
    }
  }

  /** 停止正在进行的端云同步。 */
  async stop(): Promise<void> {
    const store: relationalStore.RdbStore | undefined = this.store;
    if (store === undefined) {
      return;
    }
    try {
      await store.stopCloudSync();
      this.phase = CloudSyncPhase.STOPPED;
      Logger.info('CloudSync', 'cloud sync stopped');
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `stop cloud sync failed: ${err.code} ${err.message}`);
    } finally {
      this.syncing = false;
      this.syncGeneration++;
      this.stopSyncWatchdog();
      this.publishSyncActive();
    }
  }

  /** 写入/更新歌单行到本地同步表，并触发防抖上云。 */

  /** 删除本地同步表中的歌单行，并触发防抖上云。 */
  async upsertPlaylists(context: common.UIAbilityContext, playlists: Playlist[],
    schedule: boolean = true): Promise<boolean> {
    return this.uploadStore.upsertPlaylists(context, playlists, schedule);
  }

  async forceUploadPlaylists(context: common.UIAbilityContext, playlists: Playlist[]): Promise<boolean> {
    return this.uploadStore.forceUploadPlaylists(context, playlists);
  }

  async forceUploadPlaylistMembers(context: common.UIAbilityContext,
    rows: PlaylistMemberRow[]): Promise<boolean> {
    return this.uploadStore.forceUploadPlaylistMembers(context, rows);
  }

  async forceUploadSongMeta(context: common.UIAbilityContext, rows: SongMetaRow[]): Promise<boolean> {
    return this.uploadStore.forceUploadSongMeta(context, rows);
  }

  async deletePlaylistRow(context: common.UIAbilityContext, id: string): Promise<boolean> {
    return this.deleteStore.deletePlaylistRow(context, id);
  }

  /** 5 秒防抖收集歌曲元数据；fullUpload 为 true 时强制覆盖上传全部本地行。 */
  async queryPlaylistMemberships(): Promise<PlaylistMemberRow[]> {
    return CloudQueryStore.queryPlaylistMemberships(this.store);
  }

  queuePlaylistMemberUpload(context: common.UIAbilityContext, rows: PlaylistMemberRow[]): void {
    this.uploadQueue.queuePlaylistMemberUpload(context, rows);
  }

  async uploadPlaylistMembersNow(context: common.UIAbilityContext,
    rows: PlaylistMemberRow[]): Promise<boolean> {
    return this.memberCoverStore.uploadPlaylistMembersNow(context, rows);
  }



  async deletePlaylistMembers(context: common.UIAbilityContext, playlistId: string): Promise<void> {
    return this.deleteStore.deletePlaylistMembers(context, playlistId);
  }

  queueSongMetaUpload(context: common.UIAbilityContext, rows: SongMetaRow[],
    fullUpload: boolean = false): void {
    this.uploadQueue.queueSongMetaUpload(context, rows, fullUpload);
  }

  /** 立即写入 songmeta 并确认目标 songKey 已落到本地表；用于上传前补元数据。 */
  async uploadSongMetaNow(context: common.UIAbilityContext, rows: SongMetaRow[],
    fullUpload: boolean = false): Promise<boolean> {
    return this.songMetaStore.uploadSongMetaNow(context, rows, fullUpload);
  }

  /**
   * 写入 songmeta：增量模式只提交变化行并删除本设备不再拥有的行。
   * 全量模式（账号登录时）覆盖写入全部本地行，不删除其他设备的数据。
   */

  /** 用户删除歌曲时移除对应云端音频行，避免下次同步把它重新还原。 */
  async deleteSongFiles(context: common.UIAbilityContext, songKeys: string[]): Promise<void> {
    return this.deleteStore.deleteSongFiles(context, songKeys);
  }

  async deleteSongMetaRows(context: common.UIAbilityContext, songKeys: string[]): Promise<void> {
    return this.deleteStore.deleteSongMetaRows(context, songKeys);
  }

  /** 立即写入音频行，返回是否发生变化。 */
  async uploadSongFilesNow(context: common.UIAbilityContext, rows: SongFileRow[],
    force: boolean = false): Promise<boolean> {
    return this.songFileStore.uploadSongFilesNow(context, rows, force);
  }


  async deleteCoverFiles(context: common.UIAbilityContext, songKeys: string[]): Promise<void> {
    return this.deleteStore.deleteCoverFiles(context, songKeys);
  }

  queueCoverFileUpload(context: common.UIAbilityContext, rows: CoverFileRow[]): void {
    this.uploadQueue.queueCoverFileUpload(context, rows);
  }



  private loadOwnedSongKeys(context: common.UIAbilityContext): Set<string> {
    return this.configStore.loadOwnedSongKeys(context);
  }

  private saveOwnedSongKeys(context: common.UIAbilityContext, keys: Set<string>): void {
    this.configStore.saveOwnedSongKeys(context, keys);
  }


  /** 读取本地同步表（云端同步完成后即为最新合并结果）。 */

  /** 等待正在执行或排队的同步结束，避免启动期自动同步与手动同步互相抢锁。 */
  async queryPlaylists(): Promise<Playlist[]> {
    return CloudQueryStore.queryPlaylists(this.store);
  }

  async querySongFiles(): Promise<SongFileRow[]> {
    return CloudQueryStore.querySongFiles(this.store);
  }

  async querySongLyrics(): Promise<SongLyricRow[]> {
    return CloudQueryStore.querySongLyrics(this.store);
  }

  async querySongLyric(songKey: string): Promise<SongLyricRow | undefined> {
    if (songKey.length === 0) {
      return undefined;
    }
    return CloudQueryStore.querySongLyric(this.store, songKey);
  }

  async queryBlockedStates(): Promise<BlockedState[]> {
    return CloudQueryStore.queryBlockedStates(this.store);
  }

  async upsertBlockedStates(context: common.UIAbilityContext, states: BlockedState[]): Promise<void> {
    if (states.length === 0) {
      return;
    }
    const ok: boolean = await this.init(context);
    const store: relationalStore.RdbStore | undefined = this.store;
    if (!ok || store === undefined) {
      return;
    }
    if (!this.hasBlockedStateTable() && !(await this.ensureBlockedStateTable(context))) {
      return;
    }
    try {
      store.beginTransaction();
      for (const state of states) {
        if (state.songKey.length === 0) {
          continue;
        }
        const values: relationalStore.ValuesBucket = {
          'songKey': state.songKey,
          'title': state.title,
          'artist': state.artist,
          'album': state.album,
          'durationSec': state.durationSec,
          'blocked': state.blocked ? 1 : 0,
          'updatedAt': state.updatedAt
        };
        store.insertSync(TABLE_BLOCKED_STATES, values,
          relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      }
      store.commit();
      Logger.info('CloudSync', `blockedstates upserted: ${states.length}`);
      await this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST, [TABLE_BLOCKED_STATES]);
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('CloudSync', 'blockedstates rollback failed');
      }
      const err = error as BusinessError;
      Logger.warn('CloudSync', `upsert blockedstates failed: ${err.code} ${err.message}`);
    }
  }

  async queryCoverFiles(): Promise<CoverFileRow[]> {
    return CloudQueryStore.queryCoverFiles(this.store);
  }

  /** 写入单条歌词行；行落本地后由 lyricStore 触发防抖同步。 */
  async upsertSongLyric(context: common.UIAbilityContext, row: SongLyricRow): Promise<boolean> {
    return this.lyricStore.upsert(context, row);
  }

  /** 批量写入歌词行（首次回填/本地冲突修正）。 */
  async upsertSongLyrics(context: common.UIAbilityContext, rows: SongLyricRow[]): Promise<number> {
    return this.lyricStore.upsertMany(context, rows);
  }

  /** 用户删除歌曲时移除云端歌词行，避免下次同步重新拉回。 */
  async deleteSongLyricRows(context: common.UIAbilityContext, songKeys: string[]): Promise<void> {
    return this.lyricStore.deleteRows(context, songKeys);
  }

  async querySongMeta(): Promise<SongMetaRow[]> {
    return CloudQueryStore.querySongMeta(this.store);
  }

  private async waitForSyncIdle(timeoutMs: number): Promise<boolean> {
    const startedAt: number = Date.now();
    while (Date.now() - startedAt < timeoutMs) {
      if (!this.syncing && !this.pendingSync) {
        // 在 finally 中保留 pendingSync 一个启动窗口，避免刚空闲就误判完成。
        await delay(SYNC_IDLE_SETTLE_MS);
        if (!this.syncing && !this.pendingSync) {
          return true;
        }
      } else {
        await delay(SYNC_IDLE_POLL_MS);
      }
    }
    return false;
  }

  /** 先双向同步再读取；同步失败返回 undefined，避免用空数据覆盖本地。 */
  async syncAndQueryPlaylists(context: common.UIAbilityContext): Promise<Playlist[] | undefined> {
    await this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_TIME_FIRST);
    await this.waitForSyncIdle(PLAYLIST_SYNC_WAIT_MS);
    if (this.syncing || this.phase !== CloudSyncPhase.SUCCESS) {
      return undefined;
    }
    return this.queryPlaylists();
  }

  /** 合并短时间内的多次改动，避免并发 cloudSync。 */
  private scheduleSync(context: common.UIAbilityContext, table?: string): void {
    if (!this.cloudSyncEnabled) {
      return;
    }
    this.context = context;
    if (table !== undefined && table.length > 0) {
      this.scheduledTables.add(table);
    } else {
      this.scheduledFullSync = true;
    }
    if (this.syncTimer !== 0) {
      return;
    }
    this.syncTimer = setTimeout(() => {
      this.syncTimer = 0;
      const full: boolean = this.scheduledFullSync;
      const tables: string[] = [];
      this.scheduledTables.forEach((name: string) => {
        tables.push(name);
      });
      this.scheduledTables.clear();
      this.scheduledFullSync = false;
      if (full || tables.length === 0) {
        this.syncNow(context).catch((err: BusinessError) => {
          noteFailure('CloudSync', 'scheduled full sync', err);
        });
        return;
      }
      this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_TIME_FIRST, tables)
        .catch((err: BusinessError) => {
          noteFailure('CloudSync', 'scheduled table sync', err);
        });
    }, SYNC_DEBOUNCE_MS);
  }

  getSnapshot(): CloudSyncSnapshot {
    const totals: CloudSyncTotals =
      new CloudSyncTotals(this.total, this.successful, this.failed, this.remained);
    return buildSyncSnapshot(this.phase, this.tables, this.tableResults, totals, this.message,
      this.code, this.lastSyncAt);
  }

  private handleProgress(details: relationalStore.ProgressDetails): void {
    const tableNames: string[] = Object.keys(details.details);
    Logger.info('CloudSync',
      `progress schedule=${details.schedule} code=${details.code} ` +
        `message=${details.message ?? ''} tables=${tableNames.length}`);
    for (const tableName of tableNames) {
      const table: relationalStore.TableDetails = details.details[tableName];
      const tableTotal: number = table.upload.total + table.download.total;
      const tableSuccessful: number = table.upload.successful + table.download.successful;
      const tableFailed: number = table.upload.failed + table.download.failed;
      const tableRemained: number = table.upload.remained + table.download.remained;
      // 逐表同步时保留其他表的结果，替换当前表的统计。
      mergeTableProgress(this.tableResults,
        new CloudSyncTableProgress(tableName, tableTotal, tableSuccessful, tableFailed, tableRemained));
    }
    const totals: CloudSyncTotals = sumTableResults(this.tableResults);
    this.total = totals.total;
    this.successful = totals.successful;
    this.failed = totals.failed;
    this.remained = totals.remained;
    this.code = details.code;
    if (details.message !== undefined && details.message.length > 0) {
      this.message = details.message;
    }
    if (details.schedule === relationalStore.Progress.SYNC_FINISH) {
      const resolve: (() => void) | undefined = this.syncFinishedResolve;
      if (resolve !== undefined) {
        this.syncFinishedResolve = undefined;
        resolve();
      }
      return;
    }
    if (tableNames.length > 0) {
      const tableName: string = tableNames[tableNames.length - 1];
      const table: relationalStore.TableDetails = details.details[tableName];
      const tableTotal: number = table.upload.total + table.download.total;
      const tableDone: number = table.upload.successful + table.upload.failed +
        table.download.successful + table.download.failed;
      appUiState.cloudSyncProgressTable = tableName;
      appUiState.cloudSyncProgressDone = Math.min(tableDone, tableTotal);
      appUiState.cloudSyncProgressTotal = tableTotal;
    }
    this.phase = CloudSyncPhase.SYNCING;
    this.publishSyncActive();
  }
}

/** 全局单例快捷入口。 */
export const cloudSyncService: CloudSyncService = CloudSyncService.getInstance();