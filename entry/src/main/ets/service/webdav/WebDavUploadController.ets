import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { I18n } from '../../common/I18n';
import { Logger } from '../../common/Logger';
import { TOAST_DEFAULT_MS } from '../../common/Timing';
import { normalizeRemotePath, remoteParentPath } from '../../common/WebDavPath';
import { WebDavBrowserItem } from '../../model/WebDavBrowserItem';
import {
  WebDavConnection,
  WebDavEntry,
  WebDavError,
  WebDavErrorKind
} from '../../model/WebDavConnection';
import { Song } from '../../model/Song';
import { nasUploadProgressState } from '../../viewmodel/NasUploadProgressState';
import { backgroundTaskCoordinator } from '../BackgroundTaskCoordinator';
import { nasTransferNotificationService } from '../NasTransferNotificationService';
import {
  NasTransferKind,
  nasUploadCompletedCount,
  resolveNasUploadResult
} from '../NasTransferRules';
import { WebDavClient } from './WebDavClient';
import { WebDavConnectionRepository, WebDavConnectionSaveResult } from './WebDavConnectionRepository';
import {
  webDavConnectionContextName,
  webDavErrorKindForCode,
  webDavErrorToastMessage
} from './WebDavErrorMapping';
import { WebDavUploadRequest, WebDavUploadResult, WebDavUploadService } from './WebDavUploadService';
import { cloneWebDavConnection } from './WebDavImportRules';
import { WebDavAuthPromptController } from './WebDavAuthPromptController';
import {
  filterWebDavUploadConnections,
  isNasUploadableSong,
  isValidWebDavFolderName,
  joinWebDavRemotePath,
  remainingUploadSongs,
  uploadExistingNames
} from './WebDavUploadRules';

const PROGRESS_UI_INTERVAL_MS: number = 200;

export enum WebDavUploadView {
  CONNECTIONS = 0,
  BROWSE = 1
}

export enum WebDavUploadPhase {
  IDLE = 0,
  CONNECTING = 1,
  LISTING = 2,
  UPLOADING = 3
}

enum WebDavUploadAuthRetry {
  NONE = 0,
  SELECT_CONNECTION = 1,
  LOAD_PATH = 2,
  CREATE_FOLDER = 3,
  UPLOAD_RESUME = 4,
  PREFLIGHT_CONNECTION = 5
}

export interface WebDavUploadHost {
  getContext: () => common.UIAbilityContext | undefined;
  ensureNotificationPermission: () => Promise<boolean>;
  showToast: (message: string, durationMs?: number) => void;
  getSongs: () => Song[];
  onUploadFinished: (connectionId: string, remotePath: string, succeeded: number,
    failed: number, cancelled: boolean) => void;
  dismissUploadPanel: () => void;
  showUploadPanel: (songIds: Song[], connectionId: string) => void;
}

function toBrowserItems(entries: WebDavEntry[]): WebDavBrowserItem[] {
  const items: WebDavBrowserItem[] = [];
  for (let i = 0; i < entries.length; i++) {
    items.push(new WebDavBrowserItem(entries[i]));
  }
  return items;
}

/**
 * 上传到 NAS 的弹层状态机：连接选择、目录浏览、新建文件夹、顺序上传、进度与取消。
 * 通过 session/connectToken 丢弃面板关闭或切换后的迟到结果；密码只在内存中使用。
 */
@ObservedV2
export class WebDavUploadController implements WebDavAuthPromptController {
  @Trace view: WebDavUploadView = WebDavUploadView.CONNECTIONS;
  @Trace phase: WebDavUploadPhase = WebDavUploadPhase.IDLE;
  @Trace connections: WebDavConnection[] = [];
  @Trace activeConnectionId: string = '';
  @Trace activeConnectionName: string = '';
  @Trace currentPath: string = '/';
  @Trace entries: WebDavBrowserItem[] = [];
  @Trace folderInputVisible: boolean = false;
  @Trace folderInputName: string = '';
  @Trace folderInputError: string = '';
  @Trace totalCount: number = 0;
  @Trace authPromptVisible: boolean = false;
  @Trace authPromptConnectionName: string = '';
  @Trace authPromptHost: string = '';
  @Trace authPromptUsername: string = '';
  @Trace authPromptError: string = '';
  @Trace authPromptBusy: boolean = false;
  @Trace authPromptEditing: boolean = false;

  private readonly host: WebDavUploadHost;
  private readonly repository: WebDavConnectionRepository = new WebDavConnectionRepository();
  private readonly uploadService: WebDavUploadService = new WebDavUploadService();
  private client: WebDavClient | undefined = undefined;
  private songs: Song[] = [];
  private session: number = 0;
  private connectToken: number = 0;
  private cancelRequested: boolean = false;
  private uploadInFlight: boolean = false;
  private panelAttached: boolean = false;
  private backgroundHeld: boolean = false;
  private lastProgressAt: number = 0;
  private authPromptConnection: WebDavConnection | undefined = undefined;
  private authRetryAction: WebDavUploadAuthRetry = WebDavUploadAuthRetry.NONE;
  private authRetryPath: string = '';
  private authRetryFolderName: string = '';
  private resumeSongs: Song[] = [];
  private resumeSucceeded: number = 0;
  private resumeFailed: number = 0;
  private resumeDestinationPath: string = '/';
  private resumeConnectionId: string = '';
  private resumeUploadedPaths: string[] = [];
  private pendingPanelSongIds: Song[] = [];
  private pendingPanelConnectionId: string = '';

  constructor(host: WebDavUploadHost) {
    this.host = host;
  }

  open(songIds: string[]): void {
    if (this.isUploading()) {
      return;
    }
    nasTransferNotificationService.cancel(NasTransferKind.UPLOAD);
    this.panelAttached = true;
    this.session++;
    this.connectToken++;
    this.closeClient();
    this.cancelRequested = false;
    this.uploadInFlight = false;
    this.releaseBackgroundQuietly();
    this.folderInputVisible = false;
    this.folderInputName = '';
    this.folderInputError = '';
    this.activeConnectionId = '';
    this.activeConnectionName = '';
    this.currentPath = '/';
    this.entries = [];
    this.view = WebDavUploadView.CONNECTIONS;
    this.phase = WebDavUploadPhase.IDLE;
    this.resetAuthPromptState();
    this.clearResumeState();
    nasUploadProgressState.clear();

    const context: common.UIAbilityContext | undefined = this.host.getContext();
    this.connections = filterWebDavUploadConnections(
      context !== undefined ? this.repository.load(context) : []);
    const wanted: Set<string> = new Set<string>();
    for (let i = 0; i < songIds.length; i++) {
      wanted.add(songIds[i]);
    }
    const allSongs: Song[] = this.host.getSongs();
    const selected: Song[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < allSongs.length; i++) {
      const song: Song = allSongs[i];
      if (!wanted.has(song.id) || seen.has(song.id) || !isNasUploadableSong(song)) {
        continue;
      }
      seen.add(song.id);
      selected.push(song);
    }
    this.songs = selected;
    this.totalCount = selected.length;
    if (selected.length === 0) {
      this.host.showToast(I18n.t('nas_upload_no_local'), TOAST_DEFAULT_MS);
    }
  }

  isUploading(): boolean {
    return this.uploadInFlight || this.phase === WebDavUploadPhase.UPLOADING;
  }

  private closeClient(): void {
    if (this.client !== undefined) {
      this.client.close();
      this.client = undefined;
    }
  }

  private closeClientIf(client: WebDavClient): void {
    if (this.client === client) {
      this.closeClient();
      return;
    }
    client.close();
  }

  private releaseBackgroundQuietly(): void {
    if (!this.backgroundHeld) {
      return;
    }
    this.backgroundHeld = false;
    backgroundTaskCoordinator.releaseOnDemandTransfer().catch((err: BusinessError) => {
      Logger.warn('WebDav', `release upload background failed: ${err.message}`);
    });
  }

  private errorKindOf(err: Object): WebDavErrorKind {
    if (err instanceof WebDavError) {
      return err.kind;
    }
    const error: BusinessError = err as BusinessError;
    return webDavErrorKindForCode(error.code);
  }

  private isAuthError(err: Object): boolean {
    return this.errorKindOf(err) === WebDavErrorKind.AUTH;
  }

  private errorDetailOf(err: Object): string {
    if (err instanceof WebDavError) {
      return err.detail;
    }
    const error: BusinessError = err as BusinessError;
    return error.message;
  }

  private showErrorToast(err: Object, connectionName: string): void {
    const kind: WebDavErrorKind = this.errorKindOf(err);
    if (kind === WebDavErrorKind.CANCELLED) {
      return;
    }
    const contextName: string = connectionName.trim().length > 0
      ? connectionName : this.activeConnectionName;
    this.host.showToast(
      webDavErrorToastMessage(kind, contextName, this.errorDetailOf(err)),
      TOAST_DEFAULT_MS);
  }

  private findConnection(connectionId: string): WebDavConnection | undefined {
    for (let i = 0; i < this.connections.length; i++) {
      if (this.connections[i].id === connectionId) {
        return this.connections[i];
      }
    }
    return undefined;
  }

  private showAuthPrompt(connection: WebDavConnection, action: WebDavUploadAuthRetry,
    path: string = '', folderName: string = ''): void {
    const cloned: WebDavConnection = cloneWebDavConnection(connection);
    this.authPromptConnection = cloned;
    this.authRetryAction = action;
    this.authRetryPath = path;
    this.authRetryFolderName = folderName;
    this.authPromptConnectionName = cloned.name;
    this.authPromptHost = cloned.host;
    this.authPromptUsername = cloned.username;
    this.authPromptError = '';
    this.authPromptBusy = false;
    this.authPromptEditing = false;
    this.authPromptVisible = true;
    this.host.dismissUploadPanel();
  }

  private resetAuthPromptState(): void {
    this.authPromptVisible = false;
    this.authPromptConnection = undefined;
    this.authRetryAction = WebDavUploadAuthRetry.NONE;
    this.authRetryPath = '';
    this.authRetryFolderName = '';
    this.authPromptConnectionName = '';
    this.authPromptHost = '';
    this.authPromptUsername = '';
    this.authPromptError = '';
    this.authPromptBusy = false;
    this.authPromptEditing = false;
    this.pendingPanelSongIds = [];
    this.pendingPanelConnectionId = '';
  }

  /** 打开上传半模态前的目标连接预检：AUTH 只弹登录框，不打开面板。 */
  async preflightTarget(songIds: Song[], connectionId: string): Promise<boolean> {
    if (connectionId.length === 0) {
      return true;
    }
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return true;
    }
    this.connections = filterWebDavUploadConnections(this.repository.load(context));
    const connection: WebDavConnection | undefined = this.findConnection(connectionId);
    if (connection === undefined) {
      return true;
    }
    const password: string = await this.repository.passwordFor(connection.id);
    const client: WebDavClient = new WebDavClient(connection, password);
    try {
      await client.connect();
      return true;
    } catch (err) {
      if (this.isAuthError(err)) {
        this.pendingPanelSongIds = songIds.slice();
        this.pendingPanelConnectionId = connectionId;
        this.showAuthPrompt(connection, WebDavUploadAuthRetry.PREFLIGHT_CONNECTION);
        return false;
      }
      return true;
    } finally {
      client.close();
    }
  }

  private clearResumeState(): void {
    this.resumeSongs = [];
    this.resumeSucceeded = 0;
    this.resumeFailed = 0;
    this.resumeDestinationPath = '/';
    this.resumeConnectionId = '';
    this.resumeUploadedPaths = [];
  }

  private clearDetachedSession(): void {
    if (this.panelAttached) {
      return;
    }
    this.closeClient();
    this.songs = [];
    this.entries = [];
    this.activeConnectionId = '';
    this.activeConnectionName = '';
    this.currentPath = '/';
    this.view = WebDavUploadView.CONNECTIONS;
    this.totalCount = 0;
  }

  async selectConnection(connection: WebDavConnection): Promise<void> {
    if (this.view !== WebDavUploadView.CONNECTIONS || this.phase !== WebDavUploadPhase.IDLE) {
      return;
    }
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return;
    }
    const session: number = this.session;
    const token: number = ++this.connectToken;
    this.closeClient();
    this.phase = WebDavUploadPhase.CONNECTING;
    try {
      const password: string = await this.repository.passwordFor(connection.id);
      if (session !== this.session || token !== this.connectToken) {
        return;
      }
      const client: WebDavClient = new WebDavClient(connection, password);
      this.client = client;
      await client.connect();
      if (session !== this.session || token !== this.connectToken) {
        this.closeClientIf(client);
        return;
      }
      const list: WebDavEntry[] = await client.list('/');
      if (session !== this.session || token !== this.connectToken) {
        this.closeClientIf(client);
        return;
      }
      this.activeConnectionId = connection.id;
      this.activeConnectionName = connection.name;
      this.currentPath = '/';
      this.entries = toBrowserItems(list);
      this.folderInputVisible = false;
      this.folderInputName = '';
      this.folderInputError = '';
      this.view = WebDavUploadView.BROWSE;
      this.phase = WebDavUploadPhase.IDLE;
    } catch (err) {
      if (session !== this.session || token !== this.connectToken) {
        return;
      }
      this.closeClient();
      this.phase = WebDavUploadPhase.IDLE;
      if (this.isAuthError(err)) {
        this.showAuthPrompt(connection, WebDavUploadAuthRetry.SELECT_CONNECTION);
        return;
      }
      this.showErrorToast(err, webDavConnectionContextName(connection.name, connection.host));
    }
  }

  private async loadPath(path: string): Promise<boolean> {
    const client: WebDavClient | undefined = this.client;
    if (client === undefined) {
      return false;
    }
    const session: number = this.session;
    const token: number = ++this.connectToken;
    const normalized: string = normalizeRemotePath(path);
    this.phase = WebDavUploadPhase.LISTING;
    try {
      const list: WebDavEntry[] = await client.list(normalized);
      if (session !== this.session || token !== this.connectToken) {
        return false;
      }
      this.entries = toBrowserItems(list);
      this.currentPath = normalized;
      this.phase = WebDavUploadPhase.IDLE;
      return true;
    } catch (err) {
      if (session !== this.session || token !== this.connectToken) {
        return false;
      }
      this.phase = WebDavUploadPhase.IDLE;
      if (this.isAuthError(err)) {
        const connection: WebDavConnection | undefined = this.findConnection(this.activeConnectionId);
        if (connection !== undefined) {
          this.closeClient();
          this.showAuthPrompt(connection, WebDavUploadAuthRetry.LOAD_PATH, normalized);
          return false;
        }
      }
      this.showErrorToast(err, this.activeConnectionName);
      return false;
    }
  }

  enterFolder(entry: WebDavEntry): void {
    if (this.view !== WebDavUploadView.BROWSE || this.phase !== WebDavUploadPhase.IDLE ||
      !entry.isDirectory) {
      return;
    }
    this.folderInputVisible = false;
    this.folderInputName = '';
    this.folderInputError = '';
    void this.loadPath(entry.path);
  }

  directories(): WebDavBrowserItem[] {
    const result: WebDavBrowserItem[] = [];
    for (let i = 0; i < this.entries.length; i++) {
      if (this.entries[i].entry.isDirectory) {
        result.push(this.entries[i]);
      }
    }
    result.sort((left: WebDavBrowserItem, right: WebDavBrowserItem): number =>
      left.entry.name.localeCompare(right.entry.name, 'zh-Hans-CN'));
    return result;
  }

  openNewFolderInput(): void {
    if (this.view !== WebDavUploadView.BROWSE || this.phase !== WebDavUploadPhase.IDLE) {
      return;
    }
    this.folderInputVisible = true;
    this.folderInputName = '';
    this.folderInputError = '';
  }

  cancelNewFolderInput(): void {
    this.folderInputVisible = false;
    this.folderInputName = '';
    this.folderInputError = '';
  }

  setFolderInputName(value: string): void {
    this.folderInputName = value;
    if (this.folderInputError.length > 0) {
      this.folderInputError = '';
    }
  }

  async confirmNewFolder(): Promise<void> {
    if (this.view !== WebDavUploadView.BROWSE || this.phase !== WebDavUploadPhase.IDLE) {
      return;
    }
    const client: WebDavClient | undefined = this.client;
    if (client === undefined) {
      return;
    }
    const name: string = this.folderInputName.trim();
    if (!isValidWebDavFolderName(name)) {
      this.folderInputError = I18n.t('nas_upload_folder_invalid');
      return;
    }
    const session: number = this.session;
    const token: number = ++this.connectToken;
    const targetPath: string = joinWebDavRemotePath(this.currentPath, name);
    this.folderInputError = '';
    this.phase = WebDavUploadPhase.LISTING;
    try {
      const created: boolean = await client.createDirectory(targetPath);
      if (session !== this.session || token !== this.connectToken) {
        return;
      }
      if (!created) {
        this.phase = WebDavUploadPhase.IDLE;
        this.folderInputError = I18n.t('nas_upload_folder_exists');
        return;
      }
      this.folderInputVisible = false;
      this.folderInputName = '';
      this.phase = WebDavUploadPhase.IDLE;
      await this.loadPath(this.currentPath);
    } catch (err) {
      if (session !== this.session || token !== this.connectToken) {
        return;
      }
      this.phase = WebDavUploadPhase.IDLE;
      if (this.isAuthError(err)) {
        const connection: WebDavConnection | undefined = this.findConnection(this.activeConnectionId);
        if (connection !== undefined) {
          this.closeClient();
          this.showAuthPrompt(connection, WebDavUploadAuthRetry.CREATE_FOLDER, this.currentPath, name);
          return;
        }
      }
      this.showErrorToast(err, this.activeConnectionName);
    }
  }

  private backToConnections(): void {
    this.connectToken++;
    this.closeClient();
    this.activeConnectionId = '';
    this.activeConnectionName = '';
    this.currentPath = '/';
    this.entries = [];
    this.folderInputVisible = false;
    this.folderInputName = '';
    this.folderInputError = '';
    this.view = WebDavUploadView.CONNECTIONS;
    this.phase = WebDavUploadPhase.IDLE;
  }

  /** 返回：目录内回上级；单连接根目录直接交由弹层关闭；多连接根目录回连接列表；其他阶段交由弹层关闭。 */
  handleBack(): boolean {
    if (this.phase !== WebDavUploadPhase.IDLE) {
      return false;
    }
    if (this.view !== WebDavUploadView.BROWSE) {
      return false;
    }
    if (this.currentPath !== '/') {
      const parent: string = remoteParentPath(this.currentPath);
      if (parent !== this.currentPath) {
        void this.loadPath(parent);
        return true;
      }
    }
    if (this.connections.length === 1) {
      return false;
    }
    this.backToConnections();
    return true;
  }

  canUpload(): boolean {
    return this.view === WebDavUploadView.BROWSE && this.phase === WebDavUploadPhase.IDLE &&
      this.totalCount > 0;
  }

  async startUpload(): Promise<void> {
    if (!this.canUpload() || this.uploadInFlight) {
      return;
    }
    const client: WebDavClient | undefined = this.client;
    if (client === undefined) {
      return;
    }
    this.resetAuthPromptState();
    this.clearResumeState();
    this.resumeConnectionId = this.activeConnectionId;
    this.resumeDestinationPath = this.currentPath;
    void this.host.ensureNotificationPermission();
    await this.runUploadBatch(this.songs, 0, 0);
  }

  private uploadExistingNamesForBatch(): Set<string> {
    const entryNames: string[] = [];
    for (let i = 0; i < this.entries.length; i++) {
      entryNames.push(this.entries[i].entry.name);
    }
    return uploadExistingNames(entryNames, this.resumeUploadedPaths);
  }

  private async runUploadBatch(batchSongs: Song[], carriedSucceeded: number,
    carriedFailed: number): Promise<void> {
    const client: WebDavClient | undefined = this.client;
    if (client === undefined || batchSongs.length === 0) {
      return;
    }
    const session: number = this.session;
    const connectionId: string = this.activeConnectionId;
    const destinationPath: string = this.currentPath;
    this.uploadInFlight = true;
    this.phase = WebDavUploadPhase.UPLOADING;
    this.cancelRequested = false;
    this.lastProgressAt = 0;
    const batchIds: string[] = [];
    for (let i = 0; i < batchSongs.length; i++) {
      batchIds.push(batchSongs[i].id);
    }
    nasUploadProgressState.beginBatch(batchIds);
    const existingNames: Set<string> = this.uploadExistingNamesForBatch();
    let backgroundRetained: boolean = false;
    try {
      await backgroundTaskCoordinator.retainOnDemandTransfer();
      backgroundRetained = true;
    } catch (err) {
      Logger.warn('WebDav', `upload background task skipped: ${(err as Error).message}`);
    }
    if (session !== this.session) {
      if (backgroundRetained) {
        backgroundTaskCoordinator.releaseOnDemandTransfer().catch((err: BusinessError) => {
          Logger.warn('WebDav', `release stale upload background failed: ${err.message}`);
        });
      }
      return;
    }
    this.backgroundHeld = backgroundRetained;
    const notificationTotal: number = Math.max(1, this.totalCount);
    const notificationSession: number =
      nasTransferNotificationService.start(NasTransferKind.UPLOAD, notificationTotal);
    let batchDone: number = 0;
    const request: WebDavUploadRequest = new WebDavUploadRequest();
    request.client = client;
    request.songs = batchSongs;
    request.destinationPath = destinationPath;
    request.existingNames = existingNames;
    request.isCancelled = (): boolean => this.cancelRequested || session !== this.session;
    request.onEntryStart = (song: Song, _index: number, _total: number): void => {
      if (session !== this.session) {
        return;
      }
      nasUploadProgressState.startSong(song.id);
      this.lastProgressAt = 0;
    };
    request.onProgress = (sent: number, totalBytes: number): void => {
      if (session !== this.session) {
        return;
      }
      const now: number = Date.now();
      if (sent >= totalBytes || now - this.lastProgressAt >= PROGRESS_UI_INTERVAL_MS) {
        this.lastProgressAt = now;
        const ratio: number = totalBytes > 0 ? sent / totalBytes : (sent > 0 ? 1 : 0);
        nasUploadProgressState.updateProgress(ratio);
      }
    };
    request.onEntryDone = (song: Song, succeeded: boolean): void => {
      if (session !== this.session) {
        return;
      }
      nasUploadProgressState.finishSong(song.id, succeeded);
      batchDone++;
      nasTransferNotificationService.update(NasTransferKind.UPLOAD, notificationSession,
        nasUploadCompletedCount(carriedSucceeded, carriedFailed, batchDone, notificationTotal),
        notificationTotal);
    };
    const result: WebDavUploadResult = new WebDavUploadResult();
    let uploadedPaths: string[] = [];
    try {
      const uploaded: WebDavUploadResult = await this.uploadService.upload(request);
      result.succeeded = uploaded.succeeded;
      result.failed = uploaded.failed;
      result.cancelledAt = uploaded.cancelledAt;
      result.lastError = uploaded.lastError;
      result.authFailedIndex = uploaded.authFailedIndex;
      uploadedPaths = uploaded.uploadedPaths.slice();
    } catch (err) {
      Logger.warn('WebDav', `upload batch failed: ${(err as BusinessError).message}`);
      result.failed = Math.max(result.failed, batchSongs.length - result.succeeded);
      result.lastError = err;
    } finally {
      if (session === this.session) {
        this.releaseBackgroundQuietly();
        this.uploadInFlight = false;
        this.cancelRequested = false;
        this.phase = WebDavUploadPhase.IDLE;
        nasUploadProgressState.finishBatch();
      }
    }
    if (session !== this.session) {
      return;
    }
    if (result.authFailedIndex >= 0) {
      this.resumeUploadedPaths = this.resumeUploadedPaths.concat(uploadedPaths);
      this.resumeSongs = remainingUploadSongs(batchSongs, result.authFailedIndex);
      this.resumeSucceeded = carriedSucceeded + result.succeeded;
      this.resumeFailed = carriedFailed + result.failed;
      this.resumeDestinationPath = destinationPath;
      this.resumeConnectionId = connectionId;
      this.closeClient();
      this.phase = WebDavUploadPhase.IDLE;
      const connection: WebDavConnection | undefined = this.findConnection(connectionId);
      if (connection !== undefined) {
        this.showAuthPrompt(connection, WebDavUploadAuthRetry.UPLOAD_RESUME);
        return;
      }
      const remainingCount: number = this.resumeSongs.length;
      const totalFailed: number = this.resumeFailed + remainingCount;
      const cancelledOnMissing: boolean = remainingCount > 0;
      const succeededTotal: number = this.resumeSucceeded;
      this.clearResumeState();
      nasTransferNotificationService.finish(NasTransferKind.UPLOAD, notificationSession,
        resolveNasUploadResult(succeededTotal, totalFailed, cancelledOnMissing));
      this.host.onUploadFinished(connectionId, destinationPath, succeededTotal, totalFailed,
        cancelledOnMissing);
      this.clearDetachedSession();
      return;
    }
    const cancelled: boolean = result.cancelledAt >= 0;
    const succeededTotal: number = carriedSucceeded + result.succeeded;
    const failedTotal: number = carriedFailed + result.failed;
    this.clearResumeState();
    this.resetAuthPromptState();
    nasTransferNotificationService.finish(NasTransferKind.UPLOAD, notificationSession,
      resolveNasUploadResult(succeededTotal, failedTotal, cancelled));
    this.host.onUploadFinished(connectionId, destinationPath, succeededTotal, failedTotal, cancelled);
    this.clearDetachedSession();
  }

  private async finishPromptRetry(session: number, client: WebDavClient): Promise<boolean> {
    if (session !== this.session) {
      client.close();
      return false;
    }
    return true;
  }

  /** 登录框提交：保存新用户名/密码并重试对应上传操作；上传批次从失败歌曲继续。 */
  async submitAuthPrompt(username: string, password: string): Promise<boolean> {
    if (this.authPromptBusy) {
      return false;
    }
    const source: WebDavConnection | undefined = this.authPromptConnection;
    if (source === undefined) {
      return false;
    }
    const trimmedUsername: string = username.trim();
    if (trimmedUsername.length === 0 || password.length === 0) {
      this.authPromptError = I18n.t('webdav_login_required');
      return false;
    }
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      this.authPromptError = I18n.t('webdav_io_failed');
      return false;
    }
    const session: number = this.session;
    const updated: WebDavConnection = cloneWebDavConnection(source);
    updated.username = trimmedUsername;
    updated.hasPassword = true;
    this.authPromptBusy = true;
    this.authPromptError = '';
    const action: WebDavUploadAuthRetry = this.authRetryAction;
    const retryPath: string = this.authRetryPath;
    const retryFolderName: string = this.authRetryFolderName;
    let client: WebDavClient | undefined = undefined;
    try {
      const saveResult: WebDavConnectionSaveResult =
        await this.repository.save(context, updated, password);
      if (!saveResult.saved) {
        this.authPromptError = I18n.t('webdav_io_failed');
        return false;
      }
      this.connections = filterWebDavUploadConnections(saveResult.connections);
      if (saveResult.secretSaveFailed) {
        this.host.showToast(I18n.t('webdav_secret_save_failed'), TOAST_DEFAULT_MS);
      }
      let savedConnection: WebDavConnection = updated;
      for (let i = 0; i < saveResult.connections.length; i++) {
        if (saveResult.connections[i].id === updated.id) {
          savedConnection = saveResult.connections[i];
          break;
        }
      }
      this.closeClient();
      client = new WebDavClient(savedConnection, password);
      try {
        await client.connect();
      } catch (connectErr) {
        client.close();
        client = undefined;
        this.authPromptError = this.isAuthError(connectErr)
          ? I18n.t('webdav_auth_failed')
          : I18n.t('webdav_connect_failed');
        return false;
      }
      if (!(await this.finishPromptRetry(session, client))) {
        client = undefined;
        return false;
      }
      if (action === WebDavUploadAuthRetry.SELECT_CONNECTION) {
        try {
          const list: WebDavEntry[] = await client.list('/');
          if (session !== this.session) {
            client.close();
            return false;
          }
          this.client = client;
          this.activeConnectionId = savedConnection.id;
          this.activeConnectionName = savedConnection.name;
          this.currentPath = '/';
          this.entries = toBrowserItems(list);
          this.folderInputVisible = false;
          this.folderInputName = '';
          this.folderInputError = '';
          this.view = WebDavUploadView.BROWSE;
          this.phase = WebDavUploadPhase.IDLE;
          this.resetAuthPromptState();
          this.clearDetachedSession();
          return true;
        } catch (listErr) {
          client.close();
          client = undefined;
          if (this.isAuthError(listErr)) {
            this.authPromptError = I18n.t('webdav_auth_failed');
            return false;
          }
          this.phase = WebDavUploadPhase.IDLE;
          this.showErrorToast(listErr, webDavConnectionContextName(savedConnection.name, savedConnection.host));
          this.resetAuthPromptState();
          return false;
        }
      }
      if (action === WebDavUploadAuthRetry.LOAD_PATH) {
        try {
          const list: WebDavEntry[] = await client.list(retryPath);
          if (session !== this.session) {
            client.close();
            return false;
          }
          this.client = client;
          this.activeConnectionId = savedConnection.id;
          this.activeConnectionName = savedConnection.name;
          this.currentPath = retryPath;
          this.entries = toBrowserItems(list);
          this.phase = WebDavUploadPhase.IDLE;
          this.resetAuthPromptState();
          this.clearDetachedSession();
          return true;
        } catch (listErr) {
          client.close();
          client = undefined;
          if (this.isAuthError(listErr)) {
            this.authPromptError = I18n.t('webdav_auth_failed');
            return false;
          }
          this.phase = WebDavUploadPhase.IDLE;
          this.showErrorToast(listErr, webDavConnectionContextName(savedConnection.name, savedConnection.host));
          this.resetAuthPromptState();
          return false;
        }
      }
      if (action === WebDavUploadAuthRetry.CREATE_FOLDER) {
        try {
          const targetPath: string = joinWebDavRemotePath(retryPath, retryFolderName);
          const created: boolean = await client.createDirectory(targetPath);
          if (session !== this.session) {
            client.close();
            return false;
          }
          this.client = client;
          this.activeConnectionId = savedConnection.id;
          this.activeConnectionName = savedConnection.name;
          this.phase = WebDavUploadPhase.IDLE;
          if (!created) {
            this.folderInputError = I18n.t('nas_upload_folder_exists');
            this.resetAuthPromptState();
            return false;
          }
          this.folderInputVisible = false;
          this.folderInputName = '';
          this.folderInputError = '';
          this.resetAuthPromptState();
          await this.loadPath(this.currentPath);
          this.clearDetachedSession();
          return true;
        } catch (mkdirErr) {
          client.close();
          client = undefined;
          if (this.isAuthError(mkdirErr)) {
            this.authPromptError = I18n.t('webdav_auth_failed');
            return false;
          }
          this.phase = WebDavUploadPhase.IDLE;
          this.showErrorToast(mkdirErr, webDavConnectionContextName(savedConnection.name, savedConnection.host));
          this.resetAuthPromptState();
          return false;
        }
      }
      if (action === WebDavUploadAuthRetry.PREFLIGHT_CONNECTION) {
        const pendingSongs: Song[] = this.pendingPanelSongIds.slice();
        const pendingConnectionId: string = this.pendingPanelConnectionId;
        client.close();
        client = undefined;
        this.resetAuthPromptState();
        this.clearDetachedSession();
        this.host.showUploadPanel(pendingSongs, pendingConnectionId);
        return true;
      }
      this.client = client;
      this.activeConnectionId = savedConnection.id;
      this.activeConnectionName = savedConnection.name;
      if (action === WebDavUploadAuthRetry.UPLOAD_RESUME) {
        const songs: Song[] = this.resumeSongs.slice();
        const carriedSucceeded: number = this.resumeSucceeded;
        const carriedFailed: number = this.resumeFailed;
        this.resetAuthPromptState();
        this.uploadInFlight = false;
        this.phase = WebDavUploadPhase.IDLE;
        if (songs.length === 0) {
          const connId: string = this.resumeConnectionId;
          const destPath: string = this.resumeDestinationPath;
          this.clearResumeState();
          this.closeClient();
          nasTransferNotificationService.cancel(NasTransferKind.UPLOAD);
          this.host.onUploadFinished(connId, destPath, carriedSucceeded, carriedFailed, true);
          this.clearDetachedSession();
          return true;
        }
        this.runUploadBatch(songs, carriedSucceeded, carriedFailed).catch((runErr: BusinessError) => {
          Logger.warn('WebDav', `resume upload failed: ${runErr.message}`);
        });
        return true;
      }
      this.resetAuthPromptState();
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('WebDav', `save upload auth prompt failed: ${err.code} ${err.message}`);
      this.authPromptError = I18n.t('webdav_io_failed');
      if (client !== undefined) {
        client.close();
      }
      return false;
    } finally {
      this.authPromptBusy = false;
    }
  }

  /** 关闭上传登录框；若在恢复上传阶段则按取消结束本次上传。 */
  cancelAuthPrompt(): void {
    const resumeAction: boolean = this.authRetryAction === WebDavUploadAuthRetry.UPLOAD_RESUME;
    const resumeConnectionId: string = this.resumeConnectionId;
    const resumeDestinationPath: string = this.resumeDestinationPath;
    const resumeSucceeded: number = this.resumeSucceeded;
    const resumeFailed: number = this.resumeFailed;
    this.resetAuthPromptState();
    if (!resumeAction) {
      this.clearDetachedSession();
      return;
    }
    this.clearResumeState();
    this.closeClient();
    this.uploadInFlight = false;
    this.cancelRequested = false;
    this.phase = WebDavUploadPhase.IDLE;
    nasTransferNotificationService.cancel(NasTransferKind.UPLOAD);
    nasUploadProgressState.finishBatch();
    this.host.onUploadFinished(resumeConnectionId, resumeDestinationPath, resumeSucceeded, resumeFailed, true);
    this.clearDetachedSession();
  }

  /** 取消当前上传批次：立即中止连接并清除当前/排队进度；完成 check 与取消 toast 沿用收尾流程。 */
  cancelUpload(): void {
    if (!this.isUploading()) {
      return;
    }
    this.cancelRequested = true;
    nasTransferNotificationService.cancel(NasTransferKind.UPLOAD);
    this.closeClient();
    nasUploadProgressState.finishBatch();
  }

  /** 面板关闭：上传中仅解除面板绑定让任务后台继续；认证登录框显示期间保留会话供重试/续传。 */
  releasePanel(): void {
    this.panelAttached = false;
    if (this.isUploading() || this.authPromptVisible) {
      return;
    }
    this.resetPanelSession();
  }

  private resetPanelSession(): void {
    this.session++;
    this.connectToken++;
    this.cancelRequested = true;
    this.uploadInFlight = false;
    this.closeClient();
    this.releaseBackgroundQuietly();
    this.phase = WebDavUploadPhase.IDLE;
    this.folderInputVisible = false;
    this.folderInputName = '';
    this.folderInputError = '';
    this.songs = [];
    this.resetAuthPromptState();
    this.clearResumeState();
  }

  /** 页面销毁：中止连接与上传、释放后台任务、清理进度状态，迟到回调按 session 丢弃。 */
  dispose(): void {
    this.panelAttached = false;
    nasTransferNotificationService.cancel(NasTransferKind.UPLOAD);
    this.resetPanelSession();
    nasUploadProgressState.clear();
  }
}
