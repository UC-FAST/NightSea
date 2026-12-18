import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { I18n } from '../../common/I18n';
import { TOAST_DEFAULT_MS } from '../../common/Timing';
import { Song } from '../../model/Song';
import {
  WebDavConnection,
  WebDavError,
  WebDavErrorKind
} from '../../model/WebDavConnection';
import { WebDavBrowserItem } from '../../model/WebDavBrowserItem';
import { WebDavClient } from './WebDavClient';
import { WebDavPasswordStatus } from './WebDavPasswordState';

export enum WebDavImportView {
  LIST = 0,
  FORM = 1,
  BROWSE = 2,
  CHOOSE_PROTOCOL = 3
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
  ensureNotificationPermission: () => Promise<boolean>;
  showToast: (message: string, durationMs?: number) => void;
  isImporting: () => boolean;
  isFolderSyncing: () => boolean;
  getSongs: () => Song[];
  markNasConnectionsPending: (ids: string[]) => void;
  removeNasConnectionState: (id: string) => void;
}

/**
 * 子控制器读写的观察状态；由 WebDavImportController 的 @Trace 字段实现。
 * 子控制器经此接口赋值时走 @Trace 访问器，UI 通知不变。
 */
export interface WebDavImportUiState {
  view: WebDavImportView;
  phase: WebDavImportPhase;
  connections: WebDavConnection[];
  passwordStatuses: WebDavPasswordStatus[];
  entries: WebDavBrowserItem[];
  editingConnection: WebDavConnection | undefined;
  activeConnectionName: string;
  activeConnectionId: string;
  connectingConnectionId: string;
  currentPath: string;
  errorKind: WebDavErrorKind | undefined;
  errorDetail: string;
  authPromptVisible: boolean;
  authPromptConnectionName: string;
  authPromptHost: string;
  authPromptUsername: string;
  authPromptError: string;
  authPromptBusy: boolean;
  authPromptEditing: boolean;
  progressBytes: number;
  progressBytesTotal: number;
  currentEntryPath: string;
  queuedPaths: string[];
  importingPaths: string[];
  completedPaths: string[];
}

/**
 * 主控制器与连接/浏览/下载子控制器共享的非观察会话状态：
 * 会话代际（丢弃过期浏览/下载结果）、取消标记、活动连接与客户端、错误映射。
 */
export class WebDavImportCore {
  readonly ui: WebDavImportUiState;
  readonly host: WebDavImportHost;
  activeConnection: WebDavConnection | undefined = undefined;
  activeClient: WebDavClient | undefined = undefined;
  connectSession: number = 0;
  connectClient: WebDavClient | undefined = undefined;
  session: number = 0;
  cancelled: boolean = false;
  cancelCurrentOnly: boolean = false;
  importInFlight: boolean = false;
  formAsRoot: boolean = false;
  /** 新建连接表单是否由协议选择页进入：为 true 时返回回到 CHOOSE_PROTOCOL。 */
  returnToProtocolChooser: boolean = false;
  /** 本次运行内删除过的连接；仅用于稳定远端键匹配，不持久化。 */
  retiredConnections: Map<string, WebDavConnection> = new Map<string, WebDavConnection>();

  constructor(ui: WebDavImportUiState, host: WebDavImportHost) {
    this.ui = ui;
    this.host = host;
  }

  isCancelled(session: number): boolean {
    return this.cancelled || this.session !== session;
  }

  closeActiveClient(): void {
    if (this.activeClient !== undefined) {
      this.activeClient.close();
      this.activeClient = undefined;
    }
  }

  closeConnectClient(): void {
    if (this.connectClient !== undefined) {
      this.connectClient.close();
      this.connectClient = undefined;
    }
  }

  setError(kind: WebDavErrorKind, detail: string): void {
    this.ui.errorKind = kind;
    this.ui.errorDetail = detail;
  }

  clearError(): void {
    this.ui.errorKind = undefined;
    this.ui.errorDetail = '';
  }

  handleError(err: Object): void {
    if (err instanceof WebDavError) {
      this.setError(err.kind, err.detail);
    } else {
      const error: BusinessError = err as BusinessError;
      this.setError(WebDavErrorKind.UNKNOWN, error.message);
    }
  }

  showErrorToast(): void {
    const kind: WebDavErrorKind | undefined = this.ui.errorKind;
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
