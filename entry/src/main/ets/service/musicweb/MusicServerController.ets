import { BusinessError } from '@kit.BasicServicesKit';
import { I18n } from '../../common/I18n';
import { Logger } from '../../common/Logger';
import { SettingsAccess } from '../../common/SettingsAccess';
import { TOAST_DEFAULT_MS } from '../../common/UiTiming';
import { musicServerState } from '../../viewmodel/MusicServerState';
import { resolveLanIpv4 } from './MusicWebAddress';
import { MusicWebHost } from './MusicWebHost';
import {
  formatMusicWebAddress, isPrivateLanIpv4, isMusicWebIdle, MUSIC_WEB_IDLE_TICK_MS, MUSIC_WEB_PORT
} from './MusicWebProtocol';
import { MusicWebServer } from './MusicWebServer';

export const MUSIC_SERVER_ENABLED_KEY: string = 'musicServerEnabled';
export const LOW_POWER_MODE_KEY: string = 'lowPowerMode';

/** 控制器外部依赖：偏好读写、后台保活、Toast 与数据宿主。 */
export interface MusicServerEnv {
  storage: SettingsAccess;
  retainBackground: () => Promise<void>;
  releaseBackground: () => Promise<void>;
  showToast: (message: string, durationMs?: number) => void;
  host: MusicWebHost;
}

/**
 * 本地音乐 Web 服务器控制器：
 * - 仅在当前存在局域网私有 IPv4（RFC 1918）且承载为 Wi-Fi/以太网（或热点主机网关探测命中）时可开启，
 *   绑定时使用实际端口展示 http://<ip>:<port>/；非局域网时隐藏入口并自动关闭开关（持久化 false）；
 * - 非低功耗：启动后申请 DATA_TRANSFER 后台保活，退后台/锁屏继续服务；
 * - 低功耗：不保活（退后台暂停监听、回前台恢复），无请求 10 分钟自动关闭服务器并关开关。
 * 所有状态变更串行排队执行，避免快速点按/前后台切换竞态。
 */
class MusicServerController {
  private env: MusicServerEnv | undefined = undefined;
  private readonly server: MusicWebServer = new MusicWebServer();
  private queue: Promise<void> = Promise.resolve();
  private keepAliveHeld: boolean = false;
  private idleTimer: number = -1;
  private currentIp: string = '';
  private initialized: boolean = false;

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
    this.initialized = true;
    musicServerState.lowPower = env.storage.getBoolean(LOW_POWER_MODE_KEY, false);
    musicServerState.enabled = env.storage.getBoolean(MUSIC_SERVER_ENABLED_KEY, false);
    musicServerState.busy = false;
    musicServerState.running = false;
    musicServerState.address = '';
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
    this.refreshAvailability();
  }

  onAppBackground(): void {
    if (!this.initialized) {
      return;
    }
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

  private persistEnabled(enabled: boolean): void {
    const env: MusicServerEnv | undefined = this.env;
    if (env !== undefined) {
      env.storage.putBoolean(MUSIC_SERVER_ENABLED_KEY, enabled);
    }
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

  private async retainKeepAlive(): Promise<void> {
    const env: MusicServerEnv | undefined = this.env;
    if (env === undefined || this.keepAliveHeld) {
      return;
    }
    this.keepAliveHeld = true;
    try {
      await env.retainBackground();
    } catch (error) {
      this.keepAliveHeld = false;
      const err: BusinessError = error as BusinessError;
      Logger.warn('MusicWeb', `retain background failed: ${err.message}`);
    }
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

  /** 非低功耗且运行中才持有后台保活；低功耗或停止时释放。 */
  private async applyKeepAlive(): Promise<void> {
    if (musicServerState.running && !musicServerState.lowPower) {
      await this.retainKeepAlive();
    } else {
      await this.releaseKeepAlive();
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
      return;
    }
    if (!available) {
      // 当前不是局域网（非 RFC 1918 私有 IPv4 或非 Wi-Fi/以太网承载）：隐藏入口的同时自动关闭服务器开关（持久化 false）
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
      this.persistEnabled(false);
      return;
    }
    musicServerState.enabled = true;
    this.persistEnabled(true);
    if (musicServerState.running || musicServerState.busy) {
      return;
    }
    await this.startServer();
  }

  private async doSetLowPower(enabled: boolean): Promise<void> {
    if (!this.initialized) {
      return;
    }
    if (musicServerState.lowPower !== enabled) {
      musicServerState.lowPower = enabled;
      this.persistLowPower(enabled);
    }
    await this.applyKeepAlive();
    this.syncIdleTimer();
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
    await this.server.stop();
    await this.releaseKeepAlive();
    musicServerState.busy = false;
    musicServerState.running = false;
    musicServerState.address = '';
  }

  private async startServer(): Promise<void> {
    if (!this.initialized || musicServerState.busy) {
      return;
    }
    const ip: string = this.currentIp;
    if (!isPrivateLanIpv4(ip)) {
      musicServerState.enabled = false;
      this.persistEnabled(false);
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
      Logger.info('MusicWeb', `listening on ${address} lowPower=${musicServerState.lowPower}`);
    } catch (error) {
      const err: BusinessError = error as BusinessError;
      Logger.warn('MusicWeb', `start failed: ${err.message}`);
      this.clearIdleTimer();
      musicServerState.running = false;
      musicServerState.address = '';
      musicServerState.enabled = false;
      this.persistEnabled(false);
      await this.releaseKeepAlive();
      this.toast(I18n.t('music_server_start_failed'), TOAST_DEFAULT_MS);
    } finally {
      musicServerState.busy = false;
    }
  }

  private async stopServer(turnOffEnabled: boolean): Promise<void> {
    this.clearIdleTimer();
    await this.server.stop();
    musicServerState.running = false;
    musicServerState.address = '';
    await this.releaseKeepAlive();
    if (turnOffEnabled) {
      musicServerState.enabled = false;
      this.persistEnabled(false);
    }
  }
}

export const musicServerController: MusicServerController = new MusicServerController();
