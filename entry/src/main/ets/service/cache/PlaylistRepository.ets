import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { Playlist } from '../../model/Playlist';
import { PlaylistMemberRow } from '../../model/PlaylistMemberRow';
import { nightSeaDatabase } from '../NightSeaDatabase';
import { PreferencesStore } from './PreferencesStore';

/** 自建歌单与 playlistmembers 表读写：RDB 优先，歌单失败时回退到 Preferences。 */
export class PlaylistRepository {
  private prefsStore: PreferencesStore;
  private playlistsLoadFailed: boolean = false;
  private rdbReady: boolean = false;

  constructor(prefsStore: PreferencesStore) {
    this.prefsStore = prefsStore;
  }

  setRdbReady(ready: boolean): void {
    this.rdbReady = ready;
  }

  didLoadFail(): boolean {
    return this.playlistsLoadFailed;
  }

  loadFromPrefs(): Playlist[] {
    this.playlistsLoadFailed = false;
    if (!this.prefsStore.available()) {
      this.playlistsLoadFailed = true;
      return [];
    }
    const raw: string = this.prefsStore.get('playlists', '') as string;
    if (raw.length === 0) {
      return [];
    }
    try {
      const parsed: Object = JSON.parse(raw);
      if (!Array.isArray(parsed)) {
        this.playlistsLoadFailed = true;
        this.prefsStore.backupCorruptValue('playlists', raw);
        return [];
      }
      const list: Playlist[] = parsed as Playlist[];
      const result: Playlist[] = [];
      for (let i = 0; i < list.length; i++) {
        const item: Playlist | undefined = list[i];
        if (item === undefined || item === null || typeof item.id !== 'string' || item.id.length === 0) {
          continue;
        }
        if (typeof item.name !== 'string') {
          item.name = '';
        }
        if (!Array.isArray(item.songIds)) {
          item.songIds = [];
        } else {
          const ids: string[] = [];
          for (let j = 0; j < item.songIds.length; j++) {
            if (typeof item.songIds[j] === 'string' && item.songIds[j].length > 0) {
              ids.push(item.songIds[j]);
            }
          }
          item.songIds = ids;
        }
        item.createdAt = typeof item.createdAt === 'number' && !Number.isNaN(item.createdAt)
          ? item.createdAt : 0;
        item.updatedAt = typeof item.updatedAt === 'number' && !Number.isNaN(item.updatedAt)
          ? item.updatedAt : 0;
        result.push(item);
      }
      return result;
    } catch (err) {
      this.playlistsLoadFailed = true;
      this.prefsStore.backupCorruptValue('playlists', raw);
      Logger.warn('Cache', 'loadPlaylists failed');
      return [];
    }
  }

  saveToPrefs(playlists: Playlist[]): void {
    if (!this.prefsStore.available()) {
      return;
    }
    this.prefsStore.put('playlists', JSON.stringify(playlists));
  }

  load(): Playlist[] {
    if (!this.rdbReady) {
      return this.loadFromPrefs();
    }
    this.playlistsLoadFailed = false;
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      this.playlistsLoadFailed = true;
      return [];
    }
    const result: Playlist[] = [];
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync(
        'SELECT id,name,songIdsJson,createdAt,updatedAt FROM library_playlists ORDER BY rowid');
      const idIndex: number = resultSet.getColumnIndex('id');
      const nameIndex: number = resultSet.getColumnIndex('name');
      const songIdsIndex: number = resultSet.getColumnIndex('songIdsJson');
      const createdIndex: number = resultSet.getColumnIndex('createdAt');
      const updatedIndex: number = resultSet.getColumnIndex('updatedAt');
      while (resultSet.goToNextRow()) {
        const id: string = resultSet.getString(idIndex);
        if (id.length === 0) {
          continue;
        }
        const playlist: Playlist = new Playlist();
        playlist.id = id;
        playlist.name = resultSet.getString(nameIndex);
        playlist.songIds = this.parseSongIds(resultSet.getString(songIdsIndex));
        playlist.createdAt = resultSet.getLong(createdIndex);
        playlist.updatedAt = resultSet.getLong(updatedIndex);
        result.push(playlist);
      }
      return result;
    } catch (error) {
      const err = error as BusinessError;
      this.playlistsLoadFailed = true;
      Logger.warn('Cache', `RDB loadPlaylists failed: ${err.code} ${err.message}`);
      return [];
    } finally {
      this.closeResultSet(resultSet);
    }
  }

  save(playlists: Playlist[]): void {
    if (!this.rdbReady) {
      this.saveToPrefs(playlists);
      return;
    }
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      this.saveToPrefs(playlists);
      return;
    }
    try {
      store.beginTransaction();
      store.executeSync('DELETE FROM library_playlists');
      if (playlists.length > 0) {
        const rows: relationalStore.ValuesBucket[] = [];
        for (const playlist of playlists) {
          const values: relationalStore.ValuesBucket = {
            'id': playlist.id,
            'name': playlist.name,
            'songIdsJson': JSON.stringify(playlist.songIds),
            'createdAt': playlist.createdAt,
            'updatedAt': playlist.updatedAt
          };
          rows.push(values);
        }
        store.batchInsertSync('library_playlists', rows);
      }
      store.commit();
    } catch (error) {
      this.safeRollback(store);
      const err = error as BusinessError;
      Logger.warn('Cache', `RDB savePlaylists failed: ${err.code} ${err.message}`);
      this.saveToPrefs(playlists);
    }
  }

  loadMemberships(): PlaylistMemberRow[] {
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      return [];
    }
    const result: PlaylistMemberRow[] = [];
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync(
        'SELECT id,playlistId,songKey,member,updatedAt FROM playlistmembers');
      const idIndex: number = resultSet.getColumnIndex('id');
      const playlistIndex: number = resultSet.getColumnIndex('playlistId');
      const songKeyIndex: number = resultSet.getColumnIndex('songKey');
      const memberIndex: number = resultSet.getColumnIndex('member');
      const updatedIndex: number = resultSet.getColumnIndex('updatedAt');
      while (resultSet.goToNextRow()) {
        const row: PlaylistMemberRow = new PlaylistMemberRow();
        row.id = resultSet.getString(idIndex);
        if (row.id.length === 0) {
          continue;
        }
        row.playlistId = resultSet.getString(playlistIndex);
        row.songKey = resultSet.getString(songKeyIndex);
        row.member = resultSet.getLong(memberIndex);
        row.updatedAt = resultSet.getLong(updatedIndex);
        result.push(row);
      }
      return result;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cache', `load playlistmembers failed: ${err.code} ${err.message}`);
      return [];
    } finally {
      this.closeResultSet(resultSet);
    }
  }

  upsertMemberships(rows: PlaylistMemberRow[]): void {
    if (rows.length === 0) {
      return;
    }
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      return;
    }
    try {
      store.beginTransaction();
      for (const row of rows) {
        const values: relationalStore.ValuesBucket = {
          'id': row.id,
          'playlistId': row.playlistId,
          'songKey': row.songKey,
          'member': row.member,
          'updatedAt': row.updatedAt
        };
        store.insertSync('playlistmembers', values,
          relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      }
      store.commit();
    } catch (error) {
      this.safeRollback(store);
      const err = error as BusinessError;
      Logger.warn('Cache', `save playlistmembers failed: ${err.code} ${err.message}`);
    }
  }

  deleteMemberships(playlistId: string): void {
    if (playlistId.length === 0) {
      return;
    }
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      return;
    }
    try {
      const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('playlistmembers');
      predicates.equalTo('playlistId', playlistId);
      store.deleteSync(predicates);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cache', `delete playlistmembers failed: ${err.code} ${err.message}`);
    }
  }

  private parseSongIds(raw: string): string[] {
    if (raw.length === 0) {
      return [];
    }
    try {
      const parsed: Object = JSON.parse(raw);
      if (!Array.isArray(parsed)) {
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
      return [];
    }
  }

  private closeResultSet(resultSet: relationalStore.ResultSet | undefined): void {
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

  private safeRollback(store: relationalStore.RdbStore): void {
    try {
      store.rollBack();
    } catch (error) {
      Logger.warn('Cache', 'RDB rollback failed');
    }
  }
}
