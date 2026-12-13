import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { Logger } from '../../common/Logger';
import { I18n } from '../../common/I18n';
import { TOAST_DEFAULT_MS } from '../../common/Timing';
import { ensureDir } from '../../common/FileUtil';
import { fileStem } from '../../common/FolderPath';
import {
  guessAudioExtension,
  normalizeRemotePath,
  remoteFolderName,
  remoteKey
} from '../../common/WebDavPath';
import { parseWebDavSourceValue, WebDavSourceRef, webDavStableFileKey } from '../../common/WebDavDedup';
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
import { ImportController, ImportSource } from '../../viewmodel/controllers/ImportController';
import { MusicFolderService } from '../MusicFolderService';
import { backgroundTaskCoordinator } from '../BackgroundTaskCoordinator';
import { WebDavClient } from './WebDavClient';
import { WebDavConnectionStore } from './WebDavConnectionStore';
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
}

const PROGRESS_UI_INTERVAL_MS: number = 200;
const COMPLETED_CHECK_MS: number = 1200;

function sameWebDavEndpoint(left: WebDavConnection, right: WebDavConnection): boolean {
  return left.host === right.host && left.port === right.port && left.basePath === right.basePath &&
    left.username === right.username && left.useTls === right.useTls &&
    left.allowSelfSigned === right.allowSelfSigned;
}

function cloneConnection(connection: WebDavConnection): WebDavConnection {
  const copy: WebDavConnection = new WebDavConnection();
  copy.id = connection.id;
  copy.name = connection.name;
  copy.host = connection.host;
  copy.port = connection.port;
  copy.basePath = connection.basePath;
  copy.username = connection.username;
  copy.useTls = connection.useTls;
  copy.allowSelfSigned = connection.allowSelfSigned;
  return copy;
}

/** WebDAV 连接、浏览、下载与导入的状态机；UI 只读 @Trace 字段并调用方法。 */
@ObservedV2
export class WebDavImportController {
  @Trace view: WebDavImportView = WebDavImportView.LIST;
  @Trace phase: WebDavImportPhase = WebDavImportPhase.IDLE;
  @Trace connections: WebDavConnection[] = [];
  @Trace entries: WebDavBrowserItem[] = [];
  @Trace editingConnection: WebDavConnection | undefined = undefined;
  @Trace activeConnectionName: string = '';
  @Trace activeConnectionId: string = '';
  /** 正在连接/首次列目录的连接 id；用于 NAS 连接行 loading。 */
  @Trace connectingConnectionId: string = '';
  @Trace currentPath: string = '/';
  @Trace errorKind: WebDavErrorKind | undefined = undefined;
  @Trace errorDetail: string = '';
  @Trace progressDone: number = 0;
  @Trace progressTotal: number = 0;
  @Trace progressBytes: number = 0;
  @Trace progressBytesTotal: number = 0;
  @Trace currentName: string = '';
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
  private readonly store: WebDavConnectionStore = new WebDavConnectionStore();
  private readonly passwordCache: Map<string, string> = new Map<string, string>();
  private activeConnection: WebDavConnection | undefined = undefined;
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
  private queuedEntries: WebDavEntry[] = [];
  private queueDraining: boolean = false;
  private lastUiProgressAt: number = 0;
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
    this.editingConnection = undefined;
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
    this.store.init(context);
    this.connections = this.store.load();
    if (!this.importInFlight) {
      this.cleanupStaleTemp(context);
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
    this.store.init(context);
    const next: WebDavConnection[] = this.store.load();
    this.connections = next;
    this.passwordCache.clear();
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
    draft.basePath = '/';
    draft.useTls = true;
    this.formAsRoot = asRoot;
    this.editingConnection = draft;
    this.view = WebDavImportView.FORM;
    this.clearError();
  }

  startEdit(connection: WebDavConnection): void {
    this.formAsRoot = false;
    this.editingConnection = cloneConnection(connection);
    this.view = WebDavImportView.FORM;
    this.clearError();
  }

  async saveConnection(draft: WebDavConnection, password: string): Promise<boolean> {
    const normalized: WebDavConnection = normalizeWebDavConnection(draft);
    if (!isValidWebDavConnection(normalized)) {
      this.setError(WebDavErrorKind.PROTOCOL, 'invalid connection');
      this.phase = WebDavImportPhase.IDLE;
      return false;
    }
    this.clearError();
    const store: WebDavConnectionStore | undefined = this.readyStore();
    if (store === undefined) {
      this.setError(WebDavErrorKind.IO, 'preferences unavailable');
      this.phase = WebDavImportPhase.IDLE;
      return false;
    }
    if (normalized.id.length === 0) {
      normalized.id = store.generateId();
    }
    const existingPassword: string = password.length > 0 ? password : await this.passwordFor(normalized.id);
    this.passwordCache.set(normalized.id, existingPassword);
    if (existingPassword.length > 0) {
      try {
        await WebDavSecretStore.save(normalized.id, existingPassword);
      } catch (err) {
        const error: BusinessError = err as BusinessError;
        Logger.warn('WebDav', `save secret failed: ${error.code} ${error.message}`);
        this.host.showToast(I18n.t('webdav_secret_save_failed'), TOAST_DEFAULT_MS);
      }
    }
    const next: WebDavConnection[] = [];
    for (let i = 0; i < this.connections.length; i++) {
      if (this.connections[i].id !== normalized.id) {
        next.push(this.connections[i]);
      }
    }
    next.push(normalized);
    next.sort((a: WebDavConnection, b: WebDavConnection): number => a.name.localeCompare(b.name));
    this.connections = next;
    store.save(next);
    this.formAsRoot = false;
    this.editingConnection = undefined;
    this.view = WebDavImportView.LIST;
    this.phase = WebDavImportPhase.IDLE;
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
      const effectivePassword: string = password.length > 0 ? password : await this.passwordFor(normalized.id);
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
    const password: string = await this.passwordFor(connection.id);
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
    const connection: WebDavConnection | undefined = this.connectionForId(connectionId);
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
    const password: string = await this.passwordFor(connectionId);
    const client: WebDavClient = new WebDavClient(connection, password);
    return client.streamSource(remotePath);
  }

  async deleteConnection(connection: WebDavConnection): Promise<void> {
    this.retiredConnections.set(connection.id, cloneConnection(connection));
    const next: WebDavConnection[] = [];
    for (let i = 0; i < this.connections.length; i++) {
      if (this.connections[i].id !== connection.id) {
        next.push(this.connections[i]);
      }
    }
    this.connections = next;
    const store: WebDavConnectionStore | undefined = this.readyStore();
    if (store !== undefined) {
      store.save(next);
    }
    this.passwordCache.delete(connection.id);
    await WebDavSecretStore.remove(connection.id);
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

  toggleSelect(item: WebDavBrowserItem): void {
    if (item.entry.isDirectory) {
      return;
    }
    item.selected = !item.selected;
  }

  selectAll(): void {
    for (let i = 0; i < this.entries.length; i++) {
      if (!this.entries[i].entry.isDirectory) {
        this.entries[i].selected = true;
      }
    }
  }

  clearSelection(): void {
    for (let i = 0; i < this.entries.length; i++) {
      this.entries[i].selected = false;
    }
  }

  selectedCount(): number {
    let count: number = 0;
    for (let i = 0; i < this.entries.length; i++) {
      if (this.entries[i].selected) {
        count++;
      }
    }
    return count;
  }

  private connectionForId(connectionId: string): WebDavConnection | undefined {
    for (let i = 0; i < this.connections.length; i++) {
      if (this.connections[i].id === connectionId) {
        return this.connections[i];
      }
    }
    return this.retiredConnections.get(connectionId);
  }

  /** 用已导入歌曲的远端来源构建稳定键；不依赖 connectionId 相同。 */
  private buildExistingDownloadKeys(songs: Song[]): Set<string> {
    const keys: Set<string> = new Set<string>();
    for (let i = 0; i < songs.length; i++) {
      const source: WebDavSourceRef | undefined = parseWebDavSourceValue(songs[i].sourcePath);
      if (source === undefined) {
        continue;
      }
      const owner: WebDavConnection | undefined = this.connectionForId(source.connectionId);
      if (owner === undefined) {
        continue;
      }
      const folder: WebDavSourceRef | undefined = parseWebDavSourceValue(songs[i].sourceFolder);
      const basePath: string = folder !== undefined ? folder.path : owner.basePath;
      keys.add(webDavStableFileKey(owner, basePath, source.path));
    }
    return keys;
  }

  async downloadAndImport(entries?: WebDavEntry[]): Promise<void> {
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
    const selected: WebDavEntry[] = entries !== undefined ? entries : this.selectedEntries();
    if (selected.length === 0) {
      return;
    }
    const session: number = this.session;
    this.cancelled = false;
    this.cancelCurrentOnly = false;
    this.phase = WebDavImportPhase.DOWNLOADING;
    this.clearError();
    this.progressDone = 0;
    this.progressTotal = selected.length;
    this.progressBytes = 0;
    this.progressBytesTotal = 0;
    this.lastUiProgressAt = 0;
    this.currentName = '';
    this.currentEntryPath = '';
    this.importingPaths = [];
    try {
      await backgroundTaskCoordinator.retainOnDemandTransfer();
      this.backgroundHeld = true;
    } catch (err) {
      Logger.warn('WebDav', `background task setup skipped: ${(err as Error).message}`);
    }

    const songs: Song[] = this.host.getSongs();
    const existingKeys: Set<string> = this.buildExistingDownloadKeys(songs);

    const sources: ImportSource[] = [];
    const downloadedPaths: string[] = [];
    let skipped: number = 0;
    let failed: number = 0;
    let cancelledAt: number = -1;
    const sessionAtStart: number = session;
    try {
      for (let i = 0; i < selected.length; i++) {
        if (this.isCancelled(sessionAtStart)) {
          cancelledAt = i;
          break;
        }
        const entry: WebDavEntry = selected[i];
        this.currentEntryPath = '';
        this.currentName = '';
        this.progressBytes = 0;
        this.progressBytesTotal = 0;
        this.lastUiProgressAt = 0;
        const logicalSource: string = remoteKey(connection.id, entry.path);
        const identityKey: string = MusicFolderService.dedupKey(logicalSource);
        const entryKey: string = webDavStableFileKey(connection, connection.basePath, entry.path);
        if (existingKeys.has(entryKey)) {
          skipped++;
          continue;
        }
        const extension: string = guessAudioExtension(entry.name, entry.mimeType);
        const tempPath: string = `${this.tempDir(context)}/${util.generateRandomUUID()}.${extension}`;
        this.currentEntryPath = entry.path;
        this.currentName = entry.name;
        this.progressBytes = 0;
        this.progressBytesTotal = entry.size;
        try {
          ensureDir(this.tempDir(context));
          await client.download(entry, tempPath,
            (received: number, total: number): void => {
              if (this.session !== sessionAtStart) {
                return;
              }
              const now: number = Date.now();
              if (received >= total || now - this.lastUiProgressAt >= PROGRESS_UI_INTERVAL_MS) {
                this.lastUiProgressAt = now;
                this.progressBytes = received;
                this.progressBytesTotal = total > 0 ? total : entry.size;
              }
            },
            (): boolean => this.isCancelled(sessionAtStart));
          const source: ImportSource = new ImportSource();
          source.uri = tempPath;
          source.identityKey = identityKey;
          source.folderName = remoteFolderName(connection.basePath, entry.path);
          source.sourceFolder = `webdav://${connection.id}${normalizeRemotePath(connection.basePath)}`;
          source.size = entry.size;
          source.modifiedAt = entry.modifiedAt;
          source.logicalSourcePath = logicalSource;
          const title: string = fileStem(entry.name);
          source.title = title.length > 0 ? title : entry.name;
          source.useFolderImport = true;
          source.copyToSandbox = true;
          sources.push(source);
          downloadedPaths.push(entry.path);
          this.tempFiles.push(tempPath);
        } catch (err) {
          if (err instanceof WebDavError && err.kind === WebDavErrorKind.CANCELLED) {
            cancelledAt = i;
            break;
          }
          failed++;
          this.handleError(err);
          Logger.warn('WebDav', `download skipped: ${entry.path}`);
        }
        this.progressDone = i + 1;
      }
      if (this.isCancelled(sessionAtStart)) {
        if (this.cancelCurrentOnly) {
          if (cancelledAt >= 0 && cancelledAt + 1 < selected.length) {
            this.prependQueuedEntries(selected.slice(cancelledAt + 1));
          }
          if (sources.length > 0) {
            this.phase = WebDavImportPhase.IMPORTING;
            this.importingPaths = downloadedPaths;
            this.importInFlight = true;
            const partialStarted: boolean = await this.importer.importSources(sources, false);
            if (partialStarted) {
              this.markCompleted(downloadedPaths);
            }
          }
        }
        return;
      }
      if (sources.length === 0) {
        if (skipped > 0) {
          this.host.showToast(I18n.t('webdav_import_skipped', skipped), TOAST_DEFAULT_MS);
        } else if (failed > 0) {
          this.host.showToast(I18n.t('webdav_import_failed'), TOAST_DEFAULT_MS);
        }
        return;
      }
      this.phase = WebDavImportPhase.IMPORTING;
      this.importingPaths = downloadedPaths;
      this.importInFlight = true;
      const started: boolean = await this.importer.importSources(sources, false);
      if (started) {
        this.markCompleted(downloadedPaths);
        this.clearSelection();
      } else {
        this.host.showToast(I18n.t('import_in_progress'), TOAST_DEFAULT_MS);
      }
      if (failed > 0) {
        this.host.showToast(I18n.t('webdav_download_partial', failed), TOAST_DEFAULT_MS);
      }
      if (skipped > 0) {
        this.host.showToast(I18n.t('webdav_import_skipped', skipped), TOAST_DEFAULT_MS);
      }
    } finally {
      await this.releaseBackground();
      if (this.importInFlight) {
        this.deleteTempFiles();
        this.importInFlight = false;
      }
      this.cancelCurrentOnly = false;
      if (this.session === sessionAtStart || this.phase === WebDavImportPhase.IMPORTING) {
        this.phase = WebDavImportPhase.IDLE;
        this.currentName = '';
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
    let added: number = 0;
    for (let i = 0; i < entries.length; i++) {
      if (this.queuedPaths.indexOf(entries[i].path) >= 0) {
        continue;
      }
      this.queuedEntries.push(entries[i]);
      this.queuedPaths = this.queuedPaths.concat([entries[i].path]);
      added++;
    }
    if (added > 0) {
      this.host.showToast(I18n.t('webdav_download_queued'), TOAST_DEFAULT_MS);
    }
  }

  /** 当前下载被取消时，把同一批次未开始的条目插回队列最前面。 */
  private prependQueuedEntries(entries: WebDavEntry[]): void {
    const accepted: WebDavEntry[] = [];
    const paths: string[] = [];
    for (let i = 0; i < entries.length; i++) {
      if (this.queuedPaths.indexOf(entries[i].path) >= 0) {
        continue;
      }
      accepted.push(entries[i]);
      paths.push(entries[i].path);
    }
    if (accepted.length === 0) {
      return;
    }
    this.queuedEntries = accepted.concat(this.queuedEntries);
    this.queuedPaths = paths.concat(this.queuedPaths);
  }

  private takeQueuedEntries(): WebDavEntry[] {
    const batch: WebDavEntry[] = this.queuedEntries;
    this.queuedEntries = [];
    this.queuedPaths = [];
    return batch;
  }

  private clearDownloadQueue(): void {
    this.queuedEntries = [];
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

  private selectedEntries(): WebDavEntry[] {
    const result: WebDavEntry[] = [];
    for (let i = 0; i < this.entries.length; i++) {
      if (!this.entries[i].entry.isDirectory && this.entries[i].selected) {
        result.push(this.entries[i].entry);
      }
    }
    return result;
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

  private async passwordFor(connectionId: string): Promise<string> {
    if (connectionId.length === 0) {
      return '';
    }
    const cached: string | undefined = this.passwordCache.get(connectionId);
    if (cached !== undefined) {
      return cached;
    }
    try {
      const password: string = await WebDavSecretStore.load(connectionId);
      this.passwordCache.set(connectionId, password);
      return password;
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      Logger.warn('WebDav', `load secret failed: ${error.code} ${error.message}`);
      return '';
    }
  }

  private isCancelled(session: number): boolean {
    return this.cancelled || this.session !== session;
  }

  private readyStore(): WebDavConnectionStore | undefined {
    if (!this.store.available()) {
      const context: common.UIAbilityContext | undefined = this.host.getContext();
      if (context === undefined) {
        return undefined;
      }
      this.store.init(context);
    }
    return this.store.available() ? this.store : undefined;
  }

  private tempDir(context: common.UIAbilityContext): string {
    return `${context.cacheDir}/${this.tempDirName}`;
  }

  private cleanupStaleTemp(context: common.UIAbilityContext): void {
    const dir: string = this.tempDir(context);
    try {
      if (!fileIo.accessSync(dir)) {
        return;
      }
      const names: string[] = fileIo.listFileSync(dir);
      for (let i = 0; i < names.length; i++) {
        try {
          fileIo.unlinkSync(`${dir}/${names[i]}`);
        } catch (err) { // silent-ok: 清理单个残留文件失败不影响启动
        }
      }
    } catch (err) {
      Logger.warn('WebDav', `cleanup temp failed: ${(err as BusinessError).message}`);
    }
  }

  private deleteTempFiles(): void {
    for (let i = 0; i < this.tempFiles.length; i++) {
      try {
        if (fileIo.accessSync(this.tempFiles[i])) {
          fileIo.unlinkSync(this.tempFiles[i]);
        }
      } catch (err) { // silent-ok: 清理下载临时文件失败不影响结果
      }
    }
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
    this.progressDone = 0;
    this.progressTotal = 0;
    this.progressBytes = 0;
    this.progressBytesTotal = 0;
    this.currentName = '';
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

  /** 歌曲是否刚完成下载与导入，短暂显示完成标记。 */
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
