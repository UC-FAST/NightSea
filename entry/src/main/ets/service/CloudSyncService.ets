import { common } from '@kit.AbilityKit';
import { preferences, relationalStore } from '@kit.ArkData';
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

const SYNC_PREFS_NAME: string = 'cloud_sync';
const KEY_LAST_SYNC_AT: string = 'lastSyncAt';
const KEY_LAST_PLAYLIST_SYNC_AT: string = 'lastPlaylistSyncAt';
const KEY_PLAYLIST_TABLE_VERSION: string = 'playlistTableVersion';
const KEY_SONG_META_OWNED: string = 'songMetaOwnedKeys';
const KEY_AUDIO_WIFI_ONLY: string = 'audioWifiOnlyEnabled';
const KEY_AUTO_UPLOAD_IMPORTED: string = 'autoUploadImportedEnabled';
const KEY_CLOUD_SYNC_ENABLED: string = 'cloudSyncEnabled';
const KEY_PENDING_PLAYLIST_DELETES: string = 'pendingPlaylistDeletes';
const PLAYLIST_TABLE_VERSION: number = 1;
const TABLE_PLAYLISTS: string = 'playlists';
const TABLE_SONG_META: string = 'songmeta';
const TABLE_SONG_FILES: string = 'songfiles';
const TABLE_SONG_COVERS: string = 'songcovers';
const TABLE_PLAYLIST_MEMBERS: string = 'playlistmembers';
const TABLE_BLOCKED_STATES: string = 'blockedstates';
const CREATE_PLAYLISTS_SQL: string =
  'CREATE TABLE IF NOT EXISTS playlists (' +
    'id TEXT PRIMARY KEY, name TEXT, createdAt INTEGER, updatedAt INTEGER)';
const CREATE_PLAYLISTS_MIGRATE_SQL: string =
  'CREATE TABLE IF NOT EXISTS playlists_migrate (' +
    'id TEXT PRIMARY KEY, name TEXT, createdAt INTEGER, updatedAt INTEGER)';
const PLAYLIST_COLUMNS: string[] = ['id', 'name', 'createdAt', 'updatedAt'];
const PLAYLIST_SYNC_RETRY_COUNT: number = 2;
const PLAYLIST_SYNC_RETRY_DELAY_MS: number = 1000;
const CREATE_SONG_META_SQL: string =
  'CREATE TABLE IF NOT EXISTS songmeta (' +
    'songKey TEXT PRIMARY KEY, title TEXT, artist TEXT, album TEXT, durationSec INTEGER, ' +
    'sizeBytes INTEGER, playCount INTEGER, contentHash TEXT, folder TEXT, ' +
    'updatedAt INTEGER)';
const CREATE_SONG_FILES_SQL: string =
  'CREATE TABLE IF NOT EXISTS songfiles (' +
    'songKey TEXT PRIMARY KEY, cloudPath TEXT, fileName TEXT, sizeBytes INTEGER, updatedAt INTEGER)';
const CREATE_SONG_COVERS_SQL: string =
  'CREATE TABLE IF NOT EXISTS songcovers (' +
    'songKey TEXT PRIMARY KEY, cloudPath TEXT, sizeBytes INTEGER, updatedAt INTEGER)';
const CREATE_PLAYLIST_MEMBERS_SQL: string =
  'CREATE TABLE IF NOT EXISTS playlistmembers (' +
    'id TEXT PRIMARY KEY, playlistId TEXT, songKey TEXT, member INTEGER, ' +
    'updatedAt INTEGER)';
const CREATE_BLOCKED_STATES_SQL: string =
  'CREATE TABLE IF NOT EXISTS blockedstates (' +
    'songKey TEXT PRIMARY KEY, title TEXT, artist TEXT, album TEXT, ' +
    'durationSec INTEGER, blocked INTEGER, updatedAt INTEGER)';
const SYNC_DEBOUNCE_MS: number = 300;
/** 姝屾洸鍏冩暟鎹叏閲忎笂浼犻槻鎶栵紝鍚堝苟鎾斁璁℃暟绛夐珮棰戝彉鍖栥€?*/
const SONG_META_DEBOUNCE_MS: number = 5000;
/** 鍚屾鎴愬姛鍚庢姂鍒惰嚜韬紩璧风殑浜戠鍙樻洿閫氱煡锛岄伩鍏嶁€滄媺鍙栤啋鍐嶅悓姝モ€濇尟鑽°€?*/
const SYNC_CHANGE_SUPPRESS_MS: number = 3000;
/** 同步多久没有进度视为卡死（长锁屏后 RDB 云同步可能不再回调）。 */
const SYNC_IDLE_TIMEOUT_MS: number = 20000;
/** 回到前台/手动同步前，超过该时长无进度就直接放弃上一轮同步。 */
const SYNC_RESUME_STALE_MS: number = 8000;
/** 看门狗检查间隔。 */
const SYNC_WATCHDOG_INTERVAL_MS: number = 2000;

/** 闊抽�?灏侀潰鏂囦欢琛屼娇鐢ㄦ櫘閫氭暟鎹〃锛屼笉渚濊�?RDB Asset�?*/
const AUDIO_SYNC_CONFIG: relationalStore.DistributedConfig = {
  autoSync: false,
  enableCloud: true,
  tableType: relationalStore.DistributedTableType.SINGLE_VERSION
};

/**
 * 鍗庝负浜戠┖闂寸浜戝悓姝ユ湇鍔★紙RDB 缁撴瀯鍖栨暟鎹級銆?
 *
 * 褰撳墠鍚屾 playlists 琛ㄧ殑姝屽崟鍒楄〃鍏冩暟鎹紱搴撲负 nightsea.db锛屾儼鎬у垵濮嬪寲�?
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

  /** 宸叉敞鍐屽埌浜戝悓姝ョ殑琛ㄥ悕銆?*/
  tables: string[] = [];
  /** 鏈€杩戜竴娆″悓姝ヤ腑姣忓紶琛ㄧ殑缁撴灉�?*/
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
  /** playlists 表最近一次成功同步时间；避免�?songfiles 等单表成功覆盖�?*/
  lastPlaylistSyncAt: number = 0;
  /** 上一轮 playlists 同步成功时间；用于区分“他端删除”与“本地尚未上云”。 */
  previousPlaylistSyncAt: number = 0;
  /** 同步关闭/未登录期间删除、待下次同步前上报删除的歌单 id。 */
  private pendingPlaylistDeletes: string[] = [];

  private store: relationalStore.RdbStore | undefined = undefined;
  private initializing: Promise<boolean> | undefined = undefined;
  /** 存储与同步表注册都完成后才为 true；避免并�?init 在注册表前提前返回�?*/
  private ready: boolean = false;
  private subscribed: boolean = false;
  private prefs: preferences.Preferences | undefined = undefined;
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
  /** �?Wi-Fi 上传音频文件；关闭时允许移动网络上传�?*/
  audioWifiOnlyEnabled: boolean = false;
  /** 导入新歌曲时自动上传到云端�?*/
  autoUploadImportedEnabled: boolean = true;
  /** 应用级云同步总开关�?*/
  cloudSyncEnabled: boolean = false;
  private syncFinished: Promise<void> | undefined = undefined;
  private syncFinishedResolve: (() => void) | undefined = undefined;
  private syncListener: (() => void) | undefined = undefined;
  private cloudChangeTimer: number = 0;
  private lastAutoPullAt: number = 0;
  private suppressCloudChangeUntil: number = 0;

  /** 娉ㄥ唽鍚屾瀹屾垚鐩戝惉锛堝崟渚嬪叏灞€锛屼緵鎾斁�?ViewModel 鍚堝苟浜戠鏁版嵁锛夈€?*/
  setSyncListener(listener: (() => void) | undefined): void {
    this.syncListener = listener;
  }

  /** 鍙鍙栦笂娆″悓姝ユ椂闂寸瓑缂撳瓨鐘舵€侊紝涓嶆墦寮€鍚屾搴撱�?*/
  loadCachedState(context: common.UIAbilityContext): void {
    this.context = context;
    const prefs: preferences.Preferences = this.ensurePrefs(context);
    try {
      this.lastSyncAt = prefs.getSync(KEY_LAST_SYNC_AT, 0) as number;
      this.lastPlaylistSyncAt = prefs.getSync(KEY_LAST_PLAYLIST_SYNC_AT, 0) as number;
      this.audioWifiOnlyEnabled = (prefs.getSync(KEY_AUDIO_WIFI_ONLY, 0) as number) === 1;
      this.autoUploadImportedEnabled = (prefs.getSync(KEY_AUTO_UPLOAD_IMPORTED, 1) as number) === 1;
      this.cloudSyncEnabled = (prefs.getSync(KEY_CLOUD_SYNC_ENABLED, 0) as number) === 1;
      const pendingDeletes: string = prefs.getSync(KEY_PENDING_PLAYLIST_DELETES, '') as string;
      this.pendingPlaylistDeletes = this.parseIdList(pendingDeletes);
      cloudFileSyncService.setEnabled(this.cloudSyncEnabled);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `load cached state failed: ${err.code} ${err.message}`);
    }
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
      prefs.putSync(KEY_LAST_PLAYLIST_SYNC_AT, this.lastPlaylistSyncAt);
      prefs.flush().catch((error: BusinessError) => {
        Logger.warn('CloudSync', `flush last sync time failed: ${error.message}`);
      });
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `save last sync time failed: ${err.code} ${err.message}`);
    }
  }

  /** 鎯版€ф墦寮€鍚屾搴擄紱閲嶅璋冪敤澶嶇敤鍚屼竴瀹炰緥銆?*/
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

  private playlistTableColumns(store: relationalStore.RdbStore): string[] {
    const names: string[] = [];
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync('PRAGMA table_info(playlists)');
      const nameIndex: number = resultSet.getColumnIndex('name');
      while (resultSet.goToNextRow()) {
        names.push(resultSet.getString(nameIndex));
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `read playlists columns failed: ${err.code} ${err.message}`);
    } finally {
      this.closeResultSet(resultSet);
    }
    return names;
  }

  /**
   * 只按实际表结构决定是否迁移，绝不因为版本偏好丢失/损坏就直接删除云同步表，
   * 否则 DROP TABLE 会被云端同步为批量删除�?
   */
  private async ensurePlaylistsSchema(store: relationalStore.RdbStore): Promise<void> {
    const columns: string[] = this.playlistTableColumns(store);
    if (columns.length === 0) {
      await store.executeSql(CREATE_PLAYLISTS_SQL);
      return;
    }
    let same: boolean = columns.length === PLAYLIST_COLUMNS.length;
    if (same) {
      for (let i = 0; i < columns.length; i++) {
        if (columns[i] !== PLAYLIST_COLUMNS[i]) {
          same = false;
          break;
        }
      }
    }
    if (same) {
      return;
    }
    Logger.warn('CloudSync', `playlists schema migrate columns=${columns.join(',')}`);
    if (columns.indexOf('id') < 0) {
      // 没有主键无法保留可同步的行，只能重建空表�?
      await store.executeSql('DROP TABLE IF EXISTS playlists');
      await store.executeSql(CREATE_PLAYLISTS_SQL);
      return;
    }
    const nameExpr: string = columns.indexOf('name') >= 0 ? 'name' : "''";
    const createdExpr: string = columns.indexOf('createdAt') >= 0 ? 'createdAt' : '0';
    const updatedExpr: string = columns.indexOf('updatedAt') >= 0 ? 'updatedAt' : '0';
    try {
      await store.beginTransaction();
      await store.executeSql('DROP TABLE IF EXISTS playlists_migrate');
      await store.executeSql(CREATE_PLAYLISTS_MIGRATE_SQL);
      await store.executeSql(
        'INSERT INTO playlists_migrate (id,name,createdAt,updatedAt) ' +
          `SELECT id,${nameExpr},${createdExpr},${updatedExpr} FROM playlists`);
      await store.executeSql('DROP TABLE playlists');
      await store.executeSql('ALTER TABLE playlists_migrate RENAME TO playlists');
      await store.commit();
      Logger.info('CloudSync', 'playlists table migrated with rows preserved');
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('CloudSync', 'playlists schema migration rollback failed');
      }
      const err = error as BusinessError;
      Logger.warn('CloudSync', `migrate playlists schema failed: ${err.code} ${err.message}`);
    }
  }

  /** 寤鸿〃骞舵敞鍐屾瓕鍗曚簯鍚屾琛紱鏈湴寤鸿〃鎴愬姛鍗冲彲璇诲啓锛屼簯娉ㄥ唽澶辫触鍙奖鍝嶄笂浜戙€?*/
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
    try {
      await this.ensurePlaylistsSchema(store);
      await store.executeSql(CREATE_SONG_META_SQL);
      await store.executeSql(CREATE_SONG_FILES_SQL);
      await store.executeSql(CREATE_SONG_COVERS_SQL);
      await store.executeSql(CREATE_PLAYLIST_MEMBERS_SQL);
      await store.executeSql(CREATE_BLOCKED_STATES_SQL);
      Logger.info('CloudSync', 'playlists/songmeta/songfiles/songcovers/playlistmembers/blockedstates tables ready');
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
        this.cloudSyncConfig());
      this.tables = cloudTables;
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
   * 娉ㄥ唽闇€瑕佷笂浜戠殑琛紙琛ㄥ繀椤诲凡鍦?sync_schema.json 涓０鏄庯級�?
   * 绌烘暟缁勮涓衡€滃綋鍓嶆病鏈夋暟鎹渶瑕佸悓姝モ€濓紝鍙洿鏂扮姸鎬侊紝涓嶅仛浠讳綍鍚屾銆?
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
        this.cloudSyncConfig());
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

  /** 注册歌单成员表；失败只影响成员同步�?*/
  private async ensurePlaylistMemberTable(context: common.UIAbilityContext): Promise<boolean> {
    const store: relationalStore.RdbStore | undefined = this.store;
    if (store === undefined) {
      return false;
    }
    if (this.playlistMemberSetupDone && this.tables.indexOf(TABLE_PLAYLIST_MEMBERS) >= 0) {
      return true;
    }
    try {
      await store.setDistributedTables([TABLE_PLAYLIST_MEMBERS],
        relationalStore.DistributedType.DISTRIBUTED_CLOUD, this.cloudSyncConfig());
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
    return this.tables.indexOf(TABLE_PLAYLIST_MEMBERS) >= 0;
  }

  /** 注册封面表；失败只影响封面同步，不回滚其他表�?*/
  private async ensureCoverTable(context: common.UIAbilityContext): Promise<boolean> {
    const store: relationalStore.RdbStore | undefined = this.store;
    if (store === undefined) {
      return false;
    }
    if (this.coverSetupDone && this.hasCoverTable()) {
      return true;
    }
    try {
      await store.setDistributedTables([TABLE_SONG_COVERS],
        relationalStore.DistributedType.DISTRIBUTED_CLOUD, this.cloudSyncConfig());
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
    return this.tables.indexOf(TABLE_SONG_COVERS) >= 0;
  }

  /** 注册屏蔽名单表；失败只影响屏蔽同步，不回滚其他表�?*/
  private async ensureBlockedStateTable(context: common.UIAbilityContext): Promise<boolean> {
    const store: relationalStore.RdbStore | undefined = this.store;
    if (store === undefined) {
      return false;
    }
    if (this.blockedSetupDone && this.tables.indexOf(TABLE_BLOCKED_STATES) >= 0) {
      return true;
    }
    try {
      await store.setDistributedTables([TABLE_BLOCKED_STATES],
        relationalStore.DistributedType.DISTRIBUTED_CLOUD, this.cloudSyncConfig());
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
    return this.tables.indexOf(TABLE_BLOCKED_STATES) >= 0;
  }

  /** 娉ㄥ唽闊抽琛紱autoSync=false锛屽彧鏈夋湰搴旂敤鏄惧紡璋冪敤鏃舵墠鍚屾銆?*/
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

  /** 保存“仅 Wi-Fi 上传”偏好�?*/
  setAudioWifiOnlyEnabled(context: common.UIAbilityContext, enabled: boolean): void {
    this.audioWifiOnlyEnabled = enabled;
    this.persistBooleanPref(context, KEY_AUDIO_WIFI_ONLY, enabled);
  }

  /** 保存“导入新歌曲时自动上传”偏好�?*/
  setAutoUploadImportedEnabled(context: common.UIAbilityContext, enabled: boolean): void {
    this.autoUploadImportedEnabled = enabled;
    this.persistBooleanPref(context, KEY_AUTO_UPLOAD_IMPORTED, enabled);
  }

  /** 应用级云同步开关：关闭后停止自动/手动同步并关闭 RDB 自动同步。 */
  async setCloudSyncEnabled(context: common.UIAbilityContext, enabled: boolean): Promise<boolean> {
    this.context = context;
    this.cloudSyncEnabled = enabled;
    this.persistBooleanPref(context, KEY_CLOUD_SYNC_ENABLED, enabled);
    cloudFileSyncService.setEnabled(enabled);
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

  private persistBooleanPref(context: common.UIAbilityContext, key: string,
    enabled: boolean): void {
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      prefs.putSync(key, enabled ? 1 : 0);
      prefs.flush().catch((error: BusinessError) => {
        Logger.warn('CloudSync', `flush ${key} failed: ${error.message}`);
      });
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `save ${key} failed: ${err.code} ${err.message}`);
    }
  }

  private activeTables(): string[] {
    return this.tables.slice();
  }

  private parseIdList(raw: string): string[] {
    const result: string[] = [];
    if (raw.length === 0) {
      return result;
    }
    const parts: string[] = raw.split('\u001F');
    for (let i = 0; i < parts.length; i++) {
      const value: string = parts[i].trim();
      if (value.length > 0 && result.indexOf(value) < 0) {
        result.push(value);
      }
    }
    return result;
  }

  private persistPendingPlaylistDeletes(context: common.UIAbilityContext): void {
    try {
      const prefs: preferences.Preferences = this.ensurePrefs(context);
      prefs.putSync(KEY_PENDING_PLAYLIST_DELETES, this.pendingPlaylistDeletes.join('\u001F'));
      prefs.flush().catch((error: BusinessError) => {
        Logger.warn('CloudSync', `flush pending playlist deletes failed: ${error.message}`);
      });
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `save pending playlist deletes failed: ${err.code} ${err.message}`);
    }
  }

  /** 记录一条待上报的歌单删除（同步关闭或未登录时调用）。 */
  queuePlaylistDelete(context: common.UIAbilityContext, id: string): void {
    if (id.length === 0 || this.pendingPlaylistDeletes.indexOf(id) >= 0) {
      return;
    }
    this.context = context;
    this.pendingPlaylistDeletes.push(id);
    this.persistPendingPlaylistDeletes(context);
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
      this.persistPendingPlaylistDeletes(context);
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

  /** 鎵嬪姩瑙﹀彂绔簯鍚屾锛涢粯璁ゆ寜鏈€鏂颁慨鏀规椂闂村弻鍚戝悓姝ャ�?*/
  async syncNow(context: common.UIAbilityContext,
    mode: relationalStore.SyncMode = relationalStore.SyncMode.SYNC_MODE_TIME_FIRST,
    tables?: string[]): Promise<void> {
    if (!this.cloudSyncEnabled) {
      this.phase = CloudSyncPhase.STOPPED;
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
      return;
    }
    const selectedTables: string[] = tables !== undefined && tables.length > 0
      ? tables.filter((table: string) => this.tables.indexOf(table) >= 0)
      : this.activeTables();
    if (selectedTables.length === 0) {
      this.phase = CloudSyncPhase.NO_TABLES;
      return;
    }
    if (this.syncing) {
      this.pendingSync = true;
      return;
    }
    this.syncing = true;
    const generation: number = ++this.syncGeneration;
    this.touchSyncActivity();
    this.startSyncWatchdog();
    try {
      // 浜戝悓姝ュ紑�?浜戠端閰嶇疆鍦ㄥ惎鍔ㄥ悗鍙兘鏈夌煭鏆傜敓鏁堝欢杩燂紝CLOUD_DISABLED(3) 鏃剁煭鏆傞噸璇曘�?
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
        if (this.pendingSync) {
          this.pendingSync = false;
          this.syncNow(context, mode).catch(() => {
          });
        }
      }
    }
    if (generation === this.syncGeneration && this.phase === CloudSyncPhase.SUCCESS) {
      // 鏈鍚屾鑷韩瀵艰嚧鐨?dataChange 涓嶅啀瑙﹀彂涓嬩竴杞嚜鍔ㄦ媺鍙栥�?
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

  /** 只同�?songfiles，避免其他表失败阻断音频行拉取�?*/
  async syncSongFilesNow(context: common.UIAbilityContext,
    mode: relationalStore.SyncMode = relationalStore.SyncMode.SYNC_MODE_CLOUD_FIRST): Promise<boolean> {
    const ok: boolean = await this.init(context);
    const store: relationalStore.RdbStore | undefined = this.store;
    if (!ok || store === undefined) {
      return false;
    }
    const registered: boolean = await this.ensureSongFileTable(context);
    if (!registered) {
      return false;
    }
    if (this.syncing) {
      return false;
    }
    this.syncing = true;
    const generation: number = ++this.syncGeneration;
    this.touchSyncActivity();
    this.startSyncWatchdog();
    try {
      await this.runCloudSync(store, mode, [TABLE_SONG_FILES], generation);
    } finally {
      if (generation === this.syncGeneration) {
        this.syncing = false;
        this.stopSyncWatchdog();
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
    this.tableResults = [];
    this.total = 0;
    this.successful = 0;
    this.failed = 0;
    this.remained = 0;
    this.message = '';
    this.code = 0;
    let firstFailureCode: number = 0;
    let firstFailureMessage: string = '';
    // 单表失败不阻断后续表；保留首个失败信息用于整体状态�?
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
          // cloudSync �?Promise 可能早于 SYNC_FINISH 回调返回，等待完成回调（最�?5 秒）�?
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
      if (tables.indexOf(TABLE_PLAYLISTS) >= 0) {
        this.previousPlaylistSyncAt = this.lastPlaylistSyncAt;
        this.lastPlaylistSyncAt = this.lastSyncAt;
      }
      this.persistLastSyncAt();
      Logger.info('CloudSync', `cloud sync finished: ${this.successful}/${this.total}`);
    }
  }

  /** 歌单表同步异常时重新触发行更新，�?RDB 触发器重建待上传日志�?*/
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

  /** 鍋滄姝ｅ湪杩涜鐨勭浜戝悓姝ャ€?*/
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
    }
  }

  /** 鍐欏�?鏇存柊姝屽崟琛屽埌鏈湴鍚屾琛紝骞惰Е鍙戦槻鎶栦笂浜戙€?*/
  async upsertPlaylists(context: common.UIAbilityContext, playlists: Playlist[],
    schedule: boolean = true): Promise<boolean> {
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
      if (schedule) {
        this.scheduleSync(context, TABLE_PLAYLISTS);
      }
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `upsert playlists failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  /** 强制重传本机歌单：删除并重建同步表行，确�?RDB 生成真实上传日志�?*/
  async forceUploadPlaylists(context: common.UIAbilityContext, playlists: Playlist[]): Promise<boolean> {
    if (playlists.length === 0) {
      return true;
    }
    const ok: boolean = await this.init(context);
    const store: relationalStore.RdbStore | undefined = this.store;
    if (!ok || store === undefined) {
      return false;
    }
    try {
      await store.beginTransaction();
      for (const playlist of playlists) {
        const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_PLAYLISTS);
        predicates.equalTo('id', playlist.id);
        await store.delete(predicates);
        const values: relationalStore.ValuesBucket = {
          'id': playlist.id,
          'name': playlist.name,
          'createdAt': playlist.createdAt,
          'updatedAt': playlist.updatedAt
        };
        await store.insert(TABLE_PLAYLISTS, values, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      }
      await store.commit();
      Logger.info('CloudSync', `playlists forced for upload: ${playlists.length}`);
      return true;
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('CloudSync', 'force playlist upload rollback failed');
      }
      const err = error as BusinessError;
      Logger.warn('CloudSync', `force upload playlists failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  /** 强制重传歌单成员关系，覆盖云端缺失或旧的成员行�?*/
  async forceUploadPlaylistMembers(context: common.UIAbilityContext,
    rows: PlaylistMemberRow[]): Promise<boolean> {
    if (rows.length === 0) {
      return true;
    }
    const ok: boolean = await this.init(context);
    const store: relationalStore.RdbStore | undefined = this.store;
    if (!ok || store === undefined) {
      return false;
    }
    try {
      await store.beginTransaction();
      for (const row of rows) {
        const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_PLAYLIST_MEMBERS);
        predicates.equalTo('id', row.id);
        await store.delete(predicates);
        await store.insert(TABLE_PLAYLIST_MEMBERS, this.playlistMemberValues(row),
          relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      }
      await store.commit();
      Logger.info('CloudSync', `playlistmembers forced for upload: ${rows.length}`);
      return true;
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('CloudSync', 'force playlist members rollback failed');
      }
      const err = error as BusinessError;
      Logger.warn('CloudSync', `force upload playlist members failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  /** 强制重传本机歌曲元数据，删除并重建同步表行以覆盖云端旧数据�?*/
  async forceUploadSongMeta(context: common.UIAbilityContext, rows: SongMetaRow[]): Promise<boolean> {
    if (rows.length === 0) {
      return true;
    }
    const ok: boolean = await this.init(context);
    const store: relationalStore.RdbStore | undefined = this.store;
    if (!ok || store === undefined) {
      return false;
    }
    try {
      await store.beginTransaction();
      for (const row of rows) {
        if (row.songKey.length === 0) {
          continue;
        }
        const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_SONG_META);
        predicates.equalTo('songKey', row.songKey);
        await store.delete(predicates);
        await store.insert(TABLE_SONG_META, this.songMetaValues(row),
          relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      }
      await store.commit();
      Logger.info('CloudSync', `songmeta forced for upload: ${rows.length}`);
      return true;
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('CloudSync', 'force songmeta upload rollback failed');
      }
      const err = error as BusinessError;
      Logger.warn('CloudSync', `force upload songmeta failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  /** 鍒犻櫎鏈湴鍚屾琛ㄤ腑鐨勬瓕鍗曡锛屽苟瑙﹀彂闃叉姈涓婁簯銆?*/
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
      this.scheduleSync(context, TABLE_PLAYLISTS);
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `delete playlist row failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  /** 5 绉掗槻鎶栨敹闆嗘瓕鏇插厓鏁版嵁锛沠ullUpload �?true 鏃跺己鍒惰鐩栦笂浼犲叏閮ㄦ湰鍦拌�?*/
  async queryPlaylistMemberships(): Promise<PlaylistMemberRow[]> {
    const store: relationalStore.RdbStore | undefined = this.store;
    const result: PlaylistMemberRow[] = [];
    if (store === undefined) {
      return result;
    }
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync(
        'SELECT id,playlistId,songKey,member,updatedAt FROM playlistmembers');
      const idIndex: number = resultSet.getColumnIndex('id');
      const playlistIndex: number = resultSet.getColumnIndex('playlistId');
      const songKeyIndex: number = resultSet.getColumnIndex('songKey');
      const memberIndex: number = resultSet.getColumnIndex('member');
      const updatedIndex: number = resultSet.getColumnIndex('updatedAt');
      while (resultSet.goToNextRow()) {
        const row: PlaylistMemberRow = new PlaylistMemberRow();
        row.id = resultSet.getString(idIndex);
        if (row.id.length === 0) {
          continue;
        }
        row.playlistId = resultSet.getString(playlistIndex);
        row.songKey = resultSet.getString(songKeyIndex);
        row.member = resultSet.getLong(memberIndex);
        row.updatedAt = resultSet.getLong(updatedIndex);
        result.push(row);
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `query playlistmembers failed: ${err.code} ${err.message}`);
    } finally {
      this.closeResultSet(resultSet);
    }
    return result;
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
      this.applyPlaylistMembers(context, batch).then((changed: boolean) => {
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
    return await this.applyPlaylistMembers(context, rows);
  }

  private async applyPlaylistMembers(context: common.UIAbilityContext,
    rows: PlaylistMemberRow[]): Promise<boolean> {
    const ok: boolean = await this.init(context);
    const store: relationalStore.RdbStore | undefined = this.store;
    if (!ok || store === undefined) {
      return false;
    }
    if (!this.hasPlaylistMemberTable() && !(await this.ensurePlaylistMemberTable(context))) {
      return false;
    }
    const existing: Map<string, string> = new Map<string, string>();
    const existingCounts: Map<string, number> = new Map<string, number>();
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync('SELECT id,member,updatedAt FROM playlistmembers');
      const idIndex: number = resultSet.getColumnIndex('id');
      const memberIndex: number = resultSet.getColumnIndex('member');
      const updatedIndex: number = resultSet.getColumnIndex('updatedAt');
      while (resultSet.goToNextRow()) {
        const id: string = resultSet.getString(idIndex);
        if (id.length === 0) {
          continue;
        }
        existing.set(id, this.playlistMemberSignature(resultSet.getLong(memberIndex),
          resultSet.getLong(updatedIndex)));
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `read playlistmembers failed: ${err.code} ${err.message}`);
      return false;
    } finally {
      this.closeResultSet(resultSet);
    }
    const toInsert: PlaylistMemberRow[] = [];
    const toUpdate: PlaylistMemberRow[] = [];
    for (const row of rows) {
      if (row.id.length === 0) {
        continue;
      }
      const old: string | undefined = existing.get(row.id);
      if (old === undefined) {
        toInsert.push(row);
      } else if (old !== this.playlistMemberSignature(row.member, row.updatedAt)) {
        toUpdate.push(row);
      }
    }
    if (toInsert.length === 0 && toUpdate.length === 0) {
      return false;
    }
    try {
      store.beginTransaction();
      if (toInsert.length > 0) {
        const values: relationalStore.ValuesBucket[] = [];
        for (const row of toInsert) {
          values.push(this.playlistMemberValues(row));
        }
        store.batchInsertSync(TABLE_PLAYLIST_MEMBERS, values);
      }
      for (const row of toUpdate) {
        store.insertSync(TABLE_PLAYLIST_MEMBERS, this.playlistMemberValues(row),
          relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      }
      store.commit();
      Logger.info('CloudSync',
        `playlistmembers uploaded inserted=${toInsert.length} updated=${toUpdate.length}`);
      return true;
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('CloudSync', 'playlistmembers rollback failed');
      }
      const err = error as BusinessError;
      Logger.warn('CloudSync', `apply playlistmembers failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  private playlistMemberValues(row: PlaylistMemberRow): relationalStore.ValuesBucket {
    return {
      'id': row.id,
      'playlistId': row.playlistId,
      'songKey': row.songKey,
      'member': row.member,
      'updatedAt': row.updatedAt
    };
  }

  private playlistMemberSignature(member: number, updatedAt: number): string {
    return [member, updatedAt].join('|');
  }

  async deletePlaylistMembers(context: common.UIAbilityContext, playlistId: string): Promise<void> {
    if (playlistId.length === 0) {
      return;
    }
    const ok: boolean = await this.init(context);
    const store: relationalStore.RdbStore | undefined = this.store;
    if (!ok || store === undefined || !this.hasPlaylistMemberTable()) {
      return;
    }
    try {
      const predicates: relationalStore.RdbPredicates =
        new relationalStore.RdbPredicates(TABLE_PLAYLIST_MEMBERS);
      predicates.equalTo('playlistId', playlistId);
      await store.delete(predicates);
      this.scheduleSync(context, TABLE_PLAYLIST_MEMBERS);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `delete playlistmembers failed: ${err.code} ${err.message}`);
    }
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
      this.applySongMeta(context, pending, full).then((diff: SongMetaDiffResult) => {
        if (!diff.changed()) {
          return;
        }
        this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST, [TABLE_SONG_META]).catch(() => {
        });
      }).catch(() => {
      });
    }, SONG_META_DEBOUNCE_MS);
  }

  /** 立即写入 songmeta 并确认目�?songKey 已落到本地表；用于上传前补元数据�?*/
  async uploadSongMetaNow(context: common.UIAbilityContext, rows: SongMetaRow[],
    fullUpload: boolean = false): Promise<boolean> {
    if (rows.length === 0) {
      return true;
    }
    await this.applySongMeta(context, rows, fullUpload);
    const keys: string[] = [];
    for (const row of rows) {
      if (row.songKey.length > 0) {
        keys.push(row.songKey);
      }
    }
    const metas: SongMetaRow[] = await this.querySongMeta();
    const found: Set<string> = new Set<string>();
    for (const meta of metas) {
      if (meta.songKey.length > 0) {
        found.add(meta.songKey);
      }
    }
    for (const key of keys) {
      if (!found.has(key)) {
        return false;
      }
    }
    return true;
  }

  /**
   * 鍐欏�?songmeta锛氬閲忔ā寮忓彧鎻愪氦鍙樺寲琛屽苟鍒犻櫎鏈澶囦笉鍐嶆嫢鏈夌殑琛岋�?
   * 鍏ㄩ噺妯″紡锛堣处鍙风櫥褰曟椂锛夎鐩栧啓鍏ュ叏閮ㄦ湰鍦拌锛屼笉鍒犻櫎鍏朵粬璁惧鐨勬暟鎹€?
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
    const existingCounts: Map<string, number> = new Map<string, number>();
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync(
        'SELECT songKey,title,artist,album,durationSec,sizeBytes,playCount,contentHash,folder,' +
          'updatedAt FROM songmeta');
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
      while (resultSet.goToNextRow()) {
        const key: string = resultSet.getString(keyIndex);
        if (key.length === 0) {
          continue;
        }
        existingCounts.set(key, resultSet.getLong(countIndex));
        existing.set(key, this.songMetaSignature(
          resultSet.getString(titleIndex),
          resultSet.getString(artistIndex),
          resultSet.getString(albumIndex),
          resultSet.getLong(durationIndex),
          resultSet.getLong(sizeIndex),
          resultSet.getLong(countIndex),
          resultSet.getString(hashIndex),
          resultSet.getString(folderIndex),
          resultSet.getLong(updatedIndex)));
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
    // 播放次数取本地与云端最大值，禁止低值覆盖高值�?
    desired.forEach((row: SongMetaRow, key: string) => {
      const cloudCount: number | undefined = existingCounts.get(key);
      if (cloudCount !== undefined && cloudCount > row.playCount) {
        row.playCount = cloudCount;
      }
    });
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

  /** 鐢ㄦ埛鍒犻櫎姝屾洸鏃剁Щ闄ゅ搴斾簯绔煶棰戣锛岄伩鍏嶄笅娆″悓姝ユ妸瀹冮噸鏂拌繕鍘熴�?*/
  async deleteSongFiles(context: common.UIAbilityContext, songKeys: string[]): Promise<void> {
    if (songKeys.length === 0) {
      return;
    }
    const ok: boolean = await this.init(context);
    const store: relationalStore.RdbStore | undefined = this.store;
    if (!ok || store === undefined) {
      return;
    }
    try {
      const cloudPaths: string[] = [];
      let resultSet: relationalStore.ResultSet | undefined = undefined;
      try {
        resultSet = store.querySqlSync('SELECT songKey,cloudPath FROM songfiles');
        const keyIndex: number = resultSet.getColumnIndex('songKey');
        const pathIndex: number = resultSet.getColumnIndex('cloudPath');
        while (resultSet.goToNextRow()) {
          if (songKeys.indexOf(resultSet.getString(keyIndex)) >= 0) {
            cloudPaths.push(resultSet.getString(pathIndex));
          }
        }
      } finally {
        this.closeResultSet(resultSet);
      }
      const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_SONG_FILES);
      predicates.in('songKey', songKeys);
      await store.delete(predicates);
      let fileDeleted: number = 0;
      const cloudRoot: string = context.cloudFileDir.length > 0
        ? context.cloudFileDir : `${context.filesDir}/cloud_audio`;
      for (const cloudPath of cloudPaths) {
        if (!cloudPath.startsWith('audio/') || cloudPath.indexOf('..') >= 0) {
          continue;
        }
        const target: string = `${cloudRoot}/${cloudPath}`;
        try {
          if (fileIo.accessSync(target)) {
            await fileIo.unlink(target);
            fileDeleted++;
          }
        } catch (error) {
          const err = error as BusinessError;
          Logger.warn('CloudSync', `delete audio file failed: ${cloudPath} ${err.code}`);
        }
      }
      Logger.info('CloudSync', `songfiles rows deleted: ${songKeys.length}, files deleted: ${fileDeleted}`);
      this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST, [TABLE_SONG_FILES]).catch(() => {
      });
      if (fileDeleted > 0) {
        cloudFileSyncService.start().catch(() => {
        });
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `delete songfiles rows failed: ${err.code} ${err.message}`);
    }
  }

  async deleteSongMetaRows(context: common.UIAbilityContext, songKeys: string[]): Promise<void> {
    if (songKeys.length === 0) {
      return;
    }
    const ok: boolean = await this.init(context);
    const store: relationalStore.RdbStore | undefined = this.store;
    if (!ok || store === undefined) {
      return;
    }
    try {
      const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_SONG_META);
      predicates.in('songKey', songKeys);
      await store.delete(predicates);
      Logger.info('CloudSync', `songmeta rows deleted: ${songKeys.length}`);
      this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST, [TABLE_SONG_META]).catch(() => {
      });
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `delete songmeta rows failed: ${err.code} ${err.message}`);
    }
  }

  /** 绔嬪嵆鍐欏叆闊抽琛岋紝杩斿洖鏄惁鍙戠敓鍙樺寲�?*/
  async uploadSongFilesNow(context: common.UIAbilityContext, rows: SongFileRow[],
    force: boolean = false): Promise<boolean> {
    return this.applySongFiles(context, rows, force);
  }

  /** 鍙彃鍏?鏇存柊闊抽琛岋紝涓嶅垹闄や簯绔煶棰戯紝閬垮厤澶氳澶囦簰鐩告竻绌烘枃浠躲�?*/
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
    // 音频内容是否变化主要由文件名（songKey 派生）和大小判断�?
    // updatedAt 不参与比较，避免不同设备还原后的时间戳差异导致重复上传�?
    return ['v9', fileName, `${sizeBytes}`, cloudPath].join('\u0001');
  }

  async deleteCoverFiles(context: common.UIAbilityContext, songKeys: string[]): Promise<void> {
    if (songKeys.length === 0) {
      return;
    }
    const ok: boolean = await this.init(context);
    const store: relationalStore.RdbStore | undefined = this.store;
    if (!ok || store === undefined || !this.hasCoverTable()) {
      return;
    }
    try {
      const cloudPaths: string[] = [];
      let resultSet: relationalStore.ResultSet | undefined = undefined;
      try {
        resultSet = store.querySqlSync('SELECT songKey,cloudPath FROM songcovers');
        const keyIndex: number = resultSet.getColumnIndex('songKey');
        const pathIndex: number = resultSet.getColumnIndex('cloudPath');
        while (resultSet.goToNextRow()) {
          if (songKeys.indexOf(resultSet.getString(keyIndex)) >= 0) {
            cloudPaths.push(resultSet.getString(pathIndex));
          }
        }
      } finally {
        this.closeResultSet(resultSet);
      }
      const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_SONG_COVERS);
      predicates.in('songKey', songKeys);
      await store.delete(predicates);
      for (const cloudPath of cloudPaths) {
        if (cloudPath.length > 0 && context.cloudFileDir.length > 0) {
          try {
            await fileIo.unlink(`${context.cloudFileDir}/${cloudPath}`);
          } catch (error) {
            Logger.warn('CloudSync', `delete cover file failed: ${cloudPath}`);
          }
        }
      }
      this.scheduleSync(context, TABLE_SONG_COVERS);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `delete songcovers rows failed: ${err.code} ${err.message}`);
    }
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
      this.applyCoverUploads(context, pending).then((changed: boolean) => {
        if (changed) {
          this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST, [TABLE_SONG_COVERS]).catch(() => {
          });
        }
      }).catch(() => {
      });
    }, SONG_META_DEBOUNCE_MS);
  }

  private async applyCoverUploads(context: common.UIAbilityContext, rows: CoverFileRow[]): Promise<boolean> {
    const ok: boolean = await this.init(context);
    const store: relationalStore.RdbStore | undefined = this.store;
    if (!ok || store === undefined) {
      return false;
    }
    if (!this.hasCoverTable() && !(await this.ensureCoverTable(context))) {
      return false;
    }
    const existing: Map<string, string> = new Map<string, string>();
    const existingCounts: Map<string, number> = new Map<string, number>();
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync('SELECT songKey,cloudPath,sizeBytes,updatedAt FROM songcovers');
      const keyIndex: number = resultSet.getColumnIndex('songKey');
      const pathIndex: number = resultSet.getColumnIndex('cloudPath');
      const sizeIndex: number = resultSet.getColumnIndex('sizeBytes');
      const updatedIndex: number = resultSet.getColumnIndex('updatedAt');
      while (resultSet.goToNextRow()) {
        const key: string = resultSet.getString(keyIndex);
        if (key.length === 0) {
          continue;
        }
        existing.set(key, this.coverFileSignature(resultSet.getString(pathIndex),
          resultSet.getLong(sizeIndex), resultSet.getLong(updatedIndex)));
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `read songcovers failed: ${err.code} ${err.message}`);
      return false;
    } finally {
      this.closeResultSet(resultSet);
    }
    const newRows: CoverFileRow[] = [];
    const updatedRows: CoverFileRow[] = [];
    for (const row of rows) {
      if (row.songKey.length === 0 || row.cloudPath.length === 0) {
        continue;
      }
      const old: string | undefined = existing.get(row.songKey);
      if (old === undefined) {
        newRows.push(row);
      } else if (old !== this.coverFileSignature(row.cloudPath, row.sizeBytes, row.updatedAt)) {
        updatedRows.push(row);
      }
    }
    if (newRows.length === 0 && updatedRows.length === 0) {
      return false;
    }
    try {
      store.beginTransaction();
      if (newRows.length > 0) {
        const values: relationalStore.ValuesBucket[] = [];
        for (const row of newRows) {
          values.push(this.coverFileValues(row));
        }
        store.batchInsertSync(TABLE_SONG_COVERS, values);
      }
      for (const row of updatedRows) {
        store.insertSync(TABLE_SONG_COVERS, this.coverFileValues(row),
          relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      }
      store.commit();
      Logger.info('CloudSync',
        `songcovers uploaded inserted=${newRows.length} updated=${updatedRows.length}`);
      return true;
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('CloudSync', 'songcovers rollback failed');
      }
      const err = error as BusinessError;
      Logger.warn('CloudSync', `apply songcovers failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  private coverFileValues(row: CoverFileRow): relationalStore.ValuesBucket {
    return {
      'songKey': row.songKey,
      'cloudPath': row.cloudPath,
      'sizeBytes': row.sizeBytes,
      'updatedAt': row.updatedAt
    };
  }

  private coverFileSignature(cloudPath: string, sizeBytes: number, updatedAt: number): string {
    return ['v1', cloudPath, `${sizeBytes}`, `${updatedAt}`].join('\u0001');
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
      'updatedAt': row.updatedAt
    };
    return values;
  }

  private songMetaSignatureOf(row: SongMetaRow): string {
    return this.songMetaSignature(row.title, row.artist, row.album, row.durationSec,
      row.sizeBytes, row.playCount, row.contentHash, row.folder, row.updatedAt);
  }

  private songMetaSignature(title: string, artist: string, album: string, durationSec: number,
    sizeBytes: number, playCount: number, contentHash: string, folder: string,
    updatedAt: number): string {
    return [title, artist, album, `${durationSec}`, `${sizeBytes}`, `${playCount}`,
      contentHash, folder, `${updatedAt}`].join('\u0001');
  }

  /** 璇诲彇鏈湴鍚屾琛紙浜戠鍚屾瀹屾垚鍚庡嵆涓烘渶鏂板悎骞剁粨鏋滐級�?*/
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

  /** 璇诲彇鏈湴鍚屾鍚庣殑闊抽琛岋紝Asset 鍙兘浠嶅浜庝笅杞戒腑�?*/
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

  async queryBlockedStates(): Promise<BlockedState[]> {
    const store: relationalStore.RdbStore | undefined = this.store;
    const result: BlockedState[] = [];
    if (store === undefined) {
      return result;
    }
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync(
        'SELECT songKey,title,artist,album,durationSec,blocked,updatedAt FROM blockedstates');
      const keyIndex: number = resultSet.getColumnIndex('songKey');
      const titleIndex: number = resultSet.getColumnIndex('title');
      const artistIndex: number = resultSet.getColumnIndex('artist');
      const albumIndex: number = resultSet.getColumnIndex('album');
      const durationIndex: number = resultSet.getColumnIndex('durationSec');
      const blockedIndex: number = resultSet.getColumnIndex('blocked');
      const updatedIndex: number = resultSet.getColumnIndex('updatedAt');
      while (resultSet.goToNextRow()) {
        const state: BlockedState = new BlockedState();
        state.songKey = resultSet.getString(keyIndex);
        if (state.songKey.length === 0) {
          continue;
        }
        state.title = resultSet.getString(titleIndex);
        state.artist = resultSet.getString(artistIndex);
        state.album = resultSet.getString(albumIndex);
        state.durationSec = resultSet.getLong(durationIndex);
        state.blocked = resultSet.getLong(blockedIndex) === 1;
        state.updatedAt = resultSet.getLong(updatedIndex);
        result.push(state);
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `query blockedstates failed: ${err.code} ${err.message}`);
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) {
          Logger.warn('CloudSync', 'close blockedstates query failed');
        }
      }
    }
    return result;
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
    const store: relationalStore.RdbStore | undefined = this.store;
    const result: CoverFileRow[] = [];
    if (store === undefined) {
      return result;
    }
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync('SELECT songKey,cloudPath,sizeBytes,updatedAt FROM songcovers');
      const keyIndex: number = resultSet.getColumnIndex('songKey');
      const cloudIndex: number = resultSet.getColumnIndex('cloudPath');
      const sizeIndex: number = resultSet.getColumnIndex('sizeBytes');
      const updatedIndex: number = resultSet.getColumnIndex('updatedAt');
      while (resultSet.goToNextRow()) {
        const row: CoverFileRow = new CoverFileRow();
        row.songKey = resultSet.getString(keyIndex);
        if (row.songKey.length === 0) {
          continue;
        }
        row.cloudPath = resultSet.getString(cloudIndex);
        row.sizeBytes = resultSet.getLong(sizeIndex);
        row.updatedAt = resultSet.getLong(updatedIndex);
        result.push(row);
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `query songcovers failed: ${err.code} ${err.message}`);
    } finally {
      this.closeResultSet(resultSet);
    }
    return result;
  }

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
          'updatedAt FROM songmeta');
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

  /** 等待正在执行或排队的同步结束，避免启动期自动同步与手动同步互相抢锁�?*/
  private async waitForSyncIdle(timeoutMs: number): Promise<void> {
    const startedAt: number = Date.now();
    while (Date.now() - startedAt < timeoutMs) {
      if (!this.syncing && !this.pendingSync) {
        // �?finally 中的 pendingSync 一个启动窗口，避免刚空闲就误判完成�?
        await delay(150);
        if (!this.syncing && !this.pendingSync) {
          return;
        }
      } else {
        await delay(100);
      }
    }
  }

  /** 鍏堝弻鍚戝悓姝ュ啀璇诲彇锛涘悓姝ュけ璐ヨ繑�?undefined锛岄伩鍏嶇敤�?绌烘暟鎹鐩栨湰鍦般€?*/
  async syncAndQueryPlaylists(context: common.UIAbilityContext): Promise<Playlist[] | undefined> {
    await this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_TIME_FIRST);
    await this.waitForSyncIdle(8000);
    if (this.syncing || this.phase !== CloudSyncPhase.SUCCESS) {
      return undefined;
    }
    return this.queryPlaylists();
  }

  /** 鍚堝苟鐭椂闂村唴鐨勫娆℃敼鍔紝閬垮厤骞跺彂 cloudSync�?*/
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

  /** 璁㈤槄浜戠鍙樺寲锛氶槻鎶栧悗鑷姩鍋氫竴娆′簯绔紭鍏堝悓姝ワ紝骞堕€氱煡椤甸潰鍚堝苟�?*/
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
            // 鑷韩鍚屾寮曡捣鐨勫彉鏇达紝蹇界暐锛岄伩鍏嶅惊鐜�?
            return;
          }
          if (Date.now() < this.suppressCloudChangeUntil) {
            // 鍒氬畬鎴愮殑鍚屾浼氬湪鏈湴鍐欏叆鍚屾簮鏁版嵁锛屽拷鐣ュ叾鍥炲０锛岄伩鍏嶆尟鑽°�?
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

  /** 浜戠鏈夊彉鍖栨椂浠ヤ簯绔紭鍏堟ā寮忔媺鍙栦竴娆°�?*/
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
      // 閫愯〃鍚屾鏃朵繚鐣欏叾浠栬〃鐨勭粨鏋滐紝鏇挎崲褰撳墠琛ㄧ殑缁熻銆?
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
  }
}

/** 鍏ㄥ眬鍗曚緥蹇嵎鍏ュ彛�?*/
export const cloudSyncService: CloudSyncService = CloudSyncService.getInstance();
