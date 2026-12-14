import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { I18n } from '../../common/I18n';
import { TOAST_DEFAULT_MS, TOAST_LONG_MS } from '../../common/Timing';
import { defaultWebDavPort, normalizeRemotePath } from '../../common/WebDavPath';
import { Song } from '../../model/Song';
import {
  isSelfSignedTlsConnection,
  isValidWebDavConnection,
  normalizeWebDavConnection,
  WebDavConnection,
  WebDavEntry,
  WebDavError,
  WebDavErrorKind
} from '../../model/WebDavConnection';
import { WebDavBrowserItem } from '../../model/WebDavBrowserItem';
import { ImportController } from '../../viewmodel/controllers/ImportController';
import { backgroundTaskCoordinator } from '../BackgroundTaskCoordinator';
import { WebDavClient } from './WebDavClient';
import {
  WebDavCloudPullResult,
  WebDavConnectionRepository,
  WebDavConnectionSaveResult
} from './WebDavConnectionRepository';
import { WebDavDownloadQueue } from './WebDavDownloadQueue';
import {
  WebDavDownloadRequest,
  WebDavDownloadResult,
  WebDavDownloadService
} from './WebDavDownloadService';
import {
  buildExistingDownloadKeys,
  cloneWebDavConnection,
  findWebDavConnection,
  sameWebDavEndpoint
} from './WebDavImportRules';
import {
  resolveWebDavPasswordState, WebDavPasswordState, WebDavPasswordStatus
} from './WebDavPasswordState';
import { WebDavSecretStore } from './WebDavSecretStore';
import { WebDavStreamSource } from './WebDavStreamSource';

export enum WebDavImportView {
  LIST = 0,
  FORM = 1,
  BROWSE = 2
}

export enum WebDavImportPhase {
  IDLE = 0,
  CONNECTING = 1,
  LISTING = 2,
  DOWNLOADING = 3,
  IMPORTING = 4
}

export interface WebDavImportHost {
  getContext: () => common.UIAbilityContext | undefined;
  showToast: (message: string, durationMs?: number) => void;
  isImporting: () => boolean;
  isFolderSyncing: () => boolean;
  getSongs: () => Song[];
  markNasConnectionsPending: (ids: string[]) => void;
  removeNasConnectionState: (id: string) => void;
}

const PROGRESS_UI_INTERVAL_MS: number = 200;
const COMPLETED_CHECK_MS: number = 1200;

/** WebDAV 连接、浏览、下载与导入的状态机；UI 只读 @Trace 字段并调用方法。 */
@ObservedV2
export class WebDavImportController {
  @Trace view: WebDavImportView = WebDavImportView.LIST;
  @Trace phase: WebDavImportPhase = WebDavImportPhase.IDLE;
  @Trace connections: WebDavConnection[] = [];
  @Trace passwordStatuses: WebDavPasswordStatus[] = [];
  @Trace entries: WebDavBrowserItem[] = [];
  @Trace editingConnection: WebDavConnection | undefined = undefined;
  @Trace activeConnectionName: string = '';
  @Trace activeConnectionId: string = '';
  /** 正在连接/首次列目录的连接 id；用于 NAS 连接行 loading。 */
  @Trace connectingConnectionId: string = '';
  @Trace currentPath: string = '/';
  @Trace errorKind: WebDavErrorKind | undefined = undefined;
  @Trace errorDetail: string = '';
  /** NAS 标签页连接认证失败时弹出的就地登录框状态。 */
  @Trace authPromptVisible: boolean = false;
  @Trace authPromptConnectionName: string = '';
  @Trace authPromptHost: string = '';
  @Trace authPromptUsername: string = '';
  @Trace authPromptError: string = '';
  @Trace authPromptBusy: boolean = false;
  /** 登录框内输入框是否持有焦点；返回手势先收键盘、再关登录框。 */
  @Trace authPromptEditing: boolean = false;
  @Trace progressBytes: number = 0;
  @Trace progressBytesTotal: number = 0;
  /** 当前正在下载的远端条目路径；用于在列表封面匹配进度。 */
  @Trace currentEntryPath: string = '';
  /** 等待当前批次结束后自动下载的远端路径。 */
  @Trace queuedPaths: string[] = [];
  /** 当前批次已完成下载、正在导入的远端路径。 */
  @Trace importingPaths: string[] = [];
  /** 下载与导入刚结束、短暂显示完成标记的远端路径。 */
  @Trace completedPaths: string[] = [];

  private readonly importer: ImportController;
  private readonly host: WebDavImportHost;
  private readonly tempDirName: string;
  private readonly browseOnly: boolean;
  private readonly repository: WebDavConnectionRepository = new WebDavConnectionRepository();
  private readonly downloader: WebDavDownloadService = new WebDavDownloadService();
  private readonly downloadQueue: WebDavDownloadQueue = new WebDavDownloadQueue();
  private activeConnection: WebDavConnection | undefined = undefined;
  private authPromptConnection: WebDavConnection | undefined = undefined;
  private activeClient: WebDavClient | undefined = undefined;
  private connectSession: number = 0;
  private connectClient: WebDavClient | undefined = undefined;
  private pathStack: string[] = ['/'];
  private tempFiles: string[] = [];
  private session: number = 0;
  private cancelled: boolean = false;
  private cancelCurrentOnly: boolean = false;
  private backgroundHeld: boolean = false;
  private importInFlight: boolean = false;
  private initialized: boolean = false;
  private addFormOnOpen: boolean = false;
  private formAsRoot: boolean = false;
  private queueDraining: boolean = false;
  private lastUiProgressAt: number = 0;
  private passwordStatusSession: number = 0;
  private completedTimers: Map<string, number> = new Map<string, number>();
  /** 本次运行内删除过的连接；仅用于稳定远端键匹配，不持久化。 */
  private retiredConnections: Map<string, WebDavConnection> = new Map<string, WebDavConnection>();

  constructor(importer: ImportController, host: WebDavImportHost, tempDirName: string = 'webdav',
    browseOnly: boolean = false) {
    this.importer = importer;
    this.host = host;
    this.tempDirName = tempDirName;
    this.browseOnly = browseOnly;
  }

  open(): void {
    const startInForm: boolean = this.addFormOnOpen;
    this.addFormOnOpen = false;
    this.formAsRoot = false;
    this.session++;
    this.connectSession++;
    this.cancelled = false;
    this.closeConnectClient();
    this.closeActiveClient();
    this.connectingConnectionId = '';
    if (!this.importInFlight) {
      this.deleteTempFiles();
    }
    this.view = WebDavImportView.LIST;
    this.phase = WebDavImportPhase.IDLE;
    this.entries = [];
    this.passwordStatuses = [];
    this.editingConnection = undefined;
    this.cancelAuthPrompt();
    this.activeConnection = undefined;
    this.activeConnectionName = '';
    this.activeConnectionId = '';
    this.currentPath = '/';
    this.pathStack = ['/'];
    this.clearError();
    this.clearProgress();
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return;
    }
    this.connections = this.repository.load(context);
    void this.refreshPasswordStatuses();
    if (!this.importInFlight) {
      this.downloader.cleanupStale(this.tempDir(context));
    }
    if (startInForm) {
      this.startAdd(true);
    }
  }

  /** 标签页首次进入时加载连接；后续进入只刷新连接，不重置当前浏览位置。 */
  ensureOpen(): void {
    if (this.host.getContext() === undefined) {
      return;
    }
    if (!this.initialized) {
      this.initialized = true;
      this.open();
      return;
    }
    this.refreshConnections();
  }

  /** 设置页可能修改了连接；只同步列表，不打断正在进行的传输。 */
  refreshConnections(): void {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return;
    }
    const next: WebDavConnection[] = this.repository.load(context);
    this.connections = next;
    this.repository.clearPasswords();
    void this.refreshPasswordStatuses();
    if (this.phase !== WebDavImportPhase.IDLE) {
      return;
    }
    const active: WebDavConnection | undefined = this.activeConnection;
    if (active === undefined) {
      return;
    }
    let matched: WebDavConnection | undefined = undefined;
    for (let i = 0; i < next.length; i++) {
      if (next[i].id === active.id) {
        matched = next[i];
        break;
      }
    }
    if (matched === undefined || !sameWebDavEndpoint(active, matched)) {
      this.resetBrowsing();
      return;
    }
    this.activeConnection = matched;
    this.activeConnectionName = matched.name;
  }

  /** 连接管理页下拉：主动拉取云端 NAS 表，然后重载本地列表。 */
  async pullFromCloud(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      this.host.showToast(I18n.t('cloud_sync_incomplete'), TOAST_LONG_MS);
      return;
    }
    let result: WebDavCloudPullResult = WebDavCloudPullResult.FAILED;
    try {
      result = await this.repository.pullFromCloud(context);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('WebDav', `pull connections failed: ${err.code} ${err.message}`);
    }
    this.refreshConnections();
    if (result === WebDavCloudPullResult.DISABLED) {
      this.host.showToast(I18n.t('cloud_sync_disabled'), TOAST_LONG_MS);
    } else if (result === WebDavCloudPullResult.FAILED) {
      this.host.showToast(I18n.t('cloud_sync_incomplete'), TOAST_LONG_MS);
    }
  }

  /** 连接是否已有密码；查询完成前返回 UNKNOWN，避免列表误报空密码。 */
  passwordStatusFor(connectionId: string): WebDavPasswordState {
    for (let i = 0; i < this.passwordStatuses.length; i++) {
      if (this.passwordStatuses[i].connectionId === connectionId) {
        return this.passwordStatuses[i].state;
      }
    }
    return WebDavPasswordState.UNKNOWN;
  }

  /** 逐个查询本机 AssetStore，并与云端 hasPassword 标记合成展示状态。 */
  private async refreshPasswordStatuses(): Promise<void> {
    const session: number = ++this.passwordStatusSession;
    const snapshot: WebDavConnection[] = this.connections.slice();
    this.passwordStatuses = [];
    const next: WebDavPasswordStatus[] = [];
    for (let i = 0; i < snapshot.length; i++) {
      const connection: WebDavConnection = snapshot[i];
      const localHasPassword: boolean | undefined = await WebDavSecretStore.has(connection.id);
      if (session !== this.passwordStatusSession) {
        return;
      }
      const status: WebDavPasswordStatus = new WebDavPasswordStatus();
      status.connectionId = connection.id;
      status.state = resolveWebDavPasswordState(localHasPassword, connection.hasPassword);
      next.push(status);
    }
    if (session !== this.passwordStatusSession) {
      return;
    }
    this.passwordStatuses = next;
  }

  /** 只中止当前下载，不关闭浏览连接；用于面板内的「取消下载」。 */
  cancelDownload(): void {
    if (this.phase === WebDavImportPhase.DOWNLOADING) {
      this.cancelled = true;
      this.cancelCurrentOnly = true;
    }
  }

  cancel(): void {
    const importing: boolean = this.importInFlight;
    this.cancelled = true;
    this.cancelAuthPrompt();
    this.formAsRoot = false;
    this.cancelCurrentOnly = false;
    this.clearDownloadQueue();
    this.session++;
    this.connectSession++;
    this.closeActiveClient();
    this.closeConnectClient();
    this.connectingConnectionId = '';
    if (!importing) {
      this.deleteTempFiles();
    }
    void this.releaseBackground();
    if (!importing) {
      this.phase = WebDavImportPhase.IDLE;
    }
  }

  /** 表单是否为面板根视图（NAS 标签页直接添加连接）。 */
  isFormRoot(): boolean {
    return this.formAsRoot;
  }

  /** 面板内部返回；返回 false 时交给 SheetSession 关闭整个面板。 */
  handleBack(): boolean {
    if (this.phase === WebDavImportPhase.CONNECTING || this.phase === WebDavImportPhase.LISTING ||
      this.phase === WebDavImportPhase.DOWNLOADING || this.phase === WebDavImportPhase.IMPORTING) {
      return true;
    }
    if (this.view === WebDavImportView.BROWSE) {
      if (this.currentPath !== '/') {
        void this.goParent();
        return true;
      }
      this.view = WebDavImportView.LIST;
      this.closeActiveClient();
      this.activeConnection = undefined;
      this.activeConnectionName = '';
      this.activeConnectionId = '';
      this.entries = [];
      this.clearError();
      return true;
    }
    if (this.view === WebDavImportView.FORM) {
      if (this.formAsRoot) {
        return false;
      }
      this.view = WebDavImportView.LIST;
      this.editingConnection = undefined;
      this.clearError();
      return true;
    }
    return false;
  }

  /** 曲库标签页关闭二级浏览：取消当前会话并回到连接列表。 */
  closeBrowse(): void {
    if (this.importInFlight) {
      return;
    }
    this.cancelled = true;
    this.deleteTempFiles();
    this.resetBrowsing();
  }

  /** NAS 页「添加连接」：下一次打开面板时直接进入新增连接表单。 */
  requestAddFormOnOpen(): void {
    this.addFormOnOpen = true;
  }

  startAdd(asRoot: boolean = false): void {
    const draft: WebDavConnection = new WebDavConnection();
    draft.rootPath = '/';
    draft.useTls = true;
    draft.port = defaultWebDavPort(true);
    this.formAsRoot = asRoot;
    this.editingConnection = draft;
    this.view = WebDavImportView.FORM;
    this.clearError();
  }

  startEdit(connection: WebDavConnection): void {
    this.formAsRoot = false;
    this.editingConnection = cloneWebDavConnection(connection);
    this.view = WebDavImportView.FORM;
    this.clearError();
  }

  /** 认证失败时就地弹出登录框；不进入完整编辑表单。 */
  private showAuthPrompt(connection: WebDavConnection): void {
    const cloned: WebDavConnection = cloneWebDavConnection(connection);
    this.authPromptConnection = cloned;
    this.authPromptConnectionName = cloned.name;
    this.authPromptHost = cloned.host;
    this.authPromptUsername = cloned.username;
    this.authPromptError = '';
    this.authPromptBusy = false;
    this.authPromptEditing = false;
    this.authPromptVisible = true;
  }

  /** 关闭认证失败登录框；调用方决定是否重试连接。 */
  cancelAuthPrompt(): void {
    this.authPromptVisible = false;
    this.authPromptConnection = undefined;
    this.authPromptConnectionName = '';
    this.authPromptHost = '';
    this.authPromptUsername = '';
    this.authPromptError = '';
    this.authPromptBusy = false;
    this.authPromptEditing = false;
  }

  /** 保存登录框输入的用户名与密码，成功后立即重试浏览。 */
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
    const updated: WebDavConnection = cloneWebDavConnection(source);
    updated.username = trimmedUsername;
    updated.hasPassword = true;
    this.authPromptBusy = true;
    this.authPromptError = '';
    try {
      const result: WebDavConnectionSaveResult =
        await this.repository.save(context, this.connections, updated, password);
      if (!result.saved) {
        this.authPromptError = I18n.t('webdav_io_failed');
        return false;
      }
      this.connections = result.connections;
      if (result.changed) {
        this.host.markNasConnectionsPending([updated.id]);
      }
      void this.refreshPasswordStatuses();
      if (result.secretSaveFailed) {
        this.host.showToast(I18n.t('webdav_secret_save_failed'), TOAST_DEFAULT_MS);
      }
      let savedConnection: WebDavConnection = updated;
      for (let i = 0; i < result.connections.length; i++) {
        if (result.connections[i].id === updated.id) {
          savedConnection = result.connections[i];
          break;
        }
      }
      await this.connectAndBrowse(savedConnection);
      if (this.view === WebDavImportView.BROWSE && this.activeConnectionId === savedConnection.id) {
        this.cancelAuthPrompt();
        return true;
      }
      // 重试未进入浏览态：登录框保持挂载，错误直接显示在框内。
      if (this.errorKind === WebDavErrorKind.AUTH) {
        this.authPromptError = I18n.t('webdav_auth_failed');
      } else if (this.errorKind !== undefined) {
        this.authPromptError = I18n.t('webdav_connect_failed');
      }
      return false;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('WebDav', `save auth prompt failed: ${err.code} ${err.message}`);
      this.authPromptError = I18n.t('webdav_io_failed');
      return false;
    } finally {
      this.authPromptBusy = false;
    }
  }

  async saveConnection(draft: WebDavConnection, password: string): Promise<boolean> {
    const normalized: WebDavConnection = normalizeWebDavConnection(draft);
    if (!isValidWebDavConnection(normalized)) {
      this.setError(WebDavErrorKind.PROTOCOL, 'invalid connection');
      this.phase = WebDavImportPhase.IDLE;
      return false;
    }
    this.clearError();
    const closeAfterSave: boolean = this.formAsRoot;
    const result: WebDavConnectionSaveResult =
      await this.repository.save(this.host.getContext(), this.connections, normalized, password);
    if (!result.saved) {
      this.setError(WebDavErrorKind.IO, 'preferences unavailable');
      this.phase = WebDavImportPhase.IDLE;
      return false;
    }
    this.connections = result.connections;
    if (result.changed) {
      this.host.markNasConnectionsPending([normalized.id]);
    }
    void this.refreshPasswordStatuses();
    if (result.secretSaveFailed) {
      this.host.showToast(I18n.t('webdav_secret_save_failed'), TOAST_DEFAULT_MS);
    }
    this.formAsRoot = false;
    this.phase = WebDavImportPhase.IDLE;
    if (closeAfterSave) {
      // NAS 标签页根表单：不切连接管理列表，由调用方关闭面板返回标签页。
      return true;
    }
    this.editingConnection = undefined;
    this.view = WebDavImportView.LIST;
    return true;
  }

  /** 使用当前表单值做一次连接测试；不保存连接、密码或浏览状态。 */
  async testConnection(draft: WebDavConnection, password: string): Promise<boolean> {
    if (this.phase !== WebDavImportPhase.IDLE) {
      return false;
    }
    const normalized: WebDavConnection = normalizeWebDavConnection(draft);
    if (!isValidWebDavConnection(normalized)) {
      this.setError(WebDavErrorKind.PROTOCOL, 'invalid connection');
      return false;
    }
    const session: number = this.session;
    this.phase = WebDavImportPhase.CONNECTING;
    this.clearError();
    try {
      const effectivePassword: string = password.length > 0
        ? password : await this.repository.passwordFor(normalized.id);
      const client: WebDavClient = new WebDavClient(normalized, effectivePassword);
      await client.connect();
      if (this.isCancelled(session)) {
        return false;
      }
      this.phase = WebDavImportPhase.IDLE;
      this.host.showToast(I18n.t('webdav_test_success'), TOAST_DEFAULT_MS);
      return true;
    } catch (err) {
      if (!this.isCancelled(session)) {
        this.handleError(err);
        this.showErrorToast();
        this.phase = WebDavImportPhase.IDLE;
      }
      return false;
    }
  }

  async connectAndBrowse(connection: WebDavConnection): Promise<void> {
    const token: number = ++this.connectSession;
    this.closeConnectClient();
    this.closeActiveClient();
    this.connectingConnectionId = connection.id;
    this.phase = WebDavImportPhase.CONNECTING;
    this.clearError();
    const password: string = await this.repository.passwordFor(connection.id);
    if (token !== this.connectSession) {
      return;
    }
    const client: WebDavClient = new WebDavClient(connection, password);
    this.connectClient = client;
    try {
      await client.connect();
    } catch (err) {
      if (token !== this.connectSession) {
        client.close();
        return;
      }
      this.connectClient = undefined;
      this.connectingConnectionId = '';
      this.phase = WebDavImportPhase.IDLE;
      if (err instanceof WebDavError && err.kind === WebDavErrorKind.CANCELLED) {
        return;
      }
      this.handleError(err);
      if (this.errorKind === WebDavErrorKind.AUTH && this.browseOnly) {
        // 就地登录：不打开完整编辑表单，也不额外弹错误 Toast。
        this.showAuthPrompt(connection);
        return;
      }
      this.showErrorToast();
      if (this.errorKind === WebDavErrorKind.AUTH && !this.browseOnly) {
        const detail: string = this.errorDetail;
        this.startEdit(connection);
        this.setError(WebDavErrorKind.AUTH, detail);
      }
      return;
    }
    if (token !== this.connectSession) {
      client.close();
      return;
    }
    this.connectClient = undefined;
    this.activeConnection = connection;
    this.activeConnectionName = connection.name;
    this.activeConnectionId = connection.id;
    this.activeClient = client;
    this.pathStack = ['/'];
    this.phase = WebDavImportPhase.IDLE;
    const listed: boolean = await this.loadPath('/');
    if (token !== this.connectSession) {
      return;
    }
    if (!listed) {
      this.closeActiveClient();
      this.activeConnection = undefined;
      this.activeConnectionName = '';
      this.activeConnectionId = '';
      this.entries = [];
      this.currentPath = '/';
      this.pathStack = ['/'];
      this.phase = WebDavImportPhase.IDLE;
      this.connectingConnectionId = '';
      return;
    }
    this.connectingConnectionId = '';
    this.view = WebDavImportView.BROWSE;
  }

  /** 该连接是否为自签名 HTTPS；在线播放/在线元数据不支持。 */
  isSelfSignedTls(connectionId: string): boolean {
    const connection: WebDavConnection | undefined =
      findWebDavConnection(connectionId, this.connections, this.retiredConnections);
    return connection !== undefined && isSelfSignedTlsConnection(connection);
  }

  /** 解析任意已保存连接的在线播放地址；不要求当前正在浏览该连接。 */
  async resolveStreamSource(connectionId: string, remotePath: string): Promise<WebDavStreamSource | undefined> {
    let connection: WebDavConnection | undefined = undefined;
    for (let i = 0; i < this.connections.length; i++) {
      if (this.connections[i].id === connectionId) {
        connection = this.connections[i];
        break;
      }
    }
    if (connection === undefined) {
      return undefined;
    }
    return this.repository.streamSource(connection, remotePath);
  }

  async deleteConnection(connection: WebDavConnection): Promise<void> {
    this.retiredConnections.set(connection.id, cloneWebDavConnection(connection));
    this.connections = this.repository.removeConnections(this.host.getContext(), this.connections, connection);
    this.host.removeNasConnectionState(connection.id);
    await this.repository.removeSecret(connection.id);
    void this.refreshPasswordStatuses();
    if (this.connectingConnectionId === connection.id) {
      this.connectSession++;
      this.closeConnectClient();
      this.connectingConnectionId = '';
      this.phase = WebDavImportPhase.IDLE;
    }
    if (this.activeConnection !== undefined && this.activeConnection.id === connection.id) {
      this.closeActiveClient();
      this.activeConnection = undefined;
      this.activeConnectionName = '';
      this.activeConnectionId = '';
    }
  }

  /** 强制重写本机 NAS 连接行；实际上传由“强制同步”统一触发。 */
  forceUploadConnections(): Promise<number> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return Promise.resolve(-1);
    }
    const ids: string[] = this.repository.load(context).map(
      (connection: WebDavConnection): string => connection.id);
    const count: number = this.repository.forceUpload(context);
    if (count > 0) {
      this.host.markNasConnectionsPending(ids);
    }
    return Promise.resolve(count);
  }

  async enter(entry: WebDavEntry): Promise<void> {
    if (!entry.isDirectory || this.phase !== WebDavImportPhase.IDLE || this.activeClient === undefined) {
      return;
    }
    this.pathStack.push(entry.path);
    await this.loadPath(entry.path);
  }

  async goParent(): Promise<void> {
    if (this.phase !== WebDavImportPhase.IDLE || this.activeClient === undefined) {
      return;
    }
    if (this.pathStack.length > 1) {
      this.pathStack.pop();
    }
    const path: string = this.pathStack.length > 0 ? this.pathStack[this.pathStack.length - 1] : '/';
    await this.loadPath(path);
  }

  /** NAS 浏览器下拉刷新：保持当前远端路径，重新列目录。 */
  async refreshCurrentPath(): Promise<void> {
    if (this.activeClient === undefined || this.phase !== WebDavImportPhase.IDLE) {
      return;
    }
    await this.loadPath(this.currentPath);
  }

  async downloadAndImport(entries: WebDavEntry[]): Promise<void> {
    if (this.phase !== WebDavImportPhase.IDLE) {
      return;
    }
    if (this.host.isImporting() || this.host.isFolderSyncing()) {
      this.host.showToast(I18n.t('import_in_progress'), TOAST_DEFAULT_MS);
      return;
    }
    const connection: WebDavConnection | undefined = this.activeConnection;
    const client: WebDavClient | undefined = this.activeClient;
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (connection === undefined || client === undefined || context === undefined) {
      return;
    }
    const selected: WebDavEntry[] = entries;
    if (selected.length === 0) {
      return;
    }
    const session: number = this.session;
    this.cancelled = false;
    this.cancelCurrentOnly = false;
    this.phase = WebDavImportPhase.DOWNLOADING;
    this.clearError();
    this.progressBytes = 0;
    this.progressBytesTotal = 0;
    this.lastUiProgressAt = 0;
    this.currentEntryPath = '';
    this.importingPaths = [];
    try {
      await backgroundTaskCoordinator.retainOnDemandTransfer();
      this.backgroundHeld = true;
    } catch (err) {
      Logger.warn('WebDav', `background task setup skipped: ${(err as Error).message}`);
    }

    const existingKeys: Set<string> =
      buildExistingDownloadKeys(this.host.getSongs(), this.connections, this.retiredConnections);
    const request: WebDavDownloadRequest = new WebDavDownloadRequest();
    request.connection = connection;
    request.client = client;
    request.entries = selected;
    request.existingKeys = existingKeys;
    request.tempDir = this.tempDir(context);
    request.isCancelled = (): boolean => this.isCancelled(session);
    request.onEntryReset = (): void => {
      this.currentEntryPath = '';
      this.progressBytes = 0;
      this.progressBytesTotal = 0;
      this.lastUiProgressAt = 0;
    };
    request.onEntryStart = (entry: WebDavEntry): void => {
      this.currentEntryPath = entry.path;
      this.progressBytes = 0;
      this.progressBytesTotal = entry.size;
      this.lastUiProgressAt = 0;
    };
    request.onProgress = (entry: WebDavEntry, received: number, total: number): void => {
      if (this.session !== session) {
        return;
      }
      const now: number = Date.now();
      if (received >= total || now - this.lastUiProgressAt >= PROGRESS_UI_INTERVAL_MS) {
        this.lastUiProgressAt = now;
        this.progressBytes = received;
        this.progressBytesTotal = total > 0 ? total : entry.size;
      }
    };
    request.onTempFile = (path: string): void => {
      this.tempFiles.push(path);
    };

    try {
      const result: WebDavDownloadResult = await this.downloader.download(request);
      if (result.lastError !== undefined) {
        this.handleError(result.lastError);
      }
      if (this.isCancelled(session)) {
        if (this.cancelCurrentOnly) {
          if (result.cancelledAt >= 0 && result.cancelledAt + 1 < selected.length) {
            this.prependQueuedEntries(selected.slice(result.cancelledAt + 1));
          }
          if (result.sources.length > 0) {
            this.phase = WebDavImportPhase.IMPORTING;
            this.importingPaths = result.downloadedPaths;
            this.importInFlight = true;
            const partialStarted: boolean = await this.importer.importSources(result.sources, false);
            if (partialStarted) {
              this.markCompleted(result.downloadedPaths);
            }
          }
        }
        return;
      }
      if (result.sources.length === 0) {
        if (result.skipped > 0) {
          this.host.showToast(I18n.t('webdav_import_skipped', result.skipped), TOAST_DEFAULT_MS);
        } else if (result.failed > 0) {
          this.host.showToast(I18n.t('webdav_import_failed'), TOAST_DEFAULT_MS);
        }
        return;
      }
      this.phase = WebDavImportPhase.IMPORTING;
      this.importingPaths = result.downloadedPaths;
      this.importInFlight = true;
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
      await this.releaseBackground();
      if (this.importInFlight) {
        this.deleteTempFiles();
        this.importInFlight = false;
      }
      this.cancelCurrentOnly = false;
      if (this.session === session || this.phase === WebDavImportPhase.IMPORTING) {
        this.phase = WebDavImportPhase.IDLE;
        this.currentEntryPath = '';
        this.importingPaths = [];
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
    if (this.queueDraining || this.phase !== WebDavImportPhase.IDLE) {
      this.enqueueDownloads(files);
      return;
    }
    await this.runDownloadQueue(files);
  }

  private enqueueDownloads(entries: WebDavEntry[]): void {
    const added: number = this.downloadQueue.enqueue(entries);
    this.queuedPaths = this.downloadQueue.paths();
    if (added > 0) {
      this.host.showToast(I18n.t('webdav_download_queued'), TOAST_DEFAULT_MS);
    }
  }

  /** 当前下载被取消时，把同一批次未开始的条目插回队列最前面。 */
  private prependQueuedEntries(entries: WebDavEntry[]): void {
    this.downloadQueue.prepend(entries);
    this.queuedPaths = this.downloadQueue.paths();
  }

  private takeQueuedEntries(): WebDavEntry[] {
    const batch: WebDavEntry[] = this.downloadQueue.take();
    this.queuedPaths = this.downloadQueue.paths();
    return batch;
  }

  private clearDownloadQueue(): void {
    this.downloadQueue.clear();
    this.queuedPaths = [];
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

  private async loadPath(path: string): Promise<boolean> {
    const client: WebDavClient | undefined = this.activeClient;
    if (client === undefined) {
      return false;
    }
    const session: number = this.session;
    const connectSession: number = this.connectSession;
    this.phase = WebDavImportPhase.LISTING;
    this.clearError();
    try {
      const list: WebDavEntry[] = await client.list(path);
      if (this.session !== session || this.connectSession !== connectSession) {
        return false;
      }
      const items: WebDavBrowserItem[] = [];
      for (let i = 0; i < list.length; i++) {
        items.push(new WebDavBrowserItem(list[i]));
      }
      this.entries = items;
      this.currentPath = normalizeRemotePath(path);
      return true;
    } catch (err) {
      if (this.session !== session || this.connectSession !== connectSession) {
        return false;
      }
      if (err instanceof WebDavError && err.kind === WebDavErrorKind.CANCELLED) {
        return false;
      }
      this.handleError(err);
      this.showErrorToast();
      return false;
    } finally {
      if (this.session === session && this.connectSession === connectSession) {
        this.phase = WebDavImportPhase.IDLE;
      }
    }
  }

  private isCancelled(session: number): boolean {
    return this.cancelled || this.session !== session;
  }

  private tempDir(context: common.UIAbilityContext): string {
    return `${context.cacheDir}/${this.tempDirName}`;
  }

  private deleteTempFiles(): void {
    this.downloader.deleteFiles(this.tempFiles);
    this.tempFiles = [];
  }

  private closeActiveClient(): void {
    if (this.activeClient !== undefined) {
      this.activeClient.close();
      this.activeClient = undefined;
    }
  }

  private closeConnectClient(): void {
    if (this.connectClient !== undefined) {
      this.connectClient.close();
      this.connectClient = undefined;
    }
  }

  private resetBrowsing(): void {
    this.session++;
    this.connectSession++;
    this.closeConnectClient();
    this.closeActiveClient();
    this.connectingConnectionId = '';
    this.activeConnection = undefined;
    this.activeConnectionName = '';
    this.activeConnectionId = '';
    this.entries = [];
    this.currentPath = '/';
    this.pathStack = ['/'];
    this.view = WebDavImportView.LIST;
    this.phase = WebDavImportPhase.IDLE;
    this.clearError();
    this.clearProgress();
  }

  private async releaseBackground(): Promise<void> {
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

  private setError(kind: WebDavErrorKind, detail: string): void {
    this.errorKind = kind;
    this.errorDetail = detail;
  }

  private clearError(): void {
    this.errorKind = undefined;
    this.errorDetail = '';
  }

  private clearProgress(): void {
    this.progressBytes = 0;
    this.progressBytesTotal = 0;
    this.currentEntryPath = '';
    this.importingPaths = [];
  }

  private markCompleted(paths: string[]): void {
    if (paths.length === 0) {
      return;
    }
    const next: string[] = this.completedPaths.slice();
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
        const index: number = this.completedPaths.indexOf(path);
        if (index >= 0) {
          const remaining: string[] = this.completedPaths.slice();
          remaining.splice(index, 1);
          this.completedPaths = remaining;
        }
      }, COMPLETED_CHECK_MS);
      this.completedTimers.set(path, timer);
    }
    if (changed) {
      this.completedPaths = next;
    }
  }

  /** 指定连接是否正在下载/排队/导入；用于 NAS 根页连接行下载徽标。 */
  isConnectionDownloading(connectionId: string): boolean {
    if (connectionId.length === 0 || connectionId !== this.activeConnectionId) {
      return false;
    }
    return this.phase === WebDavImportPhase.DOWNLOADING ||
      this.phase === WebDavImportPhase.IMPORTING ||
      this.currentEntryPath.length > 0 ||
      this.queuedPaths.length > 0 ||
      this.importingPaths.length > 0;
  }

  isSongCompleted(song: Song): boolean {
    return song.remoteConnectionId === this.activeConnectionId &&
      song.sourcePath.length > 0 && this.completedPaths.indexOf(song.sourcePath) >= 0;
  }

  /** 歌曲是否正在导入本地曲库。 */
  isSongImporting(song: Song): boolean {
    return song.remoteConnectionId === this.activeConnectionId &&
      song.sourcePath.length > 0 && this.importingPaths.indexOf(song.sourcePath) >= 0;
  }

  /** 歌曲是否正在等待当前下载批次完成。 */
  isSongQueued(song: Song): boolean {
    return song.remoteConnectionId === this.activeConnectionId &&
      song.sourcePath.length > 0 && this.queuedPaths.indexOf(song.sourcePath) >= 0;
  }

  /** 当前歌曲的 NAS 下载进度；未在下载或不是当前条目时返回 -1。 */
  downloadProgressForSong(song: Song): number {
    if (this.phase !== WebDavImportPhase.DOWNLOADING ||
      song.remoteConnectionId !== this.activeConnectionId ||
      song.sourcePath.length === 0 || song.sourcePath !== this.currentEntryPath) {
      return -1;
    }
    if (this.progressBytesTotal <= 0) {
      return 0;
    }
    const ratio: number = this.progressBytes / this.progressBytesTotal;
    return Math.max(0, Math.min(1, ratio));
  }

  private handleError(err: Object): void {
    if (err instanceof WebDavError) {
      this.setError(err.kind, err.detail);
    } else {
      const error: BusinessError = err as BusinessError;
      this.setError(WebDavErrorKind.UNKNOWN, error.message);
    }
  }

  private showErrorToast(): void {
    const kind: WebDavErrorKind | undefined = this.errorKind;
    if (kind === undefined) {
      return;
    }
    let message: string = I18n.t('webdav_connect_failed');
    if (kind === WebDavErrorKind.AUTH) {
      message = I18n.t('webdav_auth_failed');
    } else if (kind === WebDavErrorKind.NOT_FOUND) {
      message = I18n.t('webdav_not_found');
    } else if (kind === WebDavErrorKind.UNSUPPORTED) {
      message = I18n.t('webdav_unsupported');
    } else if (kind === WebDavErrorKind.TIMEOUT) {
      message = I18n.t('webdav_timeout');
    } else if (kind === WebDavErrorKind.DNS) {
      message = I18n.t('webdav_dns_failed');
    } else if (kind === WebDavErrorKind.TLS) {
      message = I18n.t('webdav_tls_failed');
    } else if (kind === WebDavErrorKind.CLEARTEXT) {
      message = I18n.t('webdav_cleartext_blocked');
    } else if (kind === WebDavErrorKind.IO) {
      message = I18n.t('webdav_io_failed');
    } else if (kind === WebDavErrorKind.PROTOCOL) {
      message = I18n.t('webdav_protocol_failed');
    }
    this.host.showToast(message, TOAST_DEFAULT_MS);
  }
}
