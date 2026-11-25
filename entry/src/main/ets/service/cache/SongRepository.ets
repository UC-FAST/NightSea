import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { Song } from '../../model/Song';
import { nightSeaDatabase } from '../NightSeaDatabase';
import { PreferencesStore } from './PreferencesStore';

/** 云端封面恢复后按行更新歌曲封面路径，避免全量重写 songs 表。 */
export class SongCoverPathUpdate {
  id: string = '';
  coverPath: string = '';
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
      Logger.warn('Cache', `songs changed listener failed: ${err.code} ${err.message}`);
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
        if (typeof item.title !== 'string') {
          item.title = '';
        }
        if (typeof item.artist !== 'string') {
          item.artist = '';
        }
        if (typeof item.album !== 'string') {
          item.album = '';
        }
        if (typeof item.coverPath !== 'string') {
          item.coverPath = '';
        }
        if (typeof item.sourcePath !== 'string') {
          item.sourcePath = '';
        }
        if (typeof item.sourceFolder !== 'string') {
          item.sourceFolder = '';
        }
        if (typeof item.folder !== 'string') {
          item.folder = '';
        }
        if (typeof item.contentHash !== 'string') {
          item.contentHash = '';
        }
        if (typeof item.loudnessGainDb !== 'number' || Number.isNaN(item.loudnessGainDb)) {
          item.loudnessGainDb = 0;
        }
        if (typeof item.loudnessReady !== 'boolean') {
          item.loudnessReady = false;
        }
        if (typeof item.loudnessSource !== 'string') {
          item.loudnessSource = '';
        }
        if (typeof item.cloudOnly !== 'boolean') {
          item.cloudOnly = false;
        }
        if (typeof item.cloudPath !== 'string') {
          item.cloudPath = '';
        }
        item.durationMs = typeof item.durationMs === 'number' && !Number.isNaN(item.durationMs)
          ? item.durationMs : 0;
        item.addedAt = typeof item.addedAt === 'number' && !Number.isNaN(item.addedAt)
          ? item.addedAt : 0;
        item.size = typeof item.size === 'number' && !Number.isNaN(item.size) ? item.size : 0;
        item.modifiedAt = typeof item.modifiedAt === 'number' && !Number.isNaN(item.modifiedAt)
          ? item.modifiedAt : 0;
        result.push(item);
      }
      return result;
    } catch (err) {
      this.songsLoadFailed = true;
      this.prefsStore.backupCorruptValue('songs', raw);
      Logger.warn('Cache', 'loadSongs failed');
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
        'SELECT id,title,artist,album,durationMs,filePath,coverPath,addedAt,sourceFolder,' +
          'sourcePath,folder,size,modifiedAt,contentHash,loudnessGainDb,loudnessReady,loudnessSource,' +
          'cloudOnly,cloudPath ' +
          'FROM songs ORDER BY rowid');
      const idIndex: number = resultSet.getColumnIndex('id');
      const titleIndex: number = resultSet.getColumnIndex('title');
      const artistIndex: number = resultSet.getColumnIndex('artist');
      const albumIndex: number = resultSet.getColumnIndex('album');
      const durationIndex: number = resultSet.getColumnIndex('durationMs');
      const fileIndex: number = resultSet.getColumnIndex('filePath');
      const coverIndex: number = resultSet.getColumnIndex('coverPath');
      const addedIndex: number = resultSet.getColumnIndex('addedAt');
      const sourceFolderIndex: number = resultSet.getColumnIndex('sourceFolder');
      const sourcePathIndex: number = resultSet.getColumnIndex('sourcePath');
      const folderIndex: number = resultSet.getColumnIndex('folder');
      const sizeIndex: number = resultSet.getColumnIndex('size');
      const modifiedIndex: number = resultSet.getColumnIndex('modifiedAt');
      const hashIndex: number = resultSet.getColumnIndex('contentHash');
      const gainIndex: number = resultSet.getColumnIndex('loudnessGainDb');
      const readyIndex: number = resultSet.getColumnIndex('loudnessReady');
      const sourceIndex: number = resultSet.getColumnIndex('loudnessSource');
      const cloudOnlyIndex: number = resultSet.getColumnIndex('cloudOnly');
      const cloudPathIndex: number = resultSet.getColumnIndex('cloudPath');
      while (resultSet.goToNextRow()) {
        const id: string = resultSet.getString(idIndex);
        const filePath: string = resultSet.getString(fileIndex);
        if (id.length === 0 || filePath.length === 0) {
          continue;
        }
        const song: Song = new Song();
        song.id = id;
        song.filePath = filePath;
        song.title = resultSet.getString(titleIndex);
        song.artist = resultSet.getString(artistIndex);
        song.album = resultSet.getString(albumIndex);
        song.durationMs = resultSet.getLong(durationIndex);
        song.coverPath = resultSet.getString(coverIndex);
        song.addedAt = resultSet.getLong(addedIndex);
        song.sourceFolder = resultSet.getString(sourceFolderIndex);
        song.sourcePath = resultSet.getString(sourcePathIndex);
        song.folder = resultSet.getString(folderIndex);
        song.size = resultSet.getLong(sizeIndex);
        song.modifiedAt = resultSet.getLong(modifiedIndex);
        song.contentHash = resultSet.getString(hashIndex);
        song.loudnessGainDb = resultSet.getDouble(gainIndex);
        song.loudnessReady = resultSet.getLong(readyIndex) === 1;
        song.loudnessSource = resultSet.getString(sourceIndex);
        song.cloudOnly = resultSet.getLong(cloudOnlyIndex) === 1;
        song.cloudPath = resultSet.getString(cloudPathIndex);
        result.push(song);
      }
      return result;
    } catch (error) {
      const err = error as BusinessError;
      this.songsLoadFailed = true;
      Logger.warn('Cache', `RDB loadSongs failed: ${err.code} ${err.message}`);
      return this.loadFromPrefs();
    } finally {
      this.closeResultSet(resultSet);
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
    try {
      store.beginTransaction();
      store.executeSync('DELETE FROM songs');
      if (songs.length > 0) {
        const rows: relationalStore.ValuesBucket[] = [];
        for (const song of songs) {
          const values: relationalStore.ValuesBucket = {
            'id': song.id,
            'title': song.title,
            'artist': song.artist,
            'album': song.album,
            'durationMs': song.durationMs,
            'filePath': song.filePath,
            'coverPath': song.coverPath,
            'addedAt': song.addedAt,
            'sourceFolder': song.sourceFolder,
            'sourcePath': song.sourcePath,
            'folder': song.folder,
            'size': song.size,
            'modifiedAt': song.modifiedAt,
            'contentHash': song.contentHash,
            'loudnessGainDb': song.loudnessGainDb,
            'loudnessReady': song.loudnessReady ? 1 : 0,
            'loudnessSource': song.loudnessSource,
            'cloudOnly': song.cloudOnly ? 1 : 0,
            'cloudPath': song.cloudPath
          };
          rows.push(values);
        }
        store.batchInsertSync('songs', rows);
      }
      store.commit();
      Logger.info('Cache', `RDB saveSongs: ${songs.length} rows in ${Date.now() - startedAt}ms`);
      this.notifySongsChanged();
    } catch (error) {
      this.safeRollback(store);
      const err = error as BusinessError;
      Logger.warn('Cache', `RDB saveSongs failed: ${err.code} ${err.message}`);
      this.saveToPrefs(songs);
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
    try {
      store.beginTransaction();
      for (let i = 0; i < updates.length; i++) {
        const values: relationalStore.ValuesBucket = {
          'coverPath': updates[i].coverPath
        };
        const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('songs');
        predicates.equalTo('id', updates[i].id);
        store.updateSync(values, predicates);
      }
      store.commit();
      return true;
    } catch (error) {
      this.safeRollback(store);
      Logger.warn('Cache', `update song cover paths failed: ${(error as BusinessError).message}`);
      return false;
    }
  }

  /**
   * 只更新单曲响度字段，避免学习到增益后全量重写 songs 表。
   * RDB 不可用时返回 false，由调用方回退到整表保存。
   */
  updateLoudness(id: string, gainDb: number, ready: boolean, source: string): boolean {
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
        'loudnessReady': ready ? 1 : 0,
        'loudnessSource': source
      };
      const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('songs');
      predicates.equalTo('id', id);
      return store.updateSync(values, predicates) > 0;
    } catch (error) {
      Logger.warn('Cache', `update song loudness failed: ${(error as BusinessError).message}`);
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
