import { common } from '@kit.AbilityKit';
import { preferences, relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { delay } from '../common/Delay';
import { nightSeaDatabase } from './NightSeaDatabase';
import { CloudSyncPhase, CloudSyncSnapshot, CloudSyncTableResult } from '../model/CloudSyncState';
import { Playlist } from '../model/Playlist';
import { SongMetaRow } from '../model/SongMetaRow';
import { SongFileRow } from '../model/SongFileRow';

const SYNC_PREFS_NAME: string = 'cloud_sync';
const KEY_LAST_SYNC_AT: string = 'lastSyncAt';
const KEY_PLAYLIST_TABLE_VERSION: string = 'playlistTableVersion';
const KEY_SONG_META_OWNED: string = 'songMetaOwnedKeys';
const KEY_AUDIO_FILE_SYNC: string = 'audioFileSyncEnabled';
const PLAYLIST_TABLE_VERSION: number = 1;
const TABLE_PLAYLISTS: string = 'playlists';
const TABLE_SONG_META: string = 'songmeta';
const TABLE_SONG_FILES: string = 'songfiles';
const CREATE_PLAYLISTS_SQL: string =
  'CREATE TABLE IF NOT EXISTS playlists (' +
    'id TEXT PRIMARY KEY, name TEXT, createdAt INTEGER, updatedAt INTEGER)';
const CREATE_SONG_META_SQL: string =
  'CREATE TABLE IF NOT EXISTS songmeta (' +
    'songKey TEXT PRIMARY KEY, title TEXT, artist TEXT, album TEXT, durationSec INTEGER, ' +
    'sizeBytes INTEGER, playCount INTEGER, contentHash TEXT, folder TEXT, ' +
    'updatedAt INTEGER, cover ASSET)';
const CREATE_SONG_FILES_SQL: string =
  'CREATE TABLE IF NOT EXISTS songfiles (' +
    'songKey TEXT PRIMARY KEY, cloudPath TEXT, fileName TEXT, sizeBytes INTEGER, updatedAt INTEGER)';
const SYNC_DEBOUNCE_MS: number = 300;
/** 歌曲元数据全量上传防抖，合并播放计数等高频变化。 */
const SONG_META_DEBOUNCE_MS: number = 5000;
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

/** 音频表只在用户手动开启，且不参与后台自动同步；同步时等待 Asset 下载完成。 */
const AUDIO_SYNC_CONFIG: relationalStore.DistributedConfig = {
  autoSync: false,
  asyncDownloadAsset: false,
  enableCloud: true,
  tableType: relationalStore.DistributedTableType.SINGLE_VERSION,
  assetDownloadOnDemand: false
};

/**
 * 华为云空间端云同步服务（RDB 结构化数据）。
 *
 * 当前同步 playlists 表的歌单列表元数据；库为 nightsea.db，惰性初始化。
 */
class SongMetaDiffResult {
  inserted: number = 0;
  updated: number = 0;
  deleted: number = 0;

  changed(): boolean {
    return this.inserted > 0 || this.updated > 0 || this.deleted > 0;
  }
}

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
  private songFileSetupDone: boolean = false;
  private pendingSync: boolean = false;
  private syncTimer: number = 0;
  private songMetaTimer: number = 0;
  private pendingSongMeta: SongMetaRow[] | undefined = undefined;
  private pendingSongMetaFull: boolean = false;
  private pendingSongFiles: SongFileRow[] | undefined = undefined;
  private pendingSongFilesForce: boolean = false;
  private songFileTimer: number = 0;
  /** 用户是否手动开启音频文件同步。 */
  audioFileSyncEnabled: boolean = false;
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
      this.audioFileSyncEnabled = (prefs.getSync(KEY_AUDIO_FILE_SYNC, 0) as number) === 1;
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
      await store.executeSql(CREATE_SONG_META_SQL);
      await store.executeSql(CREATE_SONG_FILES_SQL);
      Logger.info('CloudSync', 'playlists/songmeta/songfiles tables ready');
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `create sync tables failed: ${err.code} ${err.message}`);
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
      const cloudTables: string[] = [TABLE_PLAYLISTS, TABLE_SONG_META];
      await store.setDistributedTables(cloudTables, relationalStore.DistributedType.DISTRIBUTED_CLOUD,
        CLOUD_SYNC_CONFIG);
      this.tables = cloudTables;
      this.subscribeCloudChanges();
      this.phase = CloudSyncPhase.IDLE;
      Logger.info('CloudSync', 'playlists/songmeta cloud tables registered');
      if (this.readAudioFileSyncEnabled(prefs)) {
        this.audioFileSyncEnabled = true;
        await this.ensureSongFileTable(context);
      }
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

  private readAudioFileSyncEnabled(prefs: preferences.Preferences): boolean {
    try {
      return (prefs.getSync(KEY_AUDIO_FILE_SYNC, 0) as number) === 1;
    } catch (error) {
      return false;
    }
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
      await store.setDistributedTables([TABLE_SONG_FILES], relationalStore.DistributedType.DISTRIBUTED_CLOUD,
        AUDIO_SYNC_CONFIG);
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

  /** 手动开启/关闭音频文件同步；关闭后不再注册或同步该表。 */
  async setAudioFileSyncEnabled(context: common.UIAbilityContext, enabled: boolean): Promise<boolean> {
    this.audioFileSyncEnabled = enabled;
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      prefs.putSync(KEY_AUDIO_FILE_SYNC, enabled ? 1 : 0);
      prefs.flush().catch((error: BusinessError) => {
        Logger.warn('CloudSync', `flush audio sync flag failed: ${error.message}`);
      });
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `save audio sync flag failed: ${err.code} ${err.message}`);
    }
    if (!enabled) {
      return true;
    }
    const ok: boolean = await this.init(context);
    if (!ok) {
      this.audioFileSyncEnabled = false;
      this.persistAudioFileSyncEnabled(context, false);
      return false;
    }
    const registered: boolean = await this.ensureSongFileTable(context);
    if (!registered) {
      this.audioFileSyncEnabled = false;
      this.persistAudioFileSyncEnabled(context, false);
    }
    return registered;
  }

  private persistAudioFileSyncEnabled(context: common.UIAbilityContext, enabled: boolean): void {
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      prefs.putSync(KEY_AUDIO_FILE_SYNC, enabled ? 1 : 0);
      prefs.flush().catch((error: BusinessError) => {
        Logger.warn('CloudSync', `flush audio sync flag failed: ${error.message}`);
      });
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `save audio sync flag failed: ${err.code} ${err.message}`);
    }
  }

  /** 当前实际参与同步的表；音频未开启时排除 songfiles。 */
  private activeTables(): string[] {
    const tables: string[] = [];
    for (const table of this.tables) {
      if (table === TABLE_SONG_FILES && !this.audioFileSyncEnabled) {
        continue;
      }
      tables.push(table);
    }
    return tables;
  }

  /** 手动触发端云同步；默认按最新修改时间双向同步。 */
  async syncNow(context: common.UIAbilityContext,
    mode: relationalStore.SyncMode = relationalStore.SyncMode.SYNC_MODE_TIME_FIRST): Promise<void> {
    const ok: boolean = await this.init(context);
    const store: relationalStore.RdbStore | undefined = this.store;
    if (!ok || store === undefined) {
      return;
    }
    if (this.activeTables().length === 0) {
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
    const tables: string[] = this.activeTables();
    // 逐表同步：单张表配置异常时不影响其他表（例如 songmeta 未在 AGC 配置时歌单仍可同步）。
    for (const table of tables) {
      this.syncFinishedResolve = undefined;
      this.syncFinished = new Promise<void>((resolve: () => void) => {
        this.syncFinishedResolve = resolve;
      });
      try {
        await store.cloudSync(mode, [table],
          (details: relationalStore.ProgressDetails) => {
            this.handleProgress(details);
          });
        // cloudSync 的 Promise 可能早于 SYNC_FINISH 回调返回，等待完成回调（最长 5 秒）。
        const finished: Promise<void> | undefined = this.syncFinished;
        if (finished !== undefined) {
          await Promise.race([finished, delay(5000)]);
        }
        if (this.code !== 0) {
          Logger.warn('CloudSync', `table ${table} failed code=${this.code}`);
          break;
        }
        Logger.info('CloudSync', `table ${table} synced`);
      } catch (error) {
        const err = error as BusinessError;
        this.phase = CloudSyncPhase.FAILED;
        this.code = err.code;
        this.message = `${table}: ${err.code}`;
        Logger.warn('CloudSync', `table ${table} sync failed: ${err.code} ${err.message}`);
        break;
      } finally {
        this.syncFinished = undefined;
        this.syncFinishedResolve = undefined;
      }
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

  /** 5 秒防抖收集歌曲元数据；fullUpload 为 true 时强制覆盖上传全部本地行。 */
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
      this.applySongMeta(context, pending, full).then((diff: SongMetaDiffResult) => {
        if (!diff.changed()) {
          return;
        }
        this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST).catch(() => {
        });
      }).catch(() => {
      });
    }, SONG_META_DEBOUNCE_MS);
  }

  /**
   * 写入 songmeta：增量模式只提交变化行并删除本设备不再拥有的行；
   * 全量模式（账号登录时）覆盖写入全部本地行，不删除其他设备的数据。
   */
  private async applySongMeta(context: common.UIAbilityContext,
    rows: SongMetaRow[], fullUpload: boolean = false): Promise<SongMetaDiffResult> {
    const diff: SongMetaDiffResult = new SongMetaDiffResult();
    const ok: boolean = await this.init(context);
    const store: relationalStore.RdbStore | undefined = this.store;
    if (!ok || store === undefined) {
      return diff;
    }
    const existing: Map<string, string> = new Map<string, string>();
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync(
        'SELECT songKey,title,artist,album,durationSec,sizeBytes,playCount,contentHash,folder,' +
          'updatedAt,cover FROM songmeta');
      const keyIndex: number = resultSet.getColumnIndex('songKey');
      const titleIndex: number = resultSet.getColumnIndex('title');
      const artistIndex: number = resultSet.getColumnIndex('artist');
      const albumIndex: number = resultSet.getColumnIndex('album');
      const durationIndex: number = resultSet.getColumnIndex('durationSec');
      const sizeIndex: number = resultSet.getColumnIndex('sizeBytes');
      const countIndex: number = resultSet.getColumnIndex('playCount');
      const hashIndex: number = resultSet.getColumnIndex('contentHash');
      const folderIndex: number = resultSet.getColumnIndex('folder');
      const updatedIndex: number = resultSet.getColumnIndex('updatedAt');
      const coverIndex: number = resultSet.getColumnIndex('cover');
      while (resultSet.goToNextRow()) {
        const key: string = resultSet.getString(keyIndex);
        if (key.length === 0) {
          continue;
        }
        const coverAsset: relationalStore.Asset | undefined =
          resultSet.isColumnNull(coverIndex) ? undefined : resultSet.getAsset(coverIndex);
        existing.set(key, this.songMetaSignature(
          resultSet.getString(titleIndex),
          resultSet.getString(artistIndex),
          resultSet.getString(albumIndex),
          resultSet.getLong(durationIndex),
          resultSet.getLong(sizeIndex),
          resultSet.getLong(countIndex),
          resultSet.getString(hashIndex),
          resultSet.getString(folderIndex),
          resultSet.getLong(updatedIndex),
          this.assetSignature(coverAsset)));
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `read songmeta failed: ${err.code} ${err.message}`);
      return diff;
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) {
          Logger.warn('CloudSync', 'close songmeta result set failed');
        }
      }
    }
    const desired: Map<string, SongMetaRow> = new Map<string, SongMetaRow>();
    for (const row of rows) {
      if (row.songKey.length > 0) {
        desired.set(row.songKey, row);
      }
    }
    const toInsert: SongMetaRow[] = [];
    const toUpdate: SongMetaRow[] = [];
    const toDelete: string[] = [];
    if (fullUpload) {
      desired.forEach((row: SongMetaRow, key: string) => {
        toUpdate.push(row);
      });
    } else {
      desired.forEach((row: SongMetaRow, key: string) => {
        const old: string | undefined = existing.get(key);
        if (old === undefined) {
          toInsert.push(row);
        } else if (old !== this.songMetaSignatureOf(row)) {
          toUpdate.push(row);
        }
      });
      const owned: Set<string> = this.loadOwnedSongKeys(context);
      existing.forEach((signature: string, key: string) => {
        if (!desired.has(key) && owned.has(key)) {
          toDelete.push(key);
        }
      });
    }
    if (toInsert.length === 0 && toUpdate.length === 0 && toDelete.length === 0) {
      Logger.info('CloudSync', 'songmeta diff: no changes');
      return diff;
    }
    try {
      store.beginTransaction();
      if (toDelete.length > 0) {
        const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_SONG_META);
        predicates.in('songKey', toDelete);
        store.deleteSync(predicates);
      }
      if (toInsert.length > 0) {
        const valuesList: relationalStore.ValuesBucket[] = [];
        for (const row of toInsert) {
          valuesList.push(this.songMetaValues(row));
        }
        store.batchInsertSync(TABLE_SONG_META, valuesList);
      }
      for (const row of toUpdate) {
        store.insertSync(TABLE_SONG_META, this.songMetaValues(row),
          relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      }
      store.commit();
      diff.inserted = toInsert.length;
      diff.updated = toUpdate.length;
      diff.deleted = toDelete.length;
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('CloudSync', 'songmeta rollback failed');
      }
      const err = error as BusinessError;
      Logger.warn('CloudSync', `apply songmeta failed: ${err.code} ${err.message}`);
      return new SongMetaDiffResult();
    }
    const ownedKeys: Set<string> = new Set<string>();
    desired.forEach((row: SongMetaRow, key: string) => {
      ownedKeys.add(key);
    });
    this.saveOwnedSongKeys(context, ownedKeys);
    if (fullUpload) {
      Logger.info('CloudSync', `songmeta full upload rows=${diff.updated}`);
    } else {
      Logger.info('CloudSync',
        `songmeta diff inserted=${diff.inserted} updated=${diff.updated} deleted=${diff.deleted}`);
    }
    return diff;
  }

  /** 用户删除歌曲时移除对应云端音频行，避免下次同步把它重新还原。 */
  async deleteSongFiles(context: common.UIAbilityContext, songKeys: string[]): Promise<void> {
    if (!this.audioFileSyncEnabled || songKeys.length === 0) {
      return;
    }
    const ok: boolean = await this.init(context);
    const store: relationalStore.RdbStore | undefined = this.store;
    if (!ok || store === undefined) {
      return;
    }
    try {
      const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_SONG_FILES);
      predicates.in('songKey', songKeys);
      await store.delete(predicates);
      Logger.info('CloudSync', `songfiles rows deleted: ${songKeys.length}`);
      this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST).catch(() => {
      });
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `delete songfiles rows failed: ${err.code} ${err.message}`);
    }
  }

  /** 立即写入音频行（手动开启同步时使用），返回是否发生变化。 */
  async uploadSongFilesNow(context: common.UIAbilityContext, rows: SongFileRow[],
    force: boolean = false): Promise<boolean> {
    if (!this.audioFileSyncEnabled) {
      return false;
    }
    return this.applySongFiles(context, rows, force);
  }

  /** 5 秒防抖收集音频行；关闭音频同步时不执行任何操作。 */
  queueSongFileUpload(context: common.UIAbilityContext, rows: SongFileRow[],
    force: boolean = false): void {
    if (!this.audioFileSyncEnabled || rows.length === 0) {
      return;
    }
    this.context = context;
    this.pendingSongFiles = rows;
    this.pendingSongFilesForce = force || this.pendingSongFilesForce;
    if (this.songFileTimer !== 0) {
      clearTimeout(this.songFileTimer);
    }
    this.songFileTimer = setTimeout(() => {
      this.songFileTimer = 0;
      const pending: SongFileRow[] | undefined = this.pendingSongFiles;
      const forceUpload: boolean = this.pendingSongFilesForce;
      this.pendingSongFiles = undefined;
      this.pendingSongFilesForce = false;
      if (pending === undefined || !this.audioFileSyncEnabled) {
        return;
      }
      this.applySongFiles(context, pending, forceUpload).then((changed: boolean) => {
        if (!changed) {
          return;
        }
        this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST).catch(() => {
        });
      }).catch(() => {
      });
    }, SONG_META_DEBOUNCE_MS);
  }

  /** 只插入/更新音频行，不删除云端音频，避免多设备互相清空文件。 */
  private async applySongFiles(context: common.UIAbilityContext, rows: SongFileRow[],
    force: boolean = false): Promise<boolean> {
    const ok: boolean = await this.init(context);
    const store: relationalStore.RdbStore | undefined = this.store;
    if (!ok || store === undefined) {
      return false;
    }
    const desired: Map<string, SongFileRow> = new Map<string, SongFileRow>();
    for (const row of rows) {
      if (row.songKey.length > 0 && row.cloudPath.length > 0) {
        desired.set(row.songKey, row);
      }
    }
    if (desired.size === 0) {
      return false;
    }
    const existing: Map<string, string> = new Map<string, string>();
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync('SELECT songKey,fileName,sizeBytes,cloudPath FROM songfiles');
      const keyIndex: number = resultSet.getColumnIndex('songKey');
      const nameIndex: number = resultSet.getColumnIndex('fileName');
      const sizeIndex: number = resultSet.getColumnIndex('sizeBytes');
      const cloudIndex: number = resultSet.getColumnIndex('cloudPath');
      while (resultSet.goToNextRow()) {
        const key: string = resultSet.getString(keyIndex);
        if (key.length === 0) {
          continue;
        }
        existing.set(key, this.songFileSignature(resultSet.getString(nameIndex),
          resultSet.getLong(sizeIndex), resultSet.getString(cloudIndex)));
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `read songfiles failed: ${err.code} ${err.message}`);
      return false;
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) {
          Logger.warn('CloudSync', 'close songfiles result set failed');
        }
      }
    }
    const toInsert: SongFileRow[] = [];
    const toUpdate: SongFileRow[] = [];
    if (force) {
      desired.forEach((row: SongFileRow, key: string) => {
        toUpdate.push(row);
      });
    } else {
      desired.forEach((row: SongFileRow, key: string) => {
        const old: string | undefined = existing.get(key);
        if (old === undefined) {
          toInsert.push(row);
        } else if (old !== this.songFileSignature(row.fileName, row.sizeBytes, row.cloudPath)) {
          toUpdate.push(row);
        }
      });
    }
    if (toInsert.length === 0 && toUpdate.length === 0) {
      Logger.info('CloudSync', 'songfiles diff: no changes');
      return false;
    }
    try {
      store.beginTransaction();
      if (toInsert.length > 0) {
        const valuesList: relationalStore.ValuesBucket[] = [];
        for (const row of toInsert) {
          valuesList.push(this.songFileValues(row));
        }
        store.batchInsertSync(TABLE_SONG_FILES, valuesList);
      }
      for (const row of toUpdate) {
        store.insertSync(TABLE_SONG_FILES, this.songFileValues(row),
          relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      }
      store.commit();
      Logger.info('CloudSync',
        `songfiles uploaded inserted=${toInsert.length} updated=${toUpdate.length}`);
      return true;
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('CloudSync', 'songfiles rollback failed');
      }
      const err = error as BusinessError;
      Logger.warn('CloudSync', `apply songfiles failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  private songFileValues(row: SongFileRow): relationalStore.ValuesBucket {
    const values: relationalStore.ValuesBucket = {
      'songKey': row.songKey,
      'cloudPath': row.cloudPath,
      'fileName': row.fileName,
      'sizeBytes': row.sizeBytes,
      'updatedAt': row.updatedAt
    };
    return values;
  }

  private songFileSignature(fileName: string, sizeBytes: number, cloudPath: string): string {
    // 音频内容是否变化主要由文件名（songKey 派生）和大小判断；
    // updatedAt 不参与比较，避免不同设备还原后的时间戳差异导致重复上传。
    return ['v9', fileName, `${sizeBytes}`, cloudPath].join('\u0001');
  }

  private loadOwnedSongKeys(context: common.UIAbilityContext): Set<string> {
    const keys: Set<string> = new Set<string>();
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      const raw: string = prefs.getSync(KEY_SONG_META_OWNED, '') as string;
      if (raw.length === 0) {
        return keys;
      }
      const parts: string[] = raw.split('\u001F');
      for (let i = 0; i < parts.length; i++) {
        if (parts[i].length > 0) {
          keys.add(parts[i]);
        }
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `load owned songmeta keys failed: ${err.code} ${err.message}`);
    }
    return keys;
  }

  private saveOwnedSongKeys(context: common.UIAbilityContext, keys: Set<string>): void {
    try {
      const parts: string[] = [];
      keys.forEach((key: string) => {
        parts.push(key);
      });
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      prefs.putSync(KEY_SONG_META_OWNED, parts.join('\u001F'));
      prefs.flush().catch((error: BusinessError) => {
        Logger.warn('CloudSync', `flush owned songmeta keys failed: ${error.message}`);
      });
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `save owned songmeta keys failed: ${err.code} ${err.message}`);
    }
  }

  private songMetaValues(row: SongMetaRow): relationalStore.ValuesBucket {
    const values: relationalStore.ValuesBucket = {
      'songKey': row.songKey,
      'title': row.title,
      'artist': row.artist,
      'album': row.album,
      'durationSec': row.durationSec,
      'sizeBytes': row.sizeBytes,
      'playCount': row.playCount,
      'contentHash': row.contentHash,
      'folder': row.folder,
      'updatedAt': row.updatedAt,
      'cover': row.cover === undefined ? null : row.cover
    };
    return values;
  }

  private songMetaSignatureOf(row: SongMetaRow): string {
    return this.songMetaSignature(row.title, row.artist, row.album, row.durationSec,
      row.sizeBytes, row.playCount, row.contentHash, row.folder, row.updatedAt,
      this.assetSignature(row.cover));
  }

  private songMetaSignature(title: string, artist: string, album: string, durationSec: number,
    sizeBytes: number, playCount: number, contentHash: string, folder: string, updatedAt: number,
    coverKey: string): string {
    return [title, artist, album, `${durationSec}`, `${sizeBytes}`, `${playCount}`,
      contentHash, folder, `${updatedAt}`, coverKey].join('\u0001');
  }

  private assetSignature(asset: relationalStore.Asset | undefined): string {
    if (asset === undefined || asset === null) {
      return '';
    }
    return `${asset.modifyTime}|${asset.size}`;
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

  /** 读取本地同步后的音频行，Asset 可能仍处于下载中。 */
  async querySongFiles(): Promise<SongFileRow[]> {
    const store: relationalStore.RdbStore | undefined = this.store;
    const result: SongFileRow[] = [];
    if (store === undefined) {
      return result;
    }
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync('SELECT songKey,cloudPath,fileName,sizeBytes,updatedAt FROM songfiles');
      const keyIndex: number = resultSet.getColumnIndex('songKey');
      const cloudIndex: number = resultSet.getColumnIndex('cloudPath');
      const nameIndex: number = resultSet.getColumnIndex('fileName');
      const sizeIndex: number = resultSet.getColumnIndex('sizeBytes');
      const updatedIndex: number = resultSet.getColumnIndex('updatedAt');
      while (resultSet.goToNextRow()) {
        const row: SongFileRow = new SongFileRow();
        row.songKey = resultSet.getString(keyIndex);
        if (row.songKey.length === 0) {
          continue;
        }
        row.cloudPath = resultSet.getString(cloudIndex);
        row.fileName = resultSet.getString(nameIndex);
        row.sizeBytes = resultSet.getLong(sizeIndex);
        row.updatedAt = resultSet.getLong(updatedIndex);
        result.push(row);
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `query songfiles failed: ${err.code} ${err.message}`);
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) {
          Logger.warn('CloudSync', 'close songfiles query failed');
        }
      }
    }
    return result;
  }

  /** 读取本地同步后的歌曲元数据，用于还原云端歌曲。 */
  async querySongMeta(): Promise<SongMetaRow[]> {
    const store: relationalStore.RdbStore | undefined = this.store;
    const result: SongMetaRow[] = [];
    if (store === undefined) {
      return result;
    }
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync(
        'SELECT songKey,title,artist,album,durationSec,sizeBytes,playCount,contentHash,folder,' +
          'updatedAt,cover FROM songmeta');
      const keyIndex: number = resultSet.getColumnIndex('songKey');
      const titleIndex: number = resultSet.getColumnIndex('title');
      const artistIndex: number = resultSet.getColumnIndex('artist');
      const albumIndex: number = resultSet.getColumnIndex('album');
      const durationIndex: number = resultSet.getColumnIndex('durationSec');
      const sizeIndex: number = resultSet.getColumnIndex('sizeBytes');
      const countIndex: number = resultSet.getColumnIndex('playCount');
      const hashIndex: number = resultSet.getColumnIndex('contentHash');
      const folderIndex: number = resultSet.getColumnIndex('folder');
      const updatedIndex: number = resultSet.getColumnIndex('updatedAt');
      const coverIndex: number = resultSet.getColumnIndex('cover');
      while (resultSet.goToNextRow()) {
        const row: SongMetaRow = new SongMetaRow();
        row.songKey = resultSet.getString(keyIndex);
        if (row.songKey.length === 0) {
          continue;
        }
        row.title = resultSet.getString(titleIndex);
        row.artist = resultSet.getString(artistIndex);
        row.album = resultSet.getString(albumIndex);
        row.durationSec = resultSet.getLong(durationIndex);
        row.sizeBytes = resultSet.getLong(sizeIndex);
        row.playCount = resultSet.getLong(countIndex);
        row.contentHash = resultSet.getString(hashIndex);
        row.folder = resultSet.getString(folderIndex);
        row.updatedAt = resultSet.getLong(updatedIndex);
        row.cover = resultSet.isColumnNull(coverIndex) ? undefined : resultSet.getAsset(coverIndex);
        result.push(row);
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `query songmeta failed: ${err.code} ${err.message}`);
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) {
          Logger.warn('CloudSync', 'close songmeta query failed');
        }
      }
    }
    return result;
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
