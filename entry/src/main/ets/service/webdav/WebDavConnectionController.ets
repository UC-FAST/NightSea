import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { I18n } from '../../common/I18n';
import { TOAST_DEFAULT_MS } from '../../common/Timing';
import {
  isValidWebDavConnection,
  normalizeWebDavConnection,
  WebDavConnection,
  WebDavError,
  WebDavErrorKind
} from '../../model/WebDavConnection';
import { WebDavBrowseController } from './WebDavBrowseController';
import { WebDavClient } from './WebDavClient';
import { webDavConnectionContextName } from './WebDavErrorMapping';
import { WebDavConnectionRepository, WebDavConnectionSaveResult } from './WebDavConnectionRepository';
import {
  WebDavImportCore, WebDavImportHost, WebDavImportPhase, WebDavImportUiState, WebDavImportView
} from './WebDavImportCore';
import { cloneWebDavConnection } from './WebDavImportRules';
import {
  resolveWebDavPasswordState, WebDavPasswordState, WebDavPasswordStatus
} from './WebDavPasswordState';
import { WebDavSecretStore } from './WebDavSecretStore';
import {
  buildDlnaConnection,
  descriptionUrlForDlnaDraft,
  isDlnaConnection,
  isValidDlnaConnection,
  isValidDlnaDescriptionUrl
} from '../dlna/DlnaConnectionRules';
import { fetchDlnaDeviceConfig } from '../dlna/DlnaDescriptionFetcher';
import { clearDlnaCacheForConnection } from '../dlna/DlnaCatalogCache';

/** WebDAV 连接保存/测试/删除、密码状态与认证失败登录框。 */
export class WebDavConnectionController {
  private readonly core: WebDavImportCore;
  private readonly ui: WebDavImportUiState;
  private readonly host: WebDavImportHost;
  private readonly repository: WebDavConnectionRepository;
  private readonly browser: WebDavBrowseController;
  private authPromptConnection: WebDavConnection | undefined = undefined;
  private passwordStatusSession: number = 0;

  constructor(core: WebDavImportCore, repository: WebDavConnectionRepository, browser: WebDavBrowseController) {
    this.core = core;
    this.ui = core.ui;
    this.host = core.host;
    this.repository = repository;
    this.browser = browser;
  }

  /** 连接是否已有密码；查询完成前返回 UNKNOWN，避免列表误报空密码。 */
  passwordStatusFor(connectionId: string): WebDavPasswordState {
    for (let i = 0; i < this.ui.passwordStatuses.length; i++) {
      if (this.ui.passwordStatuses[i].connectionId === connectionId) {
        return this.ui.passwordStatuses[i].state;
      }
    }
    return WebDavPasswordState.UNKNOWN;
  }

  /** 逐个查询本机 AssetStore，并与云端 hasPassword 标记合成展示状态。 */
  async refreshPasswordStatuses(): Promise<void> {
    const session: number = ++this.passwordStatusSession;
    const snapshot: WebDavConnection[] = this.ui.connections.slice();
    this.ui.passwordStatuses = [];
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
    this.ui.passwordStatuses = next;
  }

  /** 认证失败时就地弹出登录框；不进入完整编辑表单。 */
  showAuthPrompt(connection: WebDavConnection): void {
    const cloned: WebDavConnection = cloneWebDavConnection(connection);
    this.authPromptConnection = cloned;
    this.ui.authPromptConnectionName = cloned.name;
    this.ui.authPromptHost = cloned.host;
    this.ui.authPromptUsername = cloned.username;
    this.ui.authPromptError = '';
    this.ui.authPromptBusy = false;
    this.ui.authPromptEditing = false;
    this.ui.authPromptVisible = true;
  }

  /** 关闭认证失败登录框；调用方决定是否重试连接。 */
  cancelAuthPrompt(): void {
    this.ui.authPromptVisible = false;
    this.authPromptConnection = undefined;
    this.ui.authPromptConnectionName = '';
    this.ui.authPromptHost = '';
    this.ui.authPromptUsername = '';
    this.ui.authPromptError = '';
    this.ui.authPromptBusy = false;
    this.ui.authPromptEditing = false;
  }

  /** 保存登录框输入的用户名与密码，成功后立即重试浏览。 */
  async submitAuthPrompt(username: string, password: string): Promise<boolean> {
    if (this.ui.authPromptBusy) {
      return false;
    }
    const source: WebDavConnection | undefined = this.authPromptConnection;
    if (source === undefined) {
      return false;
    }
    const trimmedUsername: string = username.trim();
    if (trimmedUsername.length === 0 || password.length === 0) {
      this.ui.authPromptError = I18n.t('webdav_login_required');
      return false;
    }
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      this.ui.authPromptError = I18n.t('webdav_io_failed');
      return false;
    }
    const updated: WebDavConnection = cloneWebDavConnection(source);
    updated.username = trimmedUsername;
    updated.hasPassword = true;
    this.ui.authPromptBusy = true;
    this.ui.authPromptError = '';
    try {
      const result: WebDavConnectionSaveResult =
        await this.repository.save(context, updated, password);
      if (!result.saved) {
        this.ui.authPromptError = I18n.t('webdav_io_failed');
        return false;
      }
      this.ui.connections = result.connections;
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
      await this.browser.connectAndBrowse(savedConnection);
      if (this.ui.view === WebDavImportView.BROWSE && this.ui.activeConnectionId === savedConnection.id) {
        this.cancelAuthPrompt();
        return true;
      }
      // 重试未进入浏览态：登录框保持挂载，错误直接显示在框内。
      if (this.ui.errorKind === WebDavErrorKind.AUTH) {
        this.ui.authPromptError = I18n.t('webdav_auth_failed');
      } else if (this.ui.errorKind !== undefined) {
        this.ui.authPromptError = I18n.t('webdav_connect_failed');
      }
      return false;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('WebDav', `save auth prompt failed: ${err.code} ${err.message}`);
      this.ui.authPromptError = I18n.t('webdav_io_failed');
      return false;
    } finally {
      this.ui.authPromptBusy = false;
    }
  }

  /** 解析 DLNA 表单草稿：拉取设备描述并构造完整连接；失败抛出 WebDavError。 */
  private async resolveDlnaDraft(draft: WebDavConnection): Promise<WebDavConnection> {
    const descriptionUrl: string = descriptionUrlForDlnaDraft(draft);
    if (!isValidDlnaDescriptionUrl(descriptionUrl)) {
      throw new WebDavError(WebDavErrorKind.PROTOCOL, 'invalid description url');
    }
    const config = await fetchDlnaDeviceConfig(descriptionUrl);
    return buildDlnaConnection(config, draft.id, draft.name);
  }

  async saveConnection(draft: WebDavConnection, password: string): Promise<boolean> {
    let normalized: WebDavConnection;
    const contextName: string = webDavConnectionContextName(draft.name, draft.host);
    if (isDlnaConnection(draft)) {
      try {
        normalized = await this.resolveDlnaDraft(draft);
      } catch (err) {
        this.core.handleError(err, contextName);
        this.ui.phase = WebDavImportPhase.IDLE;
        return false;
      }
      if (!isValidDlnaConnection(normalized)) {
        this.core.setError(WebDavErrorKind.PROTOCOL, 'invalid dlna connection', contextName);
        this.ui.phase = WebDavImportPhase.IDLE;
        return false;
      }
    } else {
      normalized = normalizeWebDavConnection(draft);
      if (!isValidWebDavConnection(normalized)) {
        this.core.setError(WebDavErrorKind.PROTOCOL, 'invalid connection', contextName);
        this.ui.phase = WebDavImportPhase.IDLE;
        return false;
      }
    }
    this.core.clearError();
    const closeAfterSave: boolean = this.core.formAsRoot;
    const result: WebDavConnectionSaveResult =
      await this.repository.save(this.host.getContext(), normalized, password);
    if (!result.saved) {
      this.core.setError(WebDavErrorKind.IO, 'preferences unavailable', contextName);
      this.ui.phase = WebDavImportPhase.IDLE;
      return false;
    }
    this.ui.connections = result.connections;
    if (result.changed) {
      this.host.markNasConnectionsPending([normalized.id]);
    }
    void this.refreshPasswordStatuses();
    if (result.secretSaveFailed) {
      this.host.showToast(I18n.t('webdav_secret_save_failed'), TOAST_DEFAULT_MS);
    }
    this.core.formAsRoot = false;
    this.core.returnToProtocolChooser = false;
    this.ui.phase = WebDavImportPhase.IDLE;
    if (closeAfterSave) {
      // NAS 标签页根表单：不切连接管理列表，由调用方关闭面板返回标签页。
      return true;
    }
    this.ui.editingConnection = undefined;
    this.ui.view = WebDavImportView.LIST;
    return true;
  }

  /** 使用当前表单值做一次连接测试；不保存连接、密码或浏览状态。 */
  async testConnection(draft: WebDavConnection, password: string): Promise<boolean> {
    if (this.ui.phase !== WebDavImportPhase.IDLE) {
      return false;
    }
    const session: number = this.core.session;
    this.ui.phase = WebDavImportPhase.CONNECTING;
    this.core.clearError();
    try {
      const normalized: WebDavConnection = isDlnaConnection(draft)
        ? await this.resolveDlnaDraft(draft) : normalizeWebDavConnection(draft);
      if (isDlnaConnection(normalized) ? !isValidDlnaConnection(normalized)
        : !isValidWebDavConnection(normalized)) {
        throw new WebDavError(WebDavErrorKind.PROTOCOL, 'invalid connection');
      }
      const effectivePassword: string = isDlnaConnection(normalized) ? '' : (password.length > 0
        ? password : await this.repository.passwordFor(normalized.id));
      const client: WebDavClient = new WebDavClient(normalized, effectivePassword);
      await client.connect();
      client.close();
      if (this.core.isCancelled(session)) {
        return false;
      }
      this.ui.phase = WebDavImportPhase.IDLE;
      this.host.showToast(I18n.t('webdav_test_success'), TOAST_DEFAULT_MS);
      return true;
    } catch (err) {
      if (!this.core.isCancelled(session)) {
        this.core.handleError(err, webDavConnectionContextName(draft.name, draft.host));
        this.core.showErrorToast();
        this.ui.phase = WebDavImportPhase.IDLE;
      }
      return false;
    }
  }

  async deleteConnection(connection: WebDavConnection): Promise<void> {
    this.core.retiredConnections.set(connection.id, cloneWebDavConnection(connection));
    clearDlnaCacheForConnection(connection.id);
    this.ui.connections = this.repository.removeConnections(this.host.getContext(), connection);
    this.host.removeNasConnectionState(connection.id);
    await this.repository.removeSecret(connection.id);
    void this.refreshPasswordStatuses();
    if (this.ui.connectingConnectionId === connection.id) {
      this.core.connectSession++;
      this.core.closeConnectClient();
      this.ui.connectingConnectionId = '';
      this.ui.phase = WebDavImportPhase.IDLE;
    }
    if (this.core.activeConnection !== undefined && this.core.activeConnection.id === connection.id) {
      this.core.closeActiveClient();
      this.core.activeConnection = undefined;
      this.ui.activeConnectionName = '';
      this.ui.activeConnectionId = '';
    }
  }
}
