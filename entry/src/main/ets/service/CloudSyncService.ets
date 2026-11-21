import { common } from '@kit.AbilityKit';
import { preferences, relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { delay } from '../common/Delay';
import { nightSeaDatabase } from './NightSeaDatabase';
import { CloudSyncPhase, CloudSyncSnapshot, CloudSyncTableResult } from '../model/CloudSyncState';
import { Playlist } from '../model/Playlist';

const SYNC_PREFS_NAME: string = 'cloud_sync';
const KEY_LAST_SYNC_AT: string = 'lastSyncAt';
const KEY_PLAYLIST_TABLE_VERSION: string = 'playlistTableVersion';
const PLAYLIST_TABLE_VERSION: number = 1;
const TABLE_PLAYLISTS: string = 'playlists';
const CREATE_PLAYLISTS_SQL: string =
  'CREATE TABLE IF NOT EXISTS playlists (' +
    'id TEXT PRIMARY KEY, name TEXT, createdAt INTEGER, updatedAt INTEGER)';
const SYNC_DEBOUNCE_MS: number = 300;
/** 同步成功后抑制自身引起的云端变更通知，避免“拉取→再同步”振荡。 */
const SYNC_CHANGE_SUPPRESS_MS: number = 3000;

/**
 * 云同步表配置：
 * - 端云同步只支持 SINGLE_VERSION（单版本表）。
 * - autoSync 允许系统在账号登录/网络恢复等时机自动触发同步。
 * - 附件（Asset 列）异步下载，避免阻塞同步主流程。
 */
const CLOUD_SYNC_CONFIG: relationalStore.DistributedConfig = {
  autoSync: true,
  asyncDownloadAsset: true,
  enableCloud: true,
  tableType: relationalStore.DistributedTableType.SINGLE_VERSION
};

/**
 * 华为云空间端云同步服务（RDB 结构化数据）。
 *
 * 当前同步 playlists 表的歌单列表元数据；库为 nightsea.db，惰性初始化。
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
  total: number = 0;
  successful: number = 0;
  failed: number = 0;
  remained: number = 0;
  message: string = '';
  code: number = 0;
  lastSyncAt: number = 0;

  private store: relationalStore.RdbStore | undefined = undefined;
  private initializing: Promise<boolean> | undefined = undefined;
  private subscribed: boolean = false;
  private prefs: preferences.Preferences | undefined = undefined;
  private context: common.UIAbilityContext | undefined = undefined;
  private playlistSetupDone: boolean = false;
  private pendingSync: boolean = false;
  private syncTimer: number = 0;
  private syncFinished: Promise<void> | undefined = undefined;
  private syncFinishedResolve: (() => void) | undefined = undefined;
  private syncListener: (() => void) | undefined = undefined;
  private cloudChangeTimer: number = 0;
  private lastAutoPullAt: number = 0;
  private suppressCloudChangeUntil: number = 0;

  /** 注册同步完成监听（单例全局，供播放器 ViewModel 合并云端数据）。 */
  setSyncListener(listener: (() => void) | undefined): void {
    this.syncListener = listener;
  }

  /** 只读取上次同步时间等缓存状态，不打开同步库。 */
  loadCachedState(context: common.UIAbilityContext): void {
    this.context = context;
    const prefs: preferences.Preferences = this.ensurePrefs(context);
    try {
      this.lastSyncAt = prefs.getSync(KEY_LAST_SYNC_AT, 0) as number;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `load cached state failed: ${err.code} ${err.message}`);
    }
  }

  hasTables(): boolean {
    return this.tables.length > 0;
  }

  private ensurePrefs(context: common.UIAbilityContext): preferences.Preferences {
    const cached: preferences.Preferences | undefined = this.prefs;
    if (cached !== undefined) {
      return cached;
    }
    const options: preferences.Options = { name: SYNC_PREFS_NAME };
    this.prefs = preferences.getPreferencesSync(context, options);
    return this.prefs;
  }

  private persistLastSyncAt(): void {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined) {
      return;
    }
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      prefs.putSync(KEY_LAST_SYNC_AT, this.lastSyncAt);
      prefs.flush().catch((error: BusinessError) => {
        Logger.warn('CloudSync', `flush last sync time failed: ${error.message}`);
      });
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `save last sync time failed: ${err.code} ${err.message}`);
    }
  }

  /** 惰性打开同步库；重复调用复用同一实例。 */
  async init(context: common.UIAbilityContext): Promise<boolean> {
    this.context = context;
    if (this.store !== undefined) {
      return true;
    }
    if (this.initializing !== undefined) {
      return this.initializing;
    }
    this.initializing = this.openStore(context);
    const ok: boolean = await this.initializing;
    this.initializing = undefined;
    if (ok) {
      await this.ensurePlaylistSetup(context);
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
    const prefs: preferences.Preferences = this.ensurePrefs(context);
    let tableVersion: number = 0;
    try {
      tableVersion = prefs.getSync(KEY_PLAYLIST_TABLE_VERSION, 0) as number;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `read playlist table version failed: ${err.code} ${err.message}`);
    }
    if (tableVersion < PLAYLIST_TABLE_VERSION) {
      try {
        await store.executeSql('DROP TABLE IF EXISTS playlists');
      } catch (error) {
        const err = error as BusinessError;
        Logger.warn('CloudSync', `drop legacy playlists table failed: ${err.code} ${err.message}`);
      }
    }
    try {
      await store.executeSql(CREATE_PLAYLISTS_SQL);
      Logger.info('CloudSync', 'playlists table ready');
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `create playlists table failed: ${err.code} ${err.message}`);
      return;
    }
    if (tableVersion < PLAYLIST_TABLE_VERSION) {
      try {
        prefs.putSync(KEY_PLAYLIST_TABLE_VERSION, PLAYLIST_TABLE_VERSION);
        prefs.flush().catch((error: BusinessError) => {
          Logger.warn('CloudSync', `flush playlist table version failed: ${error.message}`);
        });
      } catch (error) {
        const err = error as BusinessError;
        Logger.warn('CloudSync', `save playlist table version failed: ${err.code} ${err.message}`);
      }
    }
    try {
      await store.setDistributedTables([TABLE_PLAYLISTS], relationalStore.DistributedType.DISTRIBUTED_CLOUD,
        CLOUD_SYNC_CONFIG);
      this.tables = [TABLE_PLAYLISTS];
      this.subscribeCloudChanges();
      this.phase = CloudSyncPhase.IDLE;
      Logger.info('CloudSync', 'playlists cloud table registered');
    } catch (error) {
      const err = error as BusinessError;
      this.message = `register playlists failed: ${err.code}`;
      Logger.warn('CloudSync', `register playlists failed: ${err.code} ${err.message}`);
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
      await store.setDistributedTables(tables, relationalStore.DistributedType.DISTRIBUTED_CLOUD,
        CLOUD_SYNC_CONFIG);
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

  /** 手动触发端云同步；默认按最新修改时间双向同步。 */
  async syncNow(context: common.UIAbilityContext,
    mode: relationalStore.SyncMode = relationalStore.SyncMode.SYNC_MODE_TIME_FIRST): Promise<void> {
    const ok: boolean = await this.init(context);
    const store: relationalStore.RdbStore | undefined = this.store;
    if (!ok || store === undefined) {
      return;
    }
    if (this.tables.length === 0) {
      this.phase = CloudSyncPhase.NO_TABLES;
      return;
    }
    if (this.syncing) {
      this.pendingSync = true;
      return;
    }
    this.syncing = true;
    try {
      // 云同步开关/云端配置在启动后可能有短暂生效延迟，CLOUD_DISABLED(3) 时短暂重试。
      const retryDelays: number[] = [0, 800, 2000];
      for (let attempt = 0; attempt < retryDelays.length; attempt++) {
        if (retryDelays[attempt] > 0) {
          await delay(retryDelays[attempt]);
        }
        await this.runCloudSync(store, mode);
        if (this.code !== 3) {
          break;
        }
        Logger.info('CloudSync', `cloud disabled, retry ${attempt + 1}`);
      }
    } finally {
      this.syncing = false;
      if (this.pendingSync) {
        this.pendingSync = false;
        this.syncNow(context, mode).catch(() => {
        });
      }
    }
    if (this.phase === CloudSyncPhase.SUCCESS) {
      // 本次同步自身导致的 dataChange 不再触发下一轮自动拉取。
      this.suppressCloudChangeUntil = Date.now() + SYNC_CHANGE_SUPPRESS_MS;
      this.notifySyncListener();
    }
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

  private async runCloudSync(store: relationalStore.RdbStore,
    mode: relationalStore.SyncMode): Promise<void> {
    this.phase = CloudSyncPhase.SYNCING;
    this.tableResults = [];
    this.total = 0;
    this.successful = 0;
    this.failed = 0;
    this.remained = 0;
    this.message = '';
    this.code = 0;
    this.syncFinishedResolve = undefined;
    this.syncFinished = new Promise<void>((resolve: () => void) => {
      this.syncFinishedResolve = resolve;
    });
    try {
      await store.cloudSync(mode, this.tables,
        (details: relationalStore.ProgressDetails) => {
          this.handleProgress(details);
        });
      // cloudSync 的 Promise 可能早于 SYNC_FINISH 回调返回，等待完成回调（最长 5 秒）。
      const finished: Promise<void> | undefined = this.syncFinished;
      if (finished !== undefined) {
        await Promise.race([finished, delay(5000)]);
      }
    } catch (error) {
      const err = error as BusinessError;
      this.phase = CloudSyncPhase.FAILED;
      this.code = err.code;
      this.message = `cloud sync failed: ${err.code}`;
      Logger.warn('CloudSync', `cloud sync failed: ${err.code} ${err.message}`);
    } finally {
      this.syncFinished = undefined;
      this.syncFinishedResolve = undefined;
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
    }
  }

  /** 写入/更新歌单行到本地同步表，并触发防抖上云。 */
  async upsertPlaylists(context: common.UIAbilityContext, playlists: Playlist[]): Promise<boolean> {
    if (playlists.length === 0) {
      return true;
    }
    const ok: boolean = await this.init(context);
    const store: relationalStore.RdbStore | undefined = this.store;
    if (!ok || store === undefined) {
      return false;
    }
    try {
      for (const playlist of playlists) {
        const values: relationalStore.ValuesBucket = {
          'id': playlist.id,
          'name': playlist.name,
          'createdAt': playlist.createdAt,
          'updatedAt': playlist.updatedAt
        };
        await store.insert(TABLE_PLAYLISTS, values, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      }
      Logger.info('CloudSync', `playlists upserted: ${playlists.length}`);
      this.scheduleSync(context);
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `upsert playlists failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  /** 删除本地同步表中的歌单行，并触发防抖上云。 */
  async deletePlaylistRow(context: common.UIAbilityContext, id: string): Promise<boolean> {
    if (id.length === 0) {
      return false;
    }
    const ok: boolean = await this.init(context);
    const store: relationalStore.RdbStore | undefined = this.store;
    if (!ok || store === undefined) {
      return false;
    }
    try {
      const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_PLAYLISTS);
      predicates.equalTo('id', id);
      await store.delete(predicates);
      Logger.info('CloudSync', 'playlist row deleted');
      this.scheduleSync(context);
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `delete playlist row failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  /** 读取本地同步表（云端同步完成后即为最新合并结果）。 */
  async queryPlaylists(): Promise<Playlist[]> {
    const store: relationalStore.RdbStore | undefined = this.store;
    const result: Playlist[] = [];
    if (store === undefined) {
      return result;
    }
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_PLAYLISTS);
    predicates.orderByDesc('updatedAt');
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = await store.query(predicates, ['id', 'name', 'createdAt', 'updatedAt']);
      const idIndex: number = resultSet.getColumnIndex('id');
      const nameIndex: number = resultSet.getColumnIndex('name');
      const createdIndex: number = resultSet.getColumnIndex('createdAt');
      const updatedIndex: number = resultSet.getColumnIndex('updatedAt');
      while (resultSet.goToNextRow()) {
        const item: Playlist = new Playlist();
        item.id = resultSet.getString(idIndex);
        item.name = resultSet.getString(nameIndex);
        item.createdAt = resultSet.getLong(createdIndex);
        item.updatedAt = resultSet.getLong(updatedIndex);
        result.push(item);
      }
      return result;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `query playlists failed: ${err.code} ${err.message}`);
      return result;
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) {
          const err = error as BusinessError;
          Logger.warn('CloudSync', `close result set failed: ${err.code} ${err.message}`);
        }
      }
    }
  }

  /** 先双向同步再读取；同步失败返回 undefined，避免用旧/空数据覆盖本地。 */
  async syncAndQueryPlaylists(context: common.UIAbilityContext): Promise<Playlist[] | undefined> {
    await this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_TIME_FIRST);
    if (this.syncing || this.phase !== CloudSyncPhase.SUCCESS) {
      return undefined;
    }
    return this.queryPlaylists();
  }

  /** 合并短时间内的多次改动，避免并发 cloudSync。 */
  private scheduleSync(context: common.UIAbilityContext): void {
    this.context = context;
    if (this.syncTimer !== 0) {
      return;
    }
    this.syncTimer = setTimeout(() => {
      this.syncTimer = 0;
      this.syncNow(context).catch(() => {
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
    if (context === undefined || this.syncing) {
      return;
    }
    this.lastAutoPullAt = Date.now();
    Logger.info('CloudSync', 'auto pull from cloud');
    this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_CLOUD_FIRST).catch(() => {
    });
  }

  private handleProgress(details: relationalStore.ProgressDetails): void {
    let total: number = 0;
    let successful: number = 0;
    let failed: number = 0;
    let remained: number = 0;
    const results: CloudSyncTableResult[] = [];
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
      total += tableTotal;
      successful += tableSuccessful;
      failed += tableFailed;
      remained += tableRemained;
      const result: CloudSyncTableResult = new CloudSyncTableResult();
      result.table = tableName;
      result.total = tableTotal;
      result.successful = tableSuccessful;
      result.failed = tableFailed;
      result.remained = tableRemained;
      results.push(result);
    }
    this.tableResults = results;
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
      if (details.code === relationalStore.ProgressCode.SUCCESS) {
        this.lastSyncAt = Date.now();
        this.persistLastSyncAt();
        this.phase = CloudSyncPhase.SUCCESS;
        Logger.info('CloudSync', `cloud sync finished: ${successful}/${total}`);
      } else {
        this.phase = CloudSyncPhase.FAILED;
        this.message = `sync code ${details.code}`;
        Logger.warn('CloudSync',
          `cloud sync finished with code ${details.code}, message=${details.message ?? ''}, ` +
            `tables=${tableNames.join(',')}`);
      }
      return;
    }
    this.phase = CloudSyncPhase.SYNCING;
  }
}

/** 全局单例快捷入口。 */
export const cloudSyncService: CloudSyncService = CloudSyncService.getInstance();
