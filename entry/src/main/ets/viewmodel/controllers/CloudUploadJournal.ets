import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { noteFailure } from '../../common/SafeTask';
import { SongFileRow } from '../../model/SongFileRow';
import { SongMetaRow } from '../../model/SongMetaRow';
import { CoverFileRow } from '../../model/CoverFileRow';
import { CloudSyncPhase } from '../../model/CloudSyncState';
import { CacheService } from '../../service/CacheService';
import { cloudFileSyncService } from '../../service/CloudFileSyncService';
import { cloudSyncService } from '../../service/CloudSyncService';
import { TABLE_SONG_FILES } from '../../service/cloud/CloudTableDefinitions';
import {
  collectOrphanArtifactKeys,
  dropPendingUploadKeys,
  mergePendingUploadLines,
  parsePendingUploads,
  PendingUploadList,
  pendingKeysWithoutSongFiles
} from './CloudUploadJournalRules';

const PENDING_UPLOAD_KEY: string = 'cloudPendingUpload';
const ORPHAN_CLEANUP_KEY: string = 'cloudOrphanCleanupDoneV1';

export interface CloudUploadJournalHost {
  getContext: () => common.UIAbilityContext | undefined;
  cloudAccountLoggedIn: () => boolean;
}

/**
 * 云端音频上传日志：待确认上传记录、失败回滚、中断恢复与历史孤儿清理。
 * 云端删除/同步调用顺序与原 CloudAudioController 一致。
 */
export class CloudUploadJournal {
  private cache: CacheService;
  private host: CloudUploadJournalHost;

  constructor(cache: CacheService, host: CloudUploadJournalHost) {
    this.cache = cache;
    this.host = host;
  }

  savePendingUploads(rows: SongFileRow[]): void {
    const existing: string = this.cache.getString(PENDING_UPLOAD_KEY, '');
    const lines: string[] = mergePendingUploadLines(existing, rows);
    if (lines.length > 0) {
      this.cache.putString(PENDING_UPLOAD_KEY, lines.join('\n'));
    }
  }

  clearPendingUploads(): void {
    this.cache.putString(PENDING_UPLOAD_KEY, '');
  }

  /** 切换/退出账号时丢弃旧账号的上传恢复与清理标记。 */
  resetAccountState(): void {
    this.clearPendingUploads();
    this.cache.putBoolean(ORPHAN_CLEANUP_KEY, false);
  }

  removePendingKeys(keys: string[]): void {
    if (keys.length === 0) {
      return;
    }
    const existing: string = this.cache.getString(PENDING_UPLOAD_KEY, '');
    if (existing.length === 0) {
      return;
    }
    this.cache.putString(PENDING_UPLOAD_KEY, dropPendingUploadKeys(existing, keys));
  }

  async rollbackNewUploads(context: common.UIAbilityContext, rows: SongFileRow[],
    keys: string[]): Promise<void> {
    if (keys.length === 0) {
      return;
    }
    let cleaned: boolean = true;
    try {
      await cloudSyncService.deleteCoverFiles(context, keys);
      await cloudSyncService.deleteSongMetaRows(context, keys);
      await cloudSyncService.deleteSongFiles(context, keys);
      for (let i = 0; i < rows.length; i++) {
        if (keys.indexOf(rows[i].songKey) >= 0 && rows[i].cloudPath.length > 0) {
          this.cache.removeCloudFile(context, rows[i].cloudPath);
        }
      }
      cloudFileSyncService.start().catch((err: BusinessError) => {
        noteFailure('CloudAudio', 'startCloudFileSync after rollback', err);
      });
      await cloudSyncService.syncNow(context);
    } catch (error) {
      cleaned = false;
      const err = error as BusinessError;
      Logger.warn('CloudAudio', `rollback upload failed: ${err.code} ${err.message}`);
    }
    if (cleaned) {
      this.removePendingKeys(keys);
    }
  }

  /** 上次上传中断后的恢复：没有 songfiles 行的 pending key 清理 meta/封面/音频。 */
  async recoverPendingUploads(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return;
    }
    const raw: string = this.cache.getString(PENDING_UPLOAD_KEY, '');
    if (raw.length === 0) {
      return;
    }
    if (!cloudSyncService.hasTables() || cloudSyncService.phase !== CloudSyncPhase.SUCCESS) {
      return;
    }
    const pending: PendingUploadList = parsePendingUploads(raw);
    const keys: string[] = pending.keys;
    const paths: string[] = pending.paths;
    if (keys.length === 0) {
      this.clearPendingUploads();
      return;
    }
    try {
      const rows: SongFileRow[] = await cloudSyncService.querySongFiles();
      const orphanKeys: string[] = pendingKeysWithoutSongFiles(keys, rows);
      if (orphanKeys.length > 0) {
        await cloudSyncService.deleteCoverFiles(context, orphanKeys);
        await cloudSyncService.deleteSongMetaRows(context, orphanKeys);
        await cloudSyncService.deleteSongFiles(context, orphanKeys);
        for (let i = 0; i < paths.length; i++) {
          this.cache.removeCloudFile(context, paths[i]);
        }
        cloudFileSyncService.start().catch((err: BusinessError) => {
          noteFailure('CloudAudio', 'startCloudFileSync after recovery', err);
        });
        await cloudSyncService.syncNow(context);
      }
      this.clearPendingUploads();
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudAudio', `pending upload recovery failed: ${err.code} ${err.message}`);
    }
  }

  /** 一次性清理没有 songfiles 行的 songcovers/songmeta 历史孤儿。 */
  async reconcileOrphanArtifacts(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || this.cache.getBoolean(ORPHAN_CLEANUP_KEY, false)) {
      return;
    }
    if (!this.host.cloudAccountLoggedIn() || !cloudSyncService.hasTables() ||
      cloudSyncService.phase !== CloudSyncPhase.SUCCESS ||
      !cloudSyncService.didLastSyncInclude(TABLE_SONG_FILES)) {
      return;
    }
    try {
      const fileRows: SongFileRow[] = await cloudSyncService.querySongFiles();
      const metaRows: SongMetaRow[] = await cloudSyncService.querySongMeta();
      const coverRows: CoverFileRow[] = await cloudSyncService.queryCoverFiles();
      const orphanKeys: string[] = collectOrphanArtifactKeys(fileRows, metaRows, coverRows);
      if (orphanKeys.length > 0) {
        await cloudSyncService.deleteCoverFiles(context, orphanKeys);
        await cloudSyncService.deleteSongMetaRows(context, orphanKeys);
        await cloudSyncService.syncNow(context);
      }
      this.cache.putBoolean(ORPHAN_CLEANUP_KEY, true);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudAudio', `orphan cleanup failed: ${err.code} ${err.message}`);
    }
  }
}
