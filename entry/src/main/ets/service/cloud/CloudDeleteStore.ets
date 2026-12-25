import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { noteFailure } from '../../common/BackgroundFailure';
import { SongMetaRow } from '../../model/SongMetaRow';
import { cloudFileSyncService } from '../CloudFileSyncService';
import { CLOUD_AUDIO_PATH_PREFIX } from '../../common/CloudConstants';
import { buildDeletedSongMeta, SONG_DELETED_MARKER } from './CloudSongTombstone';
import { CloudSyncRows } from './CloudSyncRows';
import { TABLE_PLAYLISTS, TABLE_PLAYLIST_MEMBERS, TABLE_SONG_COVERS, TABLE_SONG_FILES, TABLE_SONG_META }
  from './CloudTableDefinitions';

/** 云音频/封面/歌单元数据的删除与云文件清理。 */
export class CloudDeleteStore {
  private initFn: (context: common.UIAbilityContext) => Promise<boolean>;
  private getStore: () => relationalStore.RdbStore | undefined;
  private hasCoverTableFn: () => boolean;
  private hasPlaylistMemberTableFn: () => boolean;
  private syncNowFn: (context: common.UIAbilityContext, table: string) => void;
  private scheduleFn: (context: common.UIAbilityContext, table: string) => void;

  constructor(initFn: (context: common.UIAbilityContext) => Promise<boolean>,
    getStore: () => relationalStore.RdbStore | undefined,
    hasCoverTableFn: () => boolean,
    hasPlaylistMemberTableFn: () => boolean,
    syncNowFn: (context: common.UIAbilityContext, table: string) => void,
    scheduleFn: (context: common.UIAbilityContext, table: string) => void) {
    this.initFn = initFn;
    this.getStore = getStore;
    this.hasCoverTableFn = hasCoverTableFn;
    this.hasPlaylistMemberTableFn = hasPlaylistMemberTableFn;
    this.syncNowFn = syncNowFn;
    this.scheduleFn = scheduleFn;
  }

  async deletePlaylistRow(context: common.UIAbilityContext, id: string): Promise<boolean> {
    if (id.length === 0) {
      return false;
    }
    const ok: boolean = await this.initFn(context);
    const store: relationalStore.RdbStore | undefined = this.getStore();
    if (!ok || store === undefined) {
      return false;
    }
    try {
      const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_PLAYLISTS);
      predicates.equalTo('id', id);
      await store.delete(predicates);
      Logger.info('CloudSync', 'playlist row deleted');
      this.scheduleFn(context, TABLE_PLAYLISTS);
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `delete playlist row failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  async deletePlaylistMembers(context: common.UIAbilityContext, playlistId: string): Promise<void> {
    if (playlistId.length === 0) {
      return;
    }
    const ok: boolean = await this.initFn(context);
    const store: relationalStore.RdbStore | undefined = this.getStore();
    if (!ok || store === undefined || !this.hasPlaylistMemberTableFn()) {
      return;
    }
    try {
      const predicates: relationalStore.RdbPredicates =
        new relationalStore.RdbPredicates(TABLE_PLAYLIST_MEMBERS);
      predicates.equalTo('playlistId', playlistId);
      await store.delete(predicates);
      this.scheduleFn(context, TABLE_PLAYLIST_MEMBERS);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `delete playlistmembers failed: ${err.code} ${err.message}`);
    }
  }

  async deleteSongMetaRows(context: common.UIAbilityContext, songKeys: string[]): Promise<void> {
    if (songKeys.length === 0) {
      return;
    }
    const ok: boolean = await this.initFn(context);
    const store: relationalStore.RdbStore | undefined = this.getStore();
    if (!ok || store === undefined) {
      return;
    }
    try {
      const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_SONG_META);
      predicates.in('songKey', songKeys);
      predicates.and();
      predicates.notEqualTo('contentHash', SONG_DELETED_MARKER);
      await store.delete(predicates);
      Logger.info('CloudSync', `songmeta rows deleted: ${songKeys.length}`);
      this.syncNowFn(context, TABLE_SONG_META);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `delete songmeta rows failed: ${err.code} ${err.message}`);
    }
  }

  /** 用户删除歌曲时写入 songmeta 墓碑；墓碑作为普通行同步，避免另一端把旧行重新上传。 */
  async tombstoneSongMetaRows(context: common.UIAbilityContext, songKeys: string[]): Promise<void> {
    if (songKeys.length === 0) {
      return;
    }
    const ok: boolean = await this.initFn(context);
    const store: relationalStore.RdbStore | undefined = this.getStore();
    if (!ok || store === undefined) {
      return;
    }
    try {
      const now: number = Date.now();
      for (const songKey of songKeys) {
        if (songKey.length === 0) {
          continue;
        }
        const row: SongMetaRow = buildDeletedSongMeta(songKey, now);
        store.insertSync(TABLE_SONG_META, CloudSyncRows.songMetaValues(row),
          relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      }
      Logger.info('CloudSync', `songmeta tombstones written: ${songKeys.length}`);
      this.syncNowFn(context, TABLE_SONG_META);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `write songmeta tombstones failed: ${err.code} ${err.message}`);
    }
  }

  async deleteSongFiles(context: common.UIAbilityContext, songKeys: string[]): Promise<void> {
    if (songKeys.length === 0) {
      return;
    }
    const ok: boolean = await this.initFn(context);
    const store: relationalStore.RdbStore | undefined = this.getStore();
    if (!ok || store === undefined) {
      return;
    }
    try {
      const cloudPaths: string[] = [];
      let resultSet: relationalStore.ResultSet | undefined = undefined;
      try {
        resultSet = store.querySqlSync('SELECT songKey,cloudPath FROM songfiles');
        const keyIndex: number = resultSet.getColumnIndex('songKey');
        const pathIndex: number = resultSet.getColumnIndex('cloudPath');
        while (resultSet.goToNextRow()) {
          if (songKeys.indexOf(resultSet.getString(keyIndex)) >= 0) {
            cloudPaths.push(resultSet.getString(pathIndex));
          }
        }
      } finally {
        if (resultSet !== undefined) {
          try {
            resultSet.close();
          } catch (error) {
            Logger.warn('CloudSync', 'close result set failed');
          }
        }
      }
      const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_SONG_FILES);
      predicates.in('songKey', songKeys);
      await store.delete(predicates);
      let fileDeleted: number = 0;
      const cloudRoot: string = context.cloudFileDir.length > 0
        ? context.cloudFileDir : `${context.filesDir}/cloud_audio`;
      for (const cloudPath of cloudPaths) {
        if (!cloudPath.startsWith(CLOUD_AUDIO_PATH_PREFIX) || cloudPath.indexOf('..') >= 0) {
          continue;
        }
        const target: string = `${cloudRoot}/${cloudPath}`;
        try {
          if (fileIo.accessSync(target)) {
            await fileIo.unlink(target);
            fileDeleted++;
          }
        } catch (error) {
          const err = error as BusinessError;
          Logger.warn('CloudSync', `delete audio file failed: ${cloudPath} ${err.code}`);
        }
      }
      Logger.info('CloudSync', `songfiles rows deleted: ${songKeys.length}, files deleted: ${fileDeleted}`);
      this.syncNowFn(context, TABLE_SONG_FILES);
      if (fileDeleted > 0) {
        cloudFileSyncService.start().catch((err: BusinessError) => {
          noteFailure('CloudDeleteStore', 'startCloudFileSync', err);
        });
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `delete songfiles rows failed: ${err.code} ${err.message}`);
    }
  }

  async deleteCoverFiles(context: common.UIAbilityContext, songKeys: string[]): Promise<void> {
    if (songKeys.length === 0) {
      return;
    }
    const ok: boolean = await this.initFn(context);
    const store: relationalStore.RdbStore | undefined = this.getStore();
    if (!ok || store === undefined || !this.hasCoverTableFn()) {
      return;
    }
    try {
      const cloudPaths: string[] = [];
      let resultSet: relationalStore.ResultSet | undefined = undefined;
      try {
        resultSet = store.querySqlSync('SELECT songKey,cloudPath FROM songcovers');
        const keyIndex: number = resultSet.getColumnIndex('songKey');
        const pathIndex: number = resultSet.getColumnIndex('cloudPath');
        while (resultSet.goToNextRow()) {
          if (songKeys.indexOf(resultSet.getString(keyIndex)) >= 0) {
            cloudPaths.push(resultSet.getString(pathIndex));
          }
        }
      } finally {
        if (resultSet !== undefined) {
          try {
            resultSet.close();
          } catch (error) {
            Logger.warn('CloudSync', 'close result set failed');
          }
        }
      }
      const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_SONG_COVERS);
      predicates.in('songKey', songKeys);
      await store.delete(predicates);
      for (const cloudPath of cloudPaths) {
        if (cloudPath.length > 0 && context.cloudFileDir.length > 0) {
          try {
            await fileIo.unlink(`${context.cloudFileDir}/${cloudPath}`);
          } catch (error) {
            Logger.warn('CloudSync', `delete cover file failed: ${cloudPath}`);
          }
        }
      }
      this.scheduleFn(context, TABLE_SONG_COVERS);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `delete songcovers rows failed: ${err.code} ${err.message}`);
    }
  }
}
