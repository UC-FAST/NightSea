import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { PlaylistMemberRow } from '../../model/PlaylistMemberRow';
import { CoverFileRow } from '../../model/CoverFileRow';
import { CloudSyncRows } from './CloudSyncRows';
import { TABLE_PLAYLIST_MEMBERS, TABLE_SONG_COVERS } from './CloudTableDefinitions';

/** playlistmembers / songcovers 差量写入。 */
export class CloudMemberCoverStore {
  private initFn: (context: common.UIAbilityContext) => Promise<boolean>;
  private getStore: () => relationalStore.RdbStore | undefined;
  private hasMemberTableFn: () => boolean;
  private ensureMemberTableFn: (context: common.UIAbilityContext) => Promise<boolean>;
  private hasCoverTableFn: () => boolean;
  private ensureCoverTableFn: (context: common.UIAbilityContext) => Promise<boolean>;

  constructor(initFn: (context: common.UIAbilityContext) => Promise<boolean>,
    getStore: () => relationalStore.RdbStore | undefined,
    hasMemberTableFn: () => boolean,
    ensureMemberTableFn: (context: common.UIAbilityContext) => Promise<boolean>,
    hasCoverTableFn: () => boolean,
    ensureCoverTableFn: (context: common.UIAbilityContext) => Promise<boolean>) {
    this.initFn = initFn;
    this.getStore = getStore;
    this.hasMemberTableFn = hasMemberTableFn;
    this.ensureMemberTableFn = ensureMemberTableFn;
    this.hasCoverTableFn = hasCoverTableFn;
    this.ensureCoverTableFn = ensureCoverTableFn;
  }

  async uploadPlaylistMembersNow(context: common.UIAbilityContext,
    rows: PlaylistMemberRow[]): Promise<boolean> {
    return await this.applyPlaylistMembers(context, rows);
  }

  async applyPlaylistMembers(context: common.UIAbilityContext,
    rows: PlaylistMemberRow[]): Promise<boolean> {
    const ok: boolean = await this.initFn(context);
    const store: relationalStore.RdbStore | undefined = this.getStore();
    if (!ok || store === undefined) {
      return false;
    }
    if (!this.hasMemberTableFn() && !(await this.ensureMemberTableFn(context))) {
      return false;
    }
    const existing: Map<string, string> = new Map<string, string>();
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
        existing.set(id, CloudSyncRows.playlistMemberSignature(resultSet.getLong(memberIndex),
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
      } else if (old !== CloudSyncRows.playlistMemberSignature(row.member, row.updatedAt)) {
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
          values.push(CloudSyncRows.playlistMemberValues(row));
        }
        store.batchInsertSync(TABLE_PLAYLIST_MEMBERS, values);
      }
      for (const row of toUpdate) {
        store.insertSync(TABLE_PLAYLIST_MEMBERS, CloudSyncRows.playlistMemberValues(row),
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

  async applyCoverUploads(context: common.UIAbilityContext, rows: CoverFileRow[]): Promise<boolean> {
    const ok: boolean = await this.initFn(context);
    const store: relationalStore.RdbStore | undefined = this.getStore();
    if (!ok || store === undefined) {
      return false;
    }
    if (!this.hasCoverTableFn() && !(await this.ensureCoverTableFn(context))) {
      return false;
    }
    const existing: Map<string, string> = new Map<string, string>();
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
        existing.set(key, CloudSyncRows.coverFileSignature(resultSet.getString(pathIndex),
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
      } else if (old !== CloudSyncRows.coverFileSignature(row.cloudPath, row.sizeBytes, row.updatedAt)) {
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
          values.push(CloudSyncRows.coverFileValues(row));
        }
        store.batchInsertSync(TABLE_SONG_COVERS, values);
      }
      for (const row of updatedRows) {
        store.insertSync(TABLE_SONG_COVERS, CloudSyncRows.coverFileValues(row),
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
}
