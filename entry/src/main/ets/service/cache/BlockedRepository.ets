import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { MS_PER_SECOND } from '../../common/Constants';
import { Logger } from '../../common/Logger';
import { closeResultSet, safeRollback } from '../RdbUtils';
import { BlockedState } from '../../model/BlockedState';
import { nightSeaDatabase } from '../NightSeaDatabase';
import { PreferencesStore } from './PreferencesStore';

/** 兼容旧 Preferences 中的毫秒字段。 */
class LegacyBlockedState {
  songKey: string = '';
  title: string = '';
  artist: string = '';
  album: string = '';
  durationMs: number = 0;
  durationSec: number = 0;
  blocked: boolean = false;
  updatedAt: number = 0;
}

/** 屏蔽名单持久化：状态表 + id 列表，RDB 优先，回退 Preferences。 */
export class BlockedRepository {
  private prefs: PreferencesStore;
  private rdbReady: boolean = false;
  private statesLoadFailed: boolean = false;
  private idsLoadFailed: boolean = false;

  constructor(prefs: PreferencesStore, rdbReady: boolean) {
    this.prefs = prefs;
    this.rdbReady = rdbReady;
  }

  setRdbReady(ready: boolean): void {
    this.rdbReady = ready;
  }

  didStatesLoadFail(): boolean {
    return this.statesLoadFailed;
  }

  didIdsLoadFail(): boolean {
    return this.idsLoadFailed;
  }

  loadStates(): BlockedState[] {
    if (!this.rdbReady) {
      return this.loadStatesFromPrefs();
    }
    this.statesLoadFailed = false;
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      this.statesLoadFailed = true;
      return [];
    }
    const result: BlockedState[] = [];
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync(
        'SELECT songKey,title,artist,album,durationSec,blocked,updatedAt ' +
          'FROM blocked_states ORDER BY rowid');
      const keyIndex: number = resultSet.getColumnIndex('songKey');
      const titleIndex: number = resultSet.getColumnIndex('title');
      const artistIndex: number = resultSet.getColumnIndex('artist');
      const albumIndex: number = resultSet.getColumnIndex('album');
      const durationIndex: number = resultSet.getColumnIndex('durationSec');
      const blockedIndex: number = resultSet.getColumnIndex('blocked');
      const updatedIndex: number = resultSet.getColumnIndex('updatedAt');
      while (resultSet.goToNextRow()) {
        const key: string = resultSet.getString(keyIndex);
        if (key.length === 0) {
          continue;
        }
        const state: BlockedState = new BlockedState();
        state.songKey = key;
        state.title = resultSet.getString(titleIndex);
        state.artist = resultSet.getString(artistIndex);
        state.album = resultSet.getString(albumIndex);
        state.durationSec = resultSet.getLong(durationIndex);
        state.blocked = resultSet.getLong(blockedIndex) === 1;
        state.updatedAt = resultSet.getLong(updatedIndex);
        result.push(state);
      }
      return result;
    } catch (error) {
      const err = error as BusinessError;
      this.statesLoadFailed = true;
      Logger.warn('Cache', `RDB loadBlockedStates failed: ${err.code} ${err.message}`);
      return [];
    } finally {
      closeResultSet(resultSet, 'Cache', true);
    }
  }

  saveStates(states: BlockedState[]): void {
    if (!this.rdbReady) {
      this.saveStatesToPrefs(states);
      return;
    }
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      this.saveStatesToPrefs(states);
      return;
    }
    try {
      store.beginTransaction();
      store.executeSync('DELETE FROM blocked_states');
      if (states.length > 0) {
        const rows: relationalStore.ValuesBucket[] = [];
        for (const state of states) {
          const values: relationalStore.ValuesBucket = {
            'songKey': state.songKey,
            'title': state.title,
            'artist': state.artist,
            'album': state.album,
            'durationSec': state.durationSec,
            'blocked': state.blocked ? 1 : 0,
            'updatedAt': state.updatedAt
          };
          rows.push(values);
        }
        store.batchInsertSync('blocked_states', rows);
      }
      store.commit();
    } catch (error) {
      safeRollback(store);
      const err = error as BusinessError;
      Logger.warn('Cache', `RDB saveBlockedStates failed: ${err.code} ${err.message}`);
      this.saveStatesToPrefs(states);
    }
  }

  loadIds(): string[] {
    if (!this.rdbReady) {
      return this.loadIdsFromPrefs();
    }
    this.idsLoadFailed = false;
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      this.idsLoadFailed = true;
      return [];
    }
    const result: string[] = [];
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync('SELECT songKey FROM blocked_ids ORDER BY rowid');
      const keyIndex: number = resultSet.getColumnIndex('songKey');
      while (resultSet.goToNextRow()) {
        const key: string = resultSet.getString(keyIndex);
        if (key.length > 0) {
          result.push(key);
        }
      }
      return result;
    } catch (error) {
      const err = error as BusinessError;
      this.idsLoadFailed = true;
      Logger.warn('Cache', `RDB loadBlockedIds failed: ${err.code} ${err.message}`);
      return [];
    } finally {
      closeResultSet(resultSet, 'Cache', true);
    }
  }

  saveIds(ids: string[]): void {
    if (!this.rdbReady) {
      this.saveIdsToPrefs(ids);
      return;
    }
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      this.saveIdsToPrefs(ids);
      return;
    }
    try {
      store.beginTransaction();
      store.executeSync('DELETE FROM blocked_ids');
      if (ids.length > 0) {
        const rows: relationalStore.ValuesBucket[] = [];
        for (const id of ids) {
          const values: relationalStore.ValuesBucket = { 'songKey': id };
          rows.push(values);
        }
        store.batchInsertSync('blocked_ids', rows);
      }
      store.commit();
    } catch (error) {
      safeRollback(store);
      const err = error as BusinessError;
      Logger.warn('Cache', `RDB saveBlockedIds failed: ${err.code} ${err.message}`);
      this.saveIdsToPrefs(ids);
    }
  }

  /** 迁移专用：始终从 Preferences 读取。 */
  loadStatesFromPrefs(): BlockedState[] {
    this.statesLoadFailed = false;
    if (!this.prefs.available()) {
      this.statesLoadFailed = true;
      return [];
    }
    const raw: string = this.prefs.get('blockedStates', '') as string;
    if (raw.length === 0) {
      return [];
    }
    try {
      const parsed: Object = JSON.parse(raw);
      if (!Array.isArray(parsed)) {
        this.statesLoadFailed = true;
        this.prefs.backupCorruptValue('blockedStates', raw);
        return [];
      }
      const list: LegacyBlockedState[] = parsed as LegacyBlockedState[];
      const result: BlockedState[] = [];
      for (let i = 0; i < list.length; i++) {
        const item: LegacyBlockedState | undefined = list[i];
        if (item === undefined || item === null || typeof item.songKey !== 'string' || item.songKey.length === 0) {
          continue;
        }
        const state: BlockedState = new BlockedState();
        state.songKey = item.songKey;
        state.title = typeof item.title === 'string' ? item.title : '';
        state.artist = typeof item.artist === 'string' ? item.artist : '';
        state.album = typeof item.album === 'string' ? item.album : '';
        state.durationSec = typeof item.durationSec === 'number' && !Number.isNaN(item.durationSec)
          ? item.durationSec
          : (typeof item.durationMs === 'number' && !Number.isNaN(item.durationMs)
            ? Math.round(item.durationMs / MS_PER_SECOND) : 0);
        state.blocked = item.blocked === true;
        state.updatedAt = typeof item.updatedAt === 'number' && !Number.isNaN(item.updatedAt) ? item.updatedAt : 0;
        result.push(state);
      }
      return result;
    } catch (err) {
      this.statesLoadFailed = true;
      this.prefs.backupCorruptValue('blockedStates', raw);
      return [];
    }
  }

  /** 迁移专用：始终写入 Preferences。 */
  saveStatesToPrefs(states: BlockedState[]): void {
    if (!this.prefs.available()) {
      return;
    }
    this.prefs.put('blockedStates', JSON.stringify(states));
  }

  /** 迁移专用：始终从 Preferences 读取。 */
  loadIdsFromPrefs(): string[] {
    this.idsLoadFailed = false;
    if (!this.prefs.available()) {
      this.idsLoadFailed = true;
      return [];
    }
    const raw: string = this.prefs.get('blockedIds', '') as string;
    if (raw.length === 0) {
      return [];
    }
    try {
      const parsed: Object = JSON.parse(raw);
      if (!Array.isArray(parsed)) {
        this.idsLoadFailed = true;
        return [];
      }
      const list: string[] = parsed as string[];
      const result: string[] = [];
      for (let i = 0; i < list.length; i++) {
        if (typeof list[i] === 'string' && list[i].length > 0) {
          result.push(list[i]);
        }
      }
      return result;
    } catch (error) {
      this.idsLoadFailed = true;
      return [];
    }
  }

  /** 迁移专用：始终写入 Preferences。 */
  saveIdsToPrefs(ids: string[]): void {
    this.prefs.put('blockedIds', JSON.stringify(ids));
  }
}
