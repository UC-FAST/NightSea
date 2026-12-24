import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { TOAST_DEFAULT_MS } from '../../common/UiTiming';
import { Song } from '../../model/Song';
import {
  NasConnection,
  NasError,
  NasErrorKind
} from '../../model/NasConnection';
import { NasBrowserItem } from '../../model/NasBrowserItem';
import { NasClient } from './NasClient';
import { nasErrorToastMessage } from './NasErrorMapping';
import { NasPasswordStatus } from './NasPasswordState';

export enum NasImportView {
  LIST = 0,
  FORM = 1,
  BROWSE = 2,
  CHOOSE_PROTOCOL = 3
}

export enum NasImportPhase {
  IDLE = 0,
  CONNECTING = 1,
  LISTING = 2,
  DOWNLOADING = 3,
  IMPORTING = 4
}

export interface NasImportHost {
  getContext: () => common.UIAbilityContext | undefined;
  requestNotificationPermission: () => Promise<boolean>;
  showToast: (message: string, durationMs?: number) => void;
  /** 当前是否处于 NAS 标签页（前台可见且无半模态遮挡）；NAS 页登录框与 Toast 仅此时弹出。 */
  isNasTabPageActive: () => boolean;
  isImporting: () => boolean;
  isMusicFolderSyncing: () => boolean;
  getSongs: () => Song[];
  markNasConnectionsPending: (ids: string[]) => void;
  removeNasConnectionState: (id: string) => void;
}

/**
 * 子控制器读写的观察状态；由 NasImportController 的 @Trace 字段实现。
 * 子控制器经此接口赋值时走 @Trace 访问器，UI 通知不变。
 */
export interface NasImportUiState {
  view: NasImportView;
  phase: NasImportPhase;
  connections: NasConnection[];
  passwordStatuses: NasPasswordStatus[];
  entries: NasBrowserItem[];
  editingConnection: NasConnection | undefined;
  activeConnectionName: string;
  activeConnectionId: string;
  connectingConnectionId: string;
  currentPath: string;
  errorKind: NasErrorKind | undefined;
  errorDetail: string;
  errorConnectionName: string;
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
export class NasImportSession {
  readonly ui: NasImportUiState;
  readonly host: NasImportHost;
  activeConnection: NasConnection | undefined = undefined;
  activeClient: NasClient | undefined = undefined;
  connectSession: number = 0;
  connectClient: NasClient | undefined = undefined;
  session: number = 0;
  cancelled: boolean = false;
  cancelCurrentOnly: boolean = false;
  importInFlight: boolean = false;
  formAsRoot: boolean = false;
  /** 新建连接表单是否由协议选择页进入：为 true 时返回回到 CHOOSE_PROTOCOL。 */
  returnToProtocolChooser: boolean = false;
  /** 本次运行内删除过的连接；仅用于稳定远端键匹配，不持久化。 */
  retiredConnections: Map<string, NasConnection> = new Map<string, NasConnection>();

  constructor(ui: NasImportUiState, host: NasImportHost) {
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

  setError(kind: NasErrorKind, detail: string, connectionName: string): void {
    this.ui.errorKind = kind;
    this.ui.errorDetail = detail;
    this.ui.errorConnectionName = connectionName.trim();
  }

  clearError(): void {
    this.ui.errorKind = undefined;
    this.ui.errorDetail = '';
    this.ui.errorConnectionName = '';
  }

  handleError(err: Object, connectionName: string): void {
    if (err instanceof NasError) {
      this.setError(err.kind, err.detail, connectionName);
    } else {
      const error: BusinessError = err as BusinessError;
      this.setError(NasErrorKind.UNKNOWN, error.message, connectionName);
    }
  }

  showErrorToast(): void {
    const kind: NasErrorKind | undefined = this.ui.errorKind;
    if (kind === undefined || kind === NasErrorKind.CANCELLED) {
      return;
    }
    this.host.showToast(
      nasErrorToastMessage(kind, this.ui.errorConnectionName, this.ui.errorDetail),
      TOAST_DEFAULT_MS);
  }
}
