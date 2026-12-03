import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { SongKey } from '../common/SongKey';
import { noteFailure } from '../common/SafeTask';
import { SongRemovalOptions } from '../common/SongRemovalOptions';
import { Song } from '../model/Song';
import { SongFileRow } from '../model/SongFileRow';
import { CacheService } from './CacheService';
import { cloudFileSyncService } from './CloudFileSyncService';
import { cloudSyncService } from './CloudSyncService';
import { SongInfoService } from './SongInfoService';

export class SongCleanupCloudResult {
  fileRowsByKey: Map<string, SongFileRow> = new Map<string, SongFileRow>();
}

export async function cleanupCloudRemovedSongs(cache: CacheService,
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
  if (options.deleteCloudAudioBlobs) {
    const rows: SongFileRow[] = await cloudSyncService.querySongFiles();
    for (let i = 0; i < rows.length; i++) {
      result.fileRowsByKey.set(rows[i].songKey, rows[i]);
    }
  }
  if (options.deleteSongMetaRows) {
    await cloudSyncService.deleteSongMetaRows(context, keys);
  }
  if (options.deleteCoverRows) {
    await cloudSyncService.deleteCoverFiles(context, keys);
  }
  if (options.deleteSongLyricRows) {
    await cloudSyncService.deleteSongLyricRows(context, keys);
  }
  if (options.deleteSongFileRows) {
    await cloudSyncService.deleteSongFiles(context, keys);
  }
  if (options.deleteCloudAudioBlobs) {
    let deleted: boolean = false;
    for (let i = 0; i < keys.length; i++) {
      const row: SongFileRow | undefined = result.fileRowsByKey.get(keys[i]);
      if (row !== undefined && row.cloudPath.length > 0) {
        cache.removeCloudFile(context, row.cloudPath);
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

export function cleanupLocalRemovedSongs(cache: CacheService,
  context: common.UIAbilityContext | undefined,
  removed: Song[], remaining: Song[], options: SongRemovalOptions,
  fileRowsByKey: Map<string, SongFileRow>): void {
  for (let i = 0; i < removed.length; i++) {
    const song: Song = removed[i];
    SongInfoService.invalidate(song.filePath);
    cache.deleteSong(song, remaining);
    if (options.deleteCloudAudioCopies) {
      cache.removeCloudAudioCopy(song);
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
      cache.removeCloudLibraryAudioCopy(context, song.id, fileName);
      cache.removeLegacyCloudAudioCopy(context, song);
    }
  }
}
