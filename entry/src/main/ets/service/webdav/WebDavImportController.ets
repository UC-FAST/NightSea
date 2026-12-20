import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { I18n } from '../../common/I18n';
import { TOAST_LONG_MS } from '../../common/Timing';
import { defaultWebDavPort } from '../../common/WebDavPath';
import { Song } from '../../model/Song';
import {
  WebDavConnection,
  WebDavEntry,
  WebDavErrorKind
} from '../../model/WebDavConnection';
import { WebDavBrowserItem } from '../../model/WebDavBrowserItem';
import { ImportController } from '../../viewmodel/controllers/ImportController';
import { WebDavBrowseActions, WebDavBrowseController } from './WebDavBrowseController';
import { WebDavConnectionController } from './WebDavConnectionController';
import {
  WebDavCloudPullResult,
  WebDavConnectionRepository
} from './WebDavConnectionRepository';
import { WebDavDownloadController } from './WebDavDownloadController';
import { WebDavDiscoveryCandidate } from './WebDavDiscoveryRules';
import { DlnaDiscoveryCandidate } from '../dlna/DlnaDiscoveryRules';
import { buildDlnaDraftConnection } from '../dlna/DlnaConnectionRules';
import {
  WebDavImportCore,
  WebDavImportHost,
  WebDavImportPhase,
  WebDavImportUiState,
  WebDavImportView
} from './WebDavImportCore';
import {
  cloneWebDavConnection,
  sameWebDavEndpoint
} from './WebDavImportRules';
import { WebDavPasswordState, WebDavPasswordStatus } from './WebDavPasswordState';
import { isSelfSignedTlsFor } from './WebDavStreamRules';
import { WebDavStreamSource } from './WebDavStreamSource';
import { WebDavAuthPromptController } from './WebDavAuthPromptController';

export { WebDavImportHost, WebDavImportPhase, WebDavImportView } from './WebDavImportCore';

/**
 * WebDAV 连接、浏览、下载与导入的状态机；UI 只读 @Trace 字段并调用方法。
 * 连接/密码/登录框、路径浏览、下载导入队列分别委托给子控制器，子控制器经 WebDavImportUiState 读写本类状态。
 */
@ObservedV2
export class WebDavImportController implements WebDavImportUiState, WebDavAuthPromptController {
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
  @Trace errorConnectionName: string = '';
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

  private readonly host: WebDavImportHost;
  private readonly repository: WebDavConnectionRepository = new WebDavConnectionRepository();
  private readonly core: WebDavImportCore;
  private readonly browser: WebDavBrowseController;
  private readonly connectionsController: WebDavConnectionController;
  private readonly downloads: WebDavDownloadController;
  private initialized: boolean = false;
  private addFormOnOpen: boolean = false;
  /** 从发现菜单进入新建表单时暂存的候选，由表单首次挂载消费。 */
  private pendingDiscoveryCandidate: WebDavDiscoveryCandidate | undefined = undefined;

  constructor(importer: ImportController, host: WebDavImportHost, tempDirName: string = 'webdav',
    browseOnly: boolean = false) {
    this.host = host;
    this.core = new WebDavImportCore(this, host);
    const actions: WebDavBrowseActions = {
      showAuthPrompt: (connection: WebDavConnection): void => this.connectionsController.showAuthPrompt(connection),
      startEdit: (connection: WebDavConnection): void => this.startEdit(connection)
    };
    this.browser = new WebDavBrowseController(this.core, this.repository, browseOnly, actions);
    this.connectionsController = new WebDavConnectionController(this.core, this.repository, this.browser);
    this.downloads = new WebDavDownloadController(this.core, importer, tempDirName);
  }

  open(): void {
    const startInForm: boolean = this.addFormOnOpen;
    this.addFormOnOpen = false;
    this.pendingDiscoveryCandidate = undefined;
    this.core.formAsRoot = false;
    this.core.returnToProtocolChooser = false;
    this.core.session++;
    this.core.connectSession++;
    this.core.cancelled = false;
    this.core.closeConnectClient();
    this.core.closeActiveClient();
    this.connectingConnectionId = '';
    if (!this.core.importInFlight) {
      this.downloads.deleteTempFiles();
    }
    this.view = WebDavImportView.LIST;
    this.phase = WebDavImportPhase.IDLE;
    this.entries = [];
    this.passwordStatuses = [];
    this.editingConnection = undefined;
    this.cancelAuthPrompt();
    this.core.activeConnection = undefined;
    this.activeConnectionName = '';
    this.activeConnectionId = '';
    this.currentPath = '/';
    this.browser.resetPathStack();
    this.core.clearError();
    this.clearProgress();
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return;
    }
    this.connections = this.repository.load(context);
    void this.connectionsController.refreshPasswordStatuses();
    if (!this.core.importInFlight) {
      this.downloads.cleanupStale(context);
    }
    if (startInForm) {
      this.startChooseProtocol(true);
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
    void this.connectionsController.refreshPasswordStatuses();
    if (this.phase !== WebDavImportPhase.IDLE) {
      return;
    }
    const active: WebDavConnection | undefined = this.core.activeConnection;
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
    this.core.activeConnection = matched;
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
    return this.connectionsController.passwordStatusFor(connectionId);
  }

  /** 只中止当前下载，不关闭浏览连接；用于面板内的「取消下载」。 */
  cancelDownload(): void {
    this.downloads.cancelDownload();
  }

  cancel(): void {
    const importing: boolean = this.core.importInFlight;
    this.pendingDiscoveryCandidate = undefined;
    this.core.cancelled = true;
    this.cancelAuthPrompt();
    this.core.formAsRoot = false;
    this.core.returnToProtocolChooser = false;
    this.core.cancelCurrentOnly = false;
    this.downloads.clearDownloadQueue();
    this.core.session++;
    this.core.connectSession++;
    this.core.closeActiveClient();
    this.core.closeConnectClient();
    this.connectingConnectionId = '';
    if (!importing) {
      this.downloads.deleteTempFiles();
    }
    void this.downloads.releaseBackground();
    if (!importing) {
      this.phase = WebDavImportPhase.IDLE;
    }
  }

  /** 表单是否为面板根视图（NAS 标签页直接添加连接）。 */
  isFormRoot(): boolean {
    return this.core.formAsRoot;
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
      this.core.closeActiveClient();
      this.core.activeConnection = undefined;
      this.activeConnectionName = '';
      this.activeConnectionId = '';
      this.entries = [];
      this.core.clearError();
      return true;
    }
    if (this.view === WebDavImportView.CHOOSE_PROTOCOL) {
      this.core.returnToProtocolChooser = false;
      if (this.core.formAsRoot) {
        return false;
      }
      this.pendingDiscoveryCandidate = undefined;
      this.view = WebDavImportView.LIST;
      this.editingConnection = undefined;
      this.core.clearError();
      return true;
    }
    if (this.view === WebDavImportView.FORM) {
      if (this.core.returnToProtocolChooser) {
        this.returnToChooserFromForm();
        return true;
      }
      if (this.core.formAsRoot) {
        return false;
      }
      this.pendingDiscoveryCandidate = undefined;
      this.view = WebDavImportView.LIST;
      this.editingConnection = undefined;
      this.core.clearError();
      return true;
    }
    return false;
  }

  /** 新建连接表单返回：回到协议选择页并保留原有的 formAsRoot 层级。 */
  private returnToChooserFromForm(): void {
    this.pendingDiscoveryCandidate = undefined;
    this.editingConnection = undefined;
    this.core.clearError();
    this.core.returnToProtocolChooser = false;
    this.view = WebDavImportView.CHOOSE_PROTOCOL;
  }

  /** 曲库标签页关闭二级浏览：取消当前会话并回到连接列表。 */
  closeBrowse(): void {
    if (this.core.importInFlight) {
      return;
    }
    this.core.cancelled = true;
    this.downloads.deleteTempFiles();
    this.resetBrowsing();
  }

  /** NAS 页「添加连接」：下一次打开面板时先进入协议选择。 */
  requestAddFormOnOpen(): void {
    this.addFormOnOpen = true;
  }

  /** 添加连接前先选择协议；asRoot 表示表单保存后直接关闭面板。 */
  startChooseProtocol(asRoot: boolean = false): void {
    this.pendingDiscoveryCandidate = undefined;
    this.core.formAsRoot = asRoot;
    this.core.returnToProtocolChooser = false;
    this.editingConnection = undefined;
    this.view = WebDavImportView.CHOOSE_PROTOCOL;
    this.core.clearError();
  }

  chooseProtocolWebDav(): void {
    if (this.view !== WebDavImportView.CHOOSE_PROTOCOL) {
      return;
    }
    this.startAdd(this.core.formAsRoot);
    this.core.returnToProtocolChooser = true;
  }

  chooseProtocolDlna(): void {
    if (this.view !== WebDavImportView.CHOOSE_PROTOCOL) {
      return;
    }
    this.startAddDlna(this.core.formAsRoot);
    this.core.returnToProtocolChooser = true;
  }

  startAdd(asRoot: boolean = false): void {
    this.pendingDiscoveryCandidate = undefined;
    const draft: WebDavConnection = new WebDavConnection();
    draft.rootPath = '/';
    draft.useTls = true;
    draft.port = defaultWebDavPort(true);
    this.core.formAsRoot = asRoot;
    this.core.returnToProtocolChooser = false;
    this.editingConnection = draft;
    this.view = WebDavImportView.FORM;
    this.core.clearError();
  }

  /** 从局域网发现候选进入新建连接表单；候选由表单首次挂载消费并回填字段。 */
  startAddFromDiscovery(candidate: WebDavDiscoveryCandidate): void {
    this.startAdd(this.core.formAsRoot);
    this.core.returnToProtocolChooser = true;
    this.pendingDiscoveryCandidate = candidate;
  }

  /** 新建 DLNA 连接表单；descriptionUrl/name 为空表示手动输入地址。 */
  startAddDlna(asRoot: boolean = false, descriptionUrl: string = '', name: string = ''): void {
    this.pendingDiscoveryCandidate = undefined;
    this.core.formAsRoot = asRoot;
    this.core.returnToProtocolChooser = false;
    this.editingConnection = buildDlnaDraftConnection(descriptionUrl, name, '');
    this.view = WebDavImportView.FORM;
    this.core.clearError();
  }

  /** 从 DLNA 发现候选进入表单，回填设备名称与描述地址。 */
  startAddFromDlnaCandidate(candidate: DlnaDiscoveryCandidate): void {
    this.startAddDlna(this.core.formAsRoot, candidate.descriptionUrl, candidate.name);
    this.core.returnToProtocolChooser = true;
  }

  /** 连接表单首次挂载时取出待回填的发现候选（一次消费）。 */
  takePendingDiscoveryCandidate(): WebDavDiscoveryCandidate | undefined {
    const candidate: WebDavDiscoveryCandidate | undefined = this.pendingDiscoveryCandidate;
    this.pendingDiscoveryCandidate = undefined;
    return candidate;
  }

  startEdit(connection: WebDavConnection): void {
    this.pendingDiscoveryCandidate = undefined;
    this.core.formAsRoot = false;
    this.core.returnToProtocolChooser = false;
    this.editingConnection = cloneWebDavConnection(connection);
    this.view = WebDavImportView.FORM;
    this.core.clearError();
  }

  /** 关闭认证失败登录框；调用方决定是否重试连接。 */
  cancelAuthPrompt(): void {
    this.connectionsController.cancelAuthPrompt();
  }

  /** 保存登录框输入的用户名与密码，成功后立即重试浏览。 */
  submitAuthPrompt(username: string, password: string): Promise<boolean> {
    return this.connectionsController.submitAuthPrompt(username, password);
  }

  saveConnection(draft: WebDavConnection, password: string): Promise<boolean> {
    return this.connectionsController.saveConnection(draft, password);
  }

  /** 使用当前表单值做一次连接测试；不保存连接、密码或浏览状态。 */
  testConnection(draft: WebDavConnection, password: string): Promise<boolean> {
    return this.connectionsController.testConnection(draft, password);
  }

  connectAndBrowse(connection: WebDavConnection): Promise<void> {
    return this.browser.connectAndBrowse(connection);
  }

  /** 该连接是否为自签名 HTTPS；在线播放/在线元数据不支持。 */
  isSelfSignedTls(connectionId: string): boolean {
    return isSelfSignedTlsFor(connectionId, this.connections, this.core.retiredConnections);
  }

  /** 解析任意已保存连接的在线播放地址；不要求当前正在浏览该连接。 */
  resolveStreamSource(connectionId: string, remotePath: string): Promise<WebDavStreamSource | undefined> {
    return this.repository.streamSourceFor(this.connections, connectionId, remotePath);
  }

  deleteConnection(connection: WebDavConnection): Promise<void> {
    return this.connectionsController.deleteConnection(connection);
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

  enter(entry: WebDavEntry): Promise<void> {
    return this.browser.enter(entry);
  }

  goParent(): Promise<void> {
    return this.browser.goParent();
  }

  /** NAS 浏览器下拉刷新：保持当前远端路径，重新列目录。 */
  refreshCurrentPath(): Promise<void> {
    return this.browser.refreshCurrentPath();
  }

  downloadAndImport(entries: WebDavEntry[]): Promise<void> {
    return this.downloads.downloadAndImport(entries);
  }

  downloadEntries(entries: WebDavEntry[]): Promise<void> {
    return this.downloads.downloadEntries(entries);
  }

  private resetBrowsing(): void {
    this.core.session++;
    this.core.connectSession++;
    this.core.closeConnectClient();
    this.core.closeActiveClient();
    this.connectingConnectionId = '';
    this.core.activeConnection = undefined;
    this.activeConnectionName = '';
    this.activeConnectionId = '';
    this.entries = [];
    this.currentPath = '/';
    this.browser.resetPathStack();
    this.core.returnToProtocolChooser = false;
    this.view = WebDavImportView.LIST;
    this.phase = WebDavImportPhase.IDLE;
    this.core.clearError();
    this.clearProgress();
  }

  private clearProgress(): void {
    this.progressBytes = 0;
    this.progressBytesTotal = 0;
    this.currentEntryPath = '';
    this.importingPaths = [];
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
}
