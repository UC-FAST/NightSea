import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { closeResultSet } from '../RdbUtils';
import { Playlist } from '../../model/Playlist';
import { SongFileRow } from '../../model/SongFileRow';
import { BlocklistState } from '../../model/BlocklistState';
import { CoverFileRow } from '../../model/CoverFileRow';
import { SongMetaRow } from '../../model/SongMetaRow';
import { SongLyricRow } from '../../model/SongLyricRow';
import { PlaylistMemberRow } from '../../model/PlaylistMemberRow';
import {
  TABLE_PLAYLISTS, TABLE_SONG_COVERS, TABLE_SONG_FILES, TABLE_SONG_META
} from './CloudTableDefinitions';

/** 云同步表读取：统一关闭 ResultSet，返回领域模型。 */
export class CloudQueryStore {
  static async queryPlaylists(store: relationalStore.RdbStore | undefined): Promise<Playlist[]> {
    const result: Playlist[] = [];
    if (store === undefined) {
      return result;
    }
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_PLAYLISTS);
    predicates.orderByDesc('updatedAt');
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = await store.query(predicates, ['id', 'name', 'createdAt', 'updatedAt']);
      const idIndex: number = resultSet.getColumnIndex('id');
      const nameIndex: number = resultSet.getColumnIndex('name');
      const createdIndex: number = resultSet.getColumnIndex('createdAt');
      const updatedIndex: number = resultSet.getColumnIndex('updatedAt');
      while (resultSet.goToNextRow()) {
        const item: Playlist = new Playlist();
        item.id = resultSet.getString(idIndex);
        item.name = resultSet.getString(nameIndex);
        item.createdAt = resultSet.getLong(createdIndex);
        item.updatedAt = resultSet.getLong(updatedIndex);
        result.push(item);
      }
      return result;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `query playlists failed: ${err.code} ${err.message}`);
      return result;
    } finally {
      closeResultSet(resultSet, 'CloudSync');
    }
  }

  static async querySongFiles(store: relationalStore.RdbStore | undefined): Promise<SongFileRow[]> {
    const result: SongFileRow[] = [];
    if (store === undefined) {
      return result;
    }
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync('SELECT songKey,cloudPath,fileName,sizeBytes,updatedAt FROM songfiles');
      const keyIndex: number = resultSet.getColumnIndex('songKey');
      const cloudIndex: number = resultSet.getColumnIndex('cloudPath');
      const nameIndex: number = resultSet.getColumnIndex('fileName');
      const sizeIndex: number = resultSet.getColumnIndex('sizeBytes');
      const updatedIndex: number = resultSet.getColumnIndex('updatedAt');
      while (resultSet.goToNextRow()) {
        const row: SongFileRow = new SongFileRow();
        row.songKey = resultSet.getString(keyIndex);
        if (row.songKey.length === 0) {
          continue;
        }
        row.cloudPath = resultSet.getString(cloudIndex);
        row.fileName = resultSet.getString(nameIndex);
        row.sizeBytes = resultSet.getLong(sizeIndex);
        row.updatedAt = resultSet.getLong(updatedIndex);
        result.push(row);
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `query songfiles failed: ${err.code} ${err.message}`);
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) {
          Logger.warn('CloudSync', 'close result set failed');
        }
      }
    }
    return result;
  }

  static async queryBlocklistStates(store: relationalStore.RdbStore | undefined): Promise<BlocklistState[]> {
    const result: BlocklistState[] = [];
    if (store === undefined) {
      return result;
    }
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync(
        'SELECT songKey,title,artist,album,durationSec,blocked,updatedAt FROM blockedstates');
      const keyIndex: number = resultSet.getColumnIndex('songKey');
      const titleIndex: number = resultSet.getColumnIndex('title');
      const artistIndex: number = resultSet.getColumnIndex('artist');
      const albumIndex: number = resultSet.getColumnIndex('album');
      const durationIndex: number = resultSet.getColumnIndex('durationSec');
      const blockedIndex: number = resultSet.getColumnIndex('blocked');
      const updatedIndex: number = resultSet.getColumnIndex('updatedAt');
      while (resultSet.goToNextRow()) {
        const state: BlocklistState = new BlocklistState();
        state.songKey = resultSet.getString(keyIndex);
        if (state.songKey.length === 0) {
          continue;
        }
        state.title = resultSet.getString(titleIndex);
        state.artist = resultSet.getString(artistIndex);
        state.album = resultSet.getString(albumIndex);
        state.durationSec = resultSet.getLong(durationIndex);
        state.blocked = resultSet.getLong(blockedIndex) === 1;
        state.updatedAt = resultSet.getLong(updatedIndex);
        result.push(state);
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `query blockedstates failed: ${err.code} ${err.message}`);
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) {
          Logger.warn('CloudSync', 'close result set failed');
        }
      }
    }
    return result;
  }

  static async queryCoverFiles(store: relationalStore.RdbStore | undefined): Promise<CoverFileRow[]> {
    const result: CoverFileRow[] = [];
    if (store === undefined) {
      return result;
    }
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync('SELECT songKey,cloudPath,sizeBytes,updatedAt FROM songcovers');
      const keyIndex: number = resultSet.getColumnIndex('songKey');
      const cloudIndex: number = resultSet.getColumnIndex('cloudPath');
      const sizeIndex: number = resultSet.getColumnIndex('sizeBytes');
      const updatedIndex: number = resultSet.getColumnIndex('updatedAt');
      while (resultSet.goToNextRow()) {
        const row: CoverFileRow = new CoverFileRow();
        row.songKey = resultSet.getString(keyIndex);
        if (row.songKey.length === 0) {
          continue;
        }
        row.cloudPath = resultSet.getString(cloudIndex);
        row.sizeBytes = resultSet.getLong(sizeIndex);
        row.updatedAt = resultSet.getLong(updatedIndex);
        result.push(row);
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `query songcovers failed: ${err.code} ${err.message}`);
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) {
          Logger.warn('CloudSync', 'close result set failed');
        }
      }
    }
    return result;
  }

  static async querySongMeta(store: relationalStore.RdbStore | undefined): Promise<SongMetaRow[]> {
    const result: SongMetaRow[] = [];
    if (store === undefined) {
      return result;
    }
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync(
        'SELECT songKey,title,artist,album,durationSec,sizeBytes,playCount,contentHash,folder,' +
          'updatedAt,loudnessLufs,loudnessPeak FROM songmeta');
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
      const lufsIndex: number = resultSet.getColumnIndex('loudnessLufs');
      const peakIndex: number = resultSet.getColumnIndex('loudnessPeak');
      while (resultSet.goToNextRow()) {
        const row: SongMetaRow = new SongMetaRow();
        row.songKey = resultSet.getString(keyIndex);
        if (row.songKey.length === 0) {
          continue;
        }
        row.title = resultSet.getString(titleIndex);
        row.artist = resultSet.getString(artistIndex);
        row.album = resultSet.getString(albumIndex);
        row.durationSec = resultSet.getLong(durationIndex);
        row.sizeBytes = resultSet.getLong(sizeIndex);
        row.playCount = resultSet.getLong(countIndex);
        row.contentHash = resultSet.getString(hashIndex);
        row.folder = resultSet.getString(folderIndex);
        row.updatedAt = resultSet.getLong(updatedIndex);
        if (!resultSet.isColumnNull(lufsIndex) && !resultSet.isColumnNull(peakIndex)) {
          row.loudnessReady = true;
          row.loudnessLufs = resultSet.getDouble(lufsIndex);
          row.loudnessPeak = resultSet.getDouble(peakIndex);
        }
        result.push(row);
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `query songmeta failed: ${err.code} ${err.message}`);
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) {
          Logger.warn('CloudSync', 'close result set failed');
        }
      }
    }
    return result;
  }

  /**
   * 本地云端媒体表的轻量修订号：行数 + 最大 updatedAt。
   * 用于在非媒体表同步完成时发现被系统自动同步/并发拉取静默落库的新歌与新封面。
   * 查询失败返回空串，由调用方跳过兜底重载。
   */
  static async queryMediaRevision(store: relationalStore.RdbStore | undefined): Promise<string> {
    if (store === undefined) {
      return '';
    }
    const tables: string[] = [TABLE_SONG_META, TABLE_SONG_FILES, TABLE_SONG_COVERS];
    const parts: string[] = [];
    for (const table of tables) {
      let resultSet: relationalStore.ResultSet | undefined = undefined;
      try {
        resultSet = await store.querySql(
          `SELECT COUNT(*) AS c, COALESCE(MAX(updatedAt), 0) AS m FROM ${table}`);
        if (!resultSet.goToNextRow()) {
          return '';
        }
        const count: number = resultSet.getLong(resultSet.getColumnIndex('c'));
        const maxUpdatedAt: number = resultSet.getLong(resultSet.getColumnIndex('m'));
        parts.push(`${count}:${maxUpdatedAt}`);
      } catch (error) {
        const err = error as BusinessError;
        Logger.warn('CloudSync',
          `query media revision for ${table} failed: ${err.code} ${err.message}`);
        return '';
      } finally {
        closeResultSet(resultSet, 'CloudSync');
      }
    }
    return parts.join(':');
  }

  static async queryPlaylistMemberships(store: relationalStore.RdbStore | undefined): Promise<PlaylistMemberRow[]> {
    const result: PlaylistMemberRow[] = [];
    if (store === undefined) {
      return result;
    }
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
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `query playlistmembers failed: ${err.code} ${err.message}`);
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) {
          Logger.warn('CloudSync', 'close result set failed');
        }
      }
    }
    return result;
  }

  static async querySongLyrics(store: relationalStore.RdbStore | undefined): Promise<SongLyricRow[]> {
    const result: SongLyricRow[] = [];
    if (store === undefined) {
      return result;
    }
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync(
        'SELECT songKey,content,sourceType,sourceDetail,cleared,updatedAt FROM songlyrics');
      const keyIndex: number = resultSet.getColumnIndex('songKey');
      const contentIndex: number = resultSet.getColumnIndex('content');
      const sourceTypeIndex: number = resultSet.getColumnIndex('sourceType');
      const sourceDetailIndex: number = resultSet.getColumnIndex('sourceDetail');
      const clearedIndex: number = resultSet.getColumnIndex('cleared');
      const updatedIndex: number = resultSet.getColumnIndex('updatedAt');
      while (resultSet.goToNextRow()) {
        const row: SongLyricRow = new SongLyricRow();
        row.songKey = resultSet.getString(keyIndex);
        if (row.songKey.length === 0) {
          continue;
        }
        row.content = resultSet.getString(contentIndex);
        row.sourceType = resultSet.getString(sourceTypeIndex);
        row.sourceDetail = resultSet.getString(sourceDetailIndex);
        row.cleared = resultSet.getLong(clearedIndex) === 1;
        row.updatedAt = resultSet.getLong(updatedIndex);
        result.push(row);
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `query songlyrics failed: ${err.code} ${err.message}`);
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) {
          Logger.warn('CloudSync', 'close result set failed');
        }
      }
    }
    return result;
  }

  static async querySongLyric(store: relationalStore.RdbStore | undefined,
    songKey: string): Promise<SongLyricRow | undefined> {
    if (store === undefined || songKey.length === 0) {
      return undefined;
    }
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      const predicates: relationalStore.RdbPredicates =
        new relationalStore.RdbPredicates('songlyrics');
      predicates.equalTo('songKey', songKey);
      resultSet = await store.query(predicates,
        ['songKey', 'content', 'sourceType', 'sourceDetail', 'cleared', 'updatedAt']);
      if (!resultSet.goToNextRow()) {
        return undefined;
      }
      const row: SongLyricRow = new SongLyricRow();
      row.songKey = resultSet.getString(resultSet.getColumnIndex('songKey'));
      row.content = resultSet.getString(resultSet.getColumnIndex('content'));
      row.sourceType = resultSet.getString(resultSet.getColumnIndex('sourceType'));
      row.sourceDetail = resultSet.getString(resultSet.getColumnIndex('sourceDetail'));
      row.cleared = resultSet.getLong(resultSet.getColumnIndex('cleared')) === 1;
      row.updatedAt = resultSet.getLong(resultSet.getColumnIndex('updatedAt'));
      return row;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `query songlyric failed: ${err.code} ${err.message}`);
      return undefined;
    } finally {
      closeResultSet(resultSet, 'CloudSync');
    }
  }
}
