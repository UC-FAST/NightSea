import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { SONG_DELETE_SYNC_WAIT_MS } from '../common/CloudSyncTiming';
import { SongKey } from '../common/SongKey';
import { noteFailure } from '../common/BackgroundFailure';
import { SongRemovalOptions } from '../common/SongRemovalOptions';
import { Song } from '../model/Song';
import { SongFileRow } from '../model/SongFileRow';
import { CloudSyncPhase } from '../model/CloudSyncState';
import {
  TABLE_SONG_COVERS, TABLE_SONG_FILES, TABLE_SONG_LYRICS, TABLE_SONG_META
} from './cloud/CloudTableDefinitions';
import { CloudAudioFileAccess } from './storage/CloudAudioFileAccess';
import { SongLibraryStore } from './storage/SongLibraryStore';
import { cloudFileSyncService } from './CloudFileSyncService';
import { cloudTableSyncService } from './CloudTableSyncService';
import { SongFileInfoService } from './SongFileInfoService';

export class SongCleanupCloudResult {
  fileRowsByKey: Map<string, SongFileRow> = new Map<string, SongFileRow>();
}

export async function cleanupCloudRemovedSongs(cloudFiles: CloudAudioFileAccess,
  context: common.UIAbilityContext | undefined,
  removed: Song[], options: SongRemovalOptions): Promise<SongCleanupCloudResult> {
  const result: SongCleanupCloudResult = new SongCleanupCloudResult();
  if (context === undefined || removed.length === 0) {
    return result;
  }
  const keys: string[] = [];
  for (let i = 0; i < removed.length; i++) {
    keys.push(SongKey.of(removed[i]));
  }
  const deleteCloudRows: boolean = options.tombstoneSongMetaRows ||
    options.deleteCoverRows || options.deleteSongLyricRows || options.deleteSongFileRows;
  if (deleteCloudRows) {
    // 先让进行中的同步收尾，避免 cloud-first 拉取把刚删除的行重新写回本地。
    await cloudTableSyncService.waitForIdleForMutation(context);
  }
  if (options.deleteCloudAudioBlobs) {
    const rows: SongFileRow[] = await cloudTableSyncService.tables.querySongFiles();
    for (let i = 0; i < rows.length; i++) {
      result.fileRowsByKey.set(rows[i].songKey, rows[i]);
    }
  }
  if (options.tombstoneSongMetaRows) {
    await cloudTableSyncService.tables.tombstoneSongMetaRows(context, keys);
  }
  if (options.deleteCoverRows) {
    await cloudTableSyncService.tables.deleteCoverFiles(context, keys);
  }
  if (options.deleteSongLyricRows) {
    await cloudTableSyncService.tables.deleteSongLyricRows(context, keys);
  }
  if (options.deleteSongFileRows) {
    await cloudTableSyncService.tables.deleteSongFiles(context, keys);
  }
  if (deleteCloudRows) {
    const tables: string[] = [];
    if (options.tombstoneSongMetaRows) {
      tables.push(TABLE_SONG_META);
    }
    if (options.deleteCoverRows) {
      tables.push(TABLE_SONG_COVERS);
    }
    if (options.deleteSongLyricRows) {
      tables.push(TABLE_SONG_LYRICS);
    }
    if (options.deleteSongFileRows) {
      tables.push(TABLE_SONG_FILES);
    }
    const synced: boolean = await cloudTableSyncService.syncTablesNowAndWait(context, tables,
      SONG_DELETE_SYNC_WAIT_MS, relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST);
    if (!synced || cloudTableSyncService.phase !== CloudSyncPhase.SUCCESS) {
      Logger.warn('CloudSync',
        `song cloud deletion sync incomplete: keys=${keys.length} tables=${tables.length}`);
    } else {
      Logger.info('CloudSync', `song cloud deletion synced: keys=${keys.length}`);
    }
  }
  if (options.deleteCloudAudioBlobs) {
    let deleted: boolean = false;
    for (let i = 0; i < keys.length; i++) {
      const row: SongFileRow | undefined = result.fileRowsByKey.get(keys[i]);
      if (row !== undefined && row.cloudPath.length > 0) {
        cloudFiles.removeCloudFile(context, row.cloudPath);
        deleted = true;
      }
    }
    if (deleted) {
      cloudFileSyncService.start().catch((err: BusinessError) => {
        noteFailure('SongCleanup', 'startCloudFileSync', err);
      });
    }
  }
  return result;
}

export function cleanupLocalRemovedSongs(songs: SongLibraryStore, cloudFiles: CloudAudioFileAccess,
  context: common.UIAbilityContext | undefined,
  removed: Song[], remaining: Song[], options: SongRemovalOptions,
  fileRowsByKey: Map<string, SongFileRow>): void {
  for (let i = 0; i < removed.length; i++) {
    const song: Song = removed[i];
    SongFileInfoService.invalidate(song.filePath);
    songs.deleteSong(song, remaining);
    if (options.deleteCloudAudioCopies) {
      cloudFiles.removeUploadedAudioCopy(song);
    }
    if (options.deleteCloudLibraryCopies && context !== undefined) {
      if (options.cloudLibraryCopiesRequireCloudPath && song.cloudPath.length === 0) {
        continue;
      }
      const row: SongFileRow | undefined = fileRowsByKey.get(SongKey.of(song));
      let fileName: string = song.filePath;
      if (row !== undefined && row.fileName.length > 0) {
        fileName = row.fileName;
      } else if (song.cloudPath.length > 0) {
        fileName = song.cloudPath;
      }
      cloudFiles.removeRestoredAudioCopy(context, song.id, fileName);
      cloudFiles.removeLegacyCloudAudioCache(context, song);
    }
  }
}
