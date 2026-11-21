import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';

const DB_NAME: string = 'nightsea.db';
const DB_SECURITY_LEVEL: relationalStore.SecurityLevel = relationalStore.SecurityLevel.S3;

const CREATE_TABLES: string[] = [
  'CREATE TABLE IF NOT EXISTS songs (' +
    'id TEXT PRIMARY KEY, title TEXT, artist TEXT, album TEXT, durationMs INTEGER, ' +
    'filePath TEXT, coverPath TEXT, addedAt INTEGER, sourceFolder TEXT, sourcePath TEXT, ' +
    'folder TEXT, size INTEGER, modifiedAt INTEGER, contentHash TEXT, ' +
    'loudnessGainDb REAL, loudnessReady INTEGER, loudnessSource TEXT)',
  'CREATE TABLE IF NOT EXISTS library_playlists (' +
    'id TEXT PRIMARY KEY, name TEXT, songIdsJson TEXT, createdAt INTEGER, updatedAt INTEGER)',
  'CREATE TABLE IF NOT EXISTS play_stats (' +
    'id TEXT PRIMARY KEY, lastPlayedAt INTEGER, count INTEGER)',
  'CREATE TABLE IF NOT EXISTS blocked_states (' +
    'songKey TEXT PRIMARY KEY, title TEXT, artist TEXT, album TEXT, ' +
    'durationMs INTEGER, blocked INTEGER, updatedAt INTEGER)',
  'CREATE TABLE IF NOT EXISTS blocked_ids (songKey TEXT PRIMARY KEY)'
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
  }
}

export const nightSeaDatabase: NightSeaDatabase = NightSeaDatabase.getInstance();
