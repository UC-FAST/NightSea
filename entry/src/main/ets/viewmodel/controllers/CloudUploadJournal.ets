import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { SongFileRow } from '../../model/SongFileRow';
import { SongMetaRow } from '../../model/SongMetaRow';
import { CoverFileRow } from '../../model/CoverFileRow';
import { CloudSyncPhase } from '../../model/CloudSyncState';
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

export interface CloudUploadJournalHost<TContext> {
  getContext: () => TContext | undefined;
  cloudAccountLoggedIn: () => boolean;
}

/** 上传日志所需的设置键值与临时云文件清理能力。 */
export interface CloudUploadJournalStore<TContext> {
  getString: (key: string, defValue: string) => string;
  putString: (key: string, value: string) => void;
  getBoolean: (key: string, defValue: boolean) => boolean;
  putBoolean: (key: string, value: boolean) => void;
  removeCloudFile: (context: TContext, cloudPath: string) => void;
}

/** 上传日志所需的云端表操作与文件同步启动端口。 */
export interface CloudUploadJournalCloud<TContext> {
  deleteCoverFiles(context: TContext, songKeys: string[]): Promise<void>;
  deleteSongMetaRows(context: TContext, songKeys: string[]): Promise<void>;
  deleteSongFiles(context: TContext, songKeys: string[]): Promise<void>;
  syncNow(context: TContext): Promise<void>;
  querySongFiles(): Promise<SongFileRow[]>;
  querySongMeta(): Promise<SongMetaRow[]>;
  queryCoverFiles(): Promise<CoverFileRow[]>;
  hasTables(): boolean;
  phase(): CloudSyncPhase;
  didLastSyncInclude(table: string): boolean;
  startFileSync(): void;
}

/**
 * 云端音频上传日志：待确认上传记录、失败回滚、中断恢复与历史孤儿清理。
 * 云端删除/同步调用顺序与原 CloudAudioController 一致。
 */
export class CloudUploadJournal<TContext> {
  private store: CloudUploadJournalStore<TContext>;
  private cloud: CloudUploadJournalCloud<TContext>;
  private host: CloudUploadJournalHost<TContext>;

  constructor(store: CloudUploadJournalStore<TContext>, cloud: CloudUploadJournalCloud<TContext>,
    host: CloudUploadJournalHost<TContext>) {
    this.store = store;
    this.cloud = cloud;
    this.host = host;
  }

  savePendingUploads(rows: SongFileRow[]): void {
    const existing: string = this.store.getString(PENDING_UPLOAD_KEY, '');
    const lines: string[] = mergePendingUploadLines(existing, rows);
    if (lines.length > 0) {
      this.store.putString(PENDING_UPLOAD_KEY, lines.join('\n'));
    }
  }

  clearPendingUploads(): void {
    this.store.putString(PENDING_UPLOAD_KEY, '');
  }

  /** 切换/退出账号时丢弃旧账号的上传恢复与清理标记。 */
  resetAccountState(): void {
    this.clearPendingUploads();
    this.store.putBoolean(ORPHAN_CLEANUP_KEY, false);
  }

  removePendingKeys(keys: string[]): void {
    if (keys.length === 0) {
      return;
    }
    const existing: string = this.store.getString(PENDING_UPLOAD_KEY, '');
    if (existing.length === 0) {
      return;
    }
    this.store.putString(PENDING_UPLOAD_KEY, dropPendingUploadKeys(existing, keys));
  }

  async rollbackNewUploads(context: TContext, rows: SongFileRow[],
    keys: string[]): Promise<void> {
    if (keys.length === 0) {
      return;
    }
    let cleaned: boolean = true;
    try {
      await this.cloud.deleteCoverFiles(context, keys);
      await this.cloud.deleteSongMetaRows(context, keys);
      await this.cloud.deleteSongFiles(context, keys);
      for (let i = 0; i < rows.length; i++) {
        if (keys.indexOf(rows[i].songKey) >= 0 && rows[i].cloudPath.length > 0) {
          this.store.removeCloudFile(context, rows[i].cloudPath);
        }
      }
      this.cloud.startFileSync();
      await this.cloud.syncNow(context);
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
  async cleanupAbandonedUploads(): Promise<void> {
    const context: TContext | undefined = this.host.getContext();
    if (context === undefined) {
      return;
    }
    const raw: string = this.store.getString(PENDING_UPLOAD_KEY, '');
    if (raw.length === 0) {
      return;
    }
    if (!this.cloud.hasTables() || this.cloud.phase() !== CloudSyncPhase.SUCCESS) {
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
      const rows: SongFileRow[] = await this.cloud.querySongFiles();
      const orphanKeys: string[] = pendingKeysWithoutSongFiles(keys, rows);
      if (orphanKeys.length > 0) {
        await this.cloud.deleteCoverFiles(context, orphanKeys);
        await this.cloud.deleteSongMetaRows(context, orphanKeys);
        await this.cloud.deleteSongFiles(context, orphanKeys);
        for (let i = 0; i < paths.length; i++) {
          this.store.removeCloudFile(context, paths[i]);
        }
        this.cloud.startFileSync();
        await this.cloud.syncNow(context);
      }
      this.clearPendingUploads();
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudAudio', `pending upload recovery failed: ${err.code} ${err.message}`);
    }
  }

  /** 一次性清理没有 songfiles 行的 songcovers/songmeta 历史孤儿。 */
  async deleteOrphanCloudArtifactsOnce(): Promise<void> {
    const context: TContext | undefined = this.host.getContext();
    if (context === undefined || this.store.getBoolean(ORPHAN_CLEANUP_KEY, false)) {
      return;
    }
    if (!this.host.cloudAccountLoggedIn() || !this.cloud.hasTables() ||
      this.cloud.phase() !== CloudSyncPhase.SUCCESS ||
      !this.cloud.didLastSyncInclude(TABLE_SONG_FILES)) {
      return;
    }
    try {
      const fileRows: SongFileRow[] = await this.cloud.querySongFiles();
      const metaRows: SongMetaRow[] = await this.cloud.querySongMeta();
      const coverRows: CoverFileRow[] = await this.cloud.queryCoverFiles();
      const orphanKeys: string[] = collectOrphanArtifactKeys(fileRows, metaRows, coverRows);
      if (orphanKeys.length > 0) {
        await this.cloud.deleteCoverFiles(context, orphanKeys);
        await this.cloud.deleteSongMetaRows(context, orphanKeys);
        await this.cloud.syncNow(context);
      }
      this.store.putBoolean(ORPHAN_CLEANUP_KEY, true);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudAudio', `orphan cleanup failed: ${err.code} ${err.message}`);
    }
  }
}
