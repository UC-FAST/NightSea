import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { withTimeout } from '../../common/AsyncTimeout';
import { Logger } from '../../common/Logger';
import { I18n } from '../../common/I18n';
import { TOAST_LONG_MS } from '../../common/UiTiming';
import { Song } from '../../model/Song';
import {
  DEFAULT_SMB_PORT,
  defaultWebDavPort,
  PROTOCOL_SMB,
  NasConnection,
  NasEntry,
  NasErrorKind
} from '../../model/NasConnection';
import { NasBrowserItem } from '../../model/NasBrowserItem';
import { ImportController } from '../../viewmodel/controllers/ImportController';
import { NasBrowseActions, NasBrowseController } from './NasBrowseController';
import { NasConnectionController } from './NasConnectionController';
import {
  NasCloudPullResult,
  NasConnectionRepository
} from './NasConnectionRepository';
import { NasDownloadController } from './NasDownloadController';
import { WebDavDiscoveryCandidate } from './WebDavDiscoveryRules';
import { SmbDiscoveryCandidate } from '../smb/SmbDiscoveryRules';
import { DlnaDiscoveryCandidate } from '../dlna/DlnaDiscoveryRules';
import { buildDlnaDraftConnection } from '../dlna/DlnaConnectionRules';
import {
  NasImportSession,
  NasImportHost,
  NasImportPhase,
  NasImportUiState,
  NasImportView
} from './NasImportSession';
import {
  cloneNasConnection,
  sameNasEndpoint
} from './NasImportRules';
import { NasPasswordState, NasPasswordStatus } from './NasPasswordState';
import { NasProbeOutcome, probeNasConnection } from './NasConnectionProbe';
import { findSavedNasConnection, isSelfSignedTlsFor } from './NasStreamRules';
import { NasStreamSource } from './NasStreamSource';
import { NasAuthPromptController } from './NasAuthPromptController';
import { NasSecretStore } from './NasSecretStore';
import { REMOTE_TEMP_DIR_NAME } from '../../common/LocalStorageNamingRules';

const CONTINUATION_NAS_PROBE_TIMEOUT_MS: number = 10000;

/**
 * NAS（WebDAV/SMB/DLNA）连接、浏览、下载与导入的状态机；UI 只读 @Trace 字段并调用方法。
 * 连接/密码/登录框、路径浏览、下载导入队列分别委托给子控制器，子控制器经 NasImportUiState 读写本类状态。
 */
@ObservedV2
export class NasImportController implements NasImportUiState, NasAuthPromptController {
  @Trace view: NasImportView = NasImportView.LIST;
  @Trace phase: NasImportPhase = NasImportPhase.IDLE;
  @Trace connections: NasConnection[] = [];
  @Trace passwordStatuses: NasPasswordStatus[] = [];
  @Trace entries: NasBrowserItem[] = [];
  @Trace editingConnection: NasConnection | undefined = undefined;
  @Trace activeConnectionName: string = '';
  @Trace activeConnectionId: string = '';
  /** 正在连接/首次列目录的连接 id；用于 NAS 连接行 loading。 */
  @Trace connectingConnectionId: string = '';
  @Trace currentPath: string = '/';
  @Trace errorKind: NasErrorKind | undefined = undefined;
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

  private readonly host: NasImportHost;
  private readonly repository: NasConnectionRepository = new NasConnectionRepository();
  private readonly core: NasImportSession;
  private readonly browser: NasBrowseController;
  private readonly connectionsController: NasConnectionController;
  private readonly downloads: NasDownloadController;
  private initialized: boolean = false;
  private addFormOnOpen: boolean = false;
  /** 从发现菜单进入新建表单时暂存的候选，由表单首次挂载消费。 */
  private pendingWebDavDiscoveryCandidate: WebDavDiscoveryCandidate | undefined = undefined;
  private pendingSmbDiscoveryCandidate: SmbDiscoveryCandidate | undefined = undefined;

  constructor(importer: ImportController, host: NasImportHost, tempDirName: string = REMOTE_TEMP_DIR_NAME,
    browseOnly: boolean = false) {
    this.host = host;
    this.core = new NasImportSession(this, host);
    const actions: NasBrowseActions = {
      showAuthPrompt: (connection: NasConnection): void => this.connectionsController.showAuthPrompt(connection),
      startEdit: (connection: NasConnection): void => this.startEdit(connection)
    };
    this.browser = new NasBrowseController(this.core, this.repository, browseOnly, actions);
    this.connectionsController = new NasConnectionController(this.core, this.repository, this.browser);
    this.downloads = new NasDownloadController(this.core, importer, tempDirName);
  }

  open(): void {
    const startInForm: boolean = this.addFormOnOpen;
    this.addFormOnOpen = false;
    this.pendingWebDavDiscoveryCandidate = undefined;
    this.pendingSmbDiscoveryCandidate = undefined;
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
    this.view = NasImportView.LIST;
    this.phase = NasImportPhase.IDLE;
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
    this.migrateSecretAliases(this.connections);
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
    const next: NasConnection[] = this.repository.load(context);
    this.connections = next;
    this.migrateSecretAliases(next);
    this.repository.clearPasswords();
    void this.connectionsController.refreshPasswordStatuses();
    if (this.phase !== NasImportPhase.IDLE) {
      return;
    }
    const active: NasConnection | undefined = this.core.activeConnection;
    if (active === undefined) {
      return;
    }
    let matched: NasConnection | undefined = undefined;
    for (let i = 0; i < next.length; i++) {
      if (next[i].id === active.id) {
        matched = next[i];
        break;
      }
    }
    if (matched === undefined || !sameNasEndpoint(active, matched)) {
      this.resetBrowsing();
      return;
    }
    this.core.activeConnection = matched;
    this.activeConnectionName = matched.name;
  }

  /** 版本兼容迁移（后续删除）：本机旧密码别名（nightsea.webdav.）后台迁移到新别名（nightsea.remote.）。 */
  private migrateSecretAliases(connections: NasConnection[]): void {
    const ids: string[] = [];
    for (let i = 0; i < connections.length; i++) {
      if (connections[i].id.length > 0) {
        ids.push(connections[i].id);
      }
    }
    if (ids.length === 0) {
      return;
    }
    NasSecretStore.migrateLegacyAliases(ids).catch((err: BusinessError) => {
      Logger.warn('Nas', `migrate secret aliases failed: ${err.message}`);
    });
  }

  /** 连接管理页下拉：主动拉取云端 NAS 表，然后重载本地列表。 */
  async pullFromCloud(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      this.host.showToast(I18n.t('cloud_sync_incomplete'), TOAST_LONG_MS);
      return;
    }
    let result: NasCloudPullResult = NasCloudPullResult.FAILED;
    try {
      result = await this.repository.pullFromCloud(context);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Nas', `pull connections failed: ${err.code} ${err.message}`);
    }
    this.refreshConnections();
    if (result === NasCloudPullResult.DISABLED) {
      this.host.showToast(I18n.t('cloud_sync_disabled'), TOAST_LONG_MS);
    } else if (result === NasCloudPullResult.FAILED) {
      this.host.showToast(I18n.t('cloud_sync_incomplete'), TOAST_LONG_MS);
    }
  }

  /** 连接是否已有密码；查询完成前返回 UNKNOWN，避免列表误报空密码。 */
  passwordStatusFor(connectionId: string): NasPasswordState {
    return this.connectionsController.passwordStatusFor(connectionId);
  }

  /** 只中止当前下载，不关闭浏览连接；用于面板内的「取消下载」。 */
  cancelDownload(): void {
    this.downloads.cancelDownload();
  }

  cancel(): void {
    const importing: boolean = this.core.importInFlight;
    this.pendingWebDavDiscoveryCandidate = undefined;
    this.pendingSmbDiscoveryCandidate = undefined;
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
      this.phase = NasImportPhase.IDLE;
    }
  }

  /** 表单是否为面板根视图（NAS 标签页直接添加连接）。 */
  isFormRoot(): boolean {
    return this.core.formAsRoot;
  }

  /** 面板内部返回；返回 false 时交给 SheetSession 关闭整个面板。 */
  handleBack(): boolean {
    if (this.phase === NasImportPhase.CONNECTING || this.phase === NasImportPhase.LISTING ||
      this.phase === NasImportPhase.DOWNLOADING || this.phase === NasImportPhase.IMPORTING) {
      return true;
    }
    if (this.view === NasImportView.BROWSE) {
      if (this.currentPath !== '/') {
        void this.goParent();
        return true;
      }
      this.view = NasImportView.LIST;
      this.core.closeActiveClient();
      this.core.activeConnection = undefined;
      this.activeConnectionName = '';
      this.activeConnectionId = '';
      this.entries = [];
      this.core.clearError();
      return true;
    }
    if (this.view === NasImportView.CHOOSE_PROTOCOL) {
      this.core.returnToProtocolChooser = false;
      if (this.core.formAsRoot) {
        return false;
      }
      this.pendingWebDavDiscoveryCandidate = undefined;
    this.pendingSmbDiscoveryCandidate = undefined;
      this.view = NasImportView.LIST;
      this.editingConnection = undefined;
      this.core.clearError();
      return true;
    }
    if (this.view === NasImportView.FORM) {
      if (this.core.returnToProtocolChooser) {
        this.returnToChooserFromForm();
        return true;
      }
      if (this.core.formAsRoot) {
        return false;
      }
      this.pendingWebDavDiscoveryCandidate = undefined;
    this.pendingSmbDiscoveryCandidate = undefined;
      this.view = NasImportView.LIST;
      this.editingConnection = undefined;
      this.core.clearError();
      return true;
    }
    return false;
  }

  /** 新建连接表单返回：回到协议选择页并保留原有的 formAsRoot 层级。 */
  private returnToChooserFromForm(): void {
    this.pendingWebDavDiscoveryCandidate = undefined;
    this.pendingSmbDiscoveryCandidate = undefined;
    this.editingConnection = undefined;
    this.core.clearError();
    this.core.returnToProtocolChooser = false;
    this.view = NasImportView.CHOOSE_PROTOCOL;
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
    this.pendingWebDavDiscoveryCandidate = undefined;
    this.pendingSmbDiscoveryCandidate = undefined;
    this.core.formAsRoot = asRoot;
    this.core.returnToProtocolChooser = false;
    this.editingConnection = undefined;
    this.view = NasImportView.CHOOSE_PROTOCOL;
    this.core.clearError();
  }

  chooseProtocolWebDav(): void {
    if (this.view !== NasImportView.CHOOSE_PROTOCOL) {
      return;
    }
    this.startAddWebDav(this.core.formAsRoot);
    this.core.returnToProtocolChooser = true;
  }

  chooseProtocolSmb(): void {
    if (this.view !== NasImportView.CHOOSE_PROTOCOL) {
      return;
    }
    this.startAddSmb(this.core.formAsRoot);
    this.core.returnToProtocolChooser = true;
  }

  chooseProtocolDlna(): void {
    if (this.view !== NasImportView.CHOOSE_PROTOCOL) {
      return;
    }
    this.startAddDlna(this.core.formAsRoot);
    this.core.returnToProtocolChooser = true;
  }

  startAddWebDav(asRoot: boolean = false): void {
    this.pendingWebDavDiscoveryCandidate = undefined;
    this.pendingSmbDiscoveryCandidate = undefined;
    const draft: NasConnection = new NasConnection();
    draft.rootPath = '/';
    draft.useTls = true;
    draft.port = defaultWebDavPort(true);
    this.core.formAsRoot = asRoot;
    this.core.returnToProtocolChooser = false;
    this.editingConnection = draft;
    this.view = NasImportView.FORM;
    this.core.clearError();
  }

  /** 新建 SMB 连接表单：默认端口 445，根路径首段填写共享名。 */
  startAddSmb(asRoot: boolean = false): void {
    this.pendingWebDavDiscoveryCandidate = undefined;
    this.pendingSmbDiscoveryCandidate = undefined;
    const draft: NasConnection = new NasConnection();
    draft.protocol = PROTOCOL_SMB;
    draft.rootPath = '/';
    draft.useTls = false;
    draft.allowSelfSigned = false;
    draft.port = DEFAULT_SMB_PORT;
    this.core.formAsRoot = asRoot;
    this.core.returnToProtocolChooser = false;
    this.editingConnection = draft;
    this.view = NasImportView.FORM;
    this.core.clearError();
  }

  /** 从局域网发现候选进入新建连接表单；候选由表单首次挂载消费并回填字段。 */
  startAddWebDavFromDiscovery(candidate: WebDavDiscoveryCandidate): void {
    this.startAddWebDav(this.core.formAsRoot);
    this.core.returnToProtocolChooser = true;
    this.pendingWebDavDiscoveryCandidate = candidate;
  }

  /** 新建 DLNA 连接表单；descriptionUrl/name 为空表示手动输入地址。 */
  startAddDlna(asRoot: boolean = false, descriptionUrl: string = '', name: string = ''): void {
    this.pendingWebDavDiscoveryCandidate = undefined;
    this.pendingSmbDiscoveryCandidate = undefined;
    this.core.formAsRoot = asRoot;
    this.core.returnToProtocolChooser = false;
    this.editingConnection = buildDlnaDraftConnection(descriptionUrl, name, '');
    this.view = NasImportView.FORM;
    this.core.clearError();
  }

  /** 从 DLNA 发现候选进入表单，回填设备名称与描述地址。 */
  startAddFromDlnaCandidate(candidate: DlnaDiscoveryCandidate): void {
    this.startAddDlna(this.core.formAsRoot, candidate.descriptionUrl, candidate.name);
    this.core.returnToProtocolChooser = true;
  }

  /** 从局域网 SMB 发现候选进入新建连接表单；候选由表单首次挂载消费并回填字段。 */
  startAddFromSmbCandidate(candidate: SmbDiscoveryCandidate): void {
    this.startAddSmb(this.core.formAsRoot);
    this.core.returnToProtocolChooser = true;
    this.pendingSmbDiscoveryCandidate = candidate;
  }

  /** 连接表单首次挂载时取出待回填的发现候选（一次消费）。 */
  takePendingWebDavDiscoveryCandidate(): WebDavDiscoveryCandidate | undefined {
    const candidate: WebDavDiscoveryCandidate | undefined = this.pendingWebDavDiscoveryCandidate;
    this.pendingWebDavDiscoveryCandidate = undefined;
    return candidate;
  }

  /** 连接表单首次挂载时取出待回填的 SMB 发现候选（一次消费）。 */
  takePendingSmbDiscoveryCandidate(): SmbDiscoveryCandidate | undefined {
    const candidate: SmbDiscoveryCandidate | undefined = this.pendingSmbDiscoveryCandidate;
    this.pendingSmbDiscoveryCandidate = undefined;
    return candidate;
  }

  startEdit(connection: NasConnection): void {
    this.pendingWebDavDiscoveryCandidate = undefined;
    this.pendingSmbDiscoveryCandidate = undefined;
    this.core.formAsRoot = false;
    this.core.returnToProtocolChooser = false;
    this.editingConnection = cloneNasConnection(connection);
    this.view = NasImportView.FORM;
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

  saveConnection(draft: NasConnection, password: string): Promise<boolean> {
    return this.connectionsController.saveConnection(draft, password);
  }

  /** 使用当前表单值做一次连接测试；不保存连接、密码或浏览状态。 */
  testConnection(draft: NasConnection, password: string): Promise<boolean> {
    return this.connectionsController.testConnection(draft, password);
  }

  connectAndBrowse(connection: NasConnection): Promise<void> {
    return this.browser.connectAndBrowse(connection);
  }

  /** 该连接是否为自签名 HTTPS；在线播放/在线元数据不支持。 */
  isSelfSignedTls(connectionId: string): boolean {
    return isSelfSignedTlsFor(connectionId, this.connections, this.core.retiredConnections);
  }

  /** 解析任意已保存连接的在线播放地址（SMB 经本机 HTTP 桥接返回回环地址）。 */
  resolveStreamSource(connectionId: string, remotePath: string): Promise<NasStreamSource | undefined> {
    return this.repository.streamSourceFor(this.connections, connectionId, remotePath);
  }

  /** 接续登录框保存用户名/密码：只更新本机连接与密钥，不触发浏览跳转。 */
  saveAuthCredential(connection: NasConnection, username: string,
    password: string): Promise<NasConnection | undefined> {
    return this.connectionsController.saveAuthCredential(connection, username, password);
  }

  /** 接续目标端连接预检：读取本机密码并执行一次三协议通用 connect；超时/异常按不可用处理。 */
  async probeConnectionAccess(connectionId: string): Promise<NasProbeOutcome> {
    const connection: NasConnection | undefined =
      findSavedNasConnection(connectionId, this.connections);
    if (connection === undefined) {
      return NasProbeOutcome.UNAVAILABLE;
    }
    const password: string = await this.repository.passwordFor(connection.id);
    try {
      return await withTimeout(probeNasConnection(connection, password),
        CONTINUATION_NAS_PROBE_TIMEOUT_MS, 'nas continuation probe');
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Nas', `probe continuation connection failed: ${err.message}`);
      return NasProbeOutcome.UNAVAILABLE;
    }
  }

  deleteConnection(connection: NasConnection): Promise<void> {
    return this.connectionsController.deleteConnection(connection);
  }

  /** 强制重写本机 NAS 连接行；实际上传由“强制同步”统一触发。 */
  forceUploadConnections(): Promise<number> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return Promise.resolve(-1);
    }
    const ids: string[] = this.repository.load(context).map(
      (connection: NasConnection): string => connection.id);
    const count: number = this.repository.forceUpload(context);
    if (count > 0) {
      this.host.markNasConnectionsPending(ids);
    }
    return Promise.resolve(count);
  }

  enter(entry: NasEntry): Promise<void> {
    return this.browser.enter(entry);
  }

  goParent(): Promise<void> {
    return this.browser.goParent();
  }

  /** NAS 浏览器下拉刷新：保持当前远端路径，重新列目录。 */
  refreshCurrentPath(): Promise<void> {
    return this.browser.refreshCurrentPath();
  }

  downloadAndImport(entries: NasEntry[]): Promise<void> {
    return this.downloads.downloadAndImport(entries);
  }

  downloadEntries(entries: NasEntry[]): Promise<void> {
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
    this.view = NasImportView.LIST;
    this.phase = NasImportPhase.IDLE;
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
    return this.phase === NasImportPhase.DOWNLOADING ||
      this.phase === NasImportPhase.IMPORTING ||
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
    if (this.phase !== NasImportPhase.DOWNLOADING ||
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
