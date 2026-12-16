import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { SongMetaRow } from '../../model/SongMetaRow';
import { SONG_DELETED_MARKER } from './CloudSongTombstone';
import { CloudQueryStore } from './CloudQueryStore';
import { CloudSyncRows } from './CloudSyncRows';
import { TABLE_SONG_META } from './CloudTableDefinitions';
import { mergeOwnedSongKeys } from './CloudOwnedKeysRules';

export class SongMetaDiffResult {
  inserted: number = 0;
  updated: number = 0;
  deleted: number = 0;

  changed(): boolean {
    return this.inserted > 0 || this.updated > 0 || this.deleted > 0;
  }
}

/** songmeta 表差量写入与上传前校验。 */
export class CloudSongMetaStore {
  private initFn: (context: common.UIAbilityContext) => Promise<boolean>;
  private getStore: () => relationalStore.RdbStore | undefined;
  private loadOwnedKeys: (context: common.UIAbilityContext) => Set<string>;
  private saveOwnedKeys: (context: common.UIAbilityContext, keys: Set<string>) => void;

  constructor(initFn: (context: common.UIAbilityContext) => Promise<boolean>,
    getStore: () => relationalStore.RdbStore | undefined,
    loadOwnedKeys: (context: common.UIAbilityContext) => Set<string>,
    saveOwnedKeys: (context: common.UIAbilityContext, keys: Set<string>) => void) {
    this.initFn = initFn;
    this.getStore = getStore;
    this.loadOwnedKeys = loadOwnedKeys;
    this.saveOwnedKeys = saveOwnedKeys;
  }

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
    const metas: SongMetaRow[] = await CloudQueryStore.querySongMeta(this.getStore());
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

  async applySongMeta(context: common.UIAbilityContext,
    rows: SongMetaRow[], fullUpload: boolean = false, partial: boolean = false): Promise<SongMetaDiffResult> {
    const diff: SongMetaDiffResult = new SongMetaDiffResult();
    const ok: boolean = await this.initFn(context);
    const store: relationalStore.RdbStore | undefined = this.getStore();
    if (!ok || store === undefined) {
      return diff;
    }
    const existing: Map<string, string> = new Map<string, string>();
    const existingCounts: Map<string, number> = new Map<string, number>();
    const tombstoneKeys: Set<string> = new Set<string>();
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
        const contentHash: string = resultSet.getString(hashIndex);
        if (contentHash === SONG_DELETED_MARKER) {
          tombstoneKeys.add(key);
        }
        existing.set(key, CloudSyncRows.songMetaSignature(
          resultSet.getString(titleIndex),
          resultSet.getString(artistIndex),
          resultSet.getString(albumIndex),
          resultSet.getLong(durationIndex),
          resultSet.getLong(sizeIndex),
          resultSet.getLong(countIndex),
          contentHash,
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
        // 墓碑优先：自动元数据推送不能复活已删除歌曲，手动上传走 forceUploadSongMeta。
        if (tombstoneKeys.has(key)) {
          return;
        }
        const old: string | undefined = existing.get(key);
        if (old === undefined) {
          toInsert.push(row);
        } else if (old !== CloudSyncRows.songMetaSignatureOf(row)) {
          // 即使是全量推送，也只写有变化的行，避免每次重写全部歌曲元数据。
          toUpdate.push(row);
        }
      });
    } else {
      desired.forEach((row: SongMetaRow, key: string) => {
        // 播放统计/扫描等自动推送不覆盖墓碑；手动上传会先删除墓碑再插入新行。
        if (tombstoneKeys.has(key)) {
          return;
        }
        const old: string | undefined = existing.get(key);
        if (old === undefined) {
          toInsert.push(row);
        } else if (old !== CloudSyncRows.songMetaSignatureOf(row)) {
          toUpdate.push(row);
        }
      });
      const owned: Set<string> = this.loadOwnedKeys(context);
      existing.forEach((signature: string, key: string) => {
        if (!desired.has(key) && owned.has(key) && !tombstoneKeys.has(key)) {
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
          valuesList.push(CloudSyncRows.songMetaValues(row));
        }
        store.batchInsertSync(TABLE_SONG_META, valuesList);
      }
      for (const row of toUpdate) {
        store.insertSync(TABLE_SONG_META, CloudSyncRows.songMetaValues(row),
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
    const desiredKeys: Set<string> = new Set<string>();
    desired.forEach((row: SongMetaRow, key: string) => {
      desiredKeys.add(key);
    });
    const ownedKeys: Set<string> = partial
      ? mergeOwnedSongKeys(this.loadOwnedKeys(context), desiredKeys) : desiredKeys;
    this.saveOwnedKeys(context, ownedKeys);
    if (fullUpload) {
      Logger.info('CloudSync', `songmeta full upload rows=${diff.updated}`);
    } else {
      Logger.info('CloudSync',
        `songmeta diff inserted=${diff.inserted} updated=${diff.updated} deleted=${diff.deleted}`);
    }
    return diff;
  }
}
