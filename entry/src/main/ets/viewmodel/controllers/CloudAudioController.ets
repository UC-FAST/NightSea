import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { delay } from '../../common/Delay';
import { Logger } from '../../common/Logger';
import { noteFailure } from '../../common/SafeTask';
import { I18n } from '../../common/I18n';
import { NetworkState } from '../../common/NetworkState';
import { StorageSpace } from '../../common/StorageSpace';
import { SongKey } from '../../common/SongKey';
import { CLOUD_AUDIO_PATH_PREFIX, CLOUD_FILE_URI_PREFIX } from '../../common/CloudConstants';
import { TOAST_DEFAULT_MS, TOAST_ERROR_MS } from '../../common/Timing';
import { Song } from '../../model/Song';
import { SongFileRow } from '../../model/SongFileRow';
import { SongMetaRow } from '../../model/SongMetaRow';
import { CoverFileRow } from '../../model/CoverFileRow';
import { CloudAudioEntry, CloudAudioUsage } from '../../model/CloudAudioEntry';
import { CloudAudioActionResult } from '../../model/CloudAudioActionResult';
import { CloudSyncPhase } from '../../model/CloudSyncState';
import { CacheService } from '../../service/CacheService';
import { CloudAudioFile, CloudAudioRestoreResult } from '../../service/cache/CloudAudioStore';
import { cloudFileSyncService, CloudFileSyncOutcome } from '../../service/CloudFileSyncService';
import { cloudSyncService } from '../../service/CloudSyncService';
import { isDeletedSongMeta } from '../../service/cloud/CloudSongTombstone';
import { TABLE_SONG_FILES } from '../../service/cloud/CloudTableDefinitions';
import { backgroundTaskCoordinator } from '../../service/BackgroundTaskCoordinator';
import { SongSourceService } from '../../service/SongSourceService';
import { LoudnessTagService } from '../../service/LoudnessTagService';
import {
  CloudTransferKind,
  cloudTransferNotificationService
} from '../../service/CloudTransferNotificationService';

const UPLOAD_FILE_SYNC_TIMEOUT_MS: number = 120000;
const DOWNLOAD_RETRY_ATTEMPTS: number = 60;
const STORAGE_SAFETY_BYTES: number = 32 * 1024 * 1024;
const STORAGE_RECHECK_EVERY_ATTEMPTS: number = 5;
const PENDING_UPLOAD_KEY: string = 'cloudPendingUpload';
const ORPHAN_CLEANUP_KEY: string = 'cloudOrphanCleanupDoneV1';

enum CloudDownloadOutcome {
  OK = 0,
  FAILED = 1,
  LOCAL_STORAGE_FULL = 2
}

/** 云端音频控制器需要宿主提供的观察状态与曲库联动口。 */
export interface CloudAudioHost {
  getContext: () => common.UIAbilityContext | undefined;
  getSongs: () => Song[];
  setSongs: (songs: Song[]) => void;
  indexOfId: (id: string) => number;
  songById: (id: string) => Song | undefined;
  getCloudAudioBusy: () => boolean;
  setCloudAudioBusy: (busy: boolean) => void;
  getCloudAudioUploadingSongId: () => string;
  setCloudAudioUploadingSongId: (id: string) => void;
  getCloudAudioDownloadingIds: () => string[];
  setCloudAudioDownloadingIds: (ids: string[]) => void;
  getAudioWifiOnlyEnabled: () => boolean;
  setAudioWifiOnlyEnabled: (enabled: boolean) => void;
  getAutoUploadImportedEnabled: () => boolean;
  setAutoUploadImportedEnabled: (enabled: boolean) => void;
  cloudAccountLoggedIn: () => boolean;
  refreshCloudFileStatusFromDb: () => Promise<void>;
  markCloudUploading: (rows: SongFileRow[]) => void;
  clearCloudUploadingForSongs: (songs: Song[]) => void;
  buildSongMetaRows: () => SongMetaRow[];
  buildSongMetaRowsForSongs: (songs: Song[]) => SongMetaRow[];
  prepareCoversForPublish: (songs: Song[]) => Promise<CoverFileRow[]>;
  commitCoversForPublish: (rows: CoverFileRow[]) => Promise<boolean>;
  pushSongCovers: (force: boolean) => void;
  bumpLibraryVersion: () => void;
  rebuildSongIndex: () => void;
  removeCloudOnlyEntries: (ids: string[]) => Promise<void>;
  showToast: (message: string, durationMs?: number) => void;
}

/** 云端音频上传/下载/删除/占用/纯云播放。 */
export class CloudAudioController {
  private cache: CacheService;
  private host: CloudAudioHost;
  private cloudDownloadTasks: Map<string, Promise<CloudDownloadOutcome>> =
    new Map<string, Promise<CloudDownloadOutcome>>();
  private songFilePushToken: number = 0;
  private transferActive: boolean = false;
  private transferTotal: number = 0;
  private transferCompleted: number = 0;

  constructor(cache: CacheService, host: CloudAudioHost) {
    this.cache = cache;
    this.host = host;
  }

  private beginTransfer(kind: CloudTransferKind, total: number): void {
    this.transferActive = true;
    this.transferTotal = Math.max(1, total);
    this.transferCompleted = 0;
    backgroundTaskCoordinator.setCloudTransferActive(true).catch((err: BusinessError) => {
      Logger.warn('CloudAudio', `background transfer task setup failed: ${err.message}`);
    });
    cloudTransferNotificationService.start(kind, total).catch((err: BusinessError) => {
      Logger.warn('CloudAudio', `cloud transfer notification start failed: ${err.message}`);
    });
  }

  private updateTransfer(completed: number): void {
    if (!this.transferActive) {
      return;
    }
    this.transferCompleted = completed;
    cloudTransferNotificationService.update(completed, this.transferTotal).catch((err: BusinessError) => {
      Logger.warn('CloudAudio', `cloud transfer notification update failed: ${err.message}`);
    });
  }

  private endTransfer(success: boolean, storageFull: boolean = false,
    localStorageFull: boolean = false): void {
    if (!this.transferActive) {
      return;
    }
    this.transferActive = false;
    backgroundTaskCoordinator.setCloudTransferActive(false).catch((err: BusinessError) => {
      Logger.warn('CloudAudio', `background transfer task release failed: ${err.message}`);
    });
    cloudTransferNotificationService.finish(success, storageFull, localStorageFull)
      .catch((err: BusinessError) => {
        Logger.warn('CloudAudio', `cloud transfer notification finish failed: ${err.message}`);
      });
  }

  isBusy(): boolean {
    return this.host.getCloudAudioBusy();
  }

  isDownloading(songId: string): boolean {
    return this.host.getCloudAudioDownloadingIds().indexOf(songId) >= 0;
  }

  setAudioWifiOnlyEnabled(enabled: boolean): void {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return;
    }
    this.host.setAudioWifiOnlyEnabled(enabled);
    cloudSyncService.setAudioWifiOnlyEnabled(context, enabled);
  }

  setAutoUploadImportedEnabled(enabled: boolean): void {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return;
    }
    this.host.setAutoUploadImportedEnabled(enabled);
    cloudSyncService.setAutoUploadImportedEnabled(context, enabled);
  }

  /** 导入新增歌曲后按偏好自动上传；失败不阻塞导入流程。 */
  autoUploadImportedSongs(songs: Song[]): void {
    if (!this.host.getAutoUploadImportedEnabled()) {
      return;
    }
    if (songs.length === 0 || !this.host.cloudAccountLoggedIn()) {
      return;
    }
    const ids: string[] = [];
    for (const song of songs) {
      ids.push(song.id);
    }
    this.uploadSongsToCloud(ids).catch((err: BusinessError) => {
      noteFailure('CloudAudio', 'autoUploadImportedSongs', err);
    });
  }

  /** 下载选中的云端歌曲；已有本地副本的歌曲自动跳过。 */
  async downloadCloudAudioForSongs(songIds: string[]): Promise<CloudAudioActionResult> {
    if (this.host.getCloudAudioBusy() || this.transferActive) {
      return CloudAudioActionResult.BUSY;
    }
    if (songIds.length === 0) {
      return CloudAudioActionResult.NOTHING_TO_TRANSFER;
    }
    if (!cloudSyncService.isEnabled()) {
      this.host.showToast(I18n.t('cloud_sync_turned_off'), TOAST_DEFAULT_MS);
      return CloudAudioActionResult.FAILED;
    }
    if (!this.host.cloudAccountLoggedIn()) {
      return CloudAudioActionResult.NOT_LOGGED_IN;
    }
    if (!(await this.canTransferCloudAudio(false))) {
      return CloudAudioActionResult.WIFI_REQUIRED;
    }
    const eligible: string[] = [];
    for (const id of songIds) {
      const song: Song | undefined = this.host.songById(id);
      if (song !== undefined && song.cloudOnly) {
        eligible.push(id);
      }
    }
    if (eligible.length === 0) {
      return CloudAudioActionResult.NOTHING_TO_TRANSFER;
    }
    this.beginTransfer(CloudTransferKind.DOWNLOAD, eligible.length);
    let attempted: boolean = false;
    let downloaded: boolean = false;
    let storageFull: boolean = false;
    let completed: number = 0;
    try {
      this.host.setCloudAudioDownloadingIds(eligible.slice());
      for (const id of eligible) {
        try {
          attempted = true;
          const outcome: CloudDownloadOutcome =
            await this.ensureCloudSongDownloadedDetailed(id, false);
          if (outcome === CloudDownloadOutcome.OK) {
            downloaded = true;
          } else if (outcome === CloudDownloadOutcome.LOCAL_STORAGE_FULL) {
            storageFull = true;
            break;
          }
        } finally {
          this.removeCloudAudioDownloadingId(id);
          completed++;
          this.updateTransfer(completed);
        }
      }
      if (storageFull) {
        return CloudAudioActionResult.LOCAL_STORAGE_FULL;
      }
      if (downloaded) {
        return CloudAudioActionResult.SUCCESS;
      }
      return attempted ? CloudAudioActionResult.FAILED : CloudAudioActionResult.NOTHING_TO_TRANSFER;
    } finally {
      this.host.setCloudAudioDownloadingIds([]);
      this.endTransfer(downloaded, false, storageFull);
    }
  }

  /** 只上传用户选中的歌曲，songfiles 行即上传清单。 */
  async uploadSongsToCloud(songIds: string[]): Promise<CloudAudioActionResult> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (this.host.getCloudAudioBusy() || this.transferActive) {
      return CloudAudioActionResult.BUSY;
    }
    if (context === undefined) {
      return CloudAudioActionResult.FAILED;
    }
    if (songIds.length === 0) {
      return CloudAudioActionResult.NOTHING_TO_TRANSFER;
    }
    if (!this.host.cloudAccountLoggedIn()) {
      return CloudAudioActionResult.NOT_LOGGED_IN;
    }
    if (!(await this.canTransferCloudAudio(false))) {
      return CloudAudioActionResult.WIFI_REQUIRED;
    }
    const selected: Song[] = [];
    for (const id of songIds) {
      const song: Song | undefined = this.host.songById(id);
      if (song === undefined || song.cloudOnly) {
        continue;
      }
      if (song.filePath.length === 0 || song.filePath.startsWith(CLOUD_FILE_URI_PREFIX) ||
        !this.cache.hasFile(song.filePath)) {
        continue;
      }
      selected.push(song);
    }
    if (selected.length === 0) {
      return CloudAudioActionResult.NOTHING_TO_TRANSFER;
    }
    await this.recoverPendingUploads();
    this.beginTransfer(CloudTransferKind.UPLOAD, selected.length);
    let success: boolean = false;
    let storageFull: boolean = false;
    let published: boolean = false;
    let uploadedRows: SongFileRow[] = [];
    let newKeys: string[] = [];
    let preparedCoverRows: CoverFileRow[] = [];
    this.host.setCloudAudioBusy(true);
    this.host.setCloudAudioUploadingSongId(selected[0].id);
    try {
      // 音频复制/准备也是上传流程的一部分；先标记，避免准备阶段仍显示“未上传”。
      const pendingRows: SongFileRow[] = [];
      for (const song of selected) {
        const key: string = SongKey.of(song);
        if (key.length > 0) {
          const row: SongFileRow = new SongFileRow();
          row.songKey = key;
          pendingRows.push(row);
        }
      }
      this.host.markCloudUploading(pendingRows);
      const token: number = ++this.songFilePushToken;
      const rows: SongFileRow[] | undefined = await this.buildSongFileRows(context, token, selected);
      if (rows === undefined) {
        return CloudAudioActionResult.BUSY;
      }
      if (rows.length === 0) {
        return CloudAudioActionResult.NOTHING_TO_TRANSFER;
      }
      uploadedRows = rows;
      const existingRows: SongFileRow[] = await cloudSyncService.querySongFiles();
      const existingKeys: Set<string> = new Set<string>();
      for (let i = 0; i < existingRows.length; i++) {
        if (existingRows[i].songKey.length > 0) {
          existingKeys.add(existingRows[i].songKey);
        }
      }
      const newRows: SongFileRow[] = rows.filter((row: SongFileRow): boolean =>
        !existingKeys.has(row.songKey));
      newKeys = newRows.map((row: SongFileRow): string => row.songKey);
      if (newRows.length > 0) {
        this.savePendingUploads(newRows);
      }
      // 只为本次选中且音频准备成功的歌曲补 songmeta；songfiles 仍是发布开关。
      const uploadedKeys: Set<string> = new Set<string>();
      for (let i = 0; i < rows.length; i++) {
        uploadedKeys.add(rows[i].songKey);
      }
      const metaSongs: Song[] = selected.filter((song: Song): boolean =>
        uploadedKeys.has(SongKey.of(song)));
      // 发布前准备封面文件；与音频文件共用下一次文件同步上传。
      preparedCoverRows = await this.host.prepareCoversForPublish(metaSongs);
      // 先把音频与封面文件同步到云端，成功后再写清单行，避免空间不足时误报“已上传”。
      const outcome: CloudFileSyncOutcome =
        await cloudFileSyncService.startAndWait(UPLOAD_FILE_SYNC_TIMEOUT_MS);
      if (outcome === CloudFileSyncOutcome.CLOUD_STORAGE_FULL) {
        storageFull = true;
        Logger.warn('CloudAudio', 'cloud storage full during audio upload');
        this.removePreparedCoverFiles(context, preparedCoverRows);
        await this.rollbackNewUploads(context, uploadedRows, newKeys);
        return CloudAudioActionResult.CLOUD_STORAGE_FULL;
      }
      if (outcome === CloudFileSyncOutcome.TIMEOUT) {
        // 超时不代表上传失败：保留 PENDING_UPLOAD_KEY 与云文件，交给 recoverPendingUploads 判断清理。
        Logger.warn('CloudAudio', 'file sync timed out, keep pending for recovery');
        return CloudAudioActionResult.FAILED;
      }
      if (outcome !== CloudFileSyncOutcome.SUCCESS) {
        Logger.warn('CloudAudio', `file sync before upload failed: ${outcome}`);
        this.removePreparedCoverFiles(context, preparedCoverRows);
        await this.rollbackNewUploads(context, uploadedRows, newKeys);
        return CloudAudioActionResult.FAILED;
      }
      const metaRows: SongMetaRow[] = this.host.buildSongMetaRowsForSongs(metaSongs);
      const metaReady: boolean = await cloudSyncService.forceUploadSongMeta(context, metaRows);
      if (!metaReady) {
        Logger.warn('CloudAudio', 'songmeta upload after audio failed');
        this.removePreparedCoverFiles(context, preparedCoverRows);
        await this.rollbackNewUploads(context, uploadedRows, newKeys);
        return CloudAudioActionResult.FAILED;
      }
      // 封面先于 songfiles 发布：先把封面行同步到云端，B 看到歌曲时即可直接恢复云封面。
      const coverSynced: boolean = await this.host.commitCoversForPublish(preparedCoverRows);
      if (!coverSynced) {
        Logger.warn('CloudAudio', 'cover before publish not confirmed, continue publishing');
      }
      const changed: boolean = await cloudSyncService.uploadSongFilesNow(context, rows);
      if (!changed) {
        await this.rollbackNewUploads(context, uploadedRows, newKeys);
        return CloudAudioActionResult.FAILED;
      }
      published = true;
      await cloudSyncService.syncNow(context);
      await this.host.refreshCloudFileStatusFromDb();
      success = true;
      this.removePendingKeys(newKeys);
      // 发布成功后再补封面；封面失败不影响歌曲发布，自动同步会重试。
      this.host.pushSongCovers(true);
      this.updateTransfer(selected.length);
      return CloudAudioActionResult.SUCCESS;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudAudio', `upload songs failed: ${err.code} ${err.message}`);
      if (!published) {
        this.removePreparedCoverFiles(context, preparedCoverRows);
        await this.rollbackNewUploads(context, uploadedRows, newKeys);
      }
      return CloudAudioActionResult.FAILED;
    } finally {
      this.host.setCloudAudioBusy(false);
      this.host.setCloudAudioUploadingSongId('');
      this.host.clearCloudUploadingForSongs(selected);
      this.endTransfer(success, storageFull);
    }
  }

  /** 多选清理云端音频；本地有文件的歌曲保留，只清除云端标记。 */
  async removeCloudAudioForSongs(songIds: string[]): Promise<boolean> {
    if (songIds.length === 0) {
      return false;
    }
    const keys: string[] = [];
    for (const id of songIds) {
      const song: Song | undefined = this.host.songById(id);
      if (song !== undefined) {
        const key: string = SongKey.of(song);
        if (key.length > 0) {
          keys.push(key);
        }
      } else if (id.length > 0) {
        // 管理面板中的孤儿云端行用 songKey 作为选择 ID。
        keys.push(id);
      }
    }
    return await this.removeCloudAudioByKeys(keys);
  }

  async getCloudAudioUsage(): Promise<CloudAudioUsage> {
    const rows: SongFileRow[] = await cloudSyncService.querySongFiles();
    const covers: CoverFileRow[] = await cloudSyncService.queryCoverFiles();
    const metas: SongMetaRow[] = await cloudSyncService.querySongMeta();
    const deletedKeys: Set<string> = new Set<string>();
    for (const meta of metas) {
      if (isDeletedSongMeta(meta) && meta.songKey.length > 0) {
        deletedKeys.add(meta.songKey);
      }
    }
    const coverSizes: Map<string, number> = new Map<string, number>();
    for (const cover of covers) {
      if (cover.songKey.length > 0) {
        coverSizes.set(cover.songKey, Math.max(0, cover.sizeBytes));
      }
    }
    const usage: CloudAudioUsage = new CloudAudioUsage();
    for (const row of rows) {
      if (deletedKeys.has(row.songKey)) {
        continue;
      }
      usage.count++;
      usage.bytes += Math.max(0, row.sizeBytes);
      const coverSize: number | undefined = coverSizes.get(row.songKey);
      if (coverSize !== undefined) {
        usage.bytes += coverSize;
      }
    }
    return usage;
  }

  async getCloudAudioEntries(): Promise<CloudAudioEntry[]> {
    const rows: SongFileRow[] = await cloudSyncService.querySongFiles();
    const metas: SongMetaRow[] = await cloudSyncService.querySongMeta();
    const metaByKey: Map<string, SongMetaRow> = new Map<string, SongMetaRow>();
    const deletedKeys: Set<string> = new Set<string>();
    for (const meta of metas) {
      if (meta.songKey.length === 0) {
        continue;
      }
      if (isDeletedSongMeta(meta)) {
        deletedKeys.add(meta.songKey);
      } else {
        metaByKey.set(meta.songKey, meta);
      }
    }
    const rowByKey: Map<string, SongFileRow> = new Map<string, SongFileRow>();
    for (const row of rows) {
      if (row.songKey.length > 0 && !deletedKeys.has(row.songKey)) {
        rowByKey.set(row.songKey, row);
      }
    }
    const entries: CloudAudioEntry[] = [];
    const seenKeys: Set<string> = new Set<string>();
    const coverRows: CoverFileRow[] = await cloudSyncService.queryCoverFiles();
    const coverSizes: Map<string, number> = new Map<string, number>();
    for (const cover of coverRows) {
      if (cover.songKey.length > 0) {
        coverSizes.set(cover.songKey, Math.max(0, cover.sizeBytes));
      }
    }
    const songs: Song[] = this.host.getSongs();
    for (const song of songs) {
      const key: string = SongKey.of(song);
      if (key.length === 0) {
        continue;
      }
      // 墓碑对应的独立本地文件保留在列表中，显示为“未上传”，允许用户手动再次上传。
      seenKeys.add(key);
      const row: SongFileRow | undefined = rowByKey.get(key);
      const entry: CloudAudioEntry = new CloudAudioEntry();
      entry.songId = song.id;
      entry.songKey = key;
      entry.title = song.title;
      entry.artist = song.artist;
      entry.coverPath = song.coverPath;
      entry.uploaded = row !== undefined;
      entry.cloudOnly = song.cloudOnly;
      entry.sizeBytes = row !== undefined ? row.sizeBytes : song.size;
      if (row !== undefined) {
        const coverSize: number | undefined = coverSizes.get(key);
        if (coverSize !== undefined) {
          entry.sizeBytes += coverSize;
        }
      }
      entry.canUpload = !song.cloudOnly && song.filePath.length > 0 &&
        !song.filePath.startsWith(CLOUD_FILE_URI_PREFIX) && this.cache.hasFile(song.filePath);
      entries.push(entry);
    }
    for (const row of rows) {
      if (row.songKey.length === 0 || seenKeys.has(row.songKey) || deletedKeys.has(row.songKey)) {
        continue;
      }
      const meta: SongMetaRow | undefined = metaByKey.get(row.songKey);
      const entry: CloudAudioEntry = new CloudAudioEntry();
      // 孤儿云端行（本机已无歌曲条目）直接用 songKey 作为选择 ID。
      entry.songId = row.songKey;
      entry.songKey = row.songKey;
      entry.title = meta !== undefined && meta.title.length > 0 ? meta.title : row.fileName;
      entry.artist = meta !== undefined ? meta.artist : '';
      entry.coverPath = '';
      entry.uploaded = true;
      entry.cloudOnly = true;
      entry.sizeBytes = row.sizeBytes;
      const coverSize: number | undefined = coverSizes.get(row.songKey);
      if (coverSize !== undefined) {
        entry.sizeBytes += coverSize;
      }
      entry.canUpload = false;
      entries.push(entry);
    }
    return entries;
  }

  /** 确保仅云端歌曲已下载到本地；已下载或下载成功返回 true。 */
  async ensureCloudSongDownloaded(songId: string, notifyWifiBlocked: boolean = true): Promise<boolean> {
    const outcome: CloudDownloadOutcome =
      await this.ensureCloudSongDownloadedDetailed(songId, notifyWifiBlocked);
    if (outcome === CloudDownloadOutcome.LOCAL_STORAGE_FULL) {
      this.host.showToast(I18n.t('local_storage_full_download'), TOAST_ERROR_MS);
    }
    return outcome === CloudDownloadOutcome.OK;
  }

  /** 下载结果供批量流程判断是否因本地空间不足提前中止。 */
  private async ensureCloudSongDownloadedDetailed(songId: string,
    notifyWifiBlocked: boolean): Promise<CloudDownloadOutcome> {
    const index: number = this.host.indexOfId(songId);
    if (index < 0) {
      return CloudDownloadOutcome.FAILED;
    }
    const song: Song = this.host.getSongs()[index];
    if (!song.cloudOnly) {
      return CloudDownloadOutcome.OK;
    }
    // 云同步关闭/账号不可用时，cloudOnly 不可下载；快速失败并提示，避免底层文件同步重试。
    if (!cloudSyncService.isEnabled() || !this.host.cloudAccountLoggedIn()) {
      this.host.showToast(I18n.t('cloud_sync_turned_off'), TOAST_DEFAULT_MS);
      return CloudDownloadOutcome.FAILED;
    }
    if (!(await this.canTransferCloudAudio(notifyWifiBlocked))) {
      return CloudDownloadOutcome.FAILED;
    }
    const existing: Promise<CloudDownloadOutcome> | undefined = this.cloudDownloadTasks.get(song.id);
    if (existing !== undefined) {
      return await existing;
    }
    const task: Promise<CloudDownloadOutcome> = this.performCloudDownload(song);
    this.cloudDownloadTasks.set(song.id, task);
    try {
      return await task;
    } finally {
      this.cloudDownloadTasks.delete(song.id);
    }
  }

  private removeCloudAudioDownloadingId(songId: string): void {
    const downloading: string[] = this.host.getCloudAudioDownloadingIds();
    if (downloading.length === 0) {
      return;
    }
    this.host.setCloudAudioDownloadingIds(
      downloading.filter((id: string) => id !== songId));
  }

  private async canTransferCloudAudio(notifyWifiBlocked: boolean): Promise<boolean> {
    if (!this.host.getAudioWifiOnlyEnabled()) {
      return true;
    }
    const wifi: boolean = await NetworkState.isWifi();
    if (wifi) {
      return true;
    }
    if (notifyWifiBlocked) {
      this.host.showToast(I18n.t('cloud_audio_wifi_required'), TOAST_DEFAULT_MS);
    }
    return false;
  }

  private savePendingUploads(rows: SongFileRow[]): void {
    const existing: string = this.cache.getString(PENDING_UPLOAD_KEY, '');
    const lines: string[] = existing.length > 0 ? existing.split('\n') : [];
    for (let i = 0; i < rows.length; i++) {
      if (rows[i].songKey.length > 0) {
        const line: string = `${rows[i].songKey}\t${rows[i].cloudPath}`;
        if (lines.indexOf(line) < 0) {
          lines.push(line);
        }
      }
    }
    if (lines.length > 0) {
      this.cache.putString(PENDING_UPLOAD_KEY, lines.join('\n'));
    }
  }

  private clearPendingUploads(): void {
    this.cache.putString(PENDING_UPLOAD_KEY, '');
  }

  /** 切换/退出账号时丢弃旧账号的上传恢复与清理标记。 */
  resetAccountState(): void {
    this.clearPendingUploads();
    this.cache.putBoolean(ORPHAN_CLEANUP_KEY, false);
    this.host.setCloudAudioDownloadingIds([]);
    this.host.setCloudAudioUploadingSongId('');
    this.host.setCloudAudioBusy(false);
    this.songFilePushToken++;
  }

  private removePendingKeys(keys: string[]): void {
    if (keys.length === 0) {
      return;
    }
    const existing: string = this.cache.getString(PENDING_UPLOAD_KEY, '');
    if (existing.length === 0) {
      return;
    }
    const lines: string[] = existing.split('\n');
    const keep: string[] = [];
    for (let i = 0; i < lines.length; i++) {
      const parts: string[] = lines[i].split('\t');
      if (parts.length === 0 || keys.indexOf(parts[0]) < 0) {
        keep.push(lines[i]);
      }
    }
    this.cache.putString(PENDING_UPLOAD_KEY, keep.join('\n'));
  }

  private async rollbackNewUploads(context: common.UIAbilityContext, rows: SongFileRow[],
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
    const lines: string[] = raw.split('\n');
    const keys: string[] = [];
    const paths: string[] = [];
    for (let i = 0; i < lines.length; i++) {
      const parts: string[] = lines[i].split('\t');
      if (parts.length > 0 && parts[0].length > 0) {
        keys.push(parts[0]);
        if (parts.length > 1 && parts[1].length > 0) {
          paths.push(parts[1]);
        }
      }
    }
    if (keys.length === 0) {
      this.clearPendingUploads();
      return;
    }
    try {
      const rows: SongFileRow[] = await cloudSyncService.querySongFiles();
      const audioKeys: Set<string> = new Set<string>();
      for (let i = 0; i < rows.length; i++) {
        if (rows[i].songKey.length > 0) {
          audioKeys.add(rows[i].songKey);
        }
      }
      const orphanKeys: string[] = [];
      for (let i = 0; i < keys.length; i++) {
        if (!audioKeys.has(keys[i])) {
          orphanKeys.push(keys[i]);
        }
      }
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
      const audioKeys: Set<string> = new Set<string>();
      for (let i = 0; i < fileRows.length; i++) {
        if (fileRows[i].songKey.length > 0) {
          audioKeys.add(fileRows[i].songKey);
        }
      }
      const orphanKeys: string[] = [];
      const seen: Set<string> = new Set<string>();
      const metaRows = await cloudSyncService.querySongMeta();
      const tombstoneKeys: Set<string> = new Set<string>();
      for (let i = 0; i < metaRows.length; i++) {
        if (isDeletedSongMeta(metaRows[i]) && metaRows[i].songKey.length > 0) {
          tombstoneKeys.add(metaRows[i].songKey);
        }
      }
      const coverRows = await cloudSyncService.queryCoverFiles();
      for (let i = 0; i < coverRows.length; i++) {
        const key: string = coverRows[i].songKey;
        if (key.length > 0 && !audioKeys.has(key) && !seen.has(key) && !tombstoneKeys.has(key)) {
          seen.add(key);
          orphanKeys.push(key);
        }
      }
      for (let i = 0; i < metaRows.length; i++) {
        if (isDeletedSongMeta(metaRows[i])) {
          continue;
        }
        const key: string = metaRows[i].songKey;
        if (key.length > 0 && !audioKeys.has(key) && !seen.has(key)) {
          seen.add(key);
          orphanKeys.push(key);
        }
      }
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

  private async removeCloudAudioByKeys(keys: string[]): Promise<boolean> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || keys.length === 0 || this.host.getCloudAudioBusy()) {
      return false;
    }
    this.host.setCloudAudioBusy(true);
    try {
      const rows: SongFileRow[] = await cloudSyncService.querySongFiles();
      const wanted: Set<string> = new Set<string>();
      for (const row of rows) {
        if (keys.indexOf(row.songKey) >= 0) {
          wanted.add(row.songKey);
          this.cache.removeCloudFile(context, row.cloudPath);
        }
      }
      if (wanted.size === 0) {
        return false;
      }
      const removeKeys: string[] = [];
      wanted.forEach((key: string) => {
        removeKeys.push(key);
      });
      await cloudSyncService.deleteCoverFiles(context, removeKeys);
      await cloudSyncService.deleteSongMetaRows(context, removeKeys);
      await cloudSyncService.deleteSongFiles(context, removeKeys);
      await cloudSyncService.syncNow(context);
      cloudFileSyncService.start().catch((err: BusinessError) => {
        noteFailure('CloudAudio', 'startCloudFileSync after removal', err);
      });
      await this.applyCloudAudioRemoval(removeKeys);
      await this.host.refreshCloudFileStatusFromDb();
      return true;
    } finally {
      this.host.setCloudAudioBusy(false);
    }
  }

  private async applyCloudAudioRemoval(keys: string[]): Promise<void> {
    const keySet: Set<string> = new Set<string>();
    for (const key of keys) {
      keySet.add(key);
    }
    const removeIds: string[] = [];
    let changed: boolean = false;
    const songs: Song[] = this.host.getSongs();
    for (const song of songs) {
      const key: string = SongKey.of(song);
      if (!keySet.has(key)) {
        continue;
      }
      if (song.cloudOnly) {
        removeIds.push(song.id);
      } else if (song.cloudPath.length > 0) {
        song.cloudPath = '';
        changed = true;
      }
    }
    if (removeIds.length > 0) {
      await this.host.removeCloudOnlyEntries(removeIds);
    }
    if (changed) {
      this.cache.saveSongs(songs);
      this.host.rebuildSongIndex();
      this.host.bumpLibraryVersion();
    }
  }

  private async buildSongFileRows(context: common.UIAbilityContext, token: number,
    songs: Song[]): Promise<SongFileRow[] | undefined> {
    const rows: SongFileRow[] = [];
    for (const song of songs) {
      if (token !== this.songFilePushToken) {
        return undefined;
      }
      const songKey: string = SongKey.of(song);
      if (songKey.length === 0 || song.cloudOnly) {
        continue;
      }
      if (!this.cache.isOwnedAudioPath(song.filePath)) {
        await SongSourceService.ensureAccess(song);
      }
      this.host.setCloudAudioUploadingSongId(song.id);
      const file: CloudAudioFile | undefined = await this.cache.prepareCloudAudioFile(context, song);
      if (file === undefined) {
        continue;
      }
      const row: SongFileRow = new SongFileRow();
      row.songKey = songKey;
      row.fileName = file.fileName;
      row.sizeBytes = file.sizeBytes;
      row.updatedAt = file.updatedAt;
      row.cloudPath = `${CLOUD_AUDIO_PATH_PREFIX}${file.fileName}`;
      rows.push(row);
    }
    this.host.markCloudUploading(rows);
    return rows;
  }

  /** 上传回滚时清理本次预准备的封面云文件，避免无行引用的本地残留。 */
  private removePreparedCoverFiles(context: common.UIAbilityContext,
    rows: CoverFileRow[]): void {
    for (let i = 0; i < rows.length; i++) {
      this.cache.removeCloudFile(context, rows[i].cloudPath);
    }
  }

  private async performCloudDownload(song: Song): Promise<CloudDownloadOutcome> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || song.cloudPath.length === 0) {
      this.host.showToast(I18n.t('cloud_song_download_failed'), TOAST_ERROR_MS);
      return CloudDownloadOutcome.FAILED;
    }
    const requiredBytes: number = Math.max(0, song.size) + STORAGE_SAFETY_BYTES;
    const freeBytes: number = await StorageSpace.freeBytes();
    if (freeBytes >= 0 && freeBytes < requiredBytes) {
      Logger.warn('CloudAudio',
        `insufficient local storage: free=${freeBytes} required=${requiredBytes}`);
      return CloudDownloadOutcome.LOCAL_STORAGE_FULL;
    }
    const downloading: string[] = this.host.getCloudAudioDownloadingIds();
    downloading.push(song.id);
    this.host.setCloudAudioDownloadingIds(downloading);
    this.host.showToast(I18n.t('cloud_song_downloading'), TOAST_DEFAULT_MS);
    try {
      cloudFileSyncService.start().catch((err: BusinessError) => {
        noteFailure('CloudAudio', 'startCloudFileSync before download', err);
      });
      const row: SongFileRow = new SongFileRow();
      row.songKey = SongKey.of(song);
      row.cloudPath = song.cloudPath;
      row.fileName = song.cloudPath.substring(song.cloudPath.lastIndexOf('/') + 1);
      row.sizeBytes = song.size;
      row.updatedAt = song.modifiedAt;
      let audioPath: string = '';
      for (let attempt = 0; attempt < DOWNLOAD_RETRY_ATTEMPTS; attempt++) {
        const restored: CloudAudioRestoreResult =
          await this.cache.restoreCloudAudio(context, song.id, row);
        if (restored.path.length > 0) {
          audioPath = restored.path;
          break;
        }
        if (restored.storageFull) {
          Logger.warn('CloudAudio',
            `local storage full while copying cloud song: ${song.cloudPath}`);
          return CloudDownloadOutcome.LOCAL_STORAGE_FULL;
        }
        if ((attempt + 1) % STORAGE_RECHECK_EVERY_ATTEMPTS === 0) {
          const remainingBytes: number = await StorageSpace.freeBytes();
          if (remainingBytes >= 0 && remainingBytes < requiredBytes) {
            Logger.warn('CloudAudio',
              `insufficient local storage during download: free=${remainingBytes} required=${requiredBytes}`);
            return CloudDownloadOutcome.LOCAL_STORAGE_FULL;
          }
        }
        if (attempt % 10 === 9) {
          cloudFileSyncService.start().catch((err: BusinessError) => {
            noteFailure('CloudAudio', 'startCloudFileSync download retry', err);
          });
        }
        await delay(1000);
      }
      if (audioPath.length === 0) {
        Logger.warn('CloudAudio', `download cloud song timed out: ${song.cloudPath}`);
        this.host.showToast(I18n.t('cloud_song_download_failed'), TOAST_ERROR_MS);
        return CloudDownloadOutcome.FAILED;
      }
      song.filePath = audioPath;
      song.cloudOnly = false;
      if (song.trackNo <= 0) {
        const trackNo: number = await LoudnessTagService.readTrackNumber(audioPath);
        if (trackNo > 0) {
          song.trackNo = trackNo;
        }
      }
      this.cache.saveSongs(this.host.getSongs());
      this.host.rebuildSongIndex();
      this.host.bumpLibraryVersion();
      return CloudDownloadOutcome.OK;
    } finally {
      const remaining: string[] = this.host.getCloudAudioDownloadingIds()
        .filter((id: string) => id !== song.id);
      this.host.setCloudAudioDownloadingIds(remaining);
    }
  }
}
