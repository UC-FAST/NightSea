import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { PlayStat } from '../../model/PlayStat';
import { nightSeaDatabase } from '../NightSeaDatabase';
import { PreferencesStore } from './PreferencesStore';

/** 播放统计持久化：RDB 优先，失败时回退 Preferences。 */
export class PlayStatsRepository {
  private prefs: PreferencesStore;
  private rdbReady: boolean = false;
  private loadFailed: boolean = false;

  constructor(prefs: PreferencesStore, rdbReady: boolean) {
    this.prefs = prefs;
    this.rdbReady = rdbReady;
  }

  setRdbReady(ready: boolean): void {
    this.rdbReady = ready;
  }

  didLoadFail(): boolean {
    return this.loadFailed;
  }

  load(): PlayStat[] {
    if (!this.rdbReady) {
      return this.loadFromPrefs();
    }
    this.loadFailed = false;
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      this.loadFailed = true;
      return [];
    }
    const result: PlayStat[] = [];
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync('SELECT id,lastPlayedAt,count FROM play_stats ORDER BY rowid');
      const idIndex: number = resultSet.getColumnIndex('id');
      const lastIndex: number = resultSet.getColumnIndex('lastPlayedAt');
      const countIndex: number = resultSet.getColumnIndex('count');
      while (resultSet.goToNextRow()) {
        const id: string = resultSet.getString(idIndex);
        if (id.length === 0) {
          continue;
        }
        const stat: PlayStat = new PlayStat();
        stat.id = id;
        stat.lastPlayedAt = resultSet.getLong(lastIndex);
        stat.count = resultSet.getLong(countIndex);
        result.push(stat);
      }
      return result;
    } catch (error) {
      const err = error as BusinessError;
      this.loadFailed = true;
      Logger.warn('Cache', `RDB loadPlayStats failed: ${err.code} ${err.message}`);
      return [];
    } finally {
      PlayStatsRepository.closeResultSet(resultSet);
    }
  }

  /** 迁移专用：始终从 Preferences 读取。 */
  loadFromPrefs(): PlayStat[] {
    this.loadFailed = false;
    if (!this.prefs.available()) {
      this.loadFailed = true;
      return [];
    }
    const raw: string = this.prefs.get('playStats', '') as string;
    if (raw.length === 0) {
      return [];
    }
    try {
      const parsed: Object = JSON.parse(raw);
      if (!Array.isArray(parsed)) {
        this.loadFailed = true;
        this.prefs.backupCorruptValue('playStats', raw);
        return [];
      }
      const list: PlayStat[] = parsed as PlayStat[];
      const result: PlayStat[] = [];
      for (let i = 0; i < list.length; i++) {
        const item: PlayStat | undefined = list[i];
        if (item === undefined || item === null || typeof item.id !== 'string' || item.id.length === 0) {
          continue;
        }
        item.count = typeof item.count === 'number' && !Number.isNaN(item.count) ? item.count : 0;
        item.lastPlayedAt = typeof item.lastPlayedAt === 'number' && !Number.isNaN(item.lastPlayedAt)
          ? item.lastPlayedAt : 0;
        result.push(item);
      }
      return result;
    } catch (err) {
      this.loadFailed = true;
      this.prefs.backupCorruptValue('playStats', raw);
      return [];
    }
  }

  save(stats: PlayStat[]): void {
    if (!this.rdbReady) {
      this.saveToPrefs(stats);
      return;
    }
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      this.saveToPrefs(stats);
      return;
    }
    try {
      store.beginTransaction();
      store.executeSync('DELETE FROM play_stats');
      if (stats.length > 0) {
        const rows: relationalStore.ValuesBucket[] = [];
        for (const stat of stats) {
          const values: relationalStore.ValuesBucket = {
            'id': stat.id,
            'lastPlayedAt': stat.lastPlayedAt,
            'count': stat.count
          };
          rows.push(values);
        }
        store.batchInsertSync('play_stats', rows);
      }
      store.commit();
    } catch (error) {
      PlayStatsRepository.safeRollback(store);
      const err = error as BusinessError;
      Logger.warn('Cache', `RDB savePlayStats failed: ${err.code} ${err.message}`);
      this.saveToPrefs(stats);
    }
  }

  /** 单行写入；RDB 不可用时返回 false，由调用方回退整表保存。 */
  saveOne(stat: PlayStat): boolean {
    if (!this.rdbReady) {
      return false;
    }
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      return false;
    }
    try {
      const values: relationalStore.ValuesBucket = {
        'id': stat.id,
        'lastPlayedAt': stat.lastPlayedAt,
        'count': stat.count
      };
      store.insertSync('play_stats', values,
        relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cache', `RDB save play stat failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  /** 迁移专用：始终写入 Preferences。 */
  saveToPrefs(stats: PlayStat[]): void {
    if (!this.prefs.available()) {
      return;
    }
    this.prefs.put('playStats', JSON.stringify(stats));
  }

  private static closeResultSet(resultSet: relationalStore.ResultSet | undefined): void {
    if (resultSet === undefined) {
      return;
    }
    try {
      resultSet.close();
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cache', `close result set failed: ${err.code} ${err.message}`);
    }
  }

  private static safeRollback(store: relationalStore.RdbStore): void {
    try {
      store.rollBack();
    } catch (error) {
      Logger.warn('Cache', 'RDB rollback failed');
    }
  }
}
