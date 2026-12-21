import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { BYTES_PER_MB, MS_PER_SECOND } from '../common/Constants';
import { Logger } from '../common/Logger';
import {
  BLOCKED_STATE_COLUMNS, CREATE_BLOCKED_STATES_SQL, CREATE_NAS_CONNECTIONS_MIGRATE_SQL,
  CREATE_NAS_CONNECTIONS_SQL, CREATE_PLAYLIST_MEMBERS_MIGRATE_SQL, CREATE_PLAYLIST_MEMBERS_SQL,
  CREATE_SONG_COVERS_MIGRATE_SQL, CREATE_SONG_COVERS_SQL, CREATE_SONG_FILES_SQL,
  CREATE_SONG_LYRICS_SQL, CREATE_SONG_META_SQL, NAS_CONNECTION_COLUMNS, PLAYLIST_MEMBER_COLUMNS,
  SONG_COVER_COLUMNS, SONG_FILE_COLUMNS, SONG_META_COLUMNS
} from './SchemaSql';
import { buildColumnCopyPlan, ColumnCopyPlan, columnsMatch } from './SchemaMigration';
import { LOCAL_SCHEMA_VERSION, SchemaAction, schemaAction } from './SchemaVersion';
import {
  canonicalRemoteSourceValue, hasLegacyRemoteSourceScheme, LEGACY_REMOTE_SOURCE_SCHEME
} from '../common/RemoteSourcePrefix';

const DB_NAME: string = 'nightsea.db';
const DB_SECURITY_LEVEL: relationalStore.SecurityLevel = relationalStore.SecurityLevel.S3;
const CREATE_SCHEMA_META_SQL: string =
  'CREATE TABLE IF NOT EXISTS schema_meta (name TEXT PRIMARY KEY, value TEXT)';
const SCHEMA_VERSION_KEY: string = 'schemaVersion';
const CREATE_PLAYLIST_MEMBERS_INDEX_SQL: string =
  'CREATE INDEX IF NOT EXISTS nightsea_idx_playlistmembers_playlist ON playlistmembers(playlistId)';
const BLOCKED_LOCAL_CREATE_SQL: string =
  'CREATE TABLE IF NOT EXISTS blocked_states (' +
    'songKey TEXT PRIMARY KEY, title TEXT, artist TEXT, album TEXT, ' +
    'durationSec INTEGER, blocked INTEGER, updatedAt INTEGER)';
// 版本兼容迁移备份表（保留一版，后续 Track B 删除）：记录 songs.sourcePath/sourceFolder 迁移前旧值。
const CREATE_SONGS_REMOTE_SOURCE_BACKUP_SQL: string =
  'CREATE TABLE IF NOT EXISTS songs_remote_source_backup (' +
    'id TEXT PRIMARY KEY, sourcePath TEXT, sourceFolder TEXT, migratedAt INTEGER)';
// 版本兼容保留（后续删除）：旧前缀 GLOB 模式，供启动自检与诊断统计使用。
const LEGACY_REMOTE_SOURCE_GLOB: string = `${LEGACY_REMOTE_SOURCE_SCHEME}*`;

const CREATE_SONGS_SQL: string =
  'CREATE TABLE IF NOT EXISTS songs (' +
    'id TEXT PRIMARY KEY, title TEXT, artist TEXT, album TEXT, durationMs INTEGER, ' +
    'filePath TEXT, coverPath TEXT, addedAt INTEGER, sourceFolder TEXT, sourcePath TEXT, ' +
    'folder TEXT, size INTEGER, modifiedAt INTEGER, contentHash TEXT, ' +
    'loudnessGainDb REAL, loudnessPeak REAL, loudnessReady INTEGER, loudnessSource TEXT, ' +
    'cloudOnly INTEGER, cloudPath TEXT, trackNo INTEGER)';
const CREATE_TABLES: string[] = [
  CREATE_SCHEMA_META_SQL,
  CREATE_SONGS_SQL,
  'CREATE TABLE IF NOT EXISTS library_playlists (' +
    'id TEXT PRIMARY KEY, name TEXT, songIdsJson TEXT, createdAt INTEGER, updatedAt INTEGER)',
  'CREATE TABLE IF NOT EXISTS play_stats (' +
    'id TEXT PRIMARY KEY, lastPlayedAt INTEGER, count INTEGER)',
  BLOCKED_LOCAL_CREATE_SQL,
  'CREATE TABLE IF NOT EXISTS blocked_ids (songKey TEXT PRIMARY KEY)',
  CREATE_SONG_META_SQL,
  CREATE_SONG_FILES_SQL,
  CREATE_SONG_COVERS_SQL,
  CREATE_SONG_LYRICS_SQL,
  CREATE_PLAYLIST_MEMBERS_SQL,
  CREATE_BLOCKED_STATES_SQL,
  CREATE_NAS_CONNECTIONS_SQL,
  CREATE_SONGS_REMOTE_SOURCE_BACKUP_SQL,
  // 云同步按歌单删除成员时避免全表扫描（Additive，可安全删除）。
  CREATE_PLAYLIST_MEMBERS_INDEX_SQL
];

/**
 * nightsea.db 的共享 RDB Store。
 * 同一进程内同名数据库只能创建一个 Store，云同步与本地音乐数据共用此单例。
 */
export class NightSeaDatabase {
  private static readonly instance: NightSeaDatabase = new NightSeaDatabase();

  static getInstance(): NightSeaDatabase {
    return NightSeaDatabase.instance;
  }

  private store: relationalStore.RdbStore | undefined = undefined;

  init(context: common.UIAbilityContext): boolean {
    const cached: relationalStore.RdbStore | undefined = this.store;
    if (cached !== undefined) {
      return true;
    }
    const config: relationalStore.StoreConfig = {
      name: DB_NAME,
      securityLevel: DB_SECURITY_LEVEL
    };
    try {
      this.store = relationalStore.getRdbStoreSync(context, config);
      this.createBaseTables(this.store);
      const stored: number = this.readSchemaVersion(this.store);
      const action: SchemaAction = schemaAction(stored, LOCAL_SCHEMA_VERSION);
      if (action === SchemaAction.CURRENT) {
        Logger.info('NightSeaDb', `schema current v${stored}`);
        // 版本兼容保留（后续删除）：schema 已为当前版本仍自检残留旧前缀（降级回写/上次迁移失败）。
        this.ensureRemoteSourcePrefixMigrated(this.store);
        return true;
      }
      if (action === SchemaAction.DOWNGRADE) {
        Logger.warn('NightSeaDb',
          `schema downgrade ignored: stored=${stored} app=${LOCAL_SCHEMA_VERSION}`);
        return true;
      }
      Logger.info('NightSeaDb', `schema migrate ${stored} -> ${LOCAL_SCHEMA_VERSION}`);
      const ok: boolean = this.runMigrations(this.store, stored);
      if (ok) {
        this.writeSchemaVersion(this.store, LOCAL_SCHEMA_VERSION);
        Logger.info('NightSeaDb', `schema stamped v${LOCAL_SCHEMA_VERSION}`);
      } else {
        Logger.warn('NightSeaDb', 'schema migration incomplete; retry next launch');
      }
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('NightSeaDb', `open store failed: ${err.code} ${err.message}`);
      this.store = undefined;
      return false;
    }
  }

  getStore(): relationalStore.RdbStore | undefined {
    return this.store;
  }

  /** 诊断：返回数据库当前记录的 schemaVersion；store 未打开返回 -1。只读，不修改 schema。 */
  getStoredSchemaVersion(): number {
    const store: relationalStore.RdbStore | undefined = this.store;
    if (store === undefined) {
      return -1;
    }
    return this.readSchemaVersion(store);
  }

  /** 诊断：统计 songs 中仍带旧 webdav:// 前缀的行数；失败或未打开返回 -1。只读。 */
  countLegacyRemoteSourceRows(): number {
    const store: relationalStore.RdbStore | undefined = this.store;
    if (store === undefined) {
      return -1;
    }
    const sql: string = 'SELECT COUNT(*) AS total FROM songs WHERE ' +
      `sourcePath GLOB '${LEGACY_REMOTE_SOURCE_GLOB}' ` +
      `OR sourceFolder GLOB '${LEGACY_REMOTE_SOURCE_GLOB}'`;
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync(sql);
      if (!resultSet.goToNextRow()) {
        return -1;
      }
      return resultSet.getLong(resultSet.getColumnIndex('total'));
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('NightSeaDb',
        `count legacy remote source rows failed: ${err.code} ${err.message}`);
      return -1;
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (closeError) { // silent-ok: 关闭诊断查询 ResultSet 失败不影响统计结果
        }
      }
    }
  }

  /** 诊断：统计迁移备份表行数；表不存在、失败或未打开返回 -1。只读。 */
  countRemoteSourceBackupRows(): number {
    const store: relationalStore.RdbStore | undefined = this.store;
    if (store === undefined) {
      return -1;
    }
    // 版本兼容保留（后续删除）：songs_remote_source_backup 为迁移备份表。
    return this.countRows(store, 'songs_remote_source_backup');
  }

  /** 版本兼容保留（后续删除）：schema 已是当前版本时幂等自检残留 webdav:// 并重写，失败保留旧值下次重试。 */
  private ensureRemoteSourcePrefixMigrated(store: relationalStore.RdbStore): void {
    const columns: string[] = this.tableColumns(store, 'songs');
    if (columns.indexOf('sourcePath') < 0 || columns.indexOf('sourceFolder') < 0) {
      return;
    }
    let hasLegacy: boolean = false;
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync(
        'SELECT id FROM songs WHERE ' +
          `sourcePath GLOB '${LEGACY_REMOTE_SOURCE_GLOB}' ` +
          `OR sourceFolder GLOB '${LEGACY_REMOTE_SOURCE_GLOB}' LIMIT 1`);
      hasLegacy = resultSet.goToNextRow();
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('NightSeaDb',
        `remote source prefix self-check query failed: ${err.code} ${err.message}`);
      return;
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (closeError) { // silent-ok: 关闭自检 ResultSet 失败不影响启动流程
        }
      }
    }
    if (!hasLegacy) {
      return;
    }
    if (this.migrateRemoteSourcePrefix(store)) {
      Logger.info('NightSeaDb', 'remote source prefix self-check migrated legacy rows');
    } else {
      Logger.warn('NightSeaDb',
        'remote source prefix self-check failed; keep legacy values and retry next launch');
    }
  }

  private runMigrations(store: relationalStore.RdbStore, from: number): boolean {
    let ok: boolean = true;
    if (from < 1) {
      if (!this.runV1BaselineMigrations(store)) {
        ok = false;
      }
    }
    // v2 -> v3：local songs 增加线性峰值，用于正增益限幅；runV1BaselineMigrations 新建表时已包含该列。
    if (from < 3) {
      try {
        store.executeSync('ALTER TABLE songs ADD COLUMN loudnessPeak REAL');
      } catch (error) {
        const err = error as BusinessError;
        Logger.info('NightSeaDb', `songs loudnessPeak column ready: ${err.code}`);
      }
      if (!this.songsTableHasColumn(store, 'loudnessPeak')) {
        Logger.warn('NightSeaDb', 'songs loudnessPeak column missing after migration');
        ok = false;
      }
    }
    // v3 -> v4：local songs 增加内嵌标签音轨号，用于专辑二级页按音轨号排序。
    if (from < 4) {
      try {
        store.executeSync('ALTER TABLE songs ADD COLUMN trackNo INTEGER');
      } catch (error) {
        const err = error as BusinessError;
        Logger.info('NightSeaDb', `songs trackNo column ready: ${err.code}`);
      }
      if (!this.songsTableHasColumn(store, 'trackNo')) {
        Logger.warn('NightSeaDb', 'songs trackNo column missing after migration');
        ok = false;
      }
    }
    // v6 -> v7：nasconnections.basePath 重命名为 rootPath，再统一 canonical 列顺序。
    // 先重命名以保留旧列值；重命名失败则跳过重建并保留旧表。云同步注册对列顺序敏感，
    // 因此随后仍用临时表重建并校验行数；v5 及更早库也在这里补齐 protocol/hasPassword。
    if (from < 7) {
      const columns: string[] = this.tableColumns(store, 'nasconnections');
      const hasBasePath: boolean = columns.indexOf('basePath') >= 0;
      const hasRootPath: boolean = columns.indexOf('rootPath') >= 0;
      let renamed: boolean = true;
      if (hasBasePath && !hasRootPath) {
        try {
          store.executeSync('ALTER TABLE nasconnections RENAME COLUMN basePath TO rootPath');
        } catch (error) {
          const err = error as BusinessError;
          Logger.warn('NightSeaDb', `rename nasconnections basePath failed: ${err.code} ${err.message}`);
          renamed = false;
          ok = false;
        }
      }
      if (renamed) {
        const defaults: Map<string, string> = new Map<string, string>();
        defaults.set('protocol', "'webdav'");
        defaults.set('password', 'NULL');
        defaults.set('hasPassword', '0');
        defaults.set('protocolConfig', "'{}'");
        defaults.set('deleted', '0');
        if (!this.rebuildTablePreservingRows(store, 'nasconnections', 'nasconnections_migrate',
          CREATE_NAS_CONNECTIONS_MIGRATE_SQL, NAS_CONNECTION_COLUMNS, 'id', defaults, '')) {
          ok = false;
        }
      }
    }
    // v7 -> v8：为已有连接补协议扩展字段；旧行默认空 JSON。
    if (from < 8 && ok) {
      const columns: string[] = this.tableColumns(store, 'nasconnections');
      if (columns.indexOf('protocolConfig') < 0) {
        try {
          store.executeSync('ALTER TABLE nasconnections ADD COLUMN protocolConfig TEXT');
        } catch (error) {
          const err = error as BusinessError;
          Logger.warn('NightSeaDb',
            `add nasconnections.protocolConfig failed: ${err.code} ${err.message}`);
          ok = false;
        }
      }
      if (ok && this.tableColumns(store, 'nasconnections').indexOf('protocolConfig') < 0) {
        Logger.warn('NightSeaDb', 'nasconnections protocolConfig column missing after migration');
        ok = false;
      }
      if (ok) {
        try {
          store.executeSync(
            "UPDATE nasconnections SET protocolConfig='{}' " +
              "WHERE protocolConfig IS NULL OR protocolConfig=''");
        } catch (error) {
          const err = error as BusinessError;
          Logger.warn('NightSeaDb',
            `initialize nasconnections.protocolConfig failed: ${err.code} ${err.message}`);
          ok = false;
        }
      }
    }
    // v8 -> v9：NAS 连接改为显式软删除墓碑，旧行默认未删除。
    if (from < 9 && ok) {
      const columns: string[] = this.tableColumns(store, 'nasconnections');
      if (columns.indexOf('deleted') < 0) {
        try {
          store.executeSync('ALTER TABLE nasconnections ADD COLUMN deleted INTEGER');
        } catch (error) {
          const err = error as BusinessError;
          Logger.warn('NightSeaDb',
            `add nasconnections.deleted failed: ${err.code} ${err.message}`);
          ok = false;
        }
      }
      if (ok && this.tableColumns(store, 'nasconnections').indexOf('deleted') < 0) {
        Logger.warn('NightSeaDb', 'nasconnections deleted column missing after migration');
        ok = false;
      }
      if (ok) {
        try {
          store.executeSync('UPDATE nasconnections SET deleted=0 WHERE deleted IS NULL');
        } catch (error) {
          const err = error as BusinessError;
          Logger.warn('NightSeaDb',
            `initialize nasconnections.deleted failed: ${err.code} ${err.message}`);
          ok = false;
        }
      }
    }
    // v9 -> v10：本地远端来源逻辑键前缀 webdav:// 迁移为 remote://，旧值备份到 songs_remote_source_backup。
    // 版本兼容迁移（后续删除）：最低支持版本达标且旧数据迁移完成后，可移除本分支与备份表。
    if (from < 10 && ok) {
      if (!this.migrateRemoteSourcePrefix(store)) {
        ok = false;
      }
    }
    // v10 -> v11：云同步 songmeta 增加响度列（综合响度 LUFS / 线性峰值，均可空）；旧行为 NULL。
    if (from < 11 && ok) {
      const before: string[] = this.songMetaColumnNames(store);
      if (before.length === 0) {
        Logger.warn('NightSeaDb', 'songmeta table missing during v11 migration');
        ok = false;
      } else {
        const missing: string[] = [];
        if (before.indexOf('loudnessLufs') < 0) {
          missing.push('loudnessLufs');
        }
        if (before.indexOf('loudnessPeak') < 0) {
          missing.push('loudnessPeak');
        }
        for (const column of missing) {
          try {
            store.executeSync(`ALTER TABLE songmeta ADD COLUMN ${column} REAL`);
          } catch (error) {
            const err = error as BusinessError;
            Logger.warn('NightSeaDb',
              `add songmeta.${column} failed: ${err.code} ${err.message}`);
            ok = false;
          }
        }
        const after: string[] = this.songMetaColumnNames(store);
        if (after.indexOf('loudnessLufs') < 0 || after.indexOf('loudnessPeak') < 0) {
          Logger.warn('NightSeaDb', 'songmeta loudness columns missing after migration');
          ok = false;
        }
        if (ok && !this.rebuildSongMetaIfNeeded(store)) {
          ok = false;
        }
      }
    }
    // v1 -> v2：songlyrics 为纯新增表，由 createBaseTables 幂等创建；不 ALTER/DROP 任何旧表字段。
    return ok;
  }

  /** v9 -> v10：重写 songs.sourcePath/sourceFolder 的 webdav:// 前缀为 remote://，提交后回读校验。 */
  private migrateRemoteSourcePrefix(store: relationalStore.RdbStore): boolean {
    const columns: string[] = this.tableColumns(store, 'songs');
    if (columns.indexOf('id') < 0 || columns.indexOf('sourcePath') < 0 ||
      columns.indexOf('sourceFolder') < 0) {
      Logger.warn('NightSeaDb', 'songs remote source prefix migrate aborted: missing columns');
      return false;
    }
    const ids: string[] = [];
    const oldPaths: string[] = [];
    const oldFolders: string[] = [];
    const newPaths: string[] = [];
    const newFolders: string[] = [];
    let totalRows: number = 0;
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync('SELECT id,sourcePath,sourceFolder FROM songs ORDER BY rowid');
      const idIndex: number = resultSet.getColumnIndex('id');
      const pathIndex: number = resultSet.getColumnIndex('sourcePath');
      const folderIndex: number = resultSet.getColumnIndex('sourceFolder');
      while (resultSet.goToNextRow()) {
        totalRows++;
        const id: string = resultSet.getString(idIndex);
        const sourcePath: string = resultSet.getString(pathIndex);
        const sourceFolder: string = resultSet.getString(folderIndex);
        const nextPath: string = canonicalRemoteSourceValue(sourcePath);
        const nextFolder: string = canonicalRemoteSourceValue(sourceFolder);
        if (nextPath !== sourcePath || nextFolder !== sourceFolder) {
          ids.push(id);
          oldPaths.push(sourcePath);
          oldFolders.push(sourceFolder);
          newPaths.push(nextPath);
          newFolders.push(nextFolder);
        }
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('NightSeaDb',
        `read songs for remote source prefix failed: ${err.code} ${err.message}`);
      return false;
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (closeError) { // silent-ok: 关闭查询 ResultSet 失败不影响迁移判断
        }
      }
    }
    if (ids.length === 0) {
      return true;
    }
    const migratedAt: number = Date.now();
    try {
      store.beginTransaction();
      store.executeSync('DELETE FROM songs_remote_source_backup');
      const backupRows: relationalStore.ValuesBucket[] = [];
      for (let i = 0; i < ids.length; i++) {
        const row: relationalStore.ValuesBucket = {
          'id': ids[i],
          'sourcePath': oldPaths[i],
          'sourceFolder': oldFolders[i],
          'migratedAt': migratedAt
        };
        backupRows.push(row);
      }
      store.batchInsertSync('songs_remote_source_backup', backupRows);
      for (let i = 0; i < ids.length; i++) {
        const values: relationalStore.ValuesBucket = {
          'sourcePath': newPaths[i],
          'sourceFolder': newFolders[i]
        };
        const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('songs');
        predicates.equalTo('id', ids[i]);
        const updated: number = store.updateSync(values, predicates);
        if (updated !== 1) {
          throw new Error(`songs remote source prefix update mismatch ${updated}/1 id=${ids[i]}`);
        }
      }
      store.commit();
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('NightSeaDb', 'songs remote source prefix rollback failed');
      }
      const err = error as BusinessError;
      Logger.warn('NightSeaDb',
        `songs remote source prefix migrate failed: ${err.code} ${err.message}`);
      return false;
    }
    // 事务内查询看不到未提交更新；提交后回读校验行数、前缀与备份对应关系。
    if (!this.verifyRemoteSourcePrefixMigration(store, totalRows, ids, oldPaths, oldFolders,
      newPaths, newFolders)) {
      this.restoreRemoteSourcePrefixBackup(store);
      return false;
    }
    Logger.info('NightSeaDb', `songs remote source prefix migrated rows=${ids.length}`);
    return true;
  }

  private verifyRemoteSourcePrefixMigration(store: relationalStore.RdbStore, expectedTotal: number,
    ids: string[], oldPaths: string[], oldFolders: string[], newPaths: string[],
    newFolders: string[]): boolean {
    const currentTotal: number = this.countRows(store, 'songs');
    if (currentTotal !== expectedTotal) {
      Logger.warn('NightSeaDb',
        `songs remote source prefix verify failed: rows ${expectedTotal} -> ${currentTotal}`);
      return false;
    }
    const actualPaths: Map<string, string> = new Map<string, string>();
    const actualFolders: Map<string, string> = new Map<string, string>();
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync('SELECT id,sourcePath,sourceFolder FROM songs');
      const idIndex: number = resultSet.getColumnIndex('id');
      const pathIndex: number = resultSet.getColumnIndex('sourcePath');
      const folderIndex: number = resultSet.getColumnIndex('sourceFolder');
      while (resultSet.goToNextRow()) {
        const id: string = resultSet.getString(idIndex);
        const sourcePath: string = resultSet.getString(pathIndex);
        const sourceFolder: string = resultSet.getString(folderIndex);
        if (hasLegacyRemoteSourceScheme(sourcePath) || hasLegacyRemoteSourceScheme(sourceFolder)) {
          Logger.warn('NightSeaDb', `songs remote source prefix still legacy: id=${id}`);
          return false;
        }
        actualPaths.set(id, sourcePath);
        actualFolders.set(id, sourceFolder);
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('NightSeaDb',
        `verify songs remote source prefix failed: ${err.code} ${err.message}`);
      return false;
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (closeError) { // silent-ok: 关闭校验 ResultSet 失败不影响迁移结果
        }
      }
    }
    for (let i = 0; i < ids.length; i++) {
      const id: string = ids[i];
      const expectedPath: string = canonicalRemoteSourceValue(oldPaths[i]);
      const expectedFolder: string = canonicalRemoteSourceValue(oldFolders[i]);
      if (newPaths[i] !== expectedPath || newFolders[i] !== expectedFolder ||
        actualPaths.get(id) !== expectedPath || actualFolders.get(id) !== expectedFolder) {
        Logger.warn('NightSeaDb', `songs remote source prefix verify mismatch id=${id}`);
        return false;
      }
    }
    return true;
  }

  private restoreRemoteSourcePrefixBackup(store: relationalStore.RdbStore): void {
    const ids: string[] = [];
    const oldPaths: string[] = [];
    const oldFolders: string[] = [];
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync(
        'SELECT id,sourcePath,sourceFolder FROM songs_remote_source_backup');
      const idIndex: number = resultSet.getColumnIndex('id');
      const pathIndex: number = resultSet.getColumnIndex('sourcePath');
      const folderIndex: number = resultSet.getColumnIndex('sourceFolder');
      while (resultSet.goToNextRow()) {
        ids.push(resultSet.getString(idIndex));
        oldPaths.push(resultSet.getString(pathIndex));
        oldFolders.push(resultSet.getString(folderIndex));
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('NightSeaDb',
        `read remote source prefix backup failed: ${err.code} ${err.message}`);
      return;
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (closeError) { // silent-ok: 关闭备份表 ResultSet 失败不影响回退
        }
      }
    }
    if (ids.length === 0) {
      return;
    }
    try {
      store.beginTransaction();
      for (let i = 0; i < ids.length; i++) {
        const values: relationalStore.ValuesBucket = {
          'sourcePath': oldPaths[i],
          'sourceFolder': oldFolders[i]
        };
        const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('songs');
        predicates.equalTo('id', ids[i]);
        store.updateSync(values, predicates);
      }
      store.commit();
      Logger.warn('NightSeaDb', `songs remote source prefix restored rows=${ids.length}`);
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('NightSeaDb', 'songs remote source prefix restore rollback failed');
      }
      const err = error as BusinessError;
      Logger.warn('NightSeaDb',
        `restore songs remote source prefix failed: ${err.code} ${err.message}`);
    }
  }

  private songsTableHasColumn(store: relationalStore.RdbStore, column: string): boolean {
    const columns: string[] = this.tableColumns(store, 'songs');
    return columns.indexOf(column) >= 0;
  }

  private readSchemaVersion(store: relationalStore.RdbStore): number {
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync(
        `SELECT value FROM schema_meta WHERE name = '${SCHEMA_VERSION_KEY}'`);
      if (!resultSet.goToNextRow()) {
        return 0;
      }
      const raw: string = resultSet.getString(resultSet.getColumnIndex('value'));
      const parsed: number = Number(raw);
      return Number.isFinite(parsed) && parsed >= 0 ? parsed : 0;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('NightSeaDb', `read schema version failed: ${err.code} ${err.message}`);
      return 0;
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) { // silent-ok: 关闭版本查询 ResultSet 失败不影响迁移判断
        }
      }
    }
  }

  private writeSchemaVersion(store: relationalStore.RdbStore, version: number): void {
    try {
      store.executeSync(
        `INSERT OR REPLACE INTO schema_meta (name, value) VALUES ('${SCHEMA_VERSION_KEY}', '${version}')`);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('NightSeaDb', `write schema version failed: ${err.code} ${err.message}`);
    }
  }

  /** 旧版本 songs 表结构不同，保留为 legacy 表并创建当前结构。 */
  private archiveLegacySongsTable(store: relationalStore.RdbStore): boolean {
    if (this.songsTableHasFileColumn(store)) {
      return true;
    }
    const legacyName: string = `songs_legacy_${Date.now()}`;
    try {
      store.executeSync(`ALTER TABLE songs RENAME TO ${legacyName}`);
      store.executeSync(CREATE_SONGS_SQL);
      Logger.warn('NightSeaDb', `legacy songs table archived as ${legacyName}`);
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('NightSeaDb', `migrate legacy songs failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  private songsTableHasFileColumn(store: relationalStore.RdbStore): boolean {
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync('PRAGMA table_info(songs)');
      const nameIndex: number = resultSet.getColumnIndex('name');
      while (resultSet.goToNextRow()) {
        if (resultSet.getString(nameIndex) === 'filePath') {
          return true;
        }
      }
      return false;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('NightSeaDb', `inspect songs schema failed: ${err.code} ${err.message}`);
      return false;
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) { // silent-ok: ResultSet 关闭失败不影响已迁移结果
        }
      }
    }
  }

  private dropLegacySongsTables(store: relationalStore.RdbStore): boolean {
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    const names: string[] = [];
    try {
      resultSet = store.querySqlSync("SELECT name FROM sqlite_master WHERE type='table'");
      const nameIndex: number = resultSet.getColumnIndex('name');
      while (resultSet.goToNextRow()) {
        const name: string = resultSet.getString(nameIndex);
        if (name.startsWith('songs_legacy_')) {
          names.push(name);
        }
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('NightSeaDb', `list legacy songs tables failed: ${err.code} ${err.message}`);
      return false;
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) { // silent-ok: ResultSet 关闭失败不影响已迁移结果
        }
      }
    }
    let ok: boolean = true;
    for (const name of names) {
      try {
        store.executeSync(`DROP TABLE IF EXISTS "${name}"`);
        Logger.info('NightSeaDb', `dropped legacy songs table=${name}`);
      } catch (error) {
        const err = error as BusinessError;
        Logger.warn('NightSeaDb',
          `drop legacy songs table ${name} failed: ${err.code} ${err.message}`);
        ok = false;
      }
    }
    return ok;
  }

  /** 幂等建表：每次启动都执行，保证表和索引存在。 */
  private createBaseTables(store: relationalStore.RdbStore): void {
    for (const sql of CREATE_TABLES) {
      try {
        store.executeSync(sql);
      } catch (error) {
        const err = error as BusinessError;
        Logger.warn('NightSeaDb', `create table failed: ${err.code} ${err.message}`);
      }
    }
  }

  /** v0 -> v1：保留现有迁移顺序；任一步失败都继续尝试其余步骤，但阻止写版本号。 */
  private runV1BaselineMigrations(store: relationalStore.RdbStore): boolean {
    let ok: boolean = true;
    if (!this.archiveLegacySongsTable(store)) {
      ok = false;
    }
    if (this.songsTableHasFileColumn(store)) {
      if (!this.dropLegacySongsTables(store)) {
        ok = false;
      }
    }
    try {
      store.executeSync('ALTER TABLE songs ADD COLUMN cloudOnly INTEGER');
    } catch (error) {
      const err = error as BusinessError;
      Logger.info('NightSeaDb', `songs cloudOnly column ready: ${err.code}`);
    }
    try {
      store.executeSync('ALTER TABLE songs ADD COLUMN cloudPath TEXT');
    } catch (error) {
      const err = error as BusinessError;
      Logger.info('NightSeaDb', `songs cloudPath column ready: ${err.code}`);
    }
    // 文件大小改为字节；旧库补列并回填后删除 sizeMB。
    try {
      store.executeSync('ALTER TABLE songmeta ADD COLUMN sizeBytes INTEGER');
    } catch (error) {
      const err = error as BusinessError;
      Logger.info('NightSeaDb', `songmeta sizeBytes column ready: ${err.code}`);
    }
    try {
      store.executeSync(
        `UPDATE songmeta SET sizeBytes = CAST(sizeMB * ${BYTES_PER_MB} AS INTEGER) ` +
          'WHERE (sizeBytes IS NULL OR sizeBytes = 0) AND sizeMB > 0');
    } catch (error) {
      const err = error as BusinessError;
      Logger.info('NightSeaDb', `songmeta sizeBytes backfill skipped: ${err.code}`);
    }
    try {
      store.executeSync('ALTER TABLE songmeta DROP COLUMN sizeMB');
      Logger.info('NightSeaDb', 'songmeta sizeMB column dropped');
    } catch (error) {
      const err = error as BusinessError;
      Logger.info('NightSeaDb', `songmeta sizeMB column drop skipped: ${err.code}`);
    }
    // ALTER 追加的列顺序与云同步 schema 不一致时会导致注册失败，重建为标准顺序。
    if (!this.rebuildSongMetaIfNeeded(store)) {
      ok = false;
    }
    if (!this.rebuildSongFilesIfNeeded(store)) {
      ok = false;
    }
    if (!this.rebuildBlocklistStatesIfNeeded(store)) {
      ok = false;
    }
    if (!this.rebuildSongCoversIfNeeded(store)) {
      ok = false;
    }
    if (!this.rebuildPlaylistMembersIfNeeded(store)) {
      ok = false;
    }
    return ok;
  }

  /** 旧成员表带 position、没有 member；保留行重建，member 缺失时按 1（真实成员）填充。 */
  private rebuildPlaylistMembersIfNeeded(store: relationalStore.RdbStore): boolean {
    return this.rebuildTablePreservingRows(store, 'playlistmembers', 'playlistmembers_migrate',
      CREATE_PLAYLIST_MEMBERS_MIGRATE_SQL, PLAYLIST_MEMBER_COLUMNS, 'id',
      this.playlistMemberDefaults(), CREATE_PLAYLIST_MEMBERS_INDEX_SQL);
  }

  /** 旧双表封面结构升级为每歌独立封面；保留行，缺失的 cloudPath/sizeBytes 用空值。 */
  private rebuildSongCoversIfNeeded(store: relationalStore.RdbStore): boolean {
    this.dropLegacyCoversTable(store);
    return this.rebuildTablePreservingRows(store, 'songcovers', 'songcovers_migrate',
      CREATE_SONG_COVERS_MIGRATE_SQL, SONG_COVER_COLUMNS, 'songKey',
      this.songCoverDefaults(), '');
  }

  private dropLegacyCoversTable(store: relationalStore.RdbStore): void {
    try {
      store.executeSync('DROP TABLE IF EXISTS covers');
    } catch (error) {
      Logger.warn('NightSeaDb', 'drop legacy covers table failed');
    }
  }

  /** 旧表逐列复制到目标结构；行数不一致或缺少主键时回滚并保留旧表。 */
  private rebuildTablePreservingRows(store: relationalStore.RdbStore, table: string,
    tempTable: string, tempCreateSql: string, expectedColumns: string[],
    primaryKey: string, defaults: Map<string, string>, postRenameSql: string): boolean {
    const actual: string[] = this.tableColumns(store, table);
    if (actual.length === 0) {
      Logger.warn('NightSeaDb', `read ${table} columns failed`);
      return false;
    }
    if (columnsMatch(actual, expectedColumns)) {
      return true;
    }
    const plan: ColumnCopyPlan | undefined =
      buildColumnCopyPlan(expectedColumns, actual, primaryKey, defaults);
    if (plan === undefined) {
      Logger.warn('NightSeaDb', `${table} migrate aborted: missing primary key ${primaryKey}`);
      return false;
    }
    const before: number = this.countRows(store, table);
    if (before < 0) {
      return false;
    }
    try {
      store.beginTransaction();
      store.executeSync(`DROP TABLE IF EXISTS ${tempTable}`);
      store.executeSync(tempCreateSql);
      store.executeSync(`INSERT INTO ${tempTable} (${plan.targets.join(',')}) ` +
        `SELECT ${plan.sources.join(',')} FROM ${table}`);
      store.executeSync(`DROP TABLE ${table}`);
      store.executeSync(`ALTER TABLE ${tempTable} RENAME TO ${table}`);
      if (postRenameSql.length > 0) {
        store.executeSync(postRenameSql);
      }
      store.commit();
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('NightSeaDb', `${table} rebuild rollback failed`);
      }
      const err = error as BusinessError;
      Logger.warn('NightSeaDb', `${table} rebuild failed: ${err.code} ${err.message}`);
      return false;
    }
    // 事务内查询看不到未提交的临时表，行数校验放在 commit 之后。
    const after: number = this.countRows(store, table);
    if (after !== before) {
      Logger.warn('NightSeaDb', `${table} row count mismatch ${before} -> ${after}`);
      return false;
    }
    Logger.info('NightSeaDb', `${table} rebuilt rows=${after}`);
    return true;
  }

  private tableColumns(store: relationalStore.RdbStore, table: string): string[] {
    const names: string[] = [];
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync(`PRAGMA table_info(${table})`);
      const nameIndex: number = resultSet.getColumnIndex('name');
      while (resultSet.goToNextRow()) {
        names.push(resultSet.getString(nameIndex));
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('NightSeaDb', `read ${table} columns failed: ${err.code} ${err.message}`);
      return [];
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) { // silent-ok: ResultSet 关闭失败不影响列读取结果
        }
      }
    }
    return names;
  }

  private countRows(store: relationalStore.RdbStore, table: string): number {
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync(`SELECT COUNT(*) AS total FROM ${table}`);
      if (!resultSet.goToNextRow()) {
        Logger.warn('NightSeaDb', `count ${table} returned no row`);
        return -1;
      }
      return resultSet.getLong(resultSet.getColumnIndex('total'));
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('NightSeaDb', `count ${table} rows failed: ${err.code} ${err.message}`);
      return -1;
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) { // silent-ok: ResultSet 关闭失败不影响行数统计
        }
      }
    }
  }

  private songCoverDefaults(): Map<string, string> {
    const defaults: Map<string, string> = new Map<string, string>();
    defaults.set('cloudPath', "''");
    defaults.set('sizeBytes', '0');
    defaults.set('updatedAt', '0');
    return defaults;
  }

  /** 旧成员表没有 member 列；旧行是真实成员，必须填 1，填 0 会变成删除墓碑。 */
  private playlistMemberDefaults(): Map<string, string> {
    const defaults: Map<string, string> = new Map<string, string>();
    defaults.set('member', '1');
    defaults.set('updatedAt', '0');
    defaults.set('playlistId', "''");
    defaults.set('songKey', "''");
    return defaults;
  }

  /** 屏蔽状态表统一使用 durationSec；旧 durationMs 数据按秒换算迁移。 */
  private rebuildBlocklistStatesIfNeeded(store: relationalStore.RdbStore): boolean {
    const first: boolean =
      this.rebuildBlockedTableIfNeeded(store, 'blocked_states', BLOCKED_LOCAL_CREATE_SQL);
    const second: boolean =
      this.rebuildBlockedTableIfNeeded(store, 'blockedstates', CREATE_BLOCKED_STATES_SQL);
    return first && second;
  }

  private rebuildBlockedTableIfNeeded(store: relationalStore.RdbStore, tableName: string,
    createSql: string): boolean {
    const names: string[] = [];
    let columnsSet: relationalStore.ResultSet | undefined = undefined;
    try {
      columnsSet = store.querySqlSync(`PRAGMA table_info(${tableName})`);
      const nameIndex: number = columnsSet.getColumnIndex('name');
      while (columnsSet.goToNextRow()) {
        names.push(columnsSet.getString(nameIndex));
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('NightSeaDb', `read ${tableName} columns failed: ${err.code} ${err.message}`);
      return false;
    } finally {
      if (columnsSet !== undefined) {
        try {
          columnsSet.close();
        } catch (error) {
          Logger.warn('NightSeaDb', `close ${tableName} columns failed`);
        }
      }
    }
    if (names.length === 0) {
      Logger.warn('NightSeaDb', `read ${tableName} columns failed`);
      return false;
    }
    if (names.length === BLOCKED_STATE_COLUMNS.length) {
      let same: boolean = true;
      for (let i = 0; i < names.length; i++) {
        if (names[i] !== BLOCKED_STATE_COLUMNS[i]) {
          same = false;
          break;
        }
      }
      if (same) {
        return true;
      }
    }
    let durationColumn: string = '';
    if (names.indexOf('durationSec') >= 0) {
      durationColumn = 'durationSec';
    } else if (names.indexOf('durationMs') >= 0) {
      durationColumn = 'durationMs';
    }
    if (durationColumn.length === 0) {
      Logger.warn('NightSeaDb', `${tableName} migrate aborted: no duration column`);
      return false;
    }
    const rows: relationalStore.ValuesBucket[] = [];
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync(
        `SELECT songKey,title,artist,album,${durationColumn},blocked,updatedAt FROM ${tableName}`);
      const keyIndex: number = resultSet.getColumnIndex('songKey');
      const titleIndex: number = resultSet.getColumnIndex('title');
      const artistIndex: number = resultSet.getColumnIndex('artist');
      const albumIndex: number = resultSet.getColumnIndex('album');
      const durationIndex: number = resultSet.getColumnIndex(durationColumn);
      const blockedIndex: number = resultSet.getColumnIndex('blocked');
      const updatedIndex: number = resultSet.getColumnIndex('updatedAt');
      while (resultSet.goToNextRow()) {
        let durationSec: number = resultSet.getLong(durationIndex);
        if (durationColumn === 'durationMs') {
          durationSec = Math.round(durationSec / MS_PER_SECOND);
        }
        const values: relationalStore.ValuesBucket = {
          'songKey': resultSet.getString(keyIndex),
          'title': resultSet.getString(titleIndex),
          'artist': resultSet.getString(artistIndex),
          'album': resultSet.getString(albumIndex),
          'durationSec': durationSec,
          'blocked': resultSet.getLong(blockedIndex),
          'updatedAt': resultSet.getLong(updatedIndex)
        };
        rows.push(values);
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('NightSeaDb', `read ${tableName} for rebuild failed: ${err.code} ${err.message}`);
      return false;
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) {
          Logger.warn('NightSeaDb', `close ${tableName} rebuild failed`);
        }
      }
    }
    try {
      store.beginTransaction();
      store.executeSync(`DROP TABLE ${tableName}`);
      store.executeSync(createSql);
      if (rows.length > 0) {
        store.batchInsertSync(tableName, rows);
      }
      store.commit();
      Logger.info('NightSeaDb', `${tableName} rebuilt rows=${rows.length}`);
      return true;
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('NightSeaDb', `${tableName} rebuild rollback failed`);
      }
      const err = error as BusinessError;
      Logger.warn('NightSeaDb', `${tableName} rebuild failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  private rebuildSongFilesIfNeeded(store: relationalStore.RdbStore): boolean {
    const names: string[] = [];
    let columnsSet: relationalStore.ResultSet | undefined = undefined;
    try {
      columnsSet = store.querySqlSync('PRAGMA table_info(songfiles)');
      const nameIndex: number = columnsSet.getColumnIndex('name');
      while (columnsSet.goToNextRow()) {
        names.push(columnsSet.getString(nameIndex));
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('NightSeaDb', `read songfiles columns failed: ${err.code} ${err.message}`);
      return false;
    } finally {
      if (columnsSet !== undefined) {
        try {
          columnsSet.close();
        } catch (error) {
          Logger.warn('NightSeaDb', 'close songfiles columns failed');
        }
      }
    }
    if (names.length === 0) {
      Logger.warn('NightSeaDb', 'read songfiles columns failed');
      return false;
    }
    if (names.length === SONG_FILE_COLUMNS.length) {
      let same: boolean = true;
      for (let i = 0; i < names.length; i++) {
        if (names[i] !== SONG_FILE_COLUMNS[i]) {
          same = false;
          break;
        }
      }
      if (same) {
        return true;
      }
    }
    const rows: relationalStore.ValuesBucket[] = [];
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync('SELECT songKey,fileName,sizeBytes,updatedAt FROM songfiles');
      const keyIndex: number = resultSet.getColumnIndex('songKey');
      const nameIndex: number = resultSet.getColumnIndex('fileName');
      const sizeIndex: number = resultSet.getColumnIndex('sizeBytes');
      const updatedIndex: number = resultSet.getColumnIndex('updatedAt');
      while (resultSet.goToNextRow()) {
        const values: relationalStore.ValuesBucket = {
          'songKey': resultSet.getString(keyIndex),
          'cloudPath': '',
          'fileName': resultSet.getString(nameIndex),
          'sizeBytes': resultSet.getLong(sizeIndex),
          'updatedAt': resultSet.getLong(updatedIndex)
        };
        rows.push(values);
      }
    } catch (error) {
      Logger.warn('NightSeaDb', 'read songfiles for rebuild failed');
      return false;
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) {
          Logger.warn('NightSeaDb', 'close songfiles rebuild failed');
        }
      }
    }
    try {
      store.beginTransaction();
      store.executeSync('DROP TABLE songfiles');
      store.executeSync(CREATE_SONG_FILES_SQL);
      if (rows.length > 0) {
        store.batchInsertSync('songfiles', rows);
      }
      store.commit();
      Logger.info('NightSeaDb', `songfiles rebuilt rows=${rows.length}`);
      return true;
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('NightSeaDb', 'songfiles rebuild rollback failed');
      }
      Logger.warn('NightSeaDb', 'songfiles rebuild failed');
      return false;
    }
  }

  private songMetaColumnNames(store: relationalStore.RdbStore): string[] {
    const names: string[] = [];
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync('PRAGMA table_info(songmeta)');
      const nameIndex: number = resultSet.getColumnIndex('name');
      while (resultSet.goToNextRow()) {
        names.push(resultSet.getString(nameIndex));
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('NightSeaDb', `read songmeta columns failed: ${err.code} ${err.message}`);
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) {
          Logger.warn('NightSeaDb', 'close songmeta columns failed');
        }
      }
    }
    return names;
  }

  private rebuildSongMetaIfNeeded(store: relationalStore.RdbStore): boolean {
    const names: string[] = this.songMetaColumnNames(store);
    if (names.length === 0) {
      Logger.warn('NightSeaDb', 'read songmeta columns failed');
      return false;
    }
    if (names.length === SONG_META_COLUMNS.length) {
      let same: boolean = true;
      for (let i = 0; i < names.length; i++) {
        if (names[i] !== SONG_META_COLUMNS[i]) {
          same = false;
          break;
        }
      }
      if (same) {
        return true;
      }
    }
    const rows: relationalStore.ValuesBucket[] = [];
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      const hasLufs: boolean = names.indexOf('loudnessLufs') >= 0;
      const hasPeak: boolean = names.indexOf('loudnessPeak') >= 0;
      const loudnessSelect: string =
        `${hasLufs ? 'loudnessLufs' : 'NULL AS loudnessLufs'},` +
        `${hasPeak ? 'loudnessPeak' : 'NULL AS loudnessPeak'}`;
      resultSet = store.querySqlSync(
        'SELECT songKey,title,artist,album,durationSec,sizeBytes,playCount,contentHash,folder,' +
          `updatedAt,${loudnessSelect} FROM songmeta`);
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
      const lufsIndex: number = resultSet.getColumnIndex('loudnessLufs');
      const peakIndex: number = resultSet.getColumnIndex('loudnessPeak');
      while (resultSet.goToNextRow()) {
        const values: relationalStore.ValuesBucket = {
          'songKey': resultSet.getString(keyIndex),
          'title': resultSet.getString(titleIndex),
          'artist': resultSet.getString(artistIndex),
          'album': resultSet.getString(albumIndex),
          'durationSec': resultSet.getLong(durationIndex),
          'sizeBytes': resultSet.getLong(sizeIndex),
          'playCount': resultSet.getLong(countIndex),
          'contentHash': resultSet.getString(hashIndex),
          'folder': resultSet.getString(folderIndex),
          'updatedAt': resultSet.getLong(updatedIndex),
          'loudnessLufs': hasLufs && !resultSet.isColumnNull(lufsIndex)
            ? resultSet.getDouble(lufsIndex) : null,
          'loudnessPeak': hasPeak && !resultSet.isColumnNull(peakIndex)
            ? resultSet.getDouble(peakIndex) : null
        };
        rows.push(values);
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('NightSeaDb', `read songmeta for rebuild failed: ${err.code} ${err.message}`);
      return false;
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) {
          Logger.warn('NightSeaDb', 'close songmeta rebuild failed');
        }
      }
    }
    try {
      store.beginTransaction();
      store.executeSync('DROP TABLE songmeta');
      store.executeSync(CREATE_SONG_META_SQL);
      if (rows.length > 0) {
        store.batchInsertSync('songmeta', rows);
      }
      store.commit();
      Logger.info('NightSeaDb', `songmeta rebuilt rows=${rows.length}`);
      return true;
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('NightSeaDb', 'songmeta rebuild rollback failed');
      }
      const err = error as BusinessError;
      Logger.warn('NightSeaDb', `songmeta rebuild failed: ${err.code} ${err.message}`);
      return false;
    }
  }
}

export const nightSeaDatabase: NightSeaDatabase = NightSeaDatabase.getInstance();
