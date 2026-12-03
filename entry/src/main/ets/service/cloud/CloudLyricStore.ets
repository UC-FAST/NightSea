import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { SongLyricRow } from '../../model/SongLyricRow';
import { TABLE_SONG_LYRICS } from './CloudTableDefinitions';

interface CloudLyricStoreDeps {
  init: (context: common.UIAbilityContext) => Promise<boolean>;
  getStore: () => relationalStore.RdbStore | undefined;
  ensureTable: (context: common.UIAbilityContext) => Promise<boolean>;
  schedule: (context: common.UIAbilityContext, table: string) => void;
  syncNow: (context: common.UIAbilityContext, table: string) => void;
}

/** songlyrics 云表的本地写入与删除；行写成功后再触发同步。 */
export class CloudLyricStore {
  private deps: CloudLyricStoreDeps;

  constructor(deps: CloudLyricStoreDeps) {
    this.deps = deps;
  }

  async upsert(context: common.UIAbilityContext, row: SongLyricRow): Promise<boolean> {
    if (row.songKey.length === 0) {
      return false;
    }
    const ok: boolean = await this.deps.init(context);
    const store: relationalStore.RdbStore | undefined = this.deps.getStore();
    if (!ok || store === undefined) {
      return false;
    }
    // 注册失败不影响本地行写入；后续注册成功时由同步补传。
    if (!(await this.deps.ensureTable(context))) {
      Logger.warn('CloudSync', 'songlyrics ensure table failed, keep local row for retry');
    }
    try {
      store.insertSync(TABLE_SONG_LYRICS, CloudLyricStore.valuesOf(row),
        relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      this.deps.schedule(context, TABLE_SONG_LYRICS);
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `upsert songlyrics failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  async upsertMany(context: common.UIAbilityContext, rows: SongLyricRow[]): Promise<number> {
    if (rows.length === 0) {
      return 0;
    }
    const ok: boolean = await this.deps.init(context);
    const store: relationalStore.RdbStore | undefined = this.deps.getStore();
    if (!ok || store === undefined) {
      return 0;
    }
    if (!(await this.deps.ensureTable(context))) {
      Logger.warn('CloudSync', 'songlyrics ensure table failed, keep local rows for retry');
    }
    let written: number = 0;
    try {
      store.beginTransaction();
      for (const row of rows) {
        if (row.songKey.length === 0) {
          continue;
        }
        store.insertSync(TABLE_SONG_LYRICS, CloudLyricStore.valuesOf(row),
          relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
        written++;
      }
      store.commit();
      if (written > 0) {
        this.deps.schedule(context, TABLE_SONG_LYRICS);
      }
      return written;
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('CloudSync', 'songlyrics rollback failed');
      }
      const err = error as BusinessError;
      Logger.warn('CloudSync', `upsert songlyrics batch failed: ${err.code} ${err.message}`);
      return 0;
    }
  }

  async deleteRows(context: common.UIAbilityContext, songKeys: string[]): Promise<void> {
    if (songKeys.length === 0) {
      return;
    }
    const ok: boolean = await this.deps.init(context);
    const store: relationalStore.RdbStore | undefined = this.deps.getStore();
    if (!ok || store === undefined) {
      return;
    }
    if (!(await this.deps.ensureTable(context))) {
      Logger.warn('CloudSync', 'songlyrics ensure table failed before delete');
    }
    try {
      const predicates: relationalStore.RdbPredicates =
        new relationalStore.RdbPredicates(TABLE_SONG_LYRICS);
      predicates.in('songKey', songKeys);
      await store.delete(predicates);
      this.deps.syncNow(context, TABLE_SONG_LYRICS);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `delete songlyrics failed: ${err.code} ${err.message}`);
    }
  }

  private static valuesOf(row: SongLyricRow): relationalStore.ValuesBucket {
    const values: relationalStore.ValuesBucket = {
      'songKey': row.songKey,
      'content': row.content,
      'sourceType': row.sourceType,
      'sourceDetail': row.sourceDetail,
      'cleared': row.cleared ? 1 : 0,
      'updatedAt': row.updatedAt
    };
    return values;
  }
}
