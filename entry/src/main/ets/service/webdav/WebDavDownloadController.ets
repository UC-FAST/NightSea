import { common } from '@kit.AbilityKit';
import { Logger } from '../../common/Logger';
import { I18n } from '../../common/I18n';
import { TOAST_DEFAULT_MS } from '../../common/Timing';
import { WebDavConnection, WebDavEntry } from '../../model/WebDavConnection';
import { ImportController } from '../../viewmodel/controllers/ImportController';
import { backgroundTaskCoordinator } from '../BackgroundTaskCoordinator';
import { nasTransferNotificationService } from '../NasTransferNotificationService';
import {
  NasTransferKind,
  NasTransferResult,
  resolveNasDownloadResult
} from '../NasTransferRules';
import { WebDavClient } from './WebDavClient';
import { WebDavDownloadQueue } from './WebDavDownloadQueue';
import {
  WebDavDownloadRequest,
  WebDavDownloadResult,
  WebDavDownloadService
} from './WebDavDownloadService';
import { WebDavImportCore, WebDavImportHost, WebDavImportPhase, WebDavImportUiState } from './WebDavImportCore';
import { buildExistingDownloadKeys } from './WebDavImportRules';

const PROGRESS_UI_INTERVAL_MS: number = 200;
const COMPLETED_CHECK_MS: number = 1200;

/** WebDAV 下载/导入队列：批次下载、排队、取消、临时文件与后台任务、完成标记。 */
export class WebDavDownloadController {
  private readonly core: WebDavImportCore;
  private readonly ui: WebDavImportUiState;
  private readonly host: WebDavImportHost;
  private readonly importer: ImportController;
  private readonly tempDirName: string;
  private readonly downloader: WebDavDownloadService = new WebDavDownloadService();
  private readonly downloadQueue: WebDavDownloadQueue = new WebDavDownloadQueue();
  private tempFiles: string[] = [];
  private backgroundHeld: boolean = false;
  private queueDraining: boolean = false;
  private lastUiProgressAt: number = 0;
  private completedTimers: Map<string, number> = new Map<string, number>();

  constructor(core: WebDavImportCore, importer: ImportController, tempDirName: string) {
    this.core = core;
    this.ui = core.ui;
    this.host = core.host;
    this.importer = importer;
    this.tempDirName = tempDirName;
  }

  /** 只中止当前下载，不关闭浏览连接；用于面板内的「取消下载」。 */
  cancelDownload(): void {
    if (this.ui.phase === WebDavImportPhase.DOWNLOADING) {
      this.core.cancelled = true;
      this.core.cancelCurrentOnly = true;
    }
  }

  async downloadAndImport(entries: WebDavEntry[]): Promise<void> {
    if (this.ui.phase !== WebDavImportPhase.IDLE) {
      return;
    }
    if (this.host.isImporting() || this.host.isFolderSyncing()) {
      this.host.showToast(I18n.t('import_in_progress'), TOAST_DEFAULT_MS);
      return;
    }
    const connection: WebDavConnection | undefined = this.core.activeConnection;
    const client: WebDavClient | undefined = this.core.activeClient;
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (connection === undefined || client === undefined || context === undefined) {
      return;
    }
    const selected: WebDavEntry[] = entries;
    if (selected.length === 0) {
      return;
    }
    const session: number = this.core.session;
    this.core.cancelled = false;
    this.core.cancelCurrentOnly = false;
    this.ui.phase = WebDavImportPhase.DOWNLOADING;
    this.core.clearError();
    this.ui.progressBytes = 0;
    this.ui.progressBytesTotal = 0;
    this.lastUiProgressAt = 0;
    this.ui.currentEntryPath = '';
    this.ui.importingPaths = [];
    void this.host.ensureNotificationPermission();
    const notificationTotal: number = Math.max(1, selected.length);
    const notificationSession: number =
      nasTransferNotificationService.start(NasTransferKind.DOWNLOAD, notificationTotal);
    let notificationCompleted: number = 0;
    let notificationClosed: boolean = false;
    try {
      await backgroundTaskCoordinator.retainOnDemandTransfer();
      this.backgroundHeld = true;
    } catch (err) {
      Logger.warn('WebDav', `background task setup skipped: ${(err as Error).message}`);
    }

    const existingKeys: Set<string> =
      buildExistingDownloadKeys(this.host.getSongs(), this.ui.connections, this.core.retiredConnections);
    const request: WebDavDownloadRequest = new WebDavDownloadRequest();
    request.connection = connection;
    request.client = client;
    request.entries = selected;
    request.existingKeys = existingKeys;
    request.tempDir = this.tempDir(context);
    request.isCancelled = (): boolean => this.core.isCancelled(session);
    request.onEntryReset = (): void => {
      this.ui.currentEntryPath = '';
      this.ui.progressBytes = 0;
      this.ui.progressBytesTotal = 0;
      this.lastUiProgressAt = 0;
    };
    request.onEntryStart = (entry: WebDavEntry): void => {
      this.ui.currentEntryPath = entry.path;
      this.ui.progressBytes = 0;
      this.ui.progressBytesTotal = entry.size;
      this.lastUiProgressAt = 0;
    };
    request.onProgress = (entry: WebDavEntry, received: number, total: number): void => {
      if (this.core.session !== session) {
        return;
      }
      const now: number = Date.now();
      if (received >= total || now - this.lastUiProgressAt >= PROGRESS_UI_INTERVAL_MS) {
        this.lastUiProgressAt = now;
        this.ui.progressBytes = received;
        this.ui.progressBytesTotal = total > 0 ? total : entry.size;
      }
    };
    request.onTempFile = (path: string): void => {
      this.tempFiles.push(path);
    };
    request.onEntryDone = (_entry: WebDavEntry, _succeeded: boolean): void => {
      notificationCompleted++;
      nasTransferNotificationService.update(NasTransferKind.DOWNLOAD, notificationSession,
        Math.min(notificationCompleted, notificationTotal), notificationTotal);
    };

    try {
      const result: WebDavDownloadResult = await this.downloader.download(request);
      if (result.lastError !== undefined) {
        this.core.handleError(result.lastError, this.ui.activeConnectionName);
      }
      if (this.core.isCancelled(session)) {
        let handoffImport: boolean = false;
        if (this.core.cancelCurrentOnly) {
          if (result.cancelledAt >= 0 && result.cancelledAt + 1 < selected.length) {
            this.prependQueuedEntries(selected.slice(result.cancelledAt + 1));
          }
          if (result.sources.length > 0) {
            handoffImport = true;
            nasTransferNotificationService.cancel(NasTransferKind.DOWNLOAD, notificationSession);
            notificationClosed = true;
            this.ui.phase = WebDavImportPhase.IMPORTING;
            this.ui.importingPaths = result.downloadedPaths;
            this.core.importInFlight = true;
            const partialStarted: boolean = await this.importer.importSources(result.sources, false);
            if (partialStarted) {
              this.markCompleted(result.downloadedPaths);
            }
          }
        }
        if (!handoffImport) {
          nasTransferNotificationService.finish(NasTransferKind.DOWNLOAD, notificationSession,
            NasTransferResult.CANCELLED);
          notificationClosed = true;
        }
        return;
      }
      if (result.sources.length === 0) {
        if (result.skipped > 0) {
          this.host.showToast(I18n.t('webdav_import_skipped', result.skipped), TOAST_DEFAULT_MS);
        } else if (result.failed > 0) {
          this.host.showToast(I18n.t('webdav_import_failed'), TOAST_DEFAULT_MS);
        }
        nasTransferNotificationService.finish(NasTransferKind.DOWNLOAD, notificationSession,
          resolveNasDownloadResult(0, result.failed, false));
        notificationClosed = true;
        return;
      }
      this.ui.phase = WebDavImportPhase.IMPORTING;
      this.ui.importingPaths = result.downloadedPaths;
      this.core.importInFlight = true;
      nasTransferNotificationService.cancel(NasTransferKind.DOWNLOAD, notificationSession);
      notificationClosed = true;
      const started: boolean = await this.importer.importSources(result.sources, false);
      if (started) {
        this.markCompleted(result.downloadedPaths);
      } else {
        this.host.showToast(I18n.t('import_in_progress'), TOAST_DEFAULT_MS);
      }
      if (result.failed > 0) {
        this.host.showToast(I18n.t('webdav_download_partial', result.failed), TOAST_DEFAULT_MS);
      }
      if (result.skipped > 0) {
        this.host.showToast(I18n.t('webdav_import_skipped', result.skipped), TOAST_DEFAULT_MS);
      }
    } finally {
      if (!notificationClosed) {
        nasTransferNotificationService.cancel(NasTransferKind.DOWNLOAD, notificationSession);
      }
      await this.releaseBackground();
      if (this.core.importInFlight) {
        this.deleteTempFiles();
        this.core.importInFlight = false;
      }
      this.core.cancelCurrentOnly = false;
      if (this.core.session === session || this.ui.phase === WebDavImportPhase.IMPORTING) {
        this.ui.phase = WebDavImportPhase.IDLE;
        this.ui.currentEntryPath = '';
        this.ui.importingPaths = [];
      }
    }
  }

  async downloadEntries(entries: WebDavEntry[]): Promise<void> {
    const files: WebDavEntry[] = [];
    for (let i = 0; i < entries.length; i++) {
      if (!entries[i].isDirectory) {
        files.push(entries[i]);
      }
    }
    if (files.length === 0) {
      return;
    }
    if (this.queueDraining || this.ui.phase !== WebDavImportPhase.IDLE) {
      this.enqueueDownloads(files);
      return;
    }
    await this.runDownloadQueue(files);
  }

  private enqueueDownloads(entries: WebDavEntry[]): void {
    const added: number = this.downloadQueue.enqueue(entries);
    this.ui.queuedPaths = this.downloadQueue.paths();
    if (added > 0) {
      this.host.showToast(I18n.t('webdav_download_queued'), TOAST_DEFAULT_MS);
    }
  }

  /** 当前下载被取消时，把同一批次未开始的条目插回队列最前面。 */
  private prependQueuedEntries(entries: WebDavEntry[]): void {
    this.downloadQueue.prepend(entries);
    this.ui.queuedPaths = this.downloadQueue.paths();
  }

  private takeQueuedEntries(): WebDavEntry[] {
    const batch: WebDavEntry[] = this.downloadQueue.take();
    this.ui.queuedPaths = this.downloadQueue.paths();
    return batch;
  }

  clearDownloadQueue(): void {
    this.downloadQueue.clear();
    this.ui.queuedPaths = [];
  }

  private async runDownloadQueue(initial: WebDavEntry[]): Promise<void> {
    this.queueDraining = true;
    let batch: WebDavEntry[] = initial;
    try {
      while (batch.length > 0) {
        await this.downloadAndImport(batch);
        batch = this.takeQueuedEntries();
      }
    } finally {
      this.queueDraining = false;
      this.clearDownloadQueue();
    }
  }

  /** 打开面板时清理上次残留的临时目录。 */
  cleanupStale(context: common.UIAbilityContext): void {
    this.downloader.cleanupStale(this.tempDir(context));
  }

  private tempDir(context: common.UIAbilityContext): string {
    return `${context.cacheDir}/${this.tempDirName}`;
  }

  deleteTempFiles(): void {
    this.downloader.deleteFiles(this.tempFiles);
    this.tempFiles = [];
  }

  async releaseBackground(): Promise<void> {
    if (!this.backgroundHeld) {
      return;
    }
    this.backgroundHeld = false;
    try {
      await backgroundTaskCoordinator.releaseOnDemandTransfer();
    } catch (err) {
      Logger.warn('WebDav', `release background failed: ${(err as Error).message}`);
    }
  }

  private markCompleted(paths: string[]): void {
    if (paths.length === 0) {
      return;
    }
    const next: string[] = this.ui.completedPaths.slice();
    let changed: boolean = false;
    for (let i = 0; i < paths.length; i++) {
      const path: string = paths[i];
      if (path.length === 0) {
        continue;
      }
      const existing: number | undefined = this.completedTimers.get(path);
      if (existing !== undefined) {
        clearTimeout(existing);
      }
      if (next.indexOf(path) < 0) {
        next.push(path);
        changed = true;
      }
      const timer: number = setTimeout(() => {
        this.completedTimers.delete(path);
        const index: number = this.ui.completedPaths.indexOf(path);
        if (index >= 0) {
          const remaining: string[] = this.ui.completedPaths.slice();
          remaining.splice(index, 1);
          this.ui.completedPaths = remaining;
        }
      }, COMPLETED_CHECK_MS);
      this.completedTimers.set(path, timer);
    }
    if (changed) {
      this.ui.completedPaths = next;
    }
  }
}
