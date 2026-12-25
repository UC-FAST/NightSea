import { BusinessError } from '@kit.BasicServicesKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { UIContext } from '@kit.ArkUI';
import { I18n } from '../../common/I18n';
import { Logger } from '../../common/Logger';
import { SettingsAccess } from '../../common/SettingsAccess';
import { Theme } from '../../common/Theme';
import { TOAST_DEFAULT_MS } from '../../common/UiTiming';
import { musicServerState } from '../../viewmodel/MusicServerState';
import { backgroundTaskCoordinator } from '../BackgroundTaskCoordinator';
import { isUserCanceledContinuousTask } from '../BackgroundTaskCancelRules';
import { resolveLanIpv4 } from './MusicWebAddress';
import { MusicWebHost } from './MusicWebHost';
import {
  formatMusicWebAddress, isPrivateLanIpv4, isMusicWebIdle, MUSIC_WEB_IDLE_TICK_MS, MUSIC_WEB_PORT
} from './MusicWebProtocol';
import { MusicWebServer } from './MusicWebServer';
import { MUSIC_WEB_SYSTEM_MAX_REQUESTS, WebSystemAuthRequest } from './MusicWebSystemAuth';
import { systemAuthToastResKey, systemAuthWireError, SystemAuthOutcome } from './SystemAuthRules';
import { systemAuthService } from './SystemAuthService';

export const LOW_POWER_MODE_KEY: string = 'lowPowerMode';
/** 系统取消长时任务后的保活恢复冷却，避免异常场景高频重建。 */
const KEEP_ALIVE_RECOVER_COOLDOWN_MS: number = 60000;

/** 控制器外部依赖：偏好读写、后台保活、通知权限、Toast、UI 上下文与数据宿主。 */
export interface MusicServerEnv {
  storage: SettingsAccess;
  retainBackground: () => Promise<boolean>;
  releaseBackground: () => Promise<void>;
  /** 引导开启系统通知权限（保活通知可见与申请成功需要）。 */
  ensureNotificationPermission: () => Promise<boolean>;
  showToast: (message: string, durationMs?: number) => void;
  /** 弹确认框所需的 UIContext；UI 尚未挂载时为 undefined。 */
  getUiContext: () => UIContext | undefined;
  host: MusicWebHost;
}

/**
 * 本地音乐 Web 服务器控制器：
 * - 仅在当前存在局域网私有 IPv4（RFC 1918）且承载为 Wi-Fi/以太网（或热点主机网关探测命中）时可开启，
 *   绑定时使用实际端口展示 http://<ip>:<port>/；非局域网时隐藏入口并自动关闭开关；
 *   服务器开关不持久化（每次启动默认为关），低功耗偏好仍持久化；
 * - 非低功耗：启动后申请 DATA_TRANSFER 后台保活（系统默认长时任务通知），退后台/锁屏继续服务；
 *   保活失败时引导开启通知权限并重试；系统回收长时任务后自动恢复，用户删除通知则停止服务器；
 * - 低功耗：不保活（退后台暂停监听、回前台恢复），无请求 10 分钟自动关闭服务器并关开关；
 * - 网页端随机答题鉴权 + 游客只读（可浏览/播放，禁收藏；游客会话 2 小时、独立请求限流）；
 *   系统鉴权（指纹/人脸/锁屏密码）仅在前台弹确认框并拉起系统验证控件，批准后签发会员会话。
 * 所有状态变更串行排队执行，避免快速点按/前后台切换竞态。
 */
class MusicServerController {
  private env: MusicServerEnv | undefined = undefined;
  private readonly server: MusicWebServer = new MusicWebServer();
  private queue: Promise<void> = Promise.resolve();
  private keepAliveHeld: boolean = false;
  private keepAliveUserCanceled: boolean = false;
  private lastKeepAliveRecoverAt: number = 0;
  private recoverDelayTimer: number = -1;
  private idleTimer: number = -1;
  private currentIp: string = '';
  private initialized: boolean = false;
  private appForeground: boolean = true;
  private promptedRequestId: string = '';
  private verifyingRequestId: string = '';
  private verifySeq: number = 0;
  private promptExpiryTimer: number = -1;
  private serverStopping: boolean = false;
  private systemAuthChangeHandling: boolean = false;
  private systemAuthChangePending: boolean = false;

  private enqueue(task: () => Promise<void>): void {
    this.queue = this.queue.then(task).catch((err: BusinessError) => {
      Logger.warn('MusicWeb', `task failed: ${err.message}`);
    });
  }

  init(env: MusicServerEnv): void {
    if (this.initialized) {
      this.refreshAvailability();
      return;
    }
    this.env = env;
    this.server.setHost(env.host);
    this.server.setSystemAuthListener((): void => this.onSystemAuthChanged());
    backgroundTaskCoordinator.setContinuousTaskCancelListener(
      (info: backgroundTaskManager.ContinuousTaskCancelInfo): boolean =>
        this.onContinuousTaskCanceled(info));
    this.clearKeepAliveRecovery();
    this.keepAliveUserCanceled = false;
    this.lastKeepAliveRecoverAt = 0;
    this.appForeground = true;
    this.promptedRequestId = '';
    this.verifyingRequestId = '';
    this.clearPromptExpiryTimer();
    this.initialized = true;
    musicServerState.lowPower = env.storage.getBoolean(LOW_POWER_MODE_KEY, false);
    // 音乐服务器开关不持久化：每次启动默认为关
    musicServerState.enabled = false;
    musicServerState.busy = false;
    musicServerState.running = false;
    musicServerState.address = '';
    musicServerState.pin = '';
    this.refreshAvailability();
  }

  /** 重新探测本机 IP/可用性，并在需要时自动启动或停止监听。 */
  refreshAvailability(): void {
    if (!this.initialized) {
      return;
    }
    this.enqueue((): Promise<void> => this.doRefreshAvailability());
  }

  setEnabled(enabled: boolean): void {
    if (!this.initialized) {
      return;
    }
    this.enqueue((): Promise<void> => this.doSetEnabled(enabled));
  }

  setLowPower(enabled: boolean): void {
    if (!this.initialized) {
      return;
    }
    this.enqueue((): Promise<void> => this.doSetLowPower(enabled));
  }

  onAppForeground(): void {
    if (!this.initialized) {
      return;
    }
    this.appForeground = true;
    this.refreshAvailability();
    this.onSystemAuthChanged();
  }

  /** UI 首次挂载/重新绑定后补弹此前因 UI 未就绪而未显示的确认框。 */
  onUiReady(): void {
    if (!this.initialized) {
      return;
    }
    this.onSystemAuthChanged();
  }

  onAppBackground(): void {
    if (!this.initialized) {
      return;
    }
    this.appForeground = false;
    this.clearPromptedSystemAuth();
    this.cancelActiveSystemAuth();
    this.enqueue((): Promise<void> => this.doAppBackground());
  }

  /** 释放资源：停计时、停监听、释放后台保活。可等待完成后再重新 init。 */
  release(): Promise<void> {
    if (!this.initialized) {
      return this.queue;
    }
    this.enqueue((): Promise<void> => this.doRelease());
    return this.queue;
  }

  private persistLowPower(enabled: boolean): void {
    const env: MusicServerEnv | undefined = this.env;
    if (env !== undefined) {
      env.storage.putBoolean(LOW_POWER_MODE_KEY, enabled);
    }
  }

  private toast(message: string, durationMs: number = TOAST_DEFAULT_MS): void {
    const env: MusicServerEnv | undefined = this.env;
    if (env !== undefined) {
      env.showToast(message, durationMs);
    }
  }

  private async retainKeepAlive(): Promise<boolean> {
    const env: MusicServerEnv | undefined = this.env;
    if (env === undefined) {
      return false;
    }
    if (this.keepAliveHeld) {
      return true;
    }
    let ok: boolean = false;
    try {
      ok = await env.retainBackground();
    } catch (error) {
      const err: BusinessError = error as BusinessError;
      Logger.warn('MusicWeb', `retain background failed: ${err.message}`);
      ok = false;
    }
    if (!ok) {
      // 申请失败时回滚本次 retain 的按需计数，避免后续重试时计数泄漏。
      try {
        await env.releaseBackground();
      } catch (error) {
        const releaseErr: BusinessError = error as BusinessError;
        Logger.warn('MusicWeb', `rollback background failed: ${releaseErr.message}`);
      }
    }
    this.keepAliveHeld = ok;
    if (!ok) {
      Logger.warn('MusicWeb', 'retain background not active');
    }
    return ok;
  }

  private async releaseKeepAlive(): Promise<void> {
    const env: MusicServerEnv | undefined = this.env;
    if (env === undefined || !this.keepAliveHeld) {
      return;
    }
    this.keepAliveHeld = false;
    try {
      await env.releaseBackground();
    } catch (error) {
      const err: BusinessError = error as BusinessError;
      Logger.warn('MusicWeb', `release background failed: ${err.message}`);
    }
  }

  /** 非低功耗且运行中才持有后台保活；低功耗或停止时释放。返回当前是否持有保活。 */
  private async applyKeepAlive(): Promise<boolean> {
    if (musicServerState.running && !musicServerState.lowPower) {
      return await this.retainKeepAlive();
    }
    await this.releaseKeepAlive();
    return true;
  }

  /** 引导通知权限并在需要时重试后台保活；仍失败则提示用户。 */
  private async ensureBackgroundNotification(): Promise<void> {
    const env: MusicServerEnv | undefined = this.env;
    if (env === undefined) {
      return;
    }
    let notificationEnabled: boolean = false;
    try {
      notificationEnabled = await env.ensureNotificationPermission();
    } catch (error) {
      const err: BusinessError = error as BusinessError;
      Logger.warn('MusicWeb', `ensure notification permission failed: ${err.message}`);
    }
    if (!this.initialized || !musicServerState.running || musicServerState.lowPower) {
      return;
    }
    if (!this.keepAliveHeld && !this.keepAliveUserCanceled) {
      const ok: boolean = await this.applyKeepAlive();
      if (!ok && !musicServerState.lowPower) {
        this.toast(I18n.t('music_server_background_failed'), TOAST_DEFAULT_MS);
      }
    }
    Logger.info('MusicWeb',
      `background keepalive notification=${notificationEnabled} held=${this.keepAliveHeld}`);
  }

  /** 系统回收 DATA_TRANSFER 长时任务：用户删除通知则停止服务器；系统原因则冷却后重建保活。返回是否已接管。 */
  private onContinuousTaskCanceled(info: backgroundTaskManager.ContinuousTaskCancelInfo): boolean {
    if (!this.initialized) {
      return false;
    }
    const detailed: number = info.detailedReason === undefined ? -1 : info.detailedReason;
    Logger.info('MusicWeb',
      `continuous task canceled: reason=${info.reason} detailed=${detailed}`);
    if (isUserCanceledContinuousTask(info.reason, detailed)) {
      this.keepAliveUserCanceled = true;
      this.clearKeepAliveRecovery();
      Logger.info('MusicWeb', 'background notification removed by user; stopping server');
      this.enqueue((): Promise<void> => this.stopServer(true));
      return true;
    }
    if (!musicServerState.running || musicServerState.lowPower) {
      return false;
    }
    const elapsed: number = Date.now() - this.lastKeepAliveRecoverAt;
    const delay: number = elapsed >= KEEP_ALIVE_RECOVER_COOLDOWN_MS
      ? 0 : KEEP_ALIVE_RECOVER_COOLDOWN_MS - elapsed;
    Logger.info('MusicWeb',
      `background task canceled by system; re-requesting (reason=${info.reason}) delay=${delay}`);
    this.scheduleKeepAliveRecovery(delay);
    return true;
  }

  private scheduleKeepAliveRecovery(delayMs: number): void {
    if (this.recoverDelayTimer >= 0) {
      return;
    }
    if (delayMs <= 0) {
      this.lastKeepAliveRecoverAt = Date.now();
      this.enqueue((): Promise<void> => this.recoverKeepAlive());
      return;
    }
    this.recoverDelayTimer = setTimeout((): void => {
      this.recoverDelayTimer = -1;
      this.lastKeepAliveRecoverAt = Date.now();
      if (!this.initialized) {
        return;
      }
      this.enqueue((): Promise<void> => this.recoverKeepAlive());
    }, delayMs);
  }

  private clearKeepAliveRecovery(): void {
    if (this.recoverDelayTimer >= 0) {
      clearTimeout(this.recoverDelayTimer);
      this.recoverDelayTimer = -1;
    }
  }

  private async recoverKeepAlive(): Promise<void> {
    if (!this.initialized || !musicServerState.running || musicServerState.lowPower ||
      this.keepAliveUserCanceled) {
      return;
    }
    // 先释放旧持有再重新申请：保持 coordinator 按需计数与 keepAliveHeld 一致。
    await this.releaseKeepAlive();
    const ok: boolean = await this.applyKeepAlive();
    Logger.info('MusicWeb', `background keepalive recovered held=${this.keepAliveHeld}`);
    if (!ok && this.appForeground) {
      await this.ensureBackgroundNotification();
    }
  }

  private clearIdleTimer(): void {
    if (this.idleTimer >= 0) {
      clearInterval(this.idleTimer);
      this.idleTimer = -1;
    }
  }

  private syncIdleTimer(): void {
    const shouldRun: boolean = this.initialized && musicServerState.running && musicServerState.lowPower;
    if (shouldRun && this.idleTimer < 0) {
      this.idleTimer = setInterval((): void => {
        if (!this.initialized) {
          return;
        }
        if (isMusicWebIdle(this.server.lastActivityAt(), Date.now(), musicServerState.lowPower) &&
          this.server.activeConnections() === 0) {
          this.enqueue((): Promise<void> => this.doIdleShutdown());
        }
      }, MUSIC_WEB_IDLE_TICK_MS);
    } else if (!shouldRun) {
      this.clearIdleTimer();
    }
  }

  private async doRefreshAvailability(): Promise<void> {
    if (!this.initialized) {
      return;
    }
    const ip: string = await resolveLanIpv4();
    this.currentIp = ip;
    const available: boolean = isPrivateLanIpv4(ip);
    musicServerState.available = available;
    if (available && musicServerState.enabled) {
      if (musicServerState.running) {
        const addressMatchesIp: boolean = musicServerState.address.indexOf(`//${ip}:`) >= 0;
        if (!addressMatchesIp) {
          Logger.info('MusicWeb', 'lan ip changed, restarting listener');
          await this.stopServer(false);
          await this.startServer();
        }
      } else if (!musicServerState.busy) {
        await this.startServer();
      }
      if (!musicServerState.lowPower && !this.keepAliveHeld && !this.keepAliveUserCanceled) {
        await this.applyKeepAlive();
      }
      return;
    }
    if (!available) {
      // 当前不是局域网（非 RFC 1918 私有 IPv4 或非 Wi-Fi/以太网承载）：隐藏入口的同时自动关闭服务器开关
      if (musicServerState.enabled || musicServerState.running || this.server.isRunning()) {
        await this.stopServer(true);
      }
      musicServerState.address = '';
      return;
    }
  }

  private async doSetEnabled(enabled: boolean): Promise<void> {
    if (!this.initialized) {
      return;
    }
    if (!enabled) {
      await this.stopServer(true);
      return;
    }
    if (!isPrivateLanIpv4(this.currentIp)) {
      const ip: string = await resolveLanIpv4();
      this.currentIp = ip;
      musicServerState.available = isPrivateLanIpv4(ip);
    }
    if (!musicServerState.available) {
      musicServerState.enabled = false;
      return;
    }
    this.clearKeepAliveRecovery();
    this.keepAliveUserCanceled = false;
    musicServerState.enabled = true;
    if (musicServerState.running || musicServerState.busy) {
      return;
    }
    await this.startServer();
    if (musicServerState.running && !musicServerState.lowPower) {
      await this.ensureBackgroundNotification();
    }
  }

  private async doSetLowPower(enabled: boolean): Promise<void> {
    if (!this.initialized) {
      return;
    }
    if (musicServerState.lowPower !== enabled) {
      musicServerState.lowPower = enabled;
      this.persistLowPower(enabled);
    }
    if (!enabled) {
      this.keepAliveUserCanceled = false;
    }
    await this.applyKeepAlive();
    this.syncIdleTimer();
    if (!enabled && musicServerState.running) {
      await this.ensureBackgroundNotification();
    }
  }

  private async doAppBackground(): Promise<void> {
    if (!this.initialized) {
      return;
    }
    if (musicServerState.lowPower && musicServerState.running) {
      Logger.info('MusicWeb', 'low power: pause listener in background');
      await this.stopServer(false);
    }
  }

  private async doIdleShutdown(): Promise<void> {
    if (!this.initialized || !musicServerState.running || !musicServerState.lowPower) {
      return;
    }
    if (!isMusicWebIdle(this.server.lastActivityAt(), Date.now(), musicServerState.lowPower) ||
      this.server.activeConnections() > 0) {
      return;
    }
    Logger.info('MusicWeb', 'idle timeout, stopping server');
    await this.stopServer(true);
    this.toast(I18n.t('music_server_idle_stopped'), TOAST_DEFAULT_MS);
  }

  private async doRelease(): Promise<void> {
    this.initialized = false;
    this.clearIdleTimer();
    this.clearPromptedSystemAuth();
    this.verifySeq++;
    this.verifyingRequestId = '';
    systemAuthService.cancelActive();
    await this.server.stop();
    this.server.clearAuth();
    await this.releaseKeepAlive();
    backgroundTaskCoordinator.setContinuousTaskCancelListener(undefined);
    this.clearKeepAliveRecovery();
    this.keepAliveUserCanceled = false;
    this.lastKeepAliveRecoverAt = 0;
    musicServerState.busy = false;
    musicServerState.running = false;
    musicServerState.address = '';
    musicServerState.pin = '';
  }

  private async startServer(): Promise<void> {
    if (!this.initialized || musicServerState.busy) {
      return;
    }
    const ip: string = this.currentIp;
    if (!isPrivateLanIpv4(ip)) {
      musicServerState.enabled = false;
      return;
    }
    musicServerState.busy = true;
    try {
      const port: number = await this.server.start(ip, MUSIC_WEB_PORT);
      const address: string = formatMusicWebAddress(ip, port);
      if (address.length === 0) {
        throw new Error('invalid server address');
      }
      musicServerState.address = address;
      musicServerState.running = true;
      await this.applyKeepAlive();
      this.syncIdleTimer();
      if (!this.server.hasAccessPin()) {
        musicServerState.pin = this.server.rotateAccessPin();
        Logger.info('MusicWeb', 'access pin ready');
      }
      Logger.info('MusicWeb', `listening on ${address} lowPower=${musicServerState.lowPower}`);
      this.onSystemAuthChanged();
    } catch (error) {
      const err: BusinessError = error as BusinessError;
      Logger.warn('MusicWeb', `start failed: ${err.message}`);
      this.clearIdleTimer();
      this.server.clearAccessPin();
      musicServerState.running = false;
      musicServerState.address = '';
      musicServerState.pin = '';
      musicServerState.enabled = false;
      await this.releaseKeepAlive();
      this.toast(I18n.t('music_server_start_failed'), TOAST_DEFAULT_MS);
    } finally {
      musicServerState.busy = false;
    }
  }

  private async stopServer(turnOffEnabled: boolean): Promise<void> {
    this.clearIdleTimer();
    this.clearKeepAliveRecovery();
    this.serverStopping = true;
    try {
      this.clearPromptedSystemAuth();
      this.cancelActiveSystemAuth();
      await this.server.stop();
      musicServerState.running = false;
      musicServerState.address = '';
      if (turnOffEnabled) {
        this.server.clearAccessPin();
        musicServerState.pin = '';
      }
      await this.releaseKeepAlive();
      if (turnOffEnabled) {
        musicServerState.enabled = false;
      }
    } finally {
      this.serverStopping = false;
    }
  }

  private showSystemAuthToast(message: string): void {
    if (!this.appForeground || message.length === 0) {
      return;
    }
    this.toast(message, TOAST_DEFAULT_MS);
  }

  private clearPromptExpiryTimer(): void {
    if (this.promptExpiryTimer >= 0) {
      clearTimeout(this.promptExpiryTimer);
      this.promptExpiryTimer = -1;
    }
  }

  private clearPromptedSystemAuth(): void {
    this.promptedRequestId = '';
    this.clearPromptExpiryTimer();
  }

  private schedulePromptExpiry(expiresAt: number): void {
    this.clearPromptExpiryTimer();
    const delayMs: number = Math.max(0, expiresAt - Date.now()) + 50;
    this.promptExpiryTimer = setTimeout((): void => {
      this.promptExpiryTimer = -1;
      this.promptedRequestId = '';
      this.onSystemAuthChanged();
    }, delayMs);
  }

  private cancelActiveSystemAuth(): void {
    this.verifySeq++;
    const verifyingId: string = this.verifyingRequestId;
    this.verifyingRequestId = '';
    systemAuthService.cancelActive();
    if (verifyingId.length > 0) {
      this.server.denySystemAuth(verifyingId, 'canceled');
    }
  }

  private onSystemAuthChanged(): void {
    if (!this.initialized) {
      return;
    }
    if (this.systemAuthChangeHandling) {
      this.systemAuthChangePending = true;
      return;
    }
    this.systemAuthChangeHandling = true;
    try {
      this.processSystemAuthChange();
      while (this.systemAuthChangePending) {
        this.systemAuthChangePending = false;
        this.processSystemAuthChange();
      }
    } finally {
      this.systemAuthChangeHandling = false;
    }
  }

  private processSystemAuthChange(): void {
    if (!this.initialized || this.serverStopping || !this.server.isRunning() ||
      !musicServerState.running) {
      this.clearPromptedSystemAuth();
      return;
    }
    const env: MusicServerEnv | undefined = this.env;
    if (env === undefined) {
      return;
    }
    if (this.verifyingRequestId.length > 0) {
      if (!this.server.isSystemAuthVerifying(this.verifyingRequestId)) {
        this.cancelActiveSystemAuth();
      }
      return;
    }
    if (!this.appForeground) {
      return;
    }
    let guard: number = 0;
    while (guard < MUSIC_WEB_SYSTEM_MAX_REQUESTS + 1) {
      guard++;
      const pending: WebSystemAuthRequest | undefined = this.server.pendingSystemAuth();
      if (pending === undefined) {
        this.clearPromptedSystemAuth();
        return;
      }
      if (pending.requestId === this.promptedRequestId) {
        return;
      }
      if (!systemAuthService.hasUsableCredential()) {
        this.server.denySystemAuth(pending.requestId, 'not_enrolled');
        this.showSystemAuthToast(I18n.t('web_auth_not_enrolled'));
        continue;
      }
      const ui: UIContext | undefined = env.getUiContext();
      if (ui === undefined) {
        return;
      }
      const requestId: string = pending.requestId;
      const code: string = pending.code;
      const expiresAt: number = pending.expiresAt;
      const ipText: string = pending.ip.length > 0 ? pending.ip : I18n.t('web_auth_request_unknown_ip');
      this.promptedRequestId = requestId;
      try {
        ui.showAlertDialog({
          title: I18n.t('web_auth_request_title'),
          message: I18n.t('web_auth_request_message', code, ipText),
          autoCancel: true,
          primaryButton: {
            value: I18n.t('web_auth_request_deny'),
            action: (): void => {
              this.rejectSystemAuth(requestId);
            }
          },
          secondaryButton: {
            value: I18n.t('web_auth_verify_action'),
            fontColor: Theme.DANGER,
            action: (): void => {
              void this.confirmSystemAuth(requestId);
            }
          }
        });
      } catch (error) {
        this.promptedRequestId = '';
        const err: BusinessError = error as BusinessError;
        Logger.warn('MusicWeb', `system auth dialog failed: ${err.message}`);
        return;
      }
      this.schedulePromptExpiry(expiresAt);
      return;
    }
  }

  private rejectSystemAuth(requestId: string): void {
    if (!this.initialized) {
      return;
    }
    if (this.verifyingRequestId === requestId) {
      return;
    }
    this.server.denySystemAuth(requestId, 'denied');
    if (this.promptedRequestId === requestId) {
      this.clearPromptedSystemAuth();
    }
    this.onSystemAuthChanged();
  }

  private async confirmSystemAuth(requestId: string): Promise<void> {
    if (!this.initialized || !this.server.isRunning() || !musicServerState.running) {
      return;
    }
    if (this.verifyingRequestId.length > 0) {
      return;
    }
    const pending: WebSystemAuthRequest | undefined = this.server.pendingSystemAuth();
    if (pending === undefined || pending.requestId !== requestId) {
      this.showSystemAuthToast(I18n.t('web_auth_expired'));
      this.clearPromptedSystemAuth();
      this.onSystemAuthChanged();
      return;
    }
    this.verifySeq++;
    const seq: number = this.verifySeq;
    this.verifyingRequestId = requestId;
    this.promptedRequestId = '';
    this.clearPromptExpiryTimer();
    if (!this.server.beginSystemAuthVerify(requestId)) {
      this.verifyingRequestId = '';
      this.showSystemAuthToast(I18n.t('web_auth_busy'));
      this.onSystemAuthChanged();
      return;
    }
    let outcome: SystemAuthOutcome = SystemAuthOutcome.ERROR;
    try {
      outcome = await systemAuthService.authenticate(I18n.t('web_auth_widget_title'));
    } catch (error) {
      const err: BusinessError = error as BusinessError;
      Logger.warn('MusicWeb', `system auth failed: ${err.message}`);
      outcome = SystemAuthOutcome.ERROR;
    }
    if (seq !== this.verifySeq) {
      return;
    }
    this.verifyingRequestId = '';
    if (outcome === SystemAuthOutcome.SUCCESS) {
      const approved: boolean = this.server.approveSystemAuth(requestId);
      this.showSystemAuthToast(I18n.t(approved ? 'web_auth_verified' : 'web_auth_failed'));
    } else {
      this.server.denySystemAuth(requestId, systemAuthWireError(outcome));
      this.showSystemAuthToast(I18n.t(systemAuthToastResKey(outcome)));
    }
    this.onSystemAuthChanged();
  }
}

export const musicServerController: MusicServerController = new MusicServerController();
