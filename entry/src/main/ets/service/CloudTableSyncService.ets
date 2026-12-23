import { appUiState } from '../viewmodel/AppUiState';
import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { noteFailure } from '../common/BackgroundFailure';
import { delay } from '../common/Delay';
import { CLOUD_SYNC_DEBOUNCE_MS, CLOUD_SYNC_RETRY_DELAYS_MS, PLAYLIST_SYNC_WAIT_MS, SYNC_DISABLE_WAIT_MS, SYNC_FINISH_TIMEOUT_MS, SYNC_IDLE_POLL_MS, SYNC_IDLE_SETTLE_MS } from '../common/CloudSyncTiming';
import { nightSeaDatabase } from './NightSeaDatabase';
import {
  CLOUD_SYNC_CODE_BLOCKED_BY_NETWORK_STRATEGY,
  CLOUD_SYNC_CODE_DISABLED,
  CLOUD_SYNC_CODE_LOCKED_BY_OTHERS,
  CLOUD_SYNC_CODE_NETWORK_ERROR,
  CLOUD_SYNC_CODE_NO_SPACE_FOR_ASSET,
  CLOUD_SYNC_CODE_PLAYLIST_RETRY,
  CLOUD_SYNC_CODE_RECORD_LIMIT_EXCEEDED,
  CLOUD_SYNC_CODE_SUCCESS,
  CLOUD_SYNC_CODE_TIMEOUT,
  CloudSyncPhase,
  CloudSyncSnapshot,
  CloudSyncTableResult
} from '../model/CloudSyncState';
import { Playlist } from '../model/Playlist';
import { PlaylistMemberRow } from '../model/PlaylistMemberRow';
import { SongMetaRow } from '../model/SongMetaRow';
import { CoverFileRow } from '../model/CoverFileRow';
import { cloudFileSyncService } from './CloudFileSyncService';
import { AccountService } from './AccountService';
import { CloudSyncCachedConfig, CloudSyncConfigStore } from './cloud/CloudSyncConfigStore';
import { CloudTableRegistry } from './cloud/CloudTableRegistry';
import { CloudTableSetup } from './cloud/CloudTableSetup';
import { CloudUploadQueue } from './cloud/CloudUploadQueue';
import { CloudChangeWatcher } from './cloud/CloudChangeWatcher';
import { expandCloudChangedTables } from './cloud/CloudChangeTables';
import {
  buildSyncSnapshot,
  CloudSyncBatchAction,
  CloudSyncBatchDecision,
  CloudSyncRunOutcome,
  CloudSyncTableProgress,
  CloudSyncTotals,
  CloudTableSyncOutcome,
  cloudSyncLogTableName,
  failedSyncTable,
  hasCloudSyncFinishTimedOut,
  mergeTableProgress,
  resolveBatchSyncDecision,
  resolveSyncRunOutcome,
  sumTableResults,
  syncProgressComplete
} from './cloud/CloudSyncProgress';
import { SongMetaDiffResult } from './cloud/CloudSongMetaStore';
import { CloudTableApi } from './cloud/CloudTableApi';
import {
  PLAYLIST_SYNC_RETRY_COUNT,
  PLAYLIST_SYNC_RETRY_DELAY_MS,
  TABLE_NAS_CONNECTIONS,
  TABLE_PLAYLISTS,
  TABLE_SONG_FILES
} from './cloud/CloudTableDefinitions';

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

/** 单次 cloudSync 调用的上下文：隔离不同表/重试之间的进度、完成码与等待。 */
class CloudSyncCall {
  code: number = 0;
  message: string = '';
  finished: boolean = false;
  sawProgress: boolean = false;
  total: number = 0;
  successful: number = 0;
  failed: number = 0;
  remained: number = 0;
  /** 当前调用最近一次进度回调/创建时间，用于完成回调空闲超时判定。 */
  lastActivityAt: number = 0;
  /** cloudSync Promise 落定时间；落定后至少再等待一个完整空闲窗口。 */
  settledAt: number = 0;
  wait: Promise<void> | undefined = undefined;
  resolveWait: (() => void) | undefined = undefined;
}

/** 多表批量 cloudSync 的执行结果。 */
class CloudSyncBatchRun {
  /** 可隔离失败，需要回退逐表同步获得权威结果。 */
  fallback: boolean = false;
  /** 代际失效（被中止），调用方直接结束本轮。 */
  aborted: boolean = false;
  outcomes: CloudTableSyncOutcome[] = [];
}

/** 音频/封面文件行使用普通数据表，不依赖 RDB Asset。 */

/**
 * 华为云空间端云同步服务（RDB 结构化数据）。
 *
 * 统一调度歌单、曲库、歌词、封面、音频文件、屏蔽状态与 NAS 连接等表的同步；
 * 库为 nightsea.db，懒初始化。
 */
export class CloudTableSyncService {
  private static readonly instance: CloudTableSyncService = new CloudTableSyncService();

  static getInstance(): CloudTableSyncService {
    return CloudTableSyncService.instance;
  }

  /** 已注册到云同步的表名。 */
  private tableNames: string[] = [];
  /** 最近一次同步中每张表的结果。 */
  tableResults: CloudSyncTableResult[] = [];
  phase: CloudSyncPhase = CloudSyncPhase.NOT_INITIALIZED;
  syncing: boolean = false;
  /** 同步代际：中止后旧回调凭此失效。 */
  private syncGeneration: number = 0;
  /** 本轮实际同步成功的表；用于判断歌词/曲库/歌单合并是否需要执行。 */
  private lastSucceededTables: string[] = [];
  /** 本轮同步失败的表。 */
  private lastFailedTables: string[] = [];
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

  private store: relationalStore.RdbStore | undefined = undefined;
  private initializing: Promise<boolean> | undefined = undefined;
  /** 存储与同步表注册都完成后才为 true；避免并发 init 在注册表前提前返回。 */
  private ready: boolean = false;
  private configStore: CloudSyncConfigStore = new CloudSyncConfigStore();
  private tableSetup: CloudTableSetup = new CloudTableSetup({
    getStore: () => this.store,
    getTables: () => this.tableNames,
    setTables: (tables: string[]): void => {
      this.tableNames = tables;
    },
    addTable: (table: string): void => {
      if (this.tableNames.indexOf(table) < 0) {
        this.tableNames.push(table);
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
  /** 逐表读写/强制上传/查询门面（含待上报歌单删除队列）；共享状态经 host 回调读取，不复制。 */
  readonly tables: CloudTableApi = new CloudTableApi({
    init: (context: common.UIAbilityContext): Promise<boolean> => this.init(context),
    getStore: () => this.store,
    setContext: (context: common.UIAbilityContext): void => {
      this.context = context;
    },
    scheduleSync: (context: common.UIAbilityContext, table: string): void => this.scheduleSync(context, table),
    syncNow: (context: common.UIAbilityContext, mode: relationalStore.SyncMode,
      tables: string[]): Promise<void> => this.syncNow(context, mode, tables),
    hasPlaylistMemberTable: (): boolean => this.hasPlaylistMemberTable(),
    hasCoverTable: (): boolean => this.hasCoverTable(),
    hasBlocklistStateTable: (): boolean => this.hasBlocklistStateTable(),
    registerPlaylistMemberTable: (): Promise<boolean> => this.registerPlaylistMemberTable(),
    registerCoverTable: (): Promise<boolean> => this.registerCoverTable(),
    registerBlocklistStateTable: (): Promise<boolean> => this.registerBlocklistStateTable(),
    registerLyricTable: (): Promise<boolean> => this.registerLyricTable(),
    loadOwnedSongKeys: (context: common.UIAbilityContext): Set<string> => this.loadOwnedSongKeys(context),
    saveOwnedSongKeys: (context: common.UIAbilityContext, keys: Set<string>): void =>
      this.saveOwnedSongKeys(context, keys),
    savePendingPlaylistDeletes: (context: common.UIAbilityContext, ids: string[]): void => {
      this.configStore.savePendingPlaylistDeletes(context, ids);
    }
  });
  private uploadQueue: CloudUploadQueue = new CloudUploadQueue({
    setContext: (context: common.UIAbilityContext): void => {
      this.context = context;
    },
    applySongMeta: (context: common.UIAbilityContext, rows: SongMetaRow[],
      partial: boolean): Promise<boolean> =>
      this.tables.applySongMeta(context, rows, partial)
        .then((diff: SongMetaDiffResult): boolean => diff.changed()),
    applyCoverFiles: (context: common.UIAbilityContext, rows: CoverFileRow[]): Promise<boolean> =>
      this.tables.uploadCoverFilesNow(context, rows),
    applyPlaylistMembers: (context: common.UIAbilityContext,
      rows: PlaylistMemberRow[]): Promise<boolean> =>
      this.tables.applyPlaylistMembers(context, rows),
    requestSync: (context: common.UIAbilityContext, table: string): void => {
      this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST, [table])
        .catch((err: BusinessError) => {
          noteFailure('CloudSync', 'uploadQueue requestSync', err);
        });
    }
  });
  private context: common.UIAbilityContext | undefined = undefined;
  private pendingSync: boolean = false;
  private pendingSyncMode: relationalStore.SyncMode = relationalStore.SyncMode.SYNC_MODE_TIME_FIRST;
  private pendingSyncTables: string[] = [];
  private pendingSyncFull: boolean = false;
  private syncTimer: number = 0;
  private scheduledTables: Set<string> = new Set<string>();

  /** 仅 Wi-Fi 上传/下载音频文件；关闭时允许移动网络传输。 */
  audioWifiOnlyEnabled: boolean = true;
  /** 导入新歌曲时自动上传到云端。 */
  autoUploadImportedEnabled: boolean = true;
  /** 应用级云同步总开关。 */
  cloudSyncEnabled: boolean = false;
  /** 当前进行中的 cloudSync 调用；旧表/已结束调用的迟到回调凭对象身份失效。 */
  private activeCall: CloudSyncCall | undefined = undefined;
  /** 中止卡死同步时发出的底层 stopCloudSync；新同步开始前等待其完成。 */
  private abortStopPromise: Promise<void> | undefined = undefined;
  private abortStopSeq: number = 0;
  private syncListener:
    ((succeededTables: string[], failedTables: string[]) => void) | undefined = undefined;
  private statusListener: (() => void) | undefined = undefined;
  private cloudChangeWatcher: CloudChangeWatcher<common.UIAbilityContext> =
    new CloudChangeWatcher<common.UIAbilityContext>({
    getStore: () => this.store,
    isSyncing: () => this.syncing,
    isEnabled: () => this.cloudSyncEnabled,
    getContext: () => this.context,
    autoPull: (context: common.UIAbilityContext, changedTables: string[]): void => {
      const selected: string[] = expandCloudChangedTables(changedTables, this.tableNames);
      const tableLabel: string = selected.length > 0 ? selected.join(',') : 'all';
      Logger.info('CloudSync', `auto pull from cloud tables=${tableLabel}`);
      this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_CLOUD_FIRST,
        selected.length > 0 ? selected : undefined).catch((err: BusinessError) => {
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

  /** 注册同步完成监听（单例全局，供播放页 ViewModel 合并云端数据）；回调携带成功/失败表快照。 */
  setSyncListener(
    listener: ((succeededTables: string[], failedTables: string[]) => void) | undefined): void {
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
  loadAndApplyCachedState(context: common.UIAbilityContext): boolean {
    this.context = context;
    const previousAudit: string = this.configStore.readStateAudit(context);
    if (previousAudit.length > 0) {
      Logger.info('CloudSync', `previous state audit:\n${previousAudit}`);
    }
    const cached: CloudSyncCachedConfig = this.configStore.loadAndReconcileCache(context);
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
    return this.loadAndApplyCachedState(context);
  }

  private applyCachedState(context: common.UIAbilityContext, cached: CloudSyncCachedConfig): void {
    const recovered: boolean = this.stateLoadDeferred;
    this.stateLoadDeferred = false;
    this.lastSyncAt = cached.lastSyncAt;
    this.lastPlaylistSyncAt = cached.lastPlaylistSyncAt;
    this.audioWifiOnlyEnabled = cached.audioWifiOnlyEnabled;
    this.autoUploadImportedEnabled = cached.autoUploadImportedEnabled;
    this.cloudSyncEnabled = cached.cloudSyncEnabled;
    this.tables.loadPendingPlaylistDeletes(cached.pendingPlaylistDeletes);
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
      this.loadAndApplyCachedState(context);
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
    return this.tableNames.length > 0;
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
    this.resetPendingSync();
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
    this.resetPendingSync();
    this.activeCall = undefined;
    this.phase = CloudSyncPhase.FAILED;
    this.code = -1;
    this.message = `sync aborted: ${reason}`;
    this.stopSyncWatchdog();
    this.publishSyncActive();
    const store: relationalStore.RdbStore | undefined = this.store;
    if (store !== undefined) {
      const seq: number = ++this.abortStopSeq;
      const pending: Promise<void> = store.stopCloudSync()
        .catch((error: BusinessError) => {
          Logger.warn('CloudSync', `abort stopCloudSync failed: ${error.code} ${error.message}`);
        })
        .finally(() => {
          if (seq === this.abortStopSeq) {
            this.abortStopPromise = undefined;
          }
        });
      this.abortStopPromise = pending;
    }
    Logger.warn('CloudSync', `sync aborted: ${reason}`);
  }

  /** 等待上一次中止发出的 stopCloudSync 落定，避免其迟到回调误中止新同步。 */
  private awaitPendingAbortStop(): Promise<void> {
    const pending: Promise<void> | undefined = this.abortStopPromise;
    if (pending !== undefined) {
      return pending;
    }
    return Promise.resolve();
  }

  /** 前台恢复/手动同步前调用：无进展的旧同步直接放弃，返回是否中止过。 */
  recoverIfStalled(): boolean {
    if (!this.syncing) {
      return false;
    }
    if (Date.now() - this.lastSyncActivityAt < SYNC_RESUME_STALE_MS) {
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
      const setup: boolean = await this.ensureSyncSetup(context);
      this.ready = true;
      if (!setup) {
        this.phase = CloudSyncPhase.FAILED;
        if (this.message.length === 0) {
          this.message = 'sync tables unavailable';
        }
      }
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
  private async ensureSyncSetup(context: common.UIAbilityContext): Promise<boolean> {
    return this.tableSetup.ensureSyncSetup(context);
  }

  /**
   * 注册需要上云的表（表必须已在 sync_schema.json 中声明）。
   * 空数组视为“当前没有数据需要同步”，只更新状态，不做任何同步。
   */
  async registerCloudTables(context: common.UIAbilityContext, tables: string[]): Promise<boolean> {
    if (tables.length === 0) {
      this.tableNames = [];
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
      this.tableNames = tables.slice();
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
  private async registerPlaylistMemberTable(): Promise<boolean> {
    return this.tableSetup.registerPlaylistMemberTable();
  }

  hasPlaylistMemberTable(): boolean {
    return this.tableSetup.hasPlaylistMemberTable();
  }

  /** 注册封面表；失败只影响封面同步，不回滚其他表。 */
  private async registerCoverTable(): Promise<boolean> {
    return this.tableSetup.registerCoverTable();
  }

  hasCoverTable(): boolean {
    return this.tableSetup.hasCoverTable();
  }

  /** 注册屏蔽名单表；失败只影响屏蔽同步，不回滚其他表。 */
  private async registerBlocklistStateTable(): Promise<boolean> {
    return this.tableSetup.registerBlocklistStateTable();
  }

  hasBlocklistStateTable(): boolean {
    return this.tableSetup.hasBlocklistStateTable();
  }

  /** 注册音频表；autoSync=false，只有本应用显式调用时才同步。 */
  private async registerSongFileTable(): Promise<boolean> {
    return this.tableSetup.registerSongFileTable();
  }

  /** 注册歌词表；autoSync 跟随云同步总开关。 */
  private async registerLyricTable(): Promise<boolean> {
    return this.tableSetup.registerLyricTable();
  }

  hasLyricTable(): boolean {
    return this.tableSetup.hasLyricTable();
  }

  hasNasConnectionTable(): boolean {
    return this.tableSetup.hasNasConnectionTable();
  }

  /** 最近一次同步是否成功同步了指定表；部分失败时只对成功表做回填/合并。 */
  didLastSyncInclude(table: string): boolean {
    return this.lastSucceededTables.indexOf(table) >= 0;
  }

  /** 保存“仅 Wi-Fi 上传”偏好。 */
  setAudioWifiOnlyEnabled(context: common.UIAbilityContext, enabled: boolean): void {
    this.audioWifiOnlyEnabled = enabled;
    this.configStore.setAudioWifiOnlyEnabled(context, enabled);
  }

  /** 保存“导入新歌曲时自动上传”偏好。 */
  setAutoUploadImportedEnabled(context: common.UIAbilityContext, enabled: boolean): void {
    this.autoUploadImportedEnabled = enabled;
    this.configStore.setAutoUploadImportedEnabled(context, enabled);
  }

  /** 立即记录用户开关意图并落盘；实际初始化/停止由 startOrStopCloudSync 完成。 */
  recordCloudSyncIntent(context: common.UIAbilityContext, enabled: boolean, source: string): void {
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

  /** 用户意图已记录后执行实际启停；设置页先 mark 再 prepare，避免重复写盘。 */
  async startOrStopCloudSync(context: common.UIAbilityContext, enabled: boolean): Promise<boolean> {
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
        if (this.tableNames.length > 0) {
          try {
            await store.setDistributedTables(this.tableNames, relationalStore.DistributedType.DISTRIBUTED_CLOUD,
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
    if (this.tableNames.length === 0) {
      // 启动期注册失败时 ready 已置位，这里显式重试一次建表与注册，避免开关开启但无表。
      const setup: boolean = await this.ensureSyncSetup(context);
      if (!setup) {
        this.phase = CloudSyncPhase.FAILED;
        if (this.message.length === 0) {
          this.message = 'sync tables unavailable';
        }
        return false;
      }
    }
    if (this.tableNames.length > 0) {
      const registered: boolean = await this.registerCloudTables(context, this.tableNames.slice());
      if (!registered) {
        return false;
      }
    }
    await this.syncNow(context);
    cloudFileSyncService.start().catch((err: BusinessError) => {
      noteFailure('CloudSync', 'startCloudFileSync after enable', err);
    });
    return true;
  }

  async pauseForLogout(context: common.UIAbilityContext): Promise<void> {
    const resume: boolean = this.cloudSyncEnabled;
    const saved: boolean = this.configStore.setResumeSyncOnLogin(context, resume);
    this.configStore.appendStateAudit(context, `logout pause resume=${resume} saved=${saved}`);
    if (!saved) {
      Logger.warn('CloudSync', 'resumeSyncOnLogin was not persisted before logout');
    }
    this.recordCloudSyncIntent(context, false, 'logout');
    await this.startOrStopCloudSync(context, false);
  }

  async restoreAfterLogin(context: common.UIAbilityContext,
    syncAfterRestore: boolean = true): Promise<boolean> {
    const resume: boolean = this.configStore.getResumeSyncOnLogin(context);
    if (!resume) {
      return false;
    }
    if (this.cloudSyncEnabled) {
      this.configStore.setResumeSyncOnLogin(context, false);
      return false;
    }
    this.recordCloudSyncIntent(context, true, 'restore');
    const ok: boolean = await this.init(context);
    if (!ok) {
      this.recordCloudSyncIntent(context, false, 'restore');
      this.configStore.appendStateAudit(context, 'restore failed at init');
      return false;
    }
    if (this.tableNames.length === 0) {
      const setup: boolean = await this.ensureSyncSetup(context);
      if (!setup) {
        this.recordCloudSyncIntent(context, false, 'restore');
        this.configStore.appendStateAudit(context, 'restore failed at setup');
        return false;
      }
    }
    if (this.tableNames.length > 0) {
      const registered: boolean = await this.registerCloudTables(context, this.tableNames.slice());
      if (!registered) {
        this.recordCloudSyncIntent(context, false, 'restore');
        this.configStore.appendStateAudit(context, 'restore failed at register');
        return false;
      }
    }
    const flushed: boolean = await this.tables.flushPendingPlaylistDeletes(context);
    if (!flushed) {
      Logger.warn('CloudSync', 'restore: flush pending playlist deletes failed');
    }
    this.configStore.setResumeSyncOnLogin(context, false);
    this.configStore.appendStateAudit(context, 'restore ok');
    cloudFileSyncService.start().catch((err: BusinessError) => {
      noteFailure('CloudSync', 'startCloudFileSync after restore', err);
    });
    if (syncAfterRestore) {
      // 启动期恢复不会经过 CloudLibraryController.onAccountLoggedIn，主动拉一轮避免只恢复开关不拉数据。
      this.syncNow(context).catch((err: BusinessError) => {
        noteFailure('CloudSync', 'sync after restore', err);
      });
    }
    return true;
  }

  /**
   * 同一设备切换华为账号时重置账号相关的同步标记，避免旧账号的
   * lastSyncAt / owned keys / 待删队列参与新账号的合并与删除判断。
   * 返回是否发生了账号变化。
   */
  async bindSyncAccount(context: common.UIAbilityContext, accountId: string): Promise<boolean> {
    if (accountId.length === 0) {
      return false;
    }
    const stored: string = this.configStore.getSyncAccountId(context);
    if (stored.length === 0) {
      this.configStore.setSyncAccountId(context, accountId);
      return false;
    }
    if (stored === accountId) {
      return false;
    }
    if (this.cloudSyncEnabled) {
      this.recordCloudSyncIntent(context, false, 'account-switch');
      await this.startOrStopCloudSync(context, false);
    }
    this.configStore.clearAccountScopedSyncState(context);
    this.lastSyncAt = 0;
    this.lastPlaylistSyncAt = 0;
    this.previousPlaylistSyncAt = 0;
    this.lastSucceededTables = [];
    this.lastFailedTables = [];
    this.tables.loadPendingPlaylistDeletes([]);
    appUiState.cloudLastSyncAt = 0;
    this.phase = CloudSyncPhase.STOPPED;
    this.configStore.setSyncAccountId(context, accountId);
    this.configStore.appendStateAudit(context, 'account changed: sync markers reset');
    Logger.info('CloudSync', 'sync account changed, markers reset');
    return true;
  }

  private activeTables(): string[] {
    return this.tableNames.slice();
  }

  /** 合并同步进行中收到的请求；删除类 NATIVE_FIRST 请求不能被后续请求降级。 */
  private mergePendingSync(mode: relationalStore.SyncMode, tables?: string[]): void {
    this.pendingSync = true;
    if (mode === relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST) {
      this.pendingSyncMode = mode;
    }
    if (tables === undefined || tables.length === 0) {
      this.pendingSyncFull = true;
      return;
    }
    for (let i = 0; i < tables.length; i++) {
      if (this.pendingSyncTables.indexOf(tables[i]) < 0) {
        this.pendingSyncTables.push(tables[i]);
      }
    }
  }

  private resetPendingSync(): void {
    this.pendingSync = false;
    this.pendingSyncMode = relationalStore.SyncMode.SYNC_MODE_TIME_FIRST;
    this.pendingSyncTables = [];
    this.pendingSyncFull = false;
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
      ? tables.filter((table: string) => this.tableNames.indexOf(table) >= 0)
      : this.activeTables();
    if (selectedTables.length === 0) {
      this.phase = CloudSyncPhase.NO_TABLES;
      this.publishSyncActive();
      return;
    }
    if (this.syncing) {
      this.mergePendingSync(mode, tables);
      this.publishSyncActive();
      return;
    }
    await this.awaitPendingAbortStop();
    if (this.syncing) {
      this.mergePendingSync(mode, tables);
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
        if (generation === this.syncGeneration) {
          const failedTable: string | undefined =
            failedSyncTable(this.tableResults, this.code, this.total, this.failed);
          if (failedTable !== undefined) {
            const repaired: number = this.deleteStaleDeleteLogRows(store, failedTable);
            if (repaired > 0) {
              Logger.warn('CloudSync',
                `retrying sync after repairing ${repaired} stale ${failedTable} delete log(s)`);
              await this.runCloudSync(store, mode, selectedTables, generation);
            }
          }
        }
        if (this.code !== CLOUD_SYNC_CODE_DISABLED) {
          break;
        }
        Logger.info('CloudSync', `cloud disabled, retry ${attempt + 1}`);
      }
    } finally {
      if (generation === this.syncGeneration) {
        const hasPending: boolean = this.pendingSync;
        const pendingMode: relationalStore.SyncMode = this.pendingSyncMode;
        const pendingTables: string[] | undefined =
          this.pendingSyncFull ? undefined : this.pendingSyncTables.slice();
        this.syncing = false;
        this.stopSyncWatchdog();
        if (hasPending) {
          this.resetPendingSync();
        }
        this.publishSyncActive();
        if (hasPending) {
          this.syncNow(context, pendingMode, pendingTables).catch((err: BusinessError) => {
            noteFailure('CloudSync', 'pending sync retry', err);
          });
        }
      }
    }
    if (generation === this.syncGeneration) {
      const succeededTables: string[] = this.lastSucceededTables.slice();
      const failedTables: string[] = this.lastFailedTables.slice();
      if (this.phase === CloudSyncPhase.SUCCESS) {
        // 本次同步自身导致的 dataChange 不再触发下一轮自动拉取；
        // 本地变更同步允许抑制窗口结束后尾随一次 cloud-first 拉取，cloud-first 自身不允许。
        const allowTrailing: boolean =
          mode !== relationalStore.SyncMode.SYNC_MODE_CLOUD_FIRST;
        this.cloudChangeWatcher.suppressFor(SYNC_CHANGE_SUPPRESS_MS, allowTrailing);
      }
      if (succeededTables.length > 0 || failedTables.length > 0) {
        this.notifySyncListener(succeededTables, failedTables);
      }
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

  /**
   * 等待当前同步与排队同步结束；用于删除、发布等需要先取得独占窗口的本地变更。
   * @returns 是否在超时前等到空闲
   */
  async waitForIdleForMutation(context: common.UIAbilityContext): Promise<boolean> {
    this.context = context;
    this.recoverIfStalled();
    await this.awaitPendingAbortStop();
    if (!this.syncing && !this.pendingSync) {
      return true;
    }
    return this.waitForSyncIdle(PLAYLIST_SYNC_WAIT_MS);
  }

  /**
   * 按指定表、指定 mode 同步并等待同步空闲。
   * 先等待当前同步结束，避免调用方请求的 mode/tables 被进行中的同步覆盖。
   */
  async syncTablesNowAndWait(context: common.UIAbilityContext, tables: string[],
    timeoutMs: number = MANUAL_SYNC_WAIT_TIMEOUT_MS,
    mode: relationalStore.SyncMode = relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST): Promise<boolean> {
    this.recoverIfStalled();
    const idle: boolean = await this.waitForSyncIdle(timeoutMs);
    if (!idle) {
      return false;
    }
    await this.syncNow(context, mode, tables);
    return this.waitForSyncIdle(timeoutMs);
  }

  private notifySyncListener(succeededTables: string[], failedTables: string[]): void {
    const listener:
      ((succeededTables: string[], failedTables: string[]) => void) | undefined = this.syncListener;
    if (listener === undefined) {
      return;
    }
    try {
      listener(succeededTables.slice(), failedTables.slice());
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `sync listener failed: ${err.code} ${err.message}`);
    }
  }

  /** 只同步 songfiles，避免其他表失败阻断音频行拉取。 */
  async syncSongFilesNow(context: common.UIAbilityContext): Promise<boolean> {
    const mode: relationalStore.SyncMode = relationalStore.SyncMode.SYNC_MODE_CLOUD_FIRST;
    const ok: boolean = await this.init(context);
    const store: relationalStore.RdbStore | undefined = this.store;
    if (!ok || store === undefined) {
      this.publishSyncActive();
      return false;
    }
    const registered: boolean = await this.registerSongFileTable();
    if (!registered) {
      this.publishSyncActive();
      return false;
    }
    if (this.syncing) {
      this.mergePendingSync(mode, [TABLE_SONG_FILES]);
      this.publishSyncActive();
      return false;
    }
    await this.awaitPendingAbortStop();
    if (this.syncing) {
      this.mergePendingSync(mode, [TABLE_SONG_FILES]);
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
        const hasPending: boolean = this.pendingSync;
        const pendingMode: relationalStore.SyncMode = this.pendingSyncMode;
        const pendingTables: string[] | undefined =
          this.pendingSyncFull ? undefined : this.pendingSyncTables.slice();
        this.syncing = false;
        this.stopSyncWatchdog();
        if (hasPending) {
          this.resetPendingSync();
        }
        this.publishSyncActive();
        if (hasPending) {
          this.syncNow(context, pendingMode, pendingTables).catch((err: BusinessError) => {
            noteFailure('CloudSync', 'pending songfiles sync retry', err);
          });
        }
      }
    }
    if (generation === this.syncGeneration && this.phase === CloudSyncPhase.SUCCESS) {
      // songfiles 主动拉取默认 cloud-first，自身回声不安排尾随拉取。
      this.cloudChangeWatcher.suppressFor(SYNC_CHANGE_SUPPRESS_MS, false);
      return true;
    }
    return false;
  }

  /**
   * 清理 RDB 端云同步遗留的删除墓碑：系统 clouddrive 对云端已不存在的
   * 删除目标可能反复 batchDelete 后返回 UNKNOWN_ERROR，导致对应表永久失败。
   * 仅在确认本轮只有单表一条操作失败后调用。
   */
  private deleteStaleDeleteLogRows(store: relationalStore.RdbStore, table: string): number {
    const logTable: string | undefined = cloudSyncLogTableName(table);
    if (logTable === undefined) {
      return 0;
    }
    const where: string = "data_key = -1 AND cloud_gid IS NOT NULL AND cloud_gid <> ''";
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    let count: number = 0;
    try {
      resultSet = store.querySqlSync(
        `SELECT COUNT(*) AS c FROM ${logTable} WHERE ${where}`);
      if (resultSet.goToNextRow()) {
        count = resultSet.getLong(resultSet.getColumnIndex('c'));
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `query stale ${table} delete logs failed: ${err.code} ${err.message}`);
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) {
          Logger.warn('CloudSync', 'close stale delete log result failed');
        }
      }
    }
    if (count <= 0) {
      return 0;
    }
    try {
      store.executeSync(`DELETE FROM ${logTable} WHERE ${where}`);
      Logger.warn('CloudSync', `repaired stale delete logs table=${table} count=${count}`);
      return count;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync',
        `repair stale ${table} delete logs failed: ${err.code} ${err.message}`);
      return 0;
    }
  }

  private createCall(): CloudSyncCall {
    const call: CloudSyncCall = new CloudSyncCall();
    call.lastActivityAt = Date.now();
    call.wait = new Promise<void>((resolve: () => void) => {
      call.resolveWait = resolve;
    });
    return call;
  }

  /** 单次调用的进度回调守卫：旧表/已结束/被中止调用的迟到回调不参与计时与状态更新。 */
  private onCallProgress(call: CloudSyncCall, generation: number,
    details: relationalStore.ProgressDetails): void {
    if (call !== this.activeCall || call.finished ||
      generation !== this.syncGeneration || !this.syncing) {
      return;
    }
    call.lastActivityAt = Date.now();
    this.touchSyncActivity();
    this.onSyncProgress(details, call);
  }

  /** 等待同步完成回调：按单次调用的最近进度与 Promise 落定时间判定空闲超时。 */
  private async waitForCallFinish(call: CloudSyncCall): Promise<void> {
    while (!call.finished) {
      if (hasCloudSyncFinishTimedOut(call.lastActivityAt, call.settledAt, Date.now(),
        SYNC_FINISH_TIMEOUT_MS)) {
        return;
      }
      await delay(SYNC_IDLE_POLL_MS);
    }
  }

  /** 超时放弃当前调用时停止底层同步并短暂等待，避免残留调用干扰下一张表。 */
  private async stopLingeringCall(store: relationalStore.RdbStore, call: CloudSyncCall): Promise<void> {
    if (call.finished) {
      return;
    }
    if (this.activeCall === call) {
      this.activeCall = undefined;
    }
    const startedAt: number = Date.now();
    try {
      await store.stopCloudSync();
      Logger.warn('CloudSync', `stopCloudSync after finish timeout elapsed=${Date.now() - startedAt}ms`);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync',
        `stopCloudSync after finish timeout failed: ${err.code} ${err.message}`);
    }
    await delay(SYNC_IDLE_SETTLE_MS);
  }

  /** 执行单张表的 cloudSync 调用（含歌单冲突重试）；返回结果，代际失效时返回 undefined。 */
  private async syncSingleTable(store: relationalStore.RdbStore, mode: relationalStore.SyncMode,
    table: string, generation: number): Promise<CloudTableSyncOutcome | undefined> {
    if (generation !== this.syncGeneration) {
      return undefined;
    }
    this.touchSyncActivity();
    const tableStartedAt: number = Date.now();
    appUiState.cloudSyncProgressTable = table;
    appUiState.cloudSyncProgressDone = 0;
    appUiState.cloudSyncProgressTotal = 0;
    const maxAttempts: number = table === TABLE_PLAYLISTS ? PLAYLIST_SYNC_RETRY_COUNT : 1;
    let tableCode: number = 0;
    let tableMessage: string = '';
    let tableFailed: number = 0;
    for (let attempt = 0; attempt < maxAttempts; attempt++) {
      if (generation !== this.syncGeneration) {
        return undefined;
      }
      this.code = 0;
      this.message = '';
      tableCode = 0;
      tableMessage = '';
      tableFailed = 0;
      const call: CloudSyncCall = this.createCall();
      this.activeCall = call;
      let abandoned: boolean = false;
      try {
        await store.cloudSync(mode, [table],
          (details: relationalStore.ProgressDetails) => {
            this.onCallProgress(call, generation, details);
          });
        call.settledAt = Date.now();
        // cloudSync 的 Promise 可能早于 SYNC_FINISH 回调返回，等待完成回调（按单次调用空闲超时）。
        await this.waitForCallFinish(call);
        if (generation !== this.syncGeneration) {
          return undefined;
        }
        tableFailed = call.failed;
        if (!call.finished) {
          const progressComplete: boolean = syncProgressComplete([table], this.tableResults,
            call.sawProgress, call.failed, call.remained);
          if (progressComplete) {
            // 少数设备/表不回调 SYNC_FINISH，但进度已确认全部完成；按成功处理避免假失败。
            tableCode = CLOUD_SYNC_CODE_SUCCESS;
            tableMessage = '';
            Logger.warn('CloudSync', `table ${table} finish missing but progress complete`);
          } else {
            tableCode = CLOUD_SYNC_CODE_TIMEOUT;
            tableMessage = `${table}: finish timeout`;
            abandoned = true;
            Logger.warn('CloudSync',
              `table ${table} finish timeout elapsed=${Date.now() - tableStartedAt}ms ` +
                `sinceActivity=${Date.now() - call.lastActivityAt}ms ` +
                `sinceSettled=${Date.now() - call.settledAt}ms sawProgress=${call.sawProgress}`);
          }
        } else {
          tableCode = call.code;
          tableMessage = call.message;
        }
      } catch (error) {
        const err = error as BusinessError;
        tableCode = err.code;
        tableMessage = `${table}: ${err.code}`;
        Logger.warn('CloudSync', `table ${table} sync failed: ${err.code} ${err.message}`);
      } finally {
        if (this.activeCall === call) {
          this.activeCall = undefined;
        }
      }
      if (abandoned) {
        await this.stopLingeringCall(store, call);
        if (generation !== this.syncGeneration) {
          return undefined;
        }
      }
      if (generation !== this.syncGeneration) {
        return undefined;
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
    const failed: boolean = tableCode !== CLOUD_SYNC_CODE_SUCCESS || tableFailed > 0;
    if (failed) {
      Logger.warn('CloudSync', `table ${table} failed code=${tableCode}`);
    } else {
      Logger.info('CloudSync', `table ${table} synced`);
    }
    Logger.info('CloudSync', `table ${table} sync duration=${Date.now() - tableStartedAt}ms`);
    return new CloudTableSyncOutcome(table, tableCode, tableMessage, failed);
  }

  /**
   * 多表批量 cloudSync：单次调用快速路径。
   * 成功直接产出全部表结果；可隔离失败回退逐表隔离；全局错误码直接让全部表失败，避免级联耗时。
   */
  private async syncTablesBatch(store: relationalStore.RdbStore, mode: relationalStore.SyncMode,
    tables: string[], generation: number): Promise<CloudSyncBatchRun> {
    const run: CloudSyncBatchRun = new CloudSyncBatchRun();
    if (generation !== this.syncGeneration) {
      run.aborted = true;
      return run;
    }
    this.touchSyncActivity();
    const startedAt: number = Date.now();
    appUiState.cloudSyncProgressTable = tables[0];
    appUiState.cloudSyncProgressDone = 0;
    appUiState.cloudSyncProgressTotal = 0;
    this.code = 0;
    this.message = '';
    const call: CloudSyncCall = this.createCall();
    this.activeCall = call;
    let code: number = 0;
    let message: string = '';
    let abandoned: boolean = false;
    try {
      await store.cloudSync(mode, tables,
        (details: relationalStore.ProgressDetails) => {
          this.onCallProgress(call, generation, details);
        });
      call.settledAt = Date.now();
      await this.waitForCallFinish(call);
      if (generation !== this.syncGeneration) {
        run.aborted = true;
        return run;
      }
      if (!call.finished) {
        if (syncProgressComplete(tables, this.tableResults, call.sawProgress,
          call.failed, call.remained)) {
          code = CLOUD_SYNC_CODE_SUCCESS;
          message = '';
          Logger.warn('CloudSync', `batch finish missing but progress complete tables=${tables.length}`);
        } else {
          code = CLOUD_SYNC_CODE_TIMEOUT;
          message = 'batch: finish timeout';
          abandoned = true;
          Logger.warn('CloudSync',
            `batch finish timeout tables=${tables.length} elapsed=${Date.now() - startedAt}ms ` +
              `sinceActivity=${Date.now() - call.lastActivityAt}ms ` +
              `sinceSettled=${Date.now() - call.settledAt}ms sawProgress=${call.sawProgress}`);
        }
      } else {
        code = call.code;
        message = call.message;
      }
    } catch (error) {
      const err = error as BusinessError;
      code = err.code;
      message = `batch: ${err.code}`;
      Logger.warn('CloudSync', `batch sync failed: ${err.code} ${err.message}`);
    } finally {
      if (this.activeCall === call) {
        this.activeCall = undefined;
      }
    }
    if (abandoned) {
      await this.stopLingeringCall(store, call);
      if (generation !== this.syncGeneration) {
        run.aborted = true;
        return run;
      }
    }
    if (generation !== this.syncGeneration) {
      run.aborted = true;
      return run;
    }
    const decision: CloudSyncBatchDecision =
      resolveBatchSyncDecision(tables, this.tableResults, code, message);
    Logger.info('CloudSync',
      `batch sync tables=${tables.length} code=${code} finished=${call.finished} ` +
        `sawProgress=${call.sawProgress} decision=${decision.action} ` +
        `duration=${Date.now() - startedAt}ms`);
    if (decision.action === CloudSyncBatchAction.FALLBACK) {
      run.fallback = true;
      Logger.warn('CloudSync',
        `batch sync fallback to per-table isolation code=${code} message=${message}`);
      return run;
    }
    const failed: boolean = decision.action === CloudSyncBatchAction.FAIL_ALL;
    const outcomeMessage: string = decision.message.length > 0
      ? decision.message : `batch: ${decision.code}`;
    for (let i = 0; i < tables.length; i++) {
      if (failed) {
        run.outcomes.push(new CloudTableSyncOutcome(tables[i], decision.code, outcomeMessage, true));
      } else {
        run.outcomes.push(new CloudTableSyncOutcome(tables[i], CLOUD_SYNC_CODE_SUCCESS, '', false));
      }
    }
    return run;
  }

  /**
   * 逐表执行同步：单表失败不阻断后续表；仅 nasconnections 在 TIME_FIRST 失败时尝试一次
   * cloud-first 拉取重置版本冲突，结果统一汇总后发布整体状态与成功/失败表快照。
   */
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
    this.phase = CloudSyncPhase.SYNCING;
    this.publishSyncActive();
    this.lastSucceededTables = [];
    this.lastFailedTables = [];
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
    const syncStartedAt: number = Date.now();
    const outcomes: CloudTableSyncOutcome[] = [];
    let disabled: boolean = false;
    if (tables.length > 1) {
      const batch: CloudSyncBatchRun = await this.syncTablesBatch(store, mode, tables, generation);
      if (batch.aborted || generation !== this.syncGeneration) {
        return;
      }
      if (!batch.fallback) {
        for (let i = 0; i < batch.outcomes.length; i++) {
          outcomes.push(batch.outcomes[i]);
        }
        for (let i = 0; i < outcomes.length; i++) {
          if (outcomes[i].code === CLOUD_SYNC_CODE_DISABLED) {
            disabled = true;
            break;
          }
        }
      } else {
        // 批量结果可隔离失败：清空批量中间结果，逐表同步给出权威结果。
        this.tableResults = [];
        this.total = 0;
        this.successful = 0;
        this.failed = 0;
        this.remained = 0;
        appUiState.cloudSyncProgressTable = '';
        appUiState.cloudSyncProgressDone = 0;
        appUiState.cloudSyncProgressTotal = 0;
      }
    }
    if (outcomes.length === 0) {
      for (const table of tables) {
        if (generation !== this.syncGeneration) {
          return;
        }
        const outcome: CloudTableSyncOutcome | undefined =
          await this.syncSingleTable(store, mode, table, generation);
        if (outcome === undefined) {
          return;
        }
        outcomes.push(outcome);
        if (outcome.code === CLOUD_SYNC_CODE_DISABLED) {
          disabled = true;
          break;
        }
      }
    }
    if (generation !== this.syncGeneration) {
      return;
    }
    if (!this.cloudSyncEnabled) {
      this.phase = CloudSyncPhase.STOPPED;
      return;
    }
    if (!disabled && mode === relationalStore.SyncMode.SYNC_MODE_TIME_FIRST) {
      let nasOutcomeIndex: number = -1;
      for (let i = 0; i < outcomes.length; i++) {
        if (outcomes[i].table === TABLE_NAS_CONNECTIONS && outcomes[i].failed) {
          nasOutcomeIndex = i;
          break;
        }
      }
      if (nasOutcomeIndex >= 0) {
        const nasCode: number = outcomes[nasOutcomeIndex].code;
        const globalFailure: boolean = nasCode === CLOUD_SYNC_CODE_TIMEOUT ||
          nasCode === CLOUD_SYNC_CODE_NETWORK_ERROR ||
          nasCode === CLOUD_SYNC_CODE_LOCKED_BY_OTHERS ||
          nasCode === CLOUD_SYNC_CODE_RECORD_LIMIT_EXCEEDED ||
          nasCode === CLOUD_SYNC_CODE_NO_SPACE_FOR_ASSET ||
          nasCode === CLOUD_SYNC_CODE_BLOCKED_BY_NETWORK_STRATEGY;
        if (!globalFailure) {
          Logger.warn('CloudSync', 'nasconnections sync failed, trying cloud-first recovery');
          const recovered: CloudTableSyncOutcome | undefined =
            await this.syncSingleTable(store, relationalStore.SyncMode.SYNC_MODE_CLOUD_FIRST,
              TABLE_NAS_CONNECTIONS, generation);
          if (recovered === undefined) {
            return;
          }
          outcomes[nasOutcomeIndex] = recovered;
          if (!recovered.failed && recovered.code === CLOUD_SYNC_CODE_SUCCESS) {
            Logger.warn('CloudSync', 'nasconnections conflict recovered via cloud-first');
          } else {
            Logger.warn('CloudSync',
              `nasconnections cloud-first recovery failed code=${recovered.code} message=${recovered.message}`);
          }
        }
      }
    }
    if (generation !== this.syncGeneration) {
      return;
    }
    const summary: CloudSyncRunOutcome = resolveSyncRunOutcome(outcomes);
    this.lastSucceededTables = summary.succeededTables.slice();
    this.lastFailedTables = summary.failedTables.slice();
    const totals: CloudSyncTotals = sumTableResults(this.tableResults);
    this.total = totals.total;
    this.successful = totals.successful;
    this.failed = totals.failed;
    this.remained = totals.remained;
    const finishedAt: number = Date.now();
    if (summary.succeededTables.indexOf(TABLE_PLAYLISTS) >= 0) {
      this.previousPlaylistSyncAt = this.lastPlaylistSyncAt;
      this.lastPlaylistSyncAt = finishedAt;
    }
    const hasFailure: boolean = summary.code !== 0 || summary.failedTables.length > 0;
    if (hasFailure) {
      this.phase = CloudSyncPhase.FAILED;
      this.code = summary.code !== 0 ? summary.code : 1;
      this.message = summary.message.length > 0 ? summary.message : `failed items: ${this.failed}`;
      if (summary.succeededTables.indexOf(TABLE_PLAYLISTS) >= 0) {
        this.persistLastSyncAt();
      }
      Logger.warn('CloudSync',
        `cloud sync failed code=${this.code} message=${this.message} failed=${this.failed} ` +
          `failedTables=${summary.failedTables.join(',')} succeededTables=${summary.succeededTables.join(',')} ` +
          `tables=${tables.length} duration=${finishedAt - syncStartedAt}ms`);
    } else {
      this.phase = CloudSyncPhase.SUCCESS;
      this.code = 0;
      this.message = '';
      this.lastSyncAt = finishedAt;
      appUiState.cloudLastSyncAt = this.lastSyncAt;
      this.persistLastSyncAt();
      Logger.info('CloudSync',
        `cloud sync finished: ${this.successful}/${this.total} tables=${tables.length} ` +
          `duration=${finishedAt - syncStartedAt}ms`);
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
      this.activeCall = undefined;
      this.syncGeneration++;
      this.stopSyncWatchdog();
      this.publishSyncActive();
    }
  }

  queuePlaylistMemberUpload(context: common.UIAbilityContext, rows: PlaylistMemberRow[]): void {
    this.uploadQueue.queuePlaylistMemberUpload(context, rows);
  }

  /**
   * 写入 songmeta：按已发布音频过滤后的本地行做差量插入/更新，不删除其他设备或历史行。
   * partial=true 时合并本次行到 owned keys，不覆盖此前记录。
   */
  queueSongMetaUpload(context: common.UIAbilityContext, rows: SongMetaRow[],
    partial: boolean = false): void {
    this.uploadQueue.queueSongMetaUpload(context, rows, partial);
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

  /** 先双向同步再读取；仅当本轮 playlists 表成功时返回，避免用失败结果覆盖本地。 */
  async syncAndQueryPlaylists(context: common.UIAbilityContext): Promise<Playlist[] | undefined> {
    await this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_TIME_FIRST);
    await this.waitForSyncIdle(PLAYLIST_SYNC_WAIT_MS);
    if (this.syncing || this.pendingSync || !this.didLastSyncInclude(TABLE_PLAYLISTS)) {
      return undefined;
    }
    return this.tables.queryPlaylists();
  }

  /** 合并短时间内的多次单表改动，避免并发 cloudSync。 */
  private scheduleSync(context: common.UIAbilityContext, table: string): void {
    if (!this.cloudSyncEnabled || table.length === 0) {
      return;
    }
    this.context = context;
    this.scheduledTables.add(table);
    if (this.syncTimer !== 0) {
      return;
    }
    this.syncTimer = setTimeout(() => {
      this.syncTimer = 0;
      const tables: string[] = [];
      this.scheduledTables.forEach((name: string) => {
        tables.push(name);
      });
      this.scheduledTables.clear();
      if (tables.length === 0) {
        return;
      }
      this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_TIME_FIRST, tables)
        .catch((err: BusinessError) => {
          noteFailure('CloudSync', 'scheduled table sync', err);
        });
    }, CLOUD_SYNC_DEBOUNCE_MS);
  }

  getSnapshot(): CloudSyncSnapshot {
    const totals: CloudSyncTotals =
      new CloudSyncTotals(this.total, this.successful, this.failed, this.remained);
    return buildSyncSnapshot(this.phase, this.tableNames, this.tableResults, totals, this.message,
      this.code, this.lastSyncAt);
  }

  private onSyncProgress(details: relationalStore.ProgressDetails, call: CloudSyncCall): void {
    const tableNames: string[] = Object.keys(details.details);
    const detailsText: string[] = [];
    let callTotal: number = 0;
    let callSuccessful: number = 0;
    let callFailed: number = 0;
    let callRemained: number = 0;
    for (const tableName of tableNames) {
      const table: relationalStore.TableDetails = details.details[tableName];
      const tableTotal: number = table.upload.total + table.download.total;
      const tableSuccessful: number = table.upload.successful + table.download.successful;
      const tableFailed: number = table.upload.failed + table.download.failed;
      const tableRemained: number = table.upload.remained + table.download.remained;
      call.sawProgress = true;
      callTotal += tableTotal;
      callSuccessful += tableSuccessful;
      callFailed += tableFailed;
      callRemained += tableRemained;
      detailsText.push(`${tableName}:${tableSuccessful}/${tableTotal},r=${tableRemained},f=${tableFailed}`);
      // 逐表/批量同步都按表写入，保留其他表的结果并替换当前表的统计。
      mergeTableProgress(this.tableResults,
        new CloudSyncTableProgress(tableName, tableTotal, tableSuccessful, tableFailed, tableRemained));
    }
    call.total = callTotal;
    call.successful = callSuccessful;
    call.failed = callFailed;
    call.remained = callRemained;
    const totals: CloudSyncTotals = sumTableResults(this.tableResults);
    this.total = totals.total;
    this.successful = totals.successful;
    this.failed = totals.failed;
    this.remained = totals.remained;
    Logger.info('CloudSync',
      `progress schedule=${details.schedule} code=${details.code} ` +
        `message=${details.message ?? ''} tables=${tableNames.length} ` +
        `total=${this.total} ok=${this.successful} failed=${this.failed} remained=${this.remained} ` +
        `detail=${detailsText.join(';')}`);
    call.code = details.code;
    if (details.message !== undefined && details.message.length > 0) {
      call.message = details.message;
    }
    if (details.schedule === relationalStore.Progress.SYNC_FINISH) {
      call.finished = true;
      this.code = call.code;
      if (call.message.length > 0) {
        this.message = call.message;
      }
      const resolve: (() => void) | undefined = call.resolveWait;
      if (resolve !== undefined) {
        call.resolveWait = undefined;
        resolve();
      }
      return;
    }
    if (!this.syncing) {
      // 同步已结束/被中止：迟到的 IN_PROGRESS 不能把对外 phase 重新置回 SYNCING。
      return;
    }
    if (tableNames.length > 0) {
      let progressTable: string = '';
      let progressDone: number = 0;
      let progressTotal: number = 0;
      for (const tableName of tableNames) {
        const table: relationalStore.TableDetails = details.details[tableName];
        const tableTotal: number = table.upload.total + table.download.total;
        const tableDone: number = table.upload.successful + table.upload.failed +
          table.download.successful + table.download.failed;
        progressTable = tableName;
        progressDone += tableDone;
        progressTotal += tableTotal;
      }
      appUiState.cloudSyncProgressTable = progressTable;
      appUiState.cloudSyncProgressDone = Math.min(progressDone, progressTotal);
      appUiState.cloudSyncProgressTotal = progressTotal;
    }
    this.phase = CloudSyncPhase.SYNCING;
    this.publishSyncActive();
  }
}

/** 全局单例快捷入口。 */
export const cloudTableSyncService: CloudTableSyncService = CloudTableSyncService.getInstance();
