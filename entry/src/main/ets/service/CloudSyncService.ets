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
import { CoverFileRow } from '../model/CoverFileRow';

const SYNC_PREFS_NAME: string = 'cloud_sync';
const KEY_LAST_SYNC_AT: string = 'lastSyncAt';
const KEY_PLAYLIST_TABLE_VERSION: string = 'playlistTableVersion';
const KEY_SONG_META_OWNED: string = 'songMetaOwnedKeys';
const KEY_AUDIO_FILE_SYNC: string = 'audioFileSyncEnabled';
const PLAYLIST_TABLE_VERSION: number = 1;
const TABLE_PLAYLISTS: string = 'playlists';
const TABLE_SONG_META: string = 'songmeta';
const TABLE_SONG_FILES: string = 'songfiles';
const TABLE_SONG_COVERS: string = 'songcovers';
const CREATE_PLAYLISTS_SQL: string =
  'CREATE TABLE IF NOT EXISTS playlists (' +
    'id TEXT PRIMARY KEY, name TEXT, createdAt INTEGER, updatedAt INTEGER)';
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
    'songKey TEXT PRIMARY KEY, cloudPath TEXT, fileName TEXT, sizeBytes INTEGER, updatedAt INTEGER)';
const SYNC_DEBOUNCE_MS: number = 300;
/** 姝屾洸鍏冩暟鎹叏閲忎笂浼犻槻鎶栵紝鍚堝苟鎾斁璁℃暟绛夐珮棰戝彉鍖栥€?*/
const SONG_META_DEBOUNCE_MS: number = 5000;
/** 鍚屾鎴愬姛鍚庢姂鍒惰嚜韬紩璧风殑浜戠鍙樻洿閫氱煡锛岄伩鍏嶁€滄媺鍙栤啋鍐嶅悓姝モ€濇尟鑽°€?*/
const SYNC_CHANGE_SUPPRESS_MS: number = 3000;

/**
 * 浜戝悓姝ヨ〃閰嶇疆锛?
 * - 绔簯鍚屾鍙敮鎸?SINGLE_VERSION锛堝崟鐗堟湰琛級銆?
 * - autoSync 鍏佽绯荤粺鍦ㄨ处鍙风櫥褰?缃戠粶鎭㈠绛夋椂鏈鸿嚜鍔ㄨЕ鍙戝悓姝ャ€?
 */
const CLOUD_SYNC_CONFIG: relationalStore.DistributedConfig = {
  autoSync: true,
  enableCloud: true,
  tableType: relationalStore.DistributedTableType.SINGLE_VERSION
};

/** 闊抽/灏侀潰鏂囦欢琛屼娇鐢ㄦ櫘閫氭暟鎹〃锛屼笉渚濊禆 RDB Asset銆?*/
const AUDIO_SYNC_CONFIG: relationalStore.DistributedConfig = {
  autoSync: false,
  enableCloud: true,
  tableType: relationalStore.DistributedTableType.SINGLE_VERSION
};

/**
 * 鍗庝负浜戠┖闂寸浜戝悓姝ユ湇鍔★紙RDB 缁撴瀯鍖栨暟鎹級銆?
 *
 * 褰撳墠鍚屾 playlists 琛ㄧ殑姝屽崟鍒楄〃鍏冩暟鎹紱搴撲负 nightsea.db锛屾儼鎬у垵濮嬪寲銆?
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
  /** 鏈€杩戜竴娆″悓姝ヤ腑姣忓紶琛ㄧ殑缁撴灉銆?*/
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
  private pendingCoverFiles: CoverFileRow[] | undefined = undefined;
  private coverFileTimer: number = 0;
  /** 鐢ㄦ埛鏄惁鎵嬪姩寮€鍚煶棰戞枃浠跺悓姝ャ€?*/
  audioFileSyncEnabled: boolean = false;
  private syncFinished: Promise<void> | undefined = undefined;
  private syncFinishedResolve: (() => void) | undefined = undefined;
  private syncListener: (() => void) | undefined = undefined;
  private cloudChangeTimer: number = 0;
  private lastAutoPullAt: number = 0;
  private suppressCloudChangeUntil: number = 0;

  /** 娉ㄥ唽鍚屾瀹屾垚鐩戝惉锛堝崟渚嬪叏灞€锛屼緵鎾斁鍣?ViewModel 鍚堝苟浜戠鏁版嵁锛夈€?*/
  setSyncListener(listener: (() => void) | undefined): void {
    this.syncListener = listener;
  }

  /** 鍙鍙栦笂娆″悓姝ユ椂闂寸瓑缂撳瓨鐘舵€侊紝涓嶆墦寮€鍚屾搴撱€?*/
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

  /** 鎯版€ф墦寮€鍚屾搴擄紱閲嶅璋冪敤澶嶇敤鍚屼竴瀹炰緥銆?*/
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
      await store.executeSql(CREATE_SONG_COVERS_SQL);
      Logger.info('CloudSync', 'playlists/songmeta/songfiles/songcovers tables ready');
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
      const cloudTables: string[] = [TABLE_PLAYLISTS, TABLE_SONG_META, TABLE_SONG_COVERS];
      await store.setDistributedTables(cloudTables, relationalStore.DistributedType.DISTRIBUTED_CLOUD,
        CLOUD_SYNC_CONFIG);
      this.tables = cloudTables;
      this.subscribeCloudChanges();
      this.phase = CloudSyncPhase.IDLE;
      Logger.info('CloudSync', 'playlists/songmeta/songcovers cloud tables registered');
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
   * 娉ㄥ唽闇€瑕佷笂浜戠殑琛紙琛ㄥ繀椤诲凡鍦?sync_schema.json 涓０鏄庯級銆?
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

  /** 鎵嬪姩寮€鍚?鍏抽棴闊抽鏂囦欢鍚屾锛涘叧闂悗涓嶅啀娉ㄥ唽鎴栧悓姝ヨ琛ㄣ€?*/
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

  /** 褰撳墠瀹為檯鍙備笌鍚屾鐨勮〃锛涢煶棰戞湭寮€鍚椂鎺掗櫎 songfiles銆?*/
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

  /** 鎵嬪姩瑙﹀彂绔簯鍚屾锛涢粯璁ゆ寜鏈€鏂颁慨鏀规椂闂村弻鍚戝悓姝ャ€?*/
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
      // 浜戝悓姝ュ紑鍏?浜戠閰嶇疆鍦ㄥ惎鍔ㄥ悗鍙兘鏈夌煭鏆傜敓鏁堝欢杩燂紝CLOUD_DISABLED(3) 鏃剁煭鏆傞噸璇曘€?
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
      // 鏈鍚屾鑷韩瀵艰嚧鐨?dataChange 涓嶅啀瑙﹀彂涓嬩竴杞嚜鍔ㄦ媺鍙栥€?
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
    // 閫愯〃鍚屾锛氬崟寮犺〃閰嶇疆寮傚父鏃朵笉褰卞搷鍏朵粬琛紙渚嬪 songmeta 鏈湪 AGC 閰嶇疆鏃舵瓕鍗曚粛鍙悓姝ワ級銆?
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
        // cloudSync 鐨?Promise 鍙兘鏃╀簬 SYNC_FINISH 鍥炶皟杩斿洖锛岀瓑寰呭畬鎴愬洖璋冿紙鏈€闀?5 绉掞級銆?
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
    }
  }

  /** 鍐欏叆/鏇存柊姝屽崟琛屽埌鏈湴鍚屾琛紝骞惰Е鍙戦槻鎶栦笂浜戙€?*/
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
      this.scheduleSync(context);
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `delete playlist row failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  /** 5 绉掗槻鎶栨敹闆嗘瓕鏇插厓鏁版嵁锛沠ullUpload 涓?true 鏃跺己鍒惰鐩栦笂浼犲叏閮ㄦ湰鍦拌銆?*/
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
   * 鍐欏叆 songmeta锛氬閲忔ā寮忓彧鎻愪氦鍙樺寲琛屽苟鍒犻櫎鏈澶囦笉鍐嶆嫢鏈夌殑琛岋紱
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

  /** 鐢ㄦ埛鍒犻櫎姝屾洸鏃剁Щ闄ゅ搴斾簯绔煶棰戣锛岄伩鍏嶄笅娆″悓姝ユ妸瀹冮噸鏂拌繕鍘熴€?*/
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

  /** 绔嬪嵆鍐欏叆闊抽琛岋紙鎵嬪姩寮€鍚悓姝ユ椂浣跨敤锛夛紝杩斿洖鏄惁鍙戠敓鍙樺寲銆?*/
  async uploadSongFilesNow(context: common.UIAbilityContext, rows: SongFileRow[],
    force: boolean = false): Promise<boolean> {
    if (!this.audioFileSyncEnabled) {
      return false;
    }
    return this.applySongFiles(context, rows, force);
  }

  /** 5 绉掗槻鎶栨敹闆嗛煶棰戣锛涘叧闂煶棰戝悓姝ユ椂涓嶆墽琛屼换浣曟搷浣溿€?*/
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

  /** 鍙彃鍏?鏇存柊闊抽琛岋紝涓嶅垹闄や簯绔煶棰戯紝閬垮厤澶氳澶囦簰鐩告竻绌烘枃浠躲€?*/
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

  async deleteCoverFiles(context: common.UIAbilityContext, songKeys: string[]): Promise<void> {
    if (songKeys.length === 0) {
      return;
    }
    const ok: boolean = await this.init(context);
    const store: relationalStore.RdbStore | undefined = this.store;
    if (!ok || store === undefined) {
      return;
    }
    try {
      const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_SONG_COVERS);
      predicates.in('songKey', songKeys);
      await store.delete(predicates);
      this.scheduleSync(context);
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
      this.applyCoverFiles(context, pending).then((changed: boolean) => {
        if (changed) {
          this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST).catch(() => {
          });
        }
      }).catch(() => {
      });
    }, SONG_META_DEBOUNCE_MS);
  }

  private async applyCoverFiles(context: common.UIAbilityContext, rows: CoverFileRow[]): Promise<boolean> {
    const ok: boolean = await this.init(context);
    const store: relationalStore.RdbStore | undefined = this.store;
    if (!ok || store === undefined) {
      return false;
    }
    const desired: Map<string, CoverFileRow> = new Map<string, CoverFileRow>();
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
      resultSet = store.querySqlSync('SELECT songKey,fileName,sizeBytes,cloudPath FROM songcovers');
      const keyIndex: number = resultSet.getColumnIndex('songKey');
      const nameIndex: number = resultSet.getColumnIndex('fileName');
      const sizeIndex: number = resultSet.getColumnIndex('sizeBytes');
      const cloudIndex: number = resultSet.getColumnIndex('cloudPath');
      while (resultSet.goToNextRow()) {
        const key: string = resultSet.getString(keyIndex);
        if (key.length === 0) {
          continue;
        }
        existing.set(key, this.coverFileSignature(resultSet.getString(nameIndex),
          resultSet.getLong(sizeIndex), resultSet.getString(cloudIndex)));
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `read songcovers failed: ${err.code} ${err.message}`);
      return false;
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) {
          Logger.warn('CloudSync', 'close songcovers result set failed');
        }
      }
    }
    const toInsert: CoverFileRow[] = [];
    const toUpdate: CoverFileRow[] = [];
    desired.forEach((row: CoverFileRow, key: string) => {
      const old: string | undefined = existing.get(key);
      if (old === undefined) {
        toInsert.push(row);
      } else if (old !== this.coverFileSignature(row.fileName, row.sizeBytes, row.cloudPath)) {
        toUpdate.push(row);
      }
    });
    if (toInsert.length === 0 && toUpdate.length === 0) {
      return false;
    }
    try {
      store.beginTransaction();
      if (toInsert.length > 0) {
        const valuesList: relationalStore.ValuesBucket[] = [];
        for (const row of toInsert) {
          valuesList.push(this.coverFileValues(row));
        }
        store.batchInsertSync(TABLE_SONG_COVERS, valuesList);
      }
      for (const row of toUpdate) {
        store.insertSync(TABLE_SONG_COVERS, this.coverFileValues(row),
          relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      }
      store.commit();
      Logger.info('CloudSync',
        `songcovers uploaded inserted=${toInsert.length} updated=${toUpdate.length}`);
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
      'fileName': row.fileName,
      'sizeBytes': row.sizeBytes,
      'updatedAt': row.updatedAt
    };
  }

  private coverFileSignature(fileName: string, sizeBytes: number, cloudPath: string): string {
    return ['v1', fileName, `${sizeBytes}`, cloudPath].join('\u0001');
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

  /** 璇诲彇鏈湴鍚屾琛紙浜戠鍚屾瀹屾垚鍚庡嵆涓烘渶鏂板悎骞剁粨鏋滐級銆?*/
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

  /** 璇诲彇鏈湴鍚屾鍚庣殑闊抽琛岋紝Asset 鍙兘浠嶅浜庝笅杞戒腑銆?*/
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

  async queryCoverFiles(): Promise<CoverFileRow[]> {
    const store: relationalStore.RdbStore | undefined = this.store;
    const result: CoverFileRow[] = [];
    if (store === undefined) {
      return result;
    }
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync('SELECT songKey,cloudPath,fileName,sizeBytes,updatedAt FROM songcovers');
      const keyIndex: number = resultSet.getColumnIndex('songKey');
      const cloudIndex: number = resultSet.getColumnIndex('cloudPath');
      const nameIndex: number = resultSet.getColumnIndex('fileName');
      const sizeIndex: number = resultSet.getColumnIndex('sizeBytes');
      const updatedIndex: number = resultSet.getColumnIndex('updatedAt');
      while (resultSet.goToNextRow()) {
        const row: CoverFileRow = new CoverFileRow();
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
      Logger.warn('CloudSync', `query songcovers failed: ${err.code} ${err.message}`);
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) {
          Logger.warn('CloudSync', 'close songcovers query failed');
        }
      }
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

  /** 鍏堝弻鍚戝悓姝ュ啀璇诲彇锛涘悓姝ュけ璐ヨ繑鍥?undefined锛岄伩鍏嶇敤鏃?绌烘暟鎹鐩栨湰鍦般€?*/
  async syncAndQueryPlaylists(context: common.UIAbilityContext): Promise<Playlist[] | undefined> {
    await this.syncNow(context, relationalStore.SyncMode.SYNC_MODE_TIME_FIRST);
    if (this.syncing || this.phase !== CloudSyncPhase.SUCCESS) {
      return undefined;
    }
    return this.queryPlaylists();
  }

  /** 鍚堝苟鐭椂闂村唴鐨勫娆℃敼鍔紝閬垮厤骞跺彂 cloudSync銆?*/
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

  /** 璁㈤槄浜戠鍙樺寲锛氶槻鎶栧悗鑷姩鍋氫竴娆′簯绔紭鍏堝悓姝ワ紝骞堕€氱煡椤甸潰鍚堝苟銆?*/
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
            // 鑷韩鍚屾寮曡捣鐨勫彉鏇达紝蹇界暐锛岄伩鍏嶅惊鐜€?
            return;
          }
          if (Date.now() < this.suppressCloudChangeUntil) {
            // 鍒氬畬鎴愮殑鍚屾浼氬湪鏈湴鍐欏叆鍚屾簮鏁版嵁锛屽拷鐣ュ叾鍥炲０锛岄伩鍏嶆尟鑽°€?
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

  /** 浜戠鏈夊彉鍖栨椂浠ヤ簯绔紭鍏堟ā寮忔媺鍙栦竴娆°€?*/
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

/** 鍏ㄥ眬鍗曚緥蹇嵎鍏ュ彛銆?*/
export const cloudSyncService: CloudSyncService = CloudSyncService.getInstance();
