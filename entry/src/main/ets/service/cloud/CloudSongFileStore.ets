import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { SongFileRow } from '../../model/SongFileRow';
import { CloudSyncRows } from './CloudSyncRows';
import { TABLE_SONG_FILES } from './CloudTableDefinitions';

/** songfiles 表写入：按内容签名差量插入/更新。 */
export class CloudSongFileStore {
  private initFn: (context: common.UIAbilityContext) => Promise<boolean>;
  private getStore: () => relationalStore.RdbStore | undefined;

  constructor(initFn: (context: common.UIAbilityContext) => Promise<boolean>,
    getStore: () => relationalStore.RdbStore | undefined) {
    this.initFn = initFn;
    this.getStore = getStore;
  }

  async uploadSongFilesNow(context: common.UIAbilityContext, rows: SongFileRow[],
    force: boolean = false): Promise<boolean> {
    const ok: boolean = await this.initFn(context);
    const store: relationalStore.RdbStore | undefined = this.getStore();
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
        existing.set(key, CloudSyncRows.songFileSignature(resultSet.getString(nameIndex),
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
        } else if (old !== CloudSyncRows.songFileSignature(row.fileName, row.sizeBytes, row.cloudPath)) {
          toUpdate.push(row);
        }
      });
    }
    if (toInsert.length === 0 && toUpdate.length === 0) {
      // 行已存在且内容一致：对调用方而言“发布已完成”，不能当作失败回滚。
      Logger.info('CloudSync', 'songfiles already up to date');
      return true;
    }
    try {
      store.beginTransaction();
      if (toInsert.length > 0) {
        const valuesList: relationalStore.ValuesBucket[] = [];
        for (const row of toInsert) {
          valuesList.push(CloudSyncRows.songFileValues(row));
        }
        store.batchInsertSync(TABLE_SONG_FILES, valuesList);
      }
      for (const row of toUpdate) {
        store.insertSync(TABLE_SONG_FILES, CloudSyncRows.songFileValues(row),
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
}
