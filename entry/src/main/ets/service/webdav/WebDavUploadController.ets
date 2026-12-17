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
import { WebDavClient } from './WebDavClient';
import { WebDavConnectionRepository } from './WebDavConnectionRepository';
import { webDavErrorKindForCode, webDavErrorToastKey } from './WebDavErrorMapping';
import { WebDavUploadRequest, WebDavUploadResult, WebDavUploadService } from './WebDavUploadService';
import {
  filterWebDavUploadConnections,
  isNasUploadableSong,
  isValidWebDavFolderName,
  joinWebDavRemotePath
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

export interface WebDavUploadHost {
  getContext: () => common.UIAbilityContext | undefined;
  showToast: (message: string, durationMs?: number) => void;
  getSongs: () => Song[];
  onUploadFinished: (connectionId: string, remotePath: string, succeeded: number,
    failed: number, cancelled: boolean) => void;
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
export class WebDavUploadController {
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

  constructor(host: WebDavUploadHost) {
    this.host = host;
  }

  open(songIds: string[]): void {
    if (this.isUploading()) {
      return;
    }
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

  private showErrorToast(err: Object): void {
    let kind: WebDavErrorKind = WebDavErrorKind.UNKNOWN;
    if (err instanceof WebDavError) {
      kind = err.kind;
    } else {
      const error: BusinessError = err as BusinessError;
      kind = webDavErrorKindForCode(error.code);
    }
    if (kind === WebDavErrorKind.CANCELLED) {
      return;
    }
    this.host.showToast(I18n.t(webDavErrorToastKey(kind)), TOAST_DEFAULT_MS);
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
      this.showErrorToast(err);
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
      this.showErrorToast(err);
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
      this.showErrorToast(err);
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
    const session: number = this.session;
    const connectionId: string = this.activeConnectionId;
    const destinationPath: string = this.currentPath;
    this.uploadInFlight = true;
    this.phase = WebDavUploadPhase.UPLOADING;
    this.cancelRequested = false;
    this.lastProgressAt = 0;
    const batchIds: string[] = [];
    for (let i = 0; i < this.songs.length; i++) {
      batchIds.push(this.songs[i].id);
    }
    nasUploadProgressState.beginBatch(batchIds);
    const existingNames: Set<string> = new Set<string>();
    for (let i = 0; i < this.entries.length; i++) {
      existingNames.add(this.entries[i].entry.name.toLowerCase());
    }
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
    const request: WebDavUploadRequest = new WebDavUploadRequest();
    request.client = client;
    request.songs = this.songs;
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
    };
    const result: WebDavUploadResult = new WebDavUploadResult();
    try {
      const uploaded: WebDavUploadResult = await this.uploadService.upload(request);
      result.succeeded = uploaded.succeeded;
      result.failed = uploaded.failed;
      result.cancelledAt = uploaded.cancelledAt;
      result.lastError = uploaded.lastError;
    } catch (err) {
      Logger.warn('WebDav', `upload batch failed: ${(err as BusinessError).message}`);
      result.failed = Math.max(result.failed, this.songs.length - result.succeeded);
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
    const cancelled: boolean = result.cancelledAt >= 0;
    this.host.onUploadFinished(connectionId, destinationPath, result.succeeded, result.failed, cancelled);
    if (!this.panelAttached) {
      this.closeClient();
      this.songs = [];
      this.entries = [];
      this.activeConnectionId = '';
      this.activeConnectionName = '';
      this.currentPath = '/';
      this.view = WebDavUploadView.CONNECTIONS;
      this.totalCount = 0;
    }
  }

  /** 取消当前上传批次：立即中止连接并清除当前/排队进度；完成 check 与取消 toast 沿用收尾流程。 */
  cancelUpload(): void {
    if (!this.isUploading()) {
      return;
    }
    this.cancelRequested = true;
    this.closeClient();
    nasUploadProgressState.finishBatch();
  }

  /** 面板关闭：上传中仅解除面板绑定让任务后台继续，否则清理连接与浏览会话。 */
  releasePanel(): void {
    this.panelAttached = false;
    if (this.isUploading()) {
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
  }

  /** 页面销毁：中止连接与上传、释放后台任务、清理进度状态，迟到回调按 session 丢弃。 */
  dispose(): void {
    this.panelAttached = false;
    this.resetPanelSession();
    nasUploadProgressState.clear();
  }
}
