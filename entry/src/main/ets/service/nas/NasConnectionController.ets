import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { I18n } from '../../common/I18n';
import { TOAST_DEFAULT_MS } from '../../common/UiTiming';
import {
  isValidNasConnection,
  normalizeNasConnection,
  NasConnection,
  NasError,
  NasErrorKind
} from '../../model/NasConnection';
import { NasBrowseController } from './NasBrowseController';
import { NasClient } from './NasClient';
import { nasConnectionContextName } from './NasErrorMapping';
import { NasConnectionRepository, NasConnectionSaveResult } from './NasConnectionRepository';
import {
  NasImportSession, NasImportHost, NasImportPhase, NasImportUiState, NasImportView
} from './NasImportSession';
import { cloneNasConnection } from './NasImportRules';
import {
  resolveNasPasswordState, NasPasswordState, NasPasswordStatus
} from './NasPasswordState';
import { NasSecretStore } from './NasSecretStore';
import {
  buildDlnaConnection,
  descriptionUrlForDlnaDraft,
  isDlnaConnection,
  isValidDlnaConnection,
  isValidDlnaDescriptionUrl
} from '../dlna/DlnaConnectionRules';
import { fetchDlnaDeviceConfig } from '../dlna/DlnaDescriptionFetcher';
import { clearDlnaCacheForConnection } from '../dlna/DlnaCatalogCache';

/** NAS（WebDAV/SMB/DLNA）连接保存/测试/删除、密码状态与认证失败登录框。 */
export class NasConnectionController {
  private readonly core: NasImportSession;
  private readonly ui: NasImportUiState;
  private readonly host: NasImportHost;
  private readonly repository: NasConnectionRepository;
  private readonly browser: NasBrowseController;
  private authPromptConnection: NasConnection | undefined = undefined;
  private passwordStatusSession: number = 0;

  constructor(core: NasImportSession, repository: NasConnectionRepository, browser: NasBrowseController) {
    this.core = core;
    this.ui = core.ui;
    this.host = core.host;
    this.repository = repository;
    this.browser = browser;
  }

  /** 连接是否已有密码；查询完成前返回 UNKNOWN，避免列表误报空密码。 */
  passwordStatusFor(connectionId: string): NasPasswordState {
    for (let i = 0; i < this.ui.passwordStatuses.length; i++) {
      if (this.ui.passwordStatuses[i].connectionId === connectionId) {
        return this.ui.passwordStatuses[i].state;
      }
    }
    return NasPasswordState.UNKNOWN;
  }

  /** 逐个查询本机 AssetStore，并与云端 hasPassword 标记合成展示状态。 */
  async refreshPasswordStatuses(): Promise<void> {
    const session: number = ++this.passwordStatusSession;
    const snapshot: NasConnection[] = this.ui.connections.slice();
    this.ui.passwordStatuses = [];
    const next: NasPasswordStatus[] = [];
    for (let i = 0; i < snapshot.length; i++) {
      const connection: NasConnection = snapshot[i];
      const localHasPassword: boolean | undefined = await NasSecretStore.has(connection.id);
      if (session !== this.passwordStatusSession) {
        return;
      }
      const status: NasPasswordStatus = new NasPasswordStatus();
      status.connectionId = connection.id;
      status.state = resolveNasPasswordState(localHasPassword, connection.hasPassword);
      next.push(status);
    }
    if (session !== this.passwordStatusSession) {
      return;
    }
    this.ui.passwordStatuses = next;
  }

  /** 认证失败时就地弹出登录框；不进入完整编辑表单。 */
  showAuthPrompt(connection: NasConnection): void {
    if (!this.host.isNasTabPageActive()) {
      Logger.info('Nas', 'auth prompt skipped: NAS tab page is not active');
      this.cancelAuthPrompt();
      return;
    }
    const cloned: NasConnection = cloneNasConnection(connection);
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
    const source: NasConnection | undefined = this.authPromptConnection;
    if (source === undefined) {
      return false;
    }
    const trimmedUsername: string = username.trim();
    if (trimmedUsername.length === 0 || password.length === 0) {
      this.ui.authPromptError = I18n.t('nas_login_required');
      return false;
    }
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      this.ui.authPromptError = I18n.t('nas_io_failed');
      return false;
    }
    const updated: NasConnection = cloneNasConnection(source);
    updated.username = trimmedUsername;
    updated.hasPassword = true;
    this.ui.authPromptBusy = true;
    this.ui.authPromptError = '';
    try {
      const result: NasConnectionSaveResult =
        await this.repository.save(context, updated, password);
      if (!result.saved) {
        this.ui.authPromptError = I18n.t('nas_io_failed');
        return false;
      }
      this.ui.connections = result.connections;
      if (result.changed) {
        this.host.markNasConnectionsPending([updated.id]);
      }
      void this.refreshPasswordStatuses();
      if (result.secretSaveFailed) {
        this.host.showToast(I18n.t('nas_secret_save_failed'), TOAST_DEFAULT_MS);
      }
      let savedConnection: NasConnection = updated;
      for (let i = 0; i < result.connections.length; i++) {
        if (result.connections[i].id === updated.id) {
          savedConnection = result.connections[i];
          break;
        }
      }
      await this.browser.connectAndBrowse(savedConnection);
      if (this.ui.view === NasImportView.BROWSE && this.ui.activeConnectionId === savedConnection.id) {
        this.cancelAuthPrompt();
        return true;
      }
      // 重试未进入浏览态：登录框保持挂载，错误直接显示在框内。
      if (this.ui.errorKind === NasErrorKind.AUTH) {
        this.ui.authPromptError = I18n.t('nas_auth_failed');
      } else if (this.ui.errorKind !== undefined) {
        this.ui.authPromptError = I18n.t('nas_connect_failed');
      }
      return false;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Nas', `save auth prompt failed: ${err.code} ${err.message}`);
      this.ui.authPromptError = I18n.t('nas_io_failed');
      return false;
    } finally {
      this.ui.authPromptBusy = false;
    }
  }

  /** 接续登录框保存用户名与密码：只更新本机连接与密钥，不跳转浏览。 */
  async saveAuthCredential(connection: NasConnection, username: string,
    password: string): Promise<NasConnection | undefined> {
    const trimmedUsername: string = username.trim();
    if (trimmedUsername.length === 0 || password.length === 0) {
      return undefined;
    }
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return undefined;
    }
    const updated: NasConnection = cloneNasConnection(connection);
    updated.username = trimmedUsername;
    updated.hasPassword = true;
    try {
      const result: NasConnectionSaveResult =
        await this.repository.save(context, updated, password);
      if (!result.saved) {
        return undefined;
      }
      this.ui.connections = result.connections;
      if (result.changed) {
        this.host.markNasConnectionsPending([updated.id]);
      }
      void this.refreshPasswordStatuses();
      if (result.secretSaveFailed) {
        this.host.showToast(I18n.t('nas_secret_save_failed'), TOAST_DEFAULT_MS);
      }
      for (let i = 0; i < result.connections.length; i++) {
        if (result.connections[i].id === updated.id) {
          return result.connections[i];
        }
      }
      return updated;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Nas', `save auth credential failed: ${err.code} ${err.message}`);
      return undefined;
    }
  }

  /** 解析 DLNA 表单草稿：拉取设备描述并构造完整连接；失败抛出 NasError。 */
  private async resolveDlnaDraft(draft: NasConnection): Promise<NasConnection> {
    const descriptionUrl: string = descriptionUrlForDlnaDraft(draft);
    if (!isValidDlnaDescriptionUrl(descriptionUrl)) {
      throw new NasError(NasErrorKind.PROTOCOL, 'invalid description url');
    }
    const config = await fetchDlnaDeviceConfig(descriptionUrl);
    return buildDlnaConnection(config, draft.id, draft.name);
  }

  async saveConnection(draft: NasConnection, password: string): Promise<boolean> {
    let normalized: NasConnection;
    const contextName: string = nasConnectionContextName(draft.name, draft.host);
    if (isDlnaConnection(draft)) {
      try {
        normalized = await this.resolveDlnaDraft(draft);
      } catch (err) {
        this.core.handleError(err, contextName);
        this.ui.phase = NasImportPhase.IDLE;
        return false;
      }
      if (!isValidDlnaConnection(normalized)) {
        this.core.setError(NasErrorKind.PROTOCOL, 'invalid dlna connection', contextName);
        this.ui.phase = NasImportPhase.IDLE;
        return false;
      }
    } else {
      normalized = normalizeNasConnection(draft);
      if (!isValidNasConnection(normalized)) {
        this.core.setError(NasErrorKind.PROTOCOL, 'invalid connection', contextName);
        this.ui.phase = NasImportPhase.IDLE;
        return false;
      }
    }
    this.core.clearError();
    const closeAfterSave: boolean = this.core.formAsRoot;
    const result: NasConnectionSaveResult =
      await this.repository.save(this.host.getContext(), normalized, password);
    if (!result.saved) {
      this.core.setError(NasErrorKind.IO, 'preferences unavailable', contextName);
      this.ui.phase = NasImportPhase.IDLE;
      return false;
    }
    this.ui.connections = result.connections;
    if (result.changed) {
      this.host.markNasConnectionsPending([normalized.id]);
    }
    void this.refreshPasswordStatuses();
    if (result.secretSaveFailed) {
      this.host.showToast(I18n.t('nas_secret_save_failed'), TOAST_DEFAULT_MS);
    }
    this.core.formAsRoot = false;
    this.core.returnToProtocolChooser = false;
    this.ui.phase = NasImportPhase.IDLE;
    if (closeAfterSave) {
      // NAS 标签页根表单：不切连接管理列表，由调用方关闭面板返回标签页。
      return true;
    }
    this.ui.editingConnection = undefined;
    this.ui.view = NasImportView.LIST;
    return true;
  }

  /** 使用当前表单值做一次连接测试；不保存连接、密码或浏览状态。 */
  async testConnection(draft: NasConnection, password: string): Promise<boolean> {
    if (this.ui.phase !== NasImportPhase.IDLE) {
      return false;
    }
    const session: number = this.core.session;
    this.ui.phase = NasImportPhase.CONNECTING;
    this.core.clearError();
    try {
      const normalized: NasConnection = isDlnaConnection(draft)
        ? await this.resolveDlnaDraft(draft) : normalizeNasConnection(draft);
      if (isDlnaConnection(normalized) ? !isValidDlnaConnection(normalized)
        : !isValidNasConnection(normalized)) {
        throw new NasError(NasErrorKind.PROTOCOL, 'invalid connection');
      }
      const effectivePassword: string = isDlnaConnection(normalized) ? '' : (password.length > 0
        ? password : await this.repository.passwordFor(normalized.id));
      const client: NasClient = new NasClient(normalized, effectivePassword);
      await client.connect();
      client.close();
      if (this.core.isCancelled(session)) {
        return false;
      }
      this.ui.phase = NasImportPhase.IDLE;
      this.host.showToast(I18n.t('nas_test_success'), TOAST_DEFAULT_MS);
      return true;
    } catch (err) {
      if (!this.core.isCancelled(session)) {
        this.core.handleError(err, nasConnectionContextName(draft.name, draft.host));
        this.core.showErrorToast();
        this.ui.phase = NasImportPhase.IDLE;
      }
      return false;
    }
  }

  async deleteConnection(connection: NasConnection): Promise<void> {
    this.core.retiredConnections.set(connection.id, cloneNasConnection(connection));
    clearDlnaCacheForConnection(connection.id);
    this.ui.connections = this.repository.removeConnections(this.host.getContext(), connection);
    this.host.removeNasConnectionState(connection.id);
    await this.repository.removeSecret(connection.id);
    void this.refreshPasswordStatuses();
    if (this.ui.connectingConnectionId === connection.id) {
      this.core.connectSession++;
      this.core.closeConnectClient();
      this.ui.connectingConnectionId = '';
      this.ui.phase = NasImportPhase.IDLE;
    }
    if (this.core.activeConnection !== undefined && this.core.activeConnection.id === connection.id) {
      this.core.closeActiveClient();
      this.core.activeConnection = undefined;
      this.ui.activeConnectionName = '';
      this.ui.activeConnectionId = '';
    }
  }
}
