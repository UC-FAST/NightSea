import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { I18n } from '../../common/I18n';
import { Logger } from '../../common/Logger';
import { TOAST_DEFAULT_MS } from '../../common/UiTiming';
import { remoteParentPath } from '../../common/NasPath';
import { normalizeRemotePath } from '../../common/RemotePath';
import { NasBrowserItem } from '../../model/NasBrowserItem';
import {
  NasConnection,
  NasEntry,
  NasError,
  NasErrorKind
} from '../../model/NasConnection';
import { Song } from '../../model/Song';
import { nasUploadProgressState } from '../../viewmodel/NasUploadProgressState';
import { backgroundTaskCoordinator } from '../BackgroundTaskCoordinator';
import { nasTransferNotificationService } from '../NasTransferNotificationService';
import {
  NasTransferKind,
  nasUploadCompletedCount,
  resolveNasUploadResult
} from '../NasTransferRules';
import { NasClient } from './NasClient';
import { NasConnectionRepository, NasConnectionSaveResult } from './NasConnectionRepository';
import {
  nasConnectionContextName,
  nasErrorKindForCode,
  nasErrorToastMessage
} from './NasErrorMapping';
import { NasUploadRequest, NasUploadResult, NasUploadService } from './NasUploadService';
import { cloneNasConnection } from './NasImportRules';
import { NasAuthPromptController } from './NasAuthPromptController';
import {
  filterNasUploadConnections,
  isNasUploadableSong,
  isValidNasFolderName,
  joinNasRemotePath,
  remainingUploadSongs,
  uploadExistingNames
} from './NasUploadRules';

const PROGRESS_UI_INTERVAL_MS: number = 200;

export enum NasUploadView {
  CONNECTIONS = 0,
  BROWSE = 1
}

export enum NasUploadPhase {
  IDLE = 0,
  CONNECTING = 1,
  LISTING = 2,
  UPLOADING = 3
}

enum NasUploadAuthRetry {
  NONE = 0,
  SELECT_CONNECTION = 1,
  LOAD_PATH = 2,
  CREATE_FOLDER = 3,
  UPLOAD_RESUME = 4,
  PREFLIGHT_CONNECTION = 5
}

export interface NasUploadHost {
  getContext: () => common.UIAbilityContext | undefined;
  requestNotificationPermission: () => Promise<boolean>;
  showToast: (message: string, durationMs?: number) => void;
  getSongs: () => Song[];
  onUploadFinished: (connectionId: string, remotePath: string, succeeded: number,
    failed: number, cancelled: boolean) => void;
  dismissUploadPanel: () => void;
  showUploadPanel: (songIds: Song[], connectionId: string) => void;
}

function toBrowserItems(entries: NasEntry[]): NasBrowserItem[] {
  const items: NasBrowserItem[] = [];
  for (let i = 0; i < entries.length; i++) {
    items.push(new NasBrowserItem(entries[i]));
  }
  return items;
}

/**
 * 上传到 NAS 的弹层状态机：连接选择、目录浏览、新建文件夹、顺序上传、进度与取消。
 * 通过 session/connectToken 丢弃面板关闭或切换后的迟到结果；密码只在内存中使用。
 */
@ObservedV2
export class NasUploadController implements NasAuthPromptController {
  @Trace view: NasUploadView = NasUploadView.CONNECTIONS;
  @Trace phase: NasUploadPhase = NasUploadPhase.IDLE;
  @Trace connections: NasConnection[] = [];
  @Trace activeConnectionId: string = '';
  @Trace activeConnectionName: string = '';
  @Trace currentPath: string = '/';
  @Trace entries: NasBrowserItem[] = [];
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

  private readonly host: NasUploadHost;
  private readonly repository: NasConnectionRepository = new NasConnectionRepository();
  private readonly uploadService: NasUploadService = new NasUploadService();
  private client: NasClient | undefined = undefined;
  private songs: Song[] = [];
  private session: number = 0;
  private connectToken: number = 0;
  private cancelRequested: boolean = false;
  private uploadInFlight: boolean = false;
  private panelAttached: boolean = false;
  private backgroundHeld: boolean = false;
  private lastProgressAt: number = 0;
  private authPromptConnection: NasConnection | undefined = undefined;
  private authRetryAction: NasUploadAuthRetry = NasUploadAuthRetry.NONE;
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

  constructor(host: NasUploadHost) {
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
    this.view = NasUploadView.CONNECTIONS;
    this.phase = NasUploadPhase.IDLE;
    this.resetAuthPromptState();
    this.clearResumeState();
    nasUploadProgressState.clear();

    const context: common.UIAbilityContext | undefined = this.host.getContext();
    this.connections = filterNasUploadConnections(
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
    return this.uploadInFlight || this.phase === NasUploadPhase.UPLOADING;
  }

  private closeClient(): void {
    if (this.client !== undefined) {
      this.client.close();
      this.client = undefined;
    }
  }

  private closeClientIf(client: NasClient): void {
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
      Logger.warn('Nas', `release upload background failed: ${err.message}`);
    });
  }

  private errorKindOf(err: Object): NasErrorKind {
    if (err instanceof NasError) {
      return err.kind;
    }
    const error: BusinessError = err as BusinessError;
    return nasErrorKindForCode(error.code);
  }

  private isAuthError(err: Object): boolean {
    return this.errorKindOf(err) === NasErrorKind.AUTH;
  }

  private errorDetailOf(err: Object): string {
    if (err instanceof NasError) {
      return err.detail;
    }
    const error: BusinessError = err as BusinessError;
    return error.message;
  }

  private showErrorToast(err: Object, connectionName: string): void {
    const kind: NasErrorKind = this.errorKindOf(err);
    if (kind === NasErrorKind.CANCELLED) {
      return;
    }
    const contextName: string = connectionName.trim().length > 0
      ? connectionName : this.activeConnectionName;
    this.host.showToast(
      nasErrorToastMessage(kind, contextName, this.errorDetailOf(err)),
      TOAST_DEFAULT_MS);
  }

  private findConnection(connectionId: string): NasConnection | undefined {
    for (let i = 0; i < this.connections.length; i++) {
      if (this.connections[i].id === connectionId) {
        return this.connections[i];
      }
    }
    return undefined;
  }

  private showAuthPrompt(connection: NasConnection, action: NasUploadAuthRetry,
    path: string = '', folderName: string = ''): void {
    const cloned: NasConnection = cloneNasConnection(connection);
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
    this.authRetryAction = NasUploadAuthRetry.NONE;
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
    this.connections = filterNasUploadConnections(this.repository.load(context));
    const connection: NasConnection | undefined = this.findConnection(connectionId);
    if (connection === undefined) {
      return true;
    }
    const password: string = await this.repository.passwordFor(connection.id);
    const client: NasClient = new NasClient(connection, password);
    try {
      await client.connect();
      return true;
    } catch (err) {
      if (this.isAuthError(err)) {
        this.pendingPanelSongIds = songIds.slice();
        this.pendingPanelConnectionId = connectionId;
        this.showAuthPrompt(connection, NasUploadAuthRetry.PREFLIGHT_CONNECTION);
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
    this.view = NasUploadView.CONNECTIONS;
    this.totalCount = 0;
  }

  async selectConnection(connection: NasConnection): Promise<void> {
    if (this.view !== NasUploadView.CONNECTIONS || this.phase !== NasUploadPhase.IDLE) {
      return;
    }
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return;
    }
    const session: number = this.session;
    const token: number = ++this.connectToken;
    this.closeClient();
    this.phase = NasUploadPhase.CONNECTING;
    try {
      const password: string = await this.repository.passwordFor(connection.id);
      if (session !== this.session || token !== this.connectToken) {
        return;
      }
      const client: NasClient = new NasClient(connection, password);
      this.client = client;
      await client.connect();
      if (session !== this.session || token !== this.connectToken) {
        this.closeClientIf(client);
        return;
      }
      const list: NasEntry[] = await client.list('/');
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
      this.view = NasUploadView.BROWSE;
      this.phase = NasUploadPhase.IDLE;
    } catch (err) {
      if (session !== this.session || token !== this.connectToken) {
        return;
      }
      this.closeClient();
      this.phase = NasUploadPhase.IDLE;
      if (this.isAuthError(err)) {
        this.showAuthPrompt(connection, NasUploadAuthRetry.SELECT_CONNECTION);
        return;
      }
      this.showErrorToast(err, nasConnectionContextName(connection.name, connection.host));
    }
  }

  private async loadPath(path: string): Promise<boolean> {
    const client: NasClient | undefined = this.client;
    if (client === undefined) {
      return false;
    }
    const session: number = this.session;
    const token: number = ++this.connectToken;
    const normalized: string = normalizeRemotePath(path);
    this.phase = NasUploadPhase.LISTING;
    try {
      const list: NasEntry[] = await client.list(normalized);
      if (session !== this.session || token !== this.connectToken) {
        return false;
      }
      this.entries = toBrowserItems(list);
      this.currentPath = normalized;
      this.phase = NasUploadPhase.IDLE;
      return true;
    } catch (err) {
      if (session !== this.session || token !== this.connectToken) {
        return false;
      }
      this.phase = NasUploadPhase.IDLE;
      if (this.isAuthError(err)) {
        const connection: NasConnection | undefined = this.findConnection(this.activeConnectionId);
        if (connection !== undefined) {
          this.closeClient();
          this.showAuthPrompt(connection, NasUploadAuthRetry.LOAD_PATH, normalized);
          return false;
        }
      }
      this.showErrorToast(err, this.activeConnectionName);
      return false;
    }
  }

  enterFolder(entry: NasEntry): void {
    if (this.view !== NasUploadView.BROWSE || this.phase !== NasUploadPhase.IDLE ||
      !entry.isDirectory) {
      return;
    }
    this.folderInputVisible = false;
    this.folderInputName = '';
    this.folderInputError = '';
    void this.loadPath(entry.path);
  }

  directories(): NasBrowserItem[] {
    const result: NasBrowserItem[] = [];
    for (let i = 0; i < this.entries.length; i++) {
      if (this.entries[i].entry.isDirectory) {
        result.push(this.entries[i]);
      }
    }
    result.sort((left: NasBrowserItem, right: NasBrowserItem): number =>
      left.entry.name.localeCompare(right.entry.name, 'zh-Hans-CN'));
    return result;
  }

  openNewFolderInput(): void {
    if (this.view !== NasUploadView.BROWSE || this.phase !== NasUploadPhase.IDLE) {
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
    if (this.view !== NasUploadView.BROWSE || this.phase !== NasUploadPhase.IDLE) {
      return;
    }
    const client: NasClient | undefined = this.client;
    if (client === undefined) {
      return;
    }
    const name: string = this.folderInputName.trim();
    if (!isValidNasFolderName(name)) {
      this.folderInputError = I18n.t('nas_upload_folder_invalid');
      return;
    }
    const session: number = this.session;
    const token: number = ++this.connectToken;
    const targetPath: string = joinNasRemotePath(this.currentPath, name);
    this.folderInputError = '';
    this.phase = NasUploadPhase.LISTING;
    try {
      const created: boolean = await client.createDirectory(targetPath);
      if (session !== this.session || token !== this.connectToken) {
        return;
      }
      if (!created) {
        this.phase = NasUploadPhase.IDLE;
        this.folderInputError = I18n.t('nas_upload_folder_exists');
        return;
      }
      this.folderInputVisible = false;
      this.folderInputName = '';
      this.phase = NasUploadPhase.IDLE;
      await this.loadPath(this.currentPath);
    } catch (err) {
      if (session !== this.session || token !== this.connectToken) {
        return;
      }
      this.phase = NasUploadPhase.IDLE;
      if (this.isAuthError(err)) {
        const connection: NasConnection | undefined = this.findConnection(this.activeConnectionId);
        if (connection !== undefined) {
          this.closeClient();
          this.showAuthPrompt(connection, NasUploadAuthRetry.CREATE_FOLDER, this.currentPath, name);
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
    this.view = NasUploadView.CONNECTIONS;
    this.phase = NasUploadPhase.IDLE;
  }

  /** 返回：目录内回上级；单连接根目录直接交由弹层关闭；多连接根目录回连接列表；其他阶段交由弹层关闭。 */
  handleBack(): boolean {
    if (this.phase !== NasUploadPhase.IDLE) {
      return false;
    }
    if (this.view !== NasUploadView.BROWSE) {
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
    return this.view === NasUploadView.BROWSE && this.phase === NasUploadPhase.IDLE &&
      this.totalCount > 0;
  }

  async startUpload(): Promise<void> {
    if (!this.canUpload() || this.uploadInFlight) {
      return;
    }
    const client: NasClient | undefined = this.client;
    if (client === undefined) {
      return;
    }
    this.resetAuthPromptState();
    this.clearResumeState();
    this.resumeConnectionId = this.activeConnectionId;
    this.resumeDestinationPath = this.currentPath;
    void this.host.requestNotificationPermission();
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
    const client: NasClient | undefined = this.client;
    if (client === undefined || batchSongs.length === 0) {
      return;
    }
    const session: number = this.session;
    const connectionId: string = this.activeConnectionId;
    const destinationPath: string = this.currentPath;
    this.uploadInFlight = true;
    this.phase = NasUploadPhase.UPLOADING;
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
      Logger.warn('Nas', `upload background task skipped: ${(err as Error).message}`);
    }
    if (session !== this.session) {
      if (backgroundRetained) {
        backgroundTaskCoordinator.releaseOnDemandTransfer().catch((err: BusinessError) => {
          Logger.warn('Nas', `release stale upload background failed: ${err.message}`);
        });
      }
      return;
    }
    this.backgroundHeld = backgroundRetained;
    const notificationTotal: number = Math.max(1, this.totalCount);
    const notificationSession: number =
      nasTransferNotificationService.start(NasTransferKind.UPLOAD, notificationTotal);
    let batchDone: number = 0;
    const request: NasUploadRequest = new NasUploadRequest();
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
    const result: NasUploadResult = new NasUploadResult();
    let uploadedPaths: string[] = [];
    try {
      const uploaded: NasUploadResult = await this.uploadService.upload(request);
      result.succeeded = uploaded.succeeded;
      result.failed = uploaded.failed;
      result.cancelledAt = uploaded.cancelledAt;
      result.lastError = uploaded.lastError;
      result.authFailedIndex = uploaded.authFailedIndex;
      uploadedPaths = uploaded.uploadedPaths.slice();
    } catch (err) {
      Logger.warn('Nas', `upload batch failed: ${(err as BusinessError).message}`);
      result.failed = Math.max(result.failed, batchSongs.length - result.succeeded);
      result.lastError = err;
    } finally {
      if (session === this.session) {
        this.releaseBackgroundQuietly();
        this.uploadInFlight = false;
        this.cancelRequested = false;
        this.phase = NasUploadPhase.IDLE;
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
      this.phase = NasUploadPhase.IDLE;
      const connection: NasConnection | undefined = this.findConnection(connectionId);
      if (connection !== undefined) {
        this.showAuthPrompt(connection, NasUploadAuthRetry.UPLOAD_RESUME);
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

  private async finishPromptRetry(session: number, client: NasClient): Promise<boolean> {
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
    const source: NasConnection | undefined = this.authPromptConnection;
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
    const updated: NasConnection = cloneNasConnection(source);
    updated.username = trimmedUsername;
    updated.hasPassword = true;
    this.authPromptBusy = true;
    this.authPromptError = '';
    const action: NasUploadAuthRetry = this.authRetryAction;
    const retryPath: string = this.authRetryPath;
    const retryFolderName: string = this.authRetryFolderName;
    let client: NasClient | undefined = undefined;
    try {
      const saveResult: NasConnectionSaveResult =
        await this.repository.save(context, updated, password);
      if (!saveResult.saved) {
        this.authPromptError = I18n.t('webdav_io_failed');
        return false;
      }
      this.connections = filterNasUploadConnections(saveResult.connections);
      if (saveResult.secretSaveFailed) {
        this.host.showToast(I18n.t('webdav_secret_save_failed'), TOAST_DEFAULT_MS);
      }
      let savedConnection: NasConnection = updated;
      for (let i = 0; i < saveResult.connections.length; i++) {
        if (saveResult.connections[i].id === updated.id) {
          savedConnection = saveResult.connections[i];
          break;
        }
      }
      this.closeClient();
      client = new NasClient(savedConnection, password);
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
      if (action === NasUploadAuthRetry.SELECT_CONNECTION) {
        try {
          const list: NasEntry[] = await client.list('/');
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
          this.view = NasUploadView.BROWSE;
          this.phase = NasUploadPhase.IDLE;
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
          this.phase = NasUploadPhase.IDLE;
          this.showErrorToast(listErr, nasConnectionContextName(savedConnection.name, savedConnection.host));
          this.resetAuthPromptState();
          return false;
        }
      }
      if (action === NasUploadAuthRetry.LOAD_PATH) {
        try {
          const list: NasEntry[] = await client.list(retryPath);
          if (session !== this.session) {
            client.close();
            return false;
          }
          this.client = client;
          this.activeConnectionId = savedConnection.id;
          this.activeConnectionName = savedConnection.name;
          this.currentPath = retryPath;
          this.entries = toBrowserItems(list);
          this.phase = NasUploadPhase.IDLE;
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
          this.phase = NasUploadPhase.IDLE;
          this.showErrorToast(listErr, nasConnectionContextName(savedConnection.name, savedConnection.host));
          this.resetAuthPromptState();
          return false;
        }
      }
      if (action === NasUploadAuthRetry.CREATE_FOLDER) {
        try {
          const targetPath: string = joinNasRemotePath(retryPath, retryFolderName);
          const created: boolean = await client.createDirectory(targetPath);
          if (session !== this.session) {
            client.close();
            return false;
          }
          this.client = client;
          this.activeConnectionId = savedConnection.id;
          this.activeConnectionName = savedConnection.name;
          this.phase = NasUploadPhase.IDLE;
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
          this.phase = NasUploadPhase.IDLE;
          this.showErrorToast(mkdirErr, nasConnectionContextName(savedConnection.name, savedConnection.host));
          this.resetAuthPromptState();
          return false;
        }
      }
      if (action === NasUploadAuthRetry.PREFLIGHT_CONNECTION) {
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
      if (action === NasUploadAuthRetry.UPLOAD_RESUME) {
        const songs: Song[] = this.resumeSongs.slice();
        const carriedSucceeded: number = this.resumeSucceeded;
        const carriedFailed: number = this.resumeFailed;
        this.resetAuthPromptState();
        this.uploadInFlight = false;
        this.phase = NasUploadPhase.IDLE;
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
          Logger.warn('Nas', `resume upload failed: ${runErr.message}`);
        });
        return true;
      }
      this.resetAuthPromptState();
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Nas', `save upload auth prompt failed: ${err.code} ${err.message}`);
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
    const resumeAction: boolean = this.authRetryAction === NasUploadAuthRetry.UPLOAD_RESUME;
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
    this.phase = NasUploadPhase.IDLE;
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
    this.phase = NasUploadPhase.IDLE;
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
