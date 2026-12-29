import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { Playlist } from '../../model/Playlist';
import { PlaylistMemberRow } from '../../model/PlaylistMemberRow';
import { SongMetaRow } from '../../model/SongMetaRow';
import { runInTransaction } from '../RdbUtils';
import { CloudSyncRows } from './CloudSyncRows';
import {
  TABLE_PLAYLISTS,
  TABLE_PLAYLIST_MEMBERS,
  TABLE_SONG_META
} from './CloudTableDefinitions';
import { CloudLoudnessValues, mergeCloudLoudnessOnMetaWrite } from './LoudnessCloudRules';

/** 歌单/成员/歌曲元数据的强制重传与本地同步表写入。 */
export class CloudUploadStore {
  private initFn: (context: common.UIAbilityContext) => Promise<boolean>;
  private getStore: () => relationalStore.RdbStore | undefined;
  private scheduleFn: (context: common.UIAbilityContext, table: string) => void;

  constructor(initFn: (context: common.UIAbilityContext) => Promise<boolean>,
    getStore: () => relationalStore.RdbStore | undefined,
    scheduleFn: (context: common.UIAbilityContext, table: string) => void) {
    this.initFn = initFn;
    this.getStore = getStore;
    this.scheduleFn = scheduleFn;
  }

  async upsertPlaylists(context: common.UIAbilityContext, playlists: Playlist[],
    schedule: boolean = true): Promise<boolean> {
    if (playlists.length === 0) {
      return true;
    }
    const ok: boolean = await this.initFn(context);
    const store: relationalStore.RdbStore | undefined = this.getStore();
    if (!ok || store === undefined) {
      return false;
    }
    const writePlaylists = (): void => {
      for (const playlist of playlists) {
        const values: relationalStore.ValuesBucket = {
          'id': playlist.id,
          'name': playlist.name,
          'createdAt': playlist.createdAt,
          'updatedAt': playlist.updatedAt
        };
        store.insertSync(TABLE_PLAYLISTS, values, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      }
    };
    try {
      if (playlists.length === 1) {
        writePlaylists();
      } else if (!runInTransaction(store, writePlaylists, 'CloudSync', 'upsert playlists failed')) {
        return false;
      }
      Logger.info('CloudSync', `playlists upserted: ${playlists.length}`);
      if (schedule) {
        this.scheduleFn(context, TABLE_PLAYLISTS);
      }
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `upsert playlists failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  async forceUploadPlaylists(context: common.UIAbilityContext, playlists: Playlist[]): Promise<boolean> {
    if (playlists.length === 0) {
      return true;
    }
    const ok: boolean = await this.initFn(context);
    const store: relationalStore.RdbStore | undefined = this.getStore();
    if (!ok || store === undefined) {
      return false;
    }
    try {
      store.beginTransaction();
      for (const playlist of playlists) {
        const values: relationalStore.ValuesBucket = {
          'id': playlist.id,
          'name': playlist.name,
          'createdAt': playlist.createdAt,
          'updatedAt': playlist.updatedAt
        };
        store.insertSync(TABLE_PLAYLISTS, values, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      }
      store.commit();
      Logger.info('CloudSync', `playlists forced for upload: ${playlists.length}`);
      return true;
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('CloudSync', 'force playlist upload rollback failed');
      }
      const err = error as BusinessError;
      Logger.warn('CloudSync', `force upload playlists failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  async forceUploadPlaylistMembers(context: common.UIAbilityContext,
    rows: PlaylistMemberRow[]): Promise<boolean> {
    if (rows.length === 0) {
      return true;
    }
    const ok: boolean = await this.initFn(context);
    const store: relationalStore.RdbStore | undefined = this.getStore();
    if (!ok || store === undefined) {
      return false;
    }
    try {
      store.beginTransaction();
      for (const row of rows) {
        store.insertSync(TABLE_PLAYLIST_MEMBERS, CloudSyncRows.playlistMemberValues(row),
          relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      }
      store.commit();
      Logger.info('CloudSync', `playlistmembers forced for upload: ${rows.length}`);
      return true;
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('CloudSync', 'force playlist members rollback failed');
      }
      const err = error as BusinessError;
      Logger.warn('CloudSync', `force upload playlist members failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  async forceUploadSongMeta(context: common.UIAbilityContext, rows: SongMetaRow[]): Promise<boolean> {
    if (rows.length === 0) {
      return true;
    }
    const ok: boolean = await this.initFn(context);
    const store: relationalStore.RdbStore | undefined = this.getStore();
    if (!ok || store === undefined) {
      return false;
    }
    const existingLoudness: Map<string, CloudLoudnessValues> = new Map<string, CloudLoudnessValues>();
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync('SELECT songKey,loudnessLufs,loudnessPeak FROM songmeta');
      const keyIndex: number = resultSet.getColumnIndex('songKey');
      const lufsIndex: number = resultSet.getColumnIndex('loudnessLufs');
      const peakIndex: number = resultSet.getColumnIndex('loudnessPeak');
      while (resultSet.goToNextRow()) {
        const key: string = resultSet.getString(keyIndex);
        if (key.length === 0) {
          continue;
        }
        const loudness: CloudLoudnessValues = new CloudLoudnessValues();
        if (!resultSet.isColumnNull(lufsIndex) && !resultSet.isColumnNull(peakIndex)) {
          loudness.ready = true;
          loudness.lufs = resultSet.getDouble(lufsIndex);
          loudness.peak = resultSet.getDouble(peakIndex);
        }
        existingLoudness.set(key, loudness);
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `read songmeta loudness before force upload failed: ${err.code} ${err.message}`);
    } finally {
      if (resultSet !== undefined) {
        try {
          resultSet.close();
        } catch (error) {
          Logger.warn('CloudSync', 'close songmeta loudness result set failed');
        }
      }
    }
    try {
      store.beginTransaction();
      for (const row of rows) {
        if (row.songKey.length === 0) {
          continue;
        }
        const oldLoudness: CloudLoudnessValues | undefined = existingLoudness.get(row.songKey);
        const merged: CloudLoudnessValues = mergeCloudLoudnessOnMetaWrite(
          row.loudnessReady, row.loudnessLufs, row.loudnessPeak,
          oldLoudness !== undefined && oldLoudness.ready,
          oldLoudness !== undefined ? oldLoudness.lufs : 0,
          oldLoudness !== undefined ? oldLoudness.peak : 0);
        row.loudnessReady = merged.ready;
        row.loudnessLufs = merged.lufs;
        row.loudnessPeak = merged.peak;
        store.insertSync(TABLE_SONG_META, CloudSyncRows.songMetaValues(row),
          relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      }
      store.commit();
      Logger.info('CloudSync', `songmeta forced for upload: ${rows.length}`);
      return true;
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('CloudSync', 'force songmeta upload rollback failed');
      }
      const err = error as BusinessError;
      Logger.warn('CloudSync', `force upload songmeta failed: ${err.code} ${err.message}`);
      return false;
    }
  }
}
