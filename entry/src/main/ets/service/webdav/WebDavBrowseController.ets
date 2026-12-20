import { normalizeRemotePath } from '../../common/WebDavPath';
import {
  WebDavConnection,
  WebDavEntry,
  WebDavError,
  WebDavErrorKind
} from '../../model/WebDavConnection';
import { WebDavBrowserItem } from '../../model/WebDavBrowserItem';
import { WebDavClient } from './WebDavClient';
import { webDavConnectionContextName } from './WebDavErrorMapping';
import { WebDavConnectionRepository } from './WebDavConnectionRepository';
import { WebDavImportCore, WebDavImportPhase, WebDavImportUiState, WebDavImportView } from './WebDavImportCore';

/** 浏览会话在认证失败时回调主控制器/连接控制器的动作。 */
export interface WebDavBrowseActions {
  showAuthPrompt: (connection: WebDavConnection) => void;
  startEdit: (connection: WebDavConnection) => void;
}

/** WebDAV 路径浏览会话：连接、列目录、进入/返回上级、下拉刷新；路径栈归本类持有。 */
export class WebDavBrowseController {
  private readonly core: WebDavImportCore;
  private readonly ui: WebDavImportUiState;
  private readonly repository: WebDavConnectionRepository;
  private readonly browseOnly: boolean;
  private readonly actions: WebDavBrowseActions;
  private pathStack: string[] = ['/'];

  constructor(core: WebDavImportCore, repository: WebDavConnectionRepository, browseOnly: boolean,
    actions: WebDavBrowseActions) {
    this.core = core;
    this.ui = core.ui;
    this.repository = repository;
    this.browseOnly = browseOnly;
    this.actions = actions;
  }

  resetPathStack(): void {
    this.pathStack = ['/'];
  }

  async connectAndBrowse(connection: WebDavConnection): Promise<void> {
    const token: number = ++this.core.connectSession;
    this.core.closeConnectClient();
    this.core.closeActiveClient();
    this.ui.connectingConnectionId = connection.id;
    this.ui.phase = WebDavImportPhase.CONNECTING;
    this.core.clearError();
    const password: string = await this.repository.passwordFor(connection.id);
    if (token !== this.core.connectSession) {
      return;
    }
    const client: WebDavClient = new WebDavClient(connection, password);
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
      this.ui.phase = WebDavImportPhase.IDLE;
      if (err instanceof WebDavError && err.kind === WebDavErrorKind.CANCELLED) {
        return;
      }
      const contextName: string = webDavConnectionContextName(connection.name, connection.host);
      this.core.handleError(err, contextName);
      if (this.ui.errorKind === WebDavErrorKind.AUTH && this.browseOnly) {
        // 就地登录：不打开完整编辑表单，也不额外弹错误 Toast。
        this.actions.showAuthPrompt(connection);
        return;
      }
      this.core.showErrorToast();
      if (this.ui.errorKind === WebDavErrorKind.AUTH && !this.browseOnly) {
        const detail: string = this.ui.errorDetail;
        this.actions.startEdit(connection);
        this.core.setError(WebDavErrorKind.AUTH, detail, contextName);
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
    this.ui.phase = WebDavImportPhase.IDLE;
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
      this.ui.phase = WebDavImportPhase.IDLE;
      this.ui.connectingConnectionId = '';
      return;
    }
    this.ui.connectingConnectionId = '';
    this.ui.view = WebDavImportView.BROWSE;
  }

  async enter(entry: WebDavEntry): Promise<void> {
    if (!entry.isDirectory || this.ui.phase !== WebDavImportPhase.IDLE || this.core.activeClient === undefined) {
      return;
    }
    this.pathStack.push(entry.path);
    await this.loadPath(entry.path);
  }

  async goParent(): Promise<void> {
    if (this.ui.phase !== WebDavImportPhase.IDLE || this.core.activeClient === undefined) {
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
    if (this.core.activeClient === undefined || this.ui.phase !== WebDavImportPhase.IDLE) {
      return;
    }
    await this.loadPath(this.ui.currentPath);
  }

  private async loadPath(path: string): Promise<boolean> {
    const client: WebDavClient | undefined = this.core.activeClient;
    if (client === undefined) {
      return false;
    }
    const session: number = this.core.session;
    const connectSession: number = this.core.connectSession;
    this.ui.phase = WebDavImportPhase.LISTING;
    this.core.clearError();
    try {
      const list: WebDavEntry[] = await client.list(path);
      if (this.core.session !== session || this.core.connectSession !== connectSession) {
        return false;
      }
      const items: WebDavBrowserItem[] = [];
      for (let i = 0; i < list.length; i++) {
        items.push(new WebDavBrowserItem(list[i]));
      }
      this.ui.entries = items;
      this.ui.currentPath = normalizeRemotePath(path);
      return true;
    } catch (err) {
      if (this.core.session !== session || this.core.connectSession !== connectSession) {
        return false;
      }
      if (err instanceof WebDavError && err.kind === WebDavErrorKind.CANCELLED) {
        return false;
      }
      this.core.handleError(err, this.ui.activeConnectionName);
      this.core.showErrorToast();
      return false;
    } finally {
      if (this.core.session === session && this.core.connectSession === connectSession) {
        this.ui.phase = WebDavImportPhase.IDLE;
      }
    }
  }
}
