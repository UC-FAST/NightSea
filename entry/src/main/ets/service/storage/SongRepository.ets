import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { RdbRowUpdate, runInTransaction, updateRowsById } from '../RdbUtils';
import { Song } from '../../model/Song';
import { normalizeSongFields } from '../../model/SongNormalize';
import { nightSeaDatabase } from '../NightSeaDatabase';
import { PreferencesStore } from './PreferencesStore';
import { SongColumnIndices, SongRowCodec } from './SongRowCodec';

/** 云端封面恢复后按行更新歌曲封面路径，避免全量重写 songs 表。 */
export class SongCoverPathUpdate {
  id: string = '';
  coverPath: string = '';
}

/** 音轨号回填后按行更新，避免全量重写 songs 表。 */
export class SongTrackNumberUpdate {
  id: string = '';
  trackNo: number = 0;
}

/** 云端响度合并后按行批量更新歌曲响度字段。 */
export class SongLoudnessUpdate {
  id: string = '';
  gainDb: number = -1;
  peak: number = 0;
  ready: boolean = false;
  source: string = '';
}

/** songs 表读写：RDB 优先，失败时回退到 Preferences。 */
export class SongRepository {
  private prefsStore: PreferencesStore;
  /** 偏好解析失败标记：加载失败时上层不能按空数据裁剪并回写。 */
  private songsLoadFailed: boolean = false;
  private rdbReady: boolean = false;
  private songsChangedListener: (() => void) | undefined = undefined;

  constructor(prefsStore: PreferencesStore) {
    this.prefsStore = prefsStore;
  }

  setRdbReady(ready: boolean): void {
    this.rdbReady = ready;
  }

  didLoadFail(): boolean {
    return this.songsLoadFailed;
  }

  setSongsChangedListener(listener: (() => void) | undefined): void {
    this.songsChangedListener = listener;
  }

  private notifySongsChanged(): void {
    const listener: (() => void) | undefined = this.songsChangedListener;
    if (listener === undefined) {
      return;
    }
    try {
      listener();
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Storage', `songs changed listener failed: ${err.code} ${err.message}`);
    }
  }

  loadFromPrefs(): Song[] {
    this.songsLoadFailed = false;
    if (!this.prefsStore.available()) {
      this.songsLoadFailed = true;
      return [];
    }
    const raw: string = this.prefsStore.get('songs', '') as string;
    if (raw.length === 0) {
      return [];
    }
    try {
      const parsed: Object = JSON.parse(raw);
      if (!Array.isArray(parsed)) {
        this.songsLoadFailed = true;
        this.prefsStore.backupCorruptValue('songs', raw);
        return [];
      }
      const list: Song[] = parsed as Song[];
      const result: Song[] = [];
      for (let i = 0; i < list.length; i++) {
        const item: Song | undefined = list[i];
        if (item === undefined || item === null || typeof item.id !== 'string' || item.id.length === 0) {
          continue;
        }
        if (typeof item.filePath !== 'string' || item.filePath.length === 0) {
          continue;
        }
        normalizeSongFields(item);
        result.push(item);
      }
      return result;
    } catch (err) {
      this.songsLoadFailed = true;
      this.prefsStore.backupCorruptValue('songs', raw);
      Logger.warn('Storage', 'loadSongs failed');
      return [];
    }
  }

  saveToPrefs(songs: Song[]): void {
    if (!this.prefsStore.available()) {
      return;
    }
    this.prefsStore.put('songs', JSON.stringify(songs));
    this.notifySongsChanged();
  }

  load(): Song[] {
    if (!this.rdbReady) {
      return this.loadFromPrefs();
    }
    this.songsLoadFailed = false;
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      this.songsLoadFailed = true;
      return [];
    }
    const result: Song[] = [];
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync(
        `SELECT ${SongRowCodec.selectColumns()} FROM songs ORDER BY rowid`);
      const indices: SongColumnIndices = new SongColumnIndices(resultSet);
      while (resultSet.goToNextRow()) {
        const song: Song = SongRowCodec.fromResultSet(resultSet, indices);
        if (song.id.length === 0 || song.filePath.length === 0) {
          continue;
        }
        result.push(song);
      }
      return result;
    } catch (error) {
      const err = error as BusinessError;
      this.songsLoadFailed = true;
      Logger.warn('Storage', `RDB loadSongs failed: ${err.code} ${err.message}`);
      return this.loadFromPrefs();
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) {
          const err = error as BusinessError;
          Logger.warn('Storage', `close result set failed: ${err.code} ${err.message}`);
        }
      }
    }
  }

  save(songs: Song[]): void {
    if (!this.rdbReady) {
      this.saveToPrefs(songs);
      return;
    }
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      this.saveToPrefs(songs);
      return;
    }
    const startedAt: number = Date.now();
    const ok: boolean = runInTransaction(store, (): void => {
      store.executeSync('DELETE FROM songs');
      if (songs.length > 0) {
        const rows: relationalStore.ValuesBucket[] = [];
        for (const song of songs) {
          rows.push(SongRowCodec.toValues(song));
        }
        store.batchInsertSync('songs', rows);
      }
    }, 'Storage', 'RDB saveSongs failed');
    if (!ok) {
      this.saveToPrefs(songs);
      return;
    }
    Logger.info('Storage', `RDB saveSongs: ${songs.length} rows in ${Date.now() - startedAt}ms`);
    this.notifySongsChanged();
  }

  /**
   * 文件夹同步提交：异步事务内增量写入新增/更新歌曲并删除缺失歌曲，避免 UI 线程全量重写 songs 表。
   * 更新行按 id 原地 update 保持 rowid；新增行用 batchInsert 覆盖写入。
   * RDB 不可用或写入失败返回 false，由调用方回退到全量保存。
   */
  async saveFolderDeltaAsync(added: Song[], updated: Song[], removedIds: string[]): Promise<boolean> {
    if (added.length === 0 && updated.length === 0 && removedIds.length === 0) {
      return true;
    }
    if (!this.rdbReady) {
      return false;
    }
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      return false;
    }
    const startedAt: number = Date.now();
    let tx: relationalStore.Transaction | undefined = undefined;
    let committed: boolean = false;
    try {
      tx = await store.createTransaction();
      if (removedIds.length > 0) {
        const deleteChunkSize: number = 500;
        for (let start = 0; start < removedIds.length; start += deleteChunkSize) {
          const chunk: string[] =
            removedIds.slice(start, Math.min(start + deleteChunkSize, removedIds.length));
          const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('songs');
          predicates.in('id', chunk);
          await tx.delete(predicates);
        }
      }
      for (let i = 0; i < updated.length; i++) {
        const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('songs');
        predicates.equalTo('id', updated[i].id);
        await tx.update(SongRowCodec.toValues(updated[i]), predicates);
      }
      const rows: relationalStore.ValuesBucket[] = [];
      for (let i = 0; i < added.length; i++) {
        rows.push(SongRowCodec.toValues(added[i]));
      }
      if (rows.length > 0) {
        const insertChunkSize: number = 500;
        for (let start = 0; start < rows.length; start += insertChunkSize) {
          const chunk: relationalStore.ValuesBucket[] =
            rows.slice(start, Math.min(start + insertChunkSize, rows.length));
          await tx.batchInsert('songs', chunk);
        }
      }
      await tx.commit();
      committed = true;
      Logger.info('Storage',
        `RDB saveFolderDelta: +${added.length} ~${updated.length} -${removedIds.length} in ` +
          `${Date.now() - startedAt}ms`);
      this.notifySongsChanged();
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Storage', `RDB saveFolderDelta failed: ${err.code} ${err.message}`);
      if (tx !== undefined && !committed) {
        try {
          await tx.rollback();
        } catch (rollbackError) {
          Logger.warn('Storage',
            `RDB saveFolderDelta rollback failed: ${(rollbackError as BusinessError).message}`);
        }
      }
      return false;
    }
  }

  /**
   * 只更新歌曲封面路径，避免云端封面恢复时全量重写 songs 表。
   * RDB 不可用时返回 false，由调用方回退到全量保存。
   */
  updateCoverPaths(updates: SongCoverPathUpdate[]): boolean {
    if (updates.length === 0) {
      return true;
    }
    if (!this.rdbReady) {
      return false;
    }
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      return false;
    }
    const rows: RdbRowUpdate[] = [];
    for (let i = 0; i < updates.length; i++) {
      const row: RdbRowUpdate = new RdbRowUpdate();
      row.id = updates[i].id;
      row.values = {
        'coverPath': updates[i].coverPath
      };
      rows.push(row);
    }
    return updateRowsById(store, 'songs', 'id', rows, 'Storage');
  }

  /**
   * 只更新歌曲音轨号，避免回填时全量重写 songs 表。
   * RDB 不可用时返回 false，由调用方回退到全量保存。
   */
  updateTrackNumbers(updates: SongTrackNumberUpdate[]): boolean {
    if (updates.length === 0) {
      return true;
    }
    if (!this.rdbReady) {
      return false;
    }
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      return false;
    }
    const rows: RdbRowUpdate[] = [];
    for (let i = 0; i < updates.length; i++) {
      const row: RdbRowUpdate = new RdbRowUpdate();
      row.id = updates[i].id;
      row.values = {
        'trackNo': updates[i].trackNo > 0 ? Math.floor(updates[i].trackNo) : 0
      };
      rows.push(row);
    }
    return updateRowsById(store, 'songs', 'id', rows, 'Storage');
  }

  /**
   * 批量更新响度字段：单事务写入，避免云端响度合并时每首一次同步 RDB 更新。
   * RDB 不可用时返回 false，由调用方回退到整表保存。
   */
  updateLoudnessBatch(updates: SongLoudnessUpdate[]): boolean {
    if (updates.length === 0) {
      return true;
    }
    if (!this.rdbReady) {
      return false;
    }
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      return false;
    }
    const rows: RdbRowUpdate[] = [];
    for (let i = 0; i < updates.length; i++) {
      const update: SongLoudnessUpdate = updates[i];
      const row: RdbRowUpdate = new RdbRowUpdate();
      row.id = update.id;
      row.values = {
        'loudnessGainDb': update.gainDb,
        'loudnessPeak': update.peak,
        'loudnessReady': update.ready ? 1 : 0,
        'loudnessSource': update.source
      };
      rows.push(row);
    }
    return updateRowsById(store, 'songs', 'id', rows, 'Storage');
  }

  /**
   * 只更新单曲响度字段，避免学习到增益后全量重写 songs 表。
   * RDB 不可用时返回 false，由调用方回退到整表保存。
   */
  updateLoudness(id: string, gainDb: number, peak: number, ready: boolean, source: string): boolean {
    if (!this.rdbReady) {
      return false;
    }
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      return false;
    }
    try {
      const values: relationalStore.ValuesBucket = {
        'loudnessGainDb': gainDb,
        'loudnessPeak': peak,
        'loudnessReady': ready ? 1 : 0,
        'loudnessSource': source
      };
      const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('songs');
      predicates.equalTo('id', id);
      return store.updateSync(values, predicates) > 0;
    } catch (error) {
      Logger.warn('Storage', `update song loudness failed: ${(error as BusinessError).message}`);
      return false;
    }
  }
}
