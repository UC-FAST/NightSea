import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';

const DB_NAME: string = 'nightsea.db';
const DB_SECURITY_LEVEL: relationalStore.SecurityLevel = relationalStore.SecurityLevel.S3;
const SONG_META_COLUMNS: string[] = [
  'songKey', 'title', 'artist', 'album', 'durationSec', 'sizeBytes',
  'playCount', 'contentHash', 'folder', 'updatedAt'
];
const SONG_META_CREATE_SQL: string =
  'CREATE TABLE IF NOT EXISTS songmeta (' +
    'songKey TEXT PRIMARY KEY, title TEXT, artist TEXT, album TEXT, durationSec INTEGER, ' +
    'sizeBytes INTEGER, playCount INTEGER, contentHash TEXT, folder TEXT, ' +
    'updatedAt INTEGER)';
const SONG_FILE_COLUMNS: string[] = ['songKey', 'cloudPath', 'fileName', 'sizeBytes', 'updatedAt'];
const SONG_FILE_CREATE_SQL: string =
  'CREATE TABLE IF NOT EXISTS songfiles (' +
    'songKey TEXT PRIMARY KEY, cloudPath TEXT, fileName TEXT, sizeBytes INTEGER, updatedAt INTEGER)';
const SONG_COVER_COLUMNS: string[] = ['songKey', 'cloudPath', 'fileName', 'sizeBytes', 'updatedAt'];
const SONG_COVER_CREATE_SQL: string =
  'CREATE TABLE IF NOT EXISTS songcovers (' +
    'songKey TEXT PRIMARY KEY, cloudPath TEXT, fileName TEXT, sizeBytes INTEGER, updatedAt INTEGER)';

const CREATE_TABLES: string[] = [
  'CREATE TABLE IF NOT EXISTS songs (' +
    'id TEXT PRIMARY KEY, title TEXT, artist TEXT, album TEXT, durationMs INTEGER, ' +
    'filePath TEXT, coverPath TEXT, addedAt INTEGER, sourceFolder TEXT, sourcePath TEXT, ' +
    'folder TEXT, size INTEGER, modifiedAt INTEGER, contentHash TEXT, ' +
      'loudnessGainDb REAL, loudnessReady INTEGER, loudnessSource TEXT, ' +
      'cloudOnly INTEGER, cloudPath TEXT)',
  'CREATE TABLE IF NOT EXISTS library_playlists (' +
    'id TEXT PRIMARY KEY, name TEXT, songIdsJson TEXT, createdAt INTEGER, updatedAt INTEGER)',
  'CREATE TABLE IF NOT EXISTS play_stats (' +
    'id TEXT PRIMARY KEY, lastPlayedAt INTEGER, count INTEGER)',
  'CREATE TABLE IF NOT EXISTS blocked_states (' +
    'songKey TEXT PRIMARY KEY, title TEXT, artist TEXT, album TEXT, ' +
    'durationMs INTEGER, blocked INTEGER, updatedAt INTEGER)',
  'CREATE TABLE IF NOT EXISTS blocked_ids (songKey TEXT PRIMARY KEY)',
  SONG_META_CREATE_SQL,
  SONG_FILE_CREATE_SQL,
  SONG_COVER_CREATE_SQL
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
      this.createTables(this.store);
      Logger.info('NightSeaDb', 'store ready');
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

  private createTables(store: relationalStore.RdbStore): void {
    for (const sql of CREATE_TABLES) {
      try {
        store.executeSync(sql);
      } catch (error) {
        const err = error as BusinessError;
        Logger.warn('NightSeaDb', `create table failed: ${err.code} ${err.message}`);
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
        'UPDATE songmeta SET sizeBytes = CAST(sizeMB * 1048576 AS INTEGER) ' +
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
    this.rebuildSongMetaIfNeeded(store);
    this.rebuildSongFilesIfNeeded(store);
  }

  private rebuildSongFilesIfNeeded(store: relationalStore.RdbStore): void {
    const names: string[] = [];
    let columnsSet: relationalStore.ResultSet | undefined = undefined;
    try {
      columnsSet = store.querySqlSync('PRAGMA table_info(songfiles)');
      const nameIndex: number = columnsSet.getColumnIndex('name');
      while (columnsSet.goToNextRow()) {
        names.push(columnsSet.getString(nameIndex));
      }
    } catch (error) {
      return;
    } finally {
      if (columnsSet !== undefined) {
        try {
          columnsSet.close();
        } catch (error) {
          Logger.warn('NightSeaDb', 'close songfiles columns failed');
        }
      }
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
        return;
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
      return;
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
      store.executeSync(SONG_FILE_CREATE_SQL);
      if (rows.length > 0) {
        store.batchInsertSync('songfiles', rows);
      }
      store.commit();
      Logger.info('NightSeaDb', `songfiles rebuilt rows=${rows.length}`);
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('NightSeaDb', 'songfiles rebuild rollback failed');
      }
      Logger.warn('NightSeaDb', 'songfiles rebuild failed');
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

  private rebuildSongMetaIfNeeded(store: relationalStore.RdbStore): void {
    const names: string[] = this.songMetaColumnNames(store);
    if (names.length === SONG_META_COLUMNS.length) {
      let same: boolean = true;
      for (let i = 0; i < names.length; i++) {
        if (names[i] !== SONG_META_COLUMNS[i]) {
          same = false;
          break;
        }
      }
      if (same) {
        return;
      }
    }
    const rows: relationalStore.ValuesBucket[] = [];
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
          'updatedAt': resultSet.getLong(updatedIndex)
        };
        rows.push(values);
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('NightSeaDb', `read songmeta for rebuild failed: ${err.code} ${err.message}`);
      return;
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
      store.executeSync(SONG_META_CREATE_SQL);
      if (rows.length > 0) {
        store.batchInsertSync('songmeta', rows);
      }
      store.commit();
      Logger.info('NightSeaDb', `songmeta rebuilt rows=${rows.length}`);
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('NightSeaDb', 'songmeta rebuild rollback failed');
      }
      const err = error as BusinessError;
      Logger.warn('NightSeaDb', `songmeta rebuild failed: ${err.code} ${err.message}`);
    }
  }
}

export const nightSeaDatabase: NightSeaDatabase = NightSeaDatabase.getInstance();
