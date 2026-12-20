import { normalizeRemotePath } from '../../common/RemotePath';
import {
  NasConnection,
  NasEntry,
  NasError,
  NasErrorKind
} from '../../model/NasConnection';
import { NasBrowserItem } from '../../model/NasBrowserItem';
import { NasClient } from './NasClient';
import { nasConnectionContextName } from './NasErrorMapping';
import { NasConnectionRepository } from './NasConnectionRepository';
import { NasImportSession, NasImportPhase, NasImportUiState, NasImportView } from './NasImportSession';

/** 浏览会话在认证失败时回调主控制器/连接控制器的动作。 */
export interface NasBrowseActions {
  showAuthPrompt: (connection: NasConnection) => void;
  startEdit: (connection: NasConnection) => void;
}

/** NAS（WebDAV/SMB/DLNA）路径浏览会话：连接、列目录、进入/返回上级、下拉刷新；路径栈归本类持有。 */
export class NasBrowseController {
  private readonly core: NasImportSession;
  private readonly ui: NasImportUiState;
  private readonly repository: NasConnectionRepository;
  private readonly browseOnly: boolean;
  private readonly actions: NasBrowseActions;
  private pathStack: string[] = ['/'];

  constructor(core: NasImportSession, repository: NasConnectionRepository, browseOnly: boolean,
    actions: NasBrowseActions) {
    this.core = core;
    this.ui = core.ui;
    this.repository = repository;
    this.browseOnly = browseOnly;
    this.actions = actions;
  }

  resetPathStack(): void {
    this.pathStack = ['/'];
  }

  async connectAndBrowse(connection: NasConnection): Promise<void> {
    const token: number = ++this.core.connectSession;
    this.core.closeConnectClient();
    this.core.closeActiveClient();
    this.ui.connectingConnectionId = connection.id;
    this.ui.phase = NasImportPhase.CONNECTING;
    this.core.clearError();
    const password: string = await this.repository.passwordFor(connection.id);
    if (token !== this.core.connectSession) {
      return;
    }
    const client: NasClient = new NasClient(connection, password);
    this.core.connectClient = client;
    try {
      await client.connect();
    } catch (err) {
      if (token !== this.core.connectSession) {
        client.close();
        return;
      }
      this.core.connectClient = undefined;
      this.ui.connectingConnectionId = '';
      this.ui.phase = NasImportPhase.IDLE;
      if (err instanceof NasError && err.kind === NasErrorKind.CANCELLED) {
        return;
      }
      const contextName: string = nasConnectionContextName(connection.name, connection.host);
      this.core.handleError(err, contextName);
      if (this.ui.errorKind === NasErrorKind.AUTH && this.browseOnly) {
        // 就地登录：不打开完整编辑表单，也不额外弹错误 Toast。
        this.actions.showAuthPrompt(connection);
        return;
      }
      this.core.showErrorToast();
      if (this.ui.errorKind === NasErrorKind.AUTH && !this.browseOnly) {
        const detail: string = this.ui.errorDetail;
        this.actions.startEdit(connection);
        this.core.setError(NasErrorKind.AUTH, detail, contextName);
      }
      return;
    }
    if (token !== this.core.connectSession) {
      client.close();
      return;
    }
    this.core.connectClient = undefined;
    this.core.activeConnection = connection;
    this.ui.activeConnectionName = connection.name;
    this.ui.activeConnectionId = connection.id;
    this.core.activeClient = client;
    this.pathStack = ['/'];
    this.ui.phase = NasImportPhase.IDLE;
    const listed: boolean = await this.loadPath('/');
    if (token !== this.core.connectSession) {
      return;
    }
    if (!listed) {
      this.core.closeActiveClient();
      this.core.activeConnection = undefined;
      this.ui.activeConnectionName = '';
      this.ui.activeConnectionId = '';
      this.ui.entries = [];
      this.ui.currentPath = '/';
      this.pathStack = ['/'];
      this.ui.phase = NasImportPhase.IDLE;
      this.ui.connectingConnectionId = '';
      return;
    }
    this.ui.connectingConnectionId = '';
    this.ui.view = NasImportView.BROWSE;
  }

  async enter(entry: NasEntry): Promise<void> {
    if (!entry.isDirectory || this.ui.phase !== NasImportPhase.IDLE || this.core.activeClient === undefined) {
      return;
    }
    this.pathStack.push(entry.path);
    await this.loadPath(entry.path);
  }

  async goParent(): Promise<void> {
    if (this.ui.phase !== NasImportPhase.IDLE || this.core.activeClient === undefined) {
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
    if (this.core.activeClient === undefined || this.ui.phase !== NasImportPhase.IDLE) {
      return;
    }
    await this.loadPath(this.ui.currentPath);
  }

  private async loadPath(path: string): Promise<boolean> {
    const client: NasClient | undefined = this.core.activeClient;
    if (client === undefined) {
      return false;
    }
    const session: number = this.core.session;
    const connectSession: number = this.core.connectSession;
    this.ui.phase = NasImportPhase.LISTING;
    this.core.clearError();
    try {
      const list: NasEntry[] = await client.list(path);
      if (this.core.session !== session || this.core.connectSession !== connectSession) {
        return false;
      }
      const items: NasBrowserItem[] = [];
      for (let i = 0; i < list.length; i++) {
        items.push(new NasBrowserItem(list[i]));
      }
      this.ui.entries = items;
      this.ui.currentPath = normalizeRemotePath(path);
      return true;
    } catch (err) {
      if (this.core.session !== session || this.core.connectSession !== connectSession) {
        return false;
      }
      if (err instanceof NasError && err.kind === NasErrorKind.CANCELLED) {
        return false;
      }
      this.core.handleError(err, this.ui.activeConnectionName);
      this.core.showErrorToast();
      return false;
    } finally {
      if (this.core.session === session && this.core.connectSession === connectSession) {
        this.ui.phase = NasImportPhase.IDLE;
      }
    }
  }
}
