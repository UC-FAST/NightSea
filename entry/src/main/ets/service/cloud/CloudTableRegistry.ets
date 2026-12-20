import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { SyncOperationError } from '../../common/SyncOperationError';
import { Logger } from '../../common/Logger';
import {
  CREATE_BLOCKED_STATES_SQL,
  CREATE_NAS_CONNECTIONS_SQL,
  CREATE_PLAYLISTS_MIGRATE_SQL,
  CREATE_PLAYLISTS_SQL,
  CREATE_PLAYLIST_MEMBERS_SQL,
  CREATE_SONG_COVERS_SQL,
  CREATE_SONG_FILES_SQL,
  CREATE_SONG_LYRICS_SQL,
  CREATE_SONG_META_SQL,
  PLAYLIST_COLUMNS
} from '../SchemaSql';
import { TABLE_PLAYLISTS, TABLE_SONG_META } from './CloudTableDefinitions';

/** 云同步表建表、结构迁移与分布式表注册。 */
export class CloudTableRegistry {
  static hasTable(tables: string[], table: string): boolean {
    return tables.indexOf(table) >= 0;
  }

  private static async executeSql(store: relationalStore.RdbStore, sql: string): Promise<void> {
    try {
      await store.executeSql(sql);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `execute sql failed: ${err.code} ${err.message}`);
      throw new SyncOperationError(err.code, err.message);
    }
  }

  private static async registerDistributedTables(store: relationalStore.RdbStore,
    tables: string[], config: relationalStore.DistributedConfig): Promise<void> {
    try {
      await store.setDistributedTables(tables, relationalStore.DistributedType.DISTRIBUTED_CLOUD, config);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `register distributed tables failed: ${err.code} ${err.message}`);
      throw new SyncOperationError(err.code, err.message);
    }
  }

  static async ensureCoreTables(store: relationalStore.RdbStore): Promise<void> {
    await CloudTableRegistry.migratePlaylistsSchema(store);
    await CloudTableRegistry.executeSql(store, CREATE_SONG_META_SQL);
    await CloudTableRegistry.executeSql(store, CREATE_SONG_FILES_SQL);
    await CloudTableRegistry.executeSql(store, CREATE_SONG_COVERS_SQL);
    await CloudTableRegistry.executeSql(store, CREATE_SONG_LYRICS_SQL);
    await CloudTableRegistry.executeSql(store, CREATE_PLAYLIST_MEMBERS_SQL);
    await CloudTableRegistry.executeSql(store, CREATE_BLOCKED_STATES_SQL);
    await CloudTableRegistry.executeSql(store, CREATE_NAS_CONNECTIONS_SQL);
    Logger.info('CloudSync',
      'playlists/songmeta/songfiles/songcovers/songlyrics/playlistmembers/blockedstates/nasconnections tables ready');
  }

  static async registerPlaylistAndSongMetaTables(store: relationalStore.RdbStore,
    config: relationalStore.DistributedConfig): Promise<string[]> {
    const tables: string[] = [TABLE_PLAYLISTS, TABLE_SONG_META];
    await CloudTableRegistry.registerDistributedTables(store, tables, config);
    return tables;
  }

  static async registerTables(store: relationalStore.RdbStore, tables: string[],
    config: relationalStore.DistributedConfig): Promise<void> {
    await CloudTableRegistry.registerDistributedTables(store, tables, config);
  }

  static async registerTable(store: relationalStore.RdbStore, table: string,
    config: relationalStore.DistributedConfig): Promise<void> {
    await CloudTableRegistry.registerDistributedTables(store, [table], config);
  }

  private static playlistColumns(store: relationalStore.RdbStore): string[] {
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
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) {
          Logger.warn('CloudSync', 'close result set failed');
        }
      }
    }
    return names;
  }

  /**
   * 只按实际表结构决定是否迁移，绝不因为版本偏好丢失/损坏就直接删除云同步表，
   * 否则 DROP TABLE 会被云端同步为批量删除。
   */
  private static async migratePlaylistsSchema(store: relationalStore.RdbStore): Promise<void> {
    const columns: string[] = CloudTableRegistry.playlistColumns(store);
    if (columns.length === 0) {
      await CloudTableRegistry.executeSql(store, CREATE_PLAYLISTS_SQL);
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
      await CloudTableRegistry.executeSql(store, 'DROP TABLE IF EXISTS playlists');
      await CloudTableRegistry.executeSql(store, CREATE_PLAYLISTS_SQL);
      return;
    }
    const nameExpr: string = columns.indexOf('name') >= 0 ? 'name' : "''";
    const createdExpr: string = columns.indexOf('createdAt') >= 0 ? 'createdAt' : '0';
    const updatedExpr: string = columns.indexOf('updatedAt') >= 0 ? 'updatedAt' : '0';
    try {
      store.beginTransaction();
      await store.executeSql('DROP TABLE IF EXISTS playlists_migrate');
      await store.executeSql(CREATE_PLAYLISTS_MIGRATE_SQL);
      await store.executeSql(
        'INSERT INTO playlists_migrate (id,name,createdAt,updatedAt) ' +
          `SELECT id,${nameExpr},${createdExpr},${updatedExpr} FROM playlists`);
      await store.executeSql('DROP TABLE playlists');
      await store.executeSql('ALTER TABLE playlists_migrate RENAME TO playlists');
      store.commit();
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
}
