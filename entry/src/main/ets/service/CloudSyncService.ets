import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { delay } from '../common/Delay';
import { nightSeaDatabase } from './NightSeaDatabase';
import { CloudSyncPhase, CloudSyncSnapshot, CloudSyncTableResult } from '../model/CloudSyncState';
import { Playlist } from '../model/Playlist';
import { PlaylistMemberRow } from '../model/PlaylistMemberRow';
import { SongMetaRow } from '../model/SongMetaRow';
import { SongFileRow } from '../model/SongFileRow';
import { CoverFileRow } from '../model/CoverFileRow';
import { BlockedState } from '../model/BlockedState';
import { cloudFileSyncService } from './CloudFileSyncService';
import { CloudSyncRows } from './cloud/CloudSyncRows';
import { CloudSyncCachedConfig, CloudSyncConfigStore } from './cloud/CloudSyncConfigStore';
import { CloudTableRegistry } from './cloud/CloudTableRegistry';
import { CloudQueryStore } from './cloud/CloudQueryStore';
import { CloudDeleteStore } from './cloud/CloudDeleteStore';
import { CloudUploadStore } from './cloud/CloudUploadStore';
import { CloudSongFileStore } from './cloud/CloudSongFileStore';
import { CloudSongMetaStore, SongMetaDiffResult } from './cloud/CloudSongMetaStore';
import { CloudMemberCoverStore } from './cloud/CloudMemberCoverStore';
import {
  AUDIO_SYNC_CONFIG,
  PLAYLIST_SYNC_RETRY_COUNT,
  PLAYLIST_SYNC_RETRY_DELAY_MS,
  PLAYLIST_TABLE_VERSION,
  TABLE_BLOCKED_STATES,
  TABLE_PLAYLISTS,
  TABLE_PLAYLIST_MEMBERS,
  TABLE_SONG_COVERS,
  TABLE_SONG_FILES,
  TABLE_SONG_META
} from './cloud/CloudTableDefinitions';

const SYNC_DEBOUNCE_MS: number = 300;
/** 歌曲元数据批量上传防抖，合并播放计数等高频变化。 */
const SONG_META_DEBOUNCE_MS: number = 5000;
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

/** 音频/封面文件行使用普通数据表，不依赖 RDB Asset。 */

/**
 * 华为云空间端云同步服务（RDB 结构化数据）。
 *
 * 当前同步 playlists 表的歌单列表元数据；库为 nightsea.db，懒初始化。
 */
@Observed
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
  private pendingPlaylistDeletes: string[] = [];

  private store: relationalStore.RdbStore | undefined = undefined;
  private initializing: Promise<boolean> | undefined = undefined;
  /** 存储与同步表注册都完成后才为 true；避免并发 init 在注册表前提前返回。 */
  private ready: boolean = false;
  private subscribed: boolean = false;
  private configStore: CloudSyncConfigStore = new CloudSyncConfigStore();
  private deleteStore: CloudDeleteStore = new CloudDeleteStore(
    (context: common.UIAbilityContext) => this.init(context),
    () => this.store,
    () => this.hasCoverTable(),
    () => this.hasPlaylistMemberTable(),
    (context: common.UIAbilityContext, table: string) => {
      this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST, [table]).catch(() => {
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
  private context: common.UIAbilityContext | undefined = undefined;
  private playlistSetupDone: boolean = false;
  private songFileSetupDone: boolean = false;
  private blockedSetupDone: boolean = false;
  private coverSetupDone: boolean = false;
  private playlistMemberSetupDone: boolean = false;
  private pendingSync: boolean = false;
  private syncTimer: number = 0;
  private scheduledTables: Set<string> = new Set<string>();
  private scheduledFullSync: boolean = false;
  private songMetaTimer: number = 0;
  private pendingSongMeta: SongMetaRow[] | undefined = undefined;
  private pendingSongMetaFull: boolean = false;
  private pendingCoverFiles: CoverFileRow[] | undefined = undefined;
  private coverFileTimer: number = 0;
  private pendingPlaylistMembers: PlaylistMemberRow[] | undefined = undefined;
  private playlistMemberTimer: number = 0;
  /** 仅 Wi-Fi 上传音频文件；关闭时允许移动网络上传。 */
  audioWifiOnlyEnabled: boolean = false;
  /** 导入新歌曲时自动上传到云端。 */
  autoUploadImportedEnabled: boolean = true;
  /** 应用级云同步总开关。 */
  cloudSyncEnabled: boolean = false;
  private syncFinished: Promise<void> | undefined = undefined;
  private syncFinishedResolve: (() => void) | undefined = undefined;
  private syncListener: (() => void) | undefined = undefined;
  private cloudChangeTimer: number = 0;
  private lastAutoPullAt: number = 0;
  private suppressCloudChangeUntil: number = 0;
  private syncActivePublished: boolean = false;

  /** 注册同步完成监听（单例全局，供播放页 ViewModel 合并云端数据）。 */
  setSyncListener(listener: (() => void) | undefined): void {
    this.syncListener = listener;
  }

  /** 把手动/自动同步共用的进行中状态发布给设置页等 UI。 */
  private publishSyncActive(): void {
    const active: boolean = this.syncing || this.pendingSync;
    if (active === this.syncActivePublished) {
      return;
    }
    this.syncActivePublished = active;
    AppStorage.setOrCreate('cloudSyncActive', active);
  }

  /** 只读取上次同步时间等缓存状态，不打开同步库。 */
  loadCachedState(context: common.UIAbilityContext): void {
    this.context = context;
    const cached: CloudSyncCachedConfig = this.configStore.load(context);
    this.lastSyncAt = cached.lastSyncAt;
    this.lastPlaylistSyncAt = cached.lastPlaylistSyncAt;
    this.audioWifiOnlyEnabled = cached.audioWifiOnlyEnabled;
    this.autoUploadImportedEnabled = cached.autoUploadImportedEnabled;
    this.cloudSyncEnabled = cached.cloudSyncEnabled;
    this.pendingPlaylistDeletes = cached.pendingPlaylistDeletes;
    AppStorage.setOrCreate('cloudSyncEnabled', this.cloudSyncEnabled);
    AppStorage.setOrCreate('cloudLastSyncAt', this.lastSyncAt);
    cloudFileSyncService.setEnabled(this.cloudSyncEnabled);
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
    if (this.songMetaTimer !== 0) {
      clearTimeout(this.songMetaTimer);
      this.songMetaTimer = 0;
    }
    if (this.coverFileTimer !== 0) {
      clearTimeout(this.coverFileTimer);
      this.coverFileTimer = 0;
    }
    if (this.playlistMemberTimer !== 0) {
      clearTimeout(this.playlistMemberTimer);
      this.playlistMemberTimer = 0;
    }
    if (this.cloudChangeTimer !== 0) {
      clearTimeout(this.cloudChangeTimer);
      this.cloudChangeTimer = 0;
    }
    this.scheduledTables.clear();
    this.scheduledFullSync = false;
    this.pendingSongMeta = undefined;
    this.pendingSongMetaFull = false;
    this.pendingCoverFiles = undefined;
    this.pendingPlaylistMembers = undefined;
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
    if (this.playlistSetupDone) {
      return;
    }
    const store: relationalStore.RdbStore | undefined = this.store;
    if (store === undefined) {
      return;
    }
    this.playlistSetupDone = true;
    const tableVersion: number = this.configStore.getPlaylistTableVersion(context);
    try {
      await CloudTableRegistry.ensureCoreTables(store);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `create sync tables failed: ${err.code} ${err.message}`);
      return;
    }
    if (tableVersion < PLAYLIST_TABLE_VERSION) {
      this.configStore.setPlaylistTableVersion(context, PLAYLIST_TABLE_VERSION);
    }
    try {
      this.tables = await CloudTableRegistry.registerCore(store, this.cloudSyncConfig());
      this.subscribeCloudChanges();
      this.phase = CloudSyncPhase.IDLE;
      Logger.info('CloudSync', 'playlists/songmeta cloud tables registered');
      await this.ensureBlockedStateTable(context);
      await this.ensureCoverTable(context);
      await this.ensurePlaylistMemberTable(context);
      await this.ensureSongFileTable(context);
    } catch (error) {
      const err = error as BusinessError;
      this.message = `register sync tables failed: ${err.code}`;
      Logger.warn('CloudSync', `register sync tables failed: ${err.code} ${err.message}`);
    }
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
      this.subscribeCloudChanges();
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
    const store: relationalStore.RdbStore | undefined = this.store;
    if (store === undefined) {
      return false;
    }
    if (this.playlistMemberSetupDone && this.tables.indexOf(TABLE_PLAYLIST_MEMBERS) >= 0) {
      return true;
    }
    try {
      await CloudTableRegistry.registerTable(store, TABLE_PLAYLIST_MEMBERS, this.cloudSyncConfig());
      if (this.tables.indexOf(TABLE_PLAYLIST_MEMBERS) < 0) {
        this.tables.push(TABLE_PLAYLIST_MEMBERS);
      }
      this.playlistMemberSetupDone = true;
      Logger.info('CloudSync', 'playlistmembers cloud table registered');
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `register playlistmembers table failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  hasPlaylistMemberTable(): boolean {
    return CloudTableRegistry.hasTable(this.tables, TABLE_PLAYLIST_MEMBERS);
  }

  /** 注册封面表；失败只影响封面同步，不回滚其他表。 */
  private async ensureCoverTable(context: common.UIAbilityContext): Promise<boolean> {
    const store: relationalStore.RdbStore | undefined = this.store;
    if (store === undefined) {
      return false;
    }
    if (this.coverSetupDone && this.hasCoverTable()) {
      return true;
    }
    try {
      await CloudTableRegistry.registerTable(store, TABLE_SONG_COVERS, this.cloudSyncConfig());
      if (this.tables.indexOf(TABLE_SONG_COVERS) < 0) {
        this.tables.push(TABLE_SONG_COVERS);
      }
      this.coverSetupDone = true;
      Logger.info('CloudSync', 'songcovers cloud table registered');
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `register songcovers table failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  hasCoverTable(): boolean {
    return CloudTableRegistry.hasTable(this.tables, TABLE_SONG_COVERS);
  }

  /** 注册屏蔽名单表；失败只影响屏蔽同步，不回滚其他表。 */
  private async ensureBlockedStateTable(context: common.UIAbilityContext): Promise<boolean> {
    const store: relationalStore.RdbStore | undefined = this.store;
    if (store === undefined) {
      return false;
    }
    if (this.blockedSetupDone && this.tables.indexOf(TABLE_BLOCKED_STATES) >= 0) {
      return true;
    }
    try {
      await CloudTableRegistry.registerTable(store, TABLE_BLOCKED_STATES, this.cloudSyncConfig());
      if (this.tables.indexOf(TABLE_BLOCKED_STATES) < 0) {
        this.tables.push(TABLE_BLOCKED_STATES);
      }
      this.blockedSetupDone = true;
      Logger.info('CloudSync', 'blockedstates cloud table registered');
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `register blockedstates table failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  hasBlockedStateTable(): boolean {
    return CloudTableRegistry.hasTable(this.tables, TABLE_BLOCKED_STATES);
  }

  /** 注册音频表；autoSync=false，只有本应用显式调用时才同步。 */
  private async ensureSongFileTable(context: common.UIAbilityContext): Promise<boolean> {
    const store: relationalStore.RdbStore | undefined = this.store;
    if (store === undefined) {
      return false;
    }
    if (this.songFileSetupDone && this.tables.indexOf(TABLE_SONG_FILES) >= 0) {
      return true;
    }
    try {
      await CloudTableRegistry.registerTable(store, TABLE_SONG_FILES, AUDIO_SYNC_CONFIG);
      if (this.tables.indexOf(TABLE_SONG_FILES) < 0) {
        this.tables.push(TABLE_SONG_FILES);
      }
      this.songFileSetupDone = true;
      Logger.info('CloudSync', 'songfiles cloud table registered');
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `register songfiles table failed: ${err.code} ${err.message}`);
      return false;
    }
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
  markCloudSyncEnabled(context: common.UIAbilityContext, enabled: boolean): void {
    this.context = context;
    this.cloudSyncEnabled = enabled;
    this.configStore.setCloudSyncEnabled(context, enabled);
    cloudFileSyncService.setEnabled(enabled);
    AppStorage.setOrCreate('cloudSyncEnabled', enabled);
    Logger.info('CloudSync', `toggle intent: ${enabled ? 'on' : 'off'}`);
  }

  async setCloudSyncEnabled(context: common.UIAbilityContext, enabled: boolean): Promise<boolean> {
    this.context = context;
    this.markCloudSyncEnabled(context, enabled);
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
        await this.waitForSyncIdle(5000);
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
    cloudFileSyncService.start().catch(() => {
    });
    return this.phase === CloudSyncPhase.SUCCESS;
  }

  async pauseForLogout(context: common.UIAbilityContext): Promise<void> {
    const resume: boolean = this.cloudSyncEnabled;
    this.configStore.setResumeSyncOnLogin(context, resume);
    await this.setCloudSyncEnabled(context, false);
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
    this.markCloudSyncEnabled(context, true);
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
    this.configStore.setResumeSyncOnLogin(context, false);
    cloudFileSyncService.start().catch(() => {
    });
    return true;
  }

  private activeTables(): string[] {
    return this.tables.slice();
  }

  /** 记录一条待上报的歌单删除（同步关闭或未登录时调用）。 */
  queuePlaylistDelete(context: common.UIAbilityContext, id: string): void {
    if (id.length === 0 || this.pendingPlaylistDeletes.indexOf(id) >= 0) {
      return;
    }
    this.context = context;
    this.pendingPlaylistDeletes.push(id);
    this.configStore.savePendingPlaylistDeletes(context, this.pendingPlaylistDeletes);
    Logger.info('CloudSync', `playlist delete queued: ${id}`);
  }

  /**
   * 把待上报的歌单删除写入同步表（playlists + playlistmembers 行），
   * 靠 RDB 变更日志在下次同步时传播到云端。
   */
  async flushPendingPlaylistDeletes(context: common.UIAbilityContext): Promise<boolean> {
    if (this.pendingPlaylistDeletes.length === 0) {
      return true;
    }
    const ok: boolean = await this.init(context);
    const store: relationalStore.RdbStore | undefined = this.store;
    if (!ok || store === undefined) {
      return false;
    }
    const ids: string[] = this.pendingPlaylistDeletes.slice();
    try {
      await store.beginTransaction();
      for (const id of ids) {
        const playlistPredicates: relationalStore.RdbPredicates =
          new relationalStore.RdbPredicates(TABLE_PLAYLISTS);
        playlistPredicates.equalTo('id', id);
        await store.delete(playlistPredicates);
        const memberPredicates: relationalStore.RdbPredicates =
          new relationalStore.RdbPredicates(TABLE_PLAYLIST_MEMBERS);
        memberPredicates.equalTo('playlistId', id);
        await store.delete(memberPredicates);
      }
      await store.commit();
      this.pendingPlaylistDeletes = [];
      this.configStore.savePendingPlaylistDeletes(context, this.pendingPlaylistDeletes);
      Logger.info('CloudSync', `pending playlist deletes flushed: ${ids.length}`);
      return true;
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('CloudSync', 'flush playlist deletes rollback failed');
      }
      const err = error as BusinessError;
      Logger.warn('CloudSync', `flush playlist deletes failed: ${err.code} ${err.message}`);
      return false;
    }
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
      const retryDelays: number[] = [0, 800, 2000];
      for (let attempt = 0; attempt < retryDelays.length; attempt++) {
        if (retryDelays[attempt] > 0) {
          await delay(retryDelays[attempt]);
        }
        await this.runCloudSync(store, mode, selectedTables, generation);
        if (this.code !== 3) {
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
          this.syncNow(context, mode).catch(() => {
          });
        }
      }
    }
    if (generation === this.syncGeneration && this.phase === CloudSyncPhase.SUCCESS) {
      // 本次同步自身导致的 dataChange 不再触发下一轮自动拉取。
      this.suppressCloudChangeUntil = Date.now() + SYNC_CHANGE_SUPPRESS_MS;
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
          this.syncNow(context).catch(() => {
          });
        }
      }
    }
    if (generation === this.syncGeneration && this.phase === CloudSyncPhase.SUCCESS) {
      this.suppressCloudChangeUntil = Date.now() + SYNC_CHANGE_SUPPRESS_MS;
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
    this.phase = CloudSyncPhase.SYNCING;
    this.publishSyncActive();
    this.tableResults = [];
    this.total = 0;
    this.successful = 0;
    this.failed = 0;
    this.remained = 0;
    this.message = '';
    this.code = 0;
    let firstFailureCode: number = 0;
    let firstFailureMessage: string = '';
    // 单表失败不阻断后续表；保留首个失败信息用于整体状态。
    for (const table of tables) {
      if (generation !== this.syncGeneration) {
        return;
      }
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
            await Promise.race([finished, delay(5000)]);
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
        if (tableCode === 0 || tableCode === 3) {
          break;
        }
        if (attempt + 1 < maxAttempts) {
          if (table === TABLE_PLAYLISTS && tableCode === 1) {
            await this.markPlaylistsDirtyForRetry(store);
          }
          Logger.info('CloudSync', `retry table ${table} after code ${tableCode}`);
          await delay(PLAYLIST_SYNC_RETRY_DELAY_MS);
        }
      }
      if (tableCode !== 0) {
        if (firstFailureCode === 0) {
          firstFailureCode = tableCode;
          firstFailureMessage = tableMessage.length > 0 ? tableMessage : `${table}: ${tableCode}`;
        }
        Logger.warn('CloudSync', `table ${table} failed code=${tableCode}`);
        if (tableCode === 3) {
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
      AppStorage.setOrCreate('cloudLastSyncAt', this.lastSyncAt);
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
    if (rows.length === 0) {
      return;
    }
    this.context = context;
    const merged: Map<string, PlaylistMemberRow> = new Map<string, PlaylistMemberRow>();
    if (this.pendingPlaylistMembers !== undefined) {
      for (const row of this.pendingPlaylistMembers) {
        merged.set(row.id, row);
      }
    }
    for (const row of rows) {
      merged.set(row.id, row);
    }
    const pending: PlaylistMemberRow[] = [];
    merged.forEach((row: PlaylistMemberRow) => {
      pending.push(row);
    });
    this.pendingPlaylistMembers = pending;
    if (this.playlistMemberTimer !== 0) {
      clearTimeout(this.playlistMemberTimer);
    }
    this.playlistMemberTimer = setTimeout(() => {
      this.playlistMemberTimer = 0;
      const batch: PlaylistMemberRow[] | undefined = this.pendingPlaylistMembers;
      this.pendingPlaylistMembers = undefined;
      if (batch === undefined) {
        return;
      }
      this.memberCoverStore.applyPlaylistMembers(context, batch).then((changed: boolean) => {
        if (changed) {
          this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST,
            [TABLE_PLAYLIST_MEMBERS]).catch(() => {
          });
        }
      }).catch(() => {
      });
    }, SYNC_DEBOUNCE_MS);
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
    this.context = context;
    this.pendingSongMeta = rows;
    this.pendingSongMetaFull = fullUpload || this.pendingSongMetaFull;
    if (this.songMetaTimer !== 0) {
      clearTimeout(this.songMetaTimer);
    }
    this.songMetaTimer = setTimeout(() => {
      this.songMetaTimer = 0;
      const pending: SongMetaRow[] | undefined = this.pendingSongMeta;
      const full: boolean = this.pendingSongMetaFull;
      this.pendingSongMeta = undefined;
      this.pendingSongMetaFull = false;
      if (pending === undefined) {
        return;
      }
      this.songMetaStore.applySongMeta(context, pending, full).then((diff: SongMetaDiffResult) => {
        if (!diff.changed()) {
          return;
        }
        this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST, [TABLE_SONG_META]).catch(() => {
        });
      }).catch(() => {
      });
    }, SONG_META_DEBOUNCE_MS);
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
    if (rows.length === 0) {
      return;
    }
    this.context = context;
    this.pendingCoverFiles = rows;
    if (this.coverFileTimer !== 0) {
      clearTimeout(this.coverFileTimer);
    }
    this.coverFileTimer = setTimeout(() => {
      this.coverFileTimer = 0;
      const pending: CoverFileRow[] | undefined = this.pendingCoverFiles;
      this.pendingCoverFiles = undefined;
      if (pending === undefined) {
        return;
      }
      this.memberCoverStore.applyCoverUploads(context, pending).then((changed: boolean) => {
        if (changed) {
          this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST, [TABLE_SONG_COVERS]).catch(() => {
          });
        }
      }).catch(() => {
      });
    }, SONG_META_DEBOUNCE_MS);
  }



  private closeResultSet(resultSet: relationalStore.ResultSet | undefined): void {
    if (resultSet === undefined) {
      return;
    }
    try {
      resultSet.close();
    } catch (error) {
      Logger.warn('CloudSync', 'close result set failed');
    }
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

  async querySongMeta(): Promise<SongMetaRow[]> {
    return CloudQueryStore.querySongMeta(this.store);
  }

  private async waitForSyncIdle(timeoutMs: number): Promise<boolean> {
    const startedAt: number = Date.now();
    while (Date.now() - startedAt < timeoutMs) {
      if (!this.syncing && !this.pendingSync) {
        // 在 finally 中保留 pendingSync 一个启动窗口，避免刚空闲就误判完成。
        await delay(150);
        if (!this.syncing && !this.pendingSync) {
          return true;
        }
      } else {
        await delay(100);
      }
    }
    return false;
  }

  /** 先双向同步再读取；同步失败返回 undefined，避免用空数据覆盖本地。 */
  async syncAndQueryPlaylists(context: common.UIAbilityContext): Promise<Playlist[] | undefined> {
    await this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_TIME_FIRST);
    await this.waitForSyncIdle(8000);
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
        this.syncNow(context).catch(() => {
        });
        return;
      }
      this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_TIME_FIRST, tables).catch(() => {
      });
    }, SYNC_DEBOUNCE_MS);
  }

  getSnapshot(): CloudSyncSnapshot {
    const snapshot: CloudSyncSnapshot = new CloudSyncSnapshot();
    snapshot.phase = this.phase;
    snapshot.tables = this.tables.slice();
    snapshot.tableResults = this.copyTableResults();
    snapshot.total = this.total;
    snapshot.successful = this.successful;
    snapshot.failed = this.failed;
    snapshot.remained = this.remained;
    snapshot.message = this.message;
    snapshot.code = this.code;
    snapshot.lastSyncAt = this.lastSyncAt;
    return snapshot;
  }

  private copyTableResults(): CloudSyncTableResult[] {
    const results: CloudSyncTableResult[] = [];
    for (const item of this.tableResults) {
      const copy: CloudSyncTableResult = new CloudSyncTableResult();
      copy.table = item.table;
      copy.total = item.total;
      copy.successful = item.successful;
      copy.failed = item.failed;
      copy.remained = item.remained;
      results.push(copy);
    }
    return results;
  }

  /** 订阅云端变化：防抖后自动做一次云端优先同步，并通知页面合并。 */
  private subscribeCloudChanges(): void {
    const store: relationalStore.RdbStore | undefined = this.store;
    if (store === undefined || this.subscribed) {
      return;
    }
    try {
      store.on('dataChange', relationalStore.SubscribeType.SUBSCRIBE_TYPE_CLOUD,
        (changed: Array<string>) => {
          Logger.info('CloudSync', `cloud data changed: ${changed.length} table(s)`);
          if (this.syncing) {
            // 自身同步引起的变更，忽略，避免循环。
            return;
          }
          if (Date.now() < this.suppressCloudChangeUntil) {
            // 刚完成的同步会在本地写入同源数据，忽略其回声，避免振荡。
            return;
          }
          if (Date.now() - this.lastAutoPullAt < 1500) {
            return;
          }
          if (this.cloudChangeTimer !== 0) {
            return;
          }
          this.cloudChangeTimer = setTimeout(() => {
            this.cloudChangeTimer = 0;
            this.autoPullFromCloud();
          }, 600);
        });
      this.subscribed = true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `subscribe cloud change failed: ${err.code} ${err.message}`);
    }
  }

  /** 云端有变化时以云端优先模式拉取一次。 */
  private autoPullFromCloud(): void {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined || this.syncing || !this.cloudSyncEnabled) {
      return;
    }
    this.lastAutoPullAt = Date.now();
    Logger.info('CloudSync', 'auto pull from cloud');
    this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_CLOUD_FIRST).catch(() => {
    });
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
      const result: CloudSyncTableResult = new CloudSyncTableResult();
      result.table = tableName;
      result.total = tableTotal;
      result.successful = tableSuccessful;
      result.failed = tableFailed;
      result.remained = tableRemained;
      // 逐表同步时保留其他表的结果，替换当前表的统计。
      let replaced: boolean = false;
      for (let i = 0; i < this.tableResults.length; i++) {
        if (this.tableResults[i].table === tableName) {
          this.tableResults[i] = result;
          replaced = true;
          break;
        }
      }
      if (!replaced) {
        this.tableResults.push(result);
      }
    }
    let total: number = 0;
    let successful: number = 0;
    let failed: number = 0;
    let remained: number = 0;
    for (const result of this.tableResults) {
      total += result.total;
      successful += result.successful;
      failed += result.failed;
      remained += result.remained;
    }
    this.total = total;
    this.successful = successful;
    this.failed = failed;
    this.remained = remained;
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
    this.phase = CloudSyncPhase.SYNCING;
    this.publishSyncActive();
  }
}

/** 全局单例快捷入口。 */
export const cloudSyncService: CloudSyncService = CloudSyncService.getInstance();
