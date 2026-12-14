import { avSession } from '@kit.AVSessionKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { isDesktopLyricShowable } from './PlaybackSessionRules';

const DESKTOP_LYRIC_VISIBILITY_GUARD_MS: number = 1000;

/** 系统桌面歌词控制器对 AudioService 的最小依赖。 */
export interface DesktopLyricHost {
  getSession: () => avSession.AVSession | undefined;
  isSessionReady: () => boolean;
  hasSong: () => boolean;
  getState: () => string;
  syncFormCard: (force: boolean) => void;
  onEnabledChanged: (enabled: boolean) => void;
  onApplyFailed: (targetEnabled: boolean) => void;
}

/**
 * 系统桌面歌词：开关应用（串行队列）、可见性请求（token 防旧 Promise）、
 * 系统侧开关/可见性回调与前后台校正。
 */
export class DesktopLyricController {
  private host: DesktopLyricHost;
  private desktopLyricEnabled: boolean = false;
  private desktopLyricApplied: boolean = false;
  /** 冷启动恢复的展示歌曲：允许在 idle 态显示桌面歌词。 */
  private desktopLyricDisplaySong: boolean = false;
  private desktopLyricVisible: boolean = false;
  private desktopLyricVisibilityRequested: boolean | undefined = undefined;
  private desktopLyricVisibilityToken: number = 0;
  private desktopLyricHideGuardUntil: number = 0;
  private appForeground: boolean = true;
  private desktopLyricQueue: Promise<void> = Promise.resolve();
  private desktopLyricController: avSession.AVSessionController | undefined = undefined;
  private desktopLyricEnabledCallback: (enabled: boolean) => void =
    (enabled: boolean): void => {
      this.onDesktopLyricEnabledFromSystem(enabled);
    };
  private desktopLyricVisibilityCallback: (visible: boolean) => void =
    (visible: boolean): void => {
      this.onDesktopLyricVisibilityChanged(visible);
    };

  constructor(host: DesktopLyricHost) {
    this.host = host;
  }

  isEnabled(): boolean {
    return this.desktopLyricEnabled;
  }

  setDisplaySongAllowed(allowed: boolean): void {
    this.desktopLyricDisplaySong = allowed;
  }

  /** initSession 开始时：解绑旧控制器并清空已应用/可见状态。 */
  resetForSessionInit(): void {
    this.unbindController();
    this.desktopLyricApplied = false;
    this.desktopLyricVisible = false;
    this.desktopLyricVisibilityRequested = undefined;
    this.desktopLyricVisibilityToken++;
    this.desktopLyricHideGuardUntil = 0;
  }

  /** 会话就绪后：绑定系统开关回调、可见性回调，并应用待生效的开关。 */
  attachSession(session: avSession.AVSession): void {
    void this.bindDesktopLyricController(session);
    try {
      session.onDesktopLyricVisibilityChanged(this.desktopLyricVisibilityCallback);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Audio', `desktop lyric visibility watch failed: ${err.code} ${err.message}`);
    }
    if (this.desktopLyricEnabled) {
      this.scheduleDesktopLyricApply();
    }
  }

  /** 当前设备是否支持系统桌面歌词；undefined 表示查询失败。 */
  async isSupported(): Promise<boolean | undefined> {
    try {
      return await avSession.isDesktopLyricSupported();
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Audio', `desktop lyric support check failed: ${err.code} ${err.message}`);
      return undefined;
    }
  }

  /** 应用前后台变化；桌面歌词在后台保持显示，回前台先校正开关再补可见性同步。 */
  setAppForeground(visible: boolean): void {
    if (this.appForeground === visible) {
      return;
    }
    this.appForeground = visible;
    if (visible) {
      this.scheduleDesktopLyricForegroundSync();
    }
  }

  /** 回前台查询系统实际桌面歌词开关；系统回调可能因后台被延迟。 */
  private async refreshDesktopLyricEnabledFromSystem(): Promise<void> {
    const controller: avSession.AVSessionController | undefined = this.desktopLyricController;
    if (controller === undefined) {
      return;
    }
    try {
      const enabled: boolean = await controller.isDesktopLyricEnabled();
      if (this.desktopLyricController !== controller) {
        return;
      }
      if (this.desktopLyricEnabled !== enabled || this.desktopLyricApplied !== enabled) {
        Logger.info('Audio', `desktop lyric enabled synced from system: ${enabled}`);
      }
      this.onDesktopLyricEnabledFromSystem(enabled);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Audio', `desktop lyric enabled query failed: ${err.code} ${err.message}`);
    }
  }

  /** 串行排到 enable/disable apply 之后，避免查询结果覆盖 App 内刚切换的状态。 */
  private scheduleDesktopLyricForegroundSync(): void {
    this.desktopLyricQueue = this.desktopLyricQueue
      .then(() => this.refreshDesktopLyricEnabledFromSystem())
      .then(() => this.syncVisibility())
      .catch((err: BusinessError) => {
        Logger.warn('Audio', `desktop lyric foreground sync failed: ${err.code} ${err.message}`);
      });
  }

  /** 设置桌面歌词开关；会话未就绪时先记录，initSession 完成后应用。 */
  setEnabled(enabled: boolean): void {
    if (this.desktopLyricEnabled === enabled) {
      return;
    }
    this.desktopLyricEnabled = enabled;
    this.host.syncFormCard(true);
    this.scheduleDesktopLyricApply();
  }

  private scheduleDesktopLyricApply(): void {
    this.desktopLyricQueue = this.desktopLyricQueue
      .then(() => this.applyDesktopLyricEnabled())
      .catch((err: BusinessError) => {
        Logger.warn('Audio', `desktop lyric apply failed: ${err.code} ${err.message}`);
      });
  }

  private notifyDesktopLyricApplyFailed(targetEnabled: boolean): void {
    this.host.onApplyFailed(targetEnabled);
  }

  private async applyDesktopLyricEnabled(): Promise<void> {
    const session: avSession.AVSession | undefined = this.host.getSession();
    if (!this.host.isSessionReady() || session === undefined) {
      return;
    }
    if (this.desktopLyricEnabled === this.desktopLyricApplied) {
      this.syncVisibility();
      return;
    }
    if (this.desktopLyricEnabled) {
      this.desktopLyricVisibilityToken++;
      this.desktopLyricVisibilityRequested = undefined;
      try {
        await session.enableDesktopLyric(true);
        if (this.host.getSession() !== session || !this.host.isSessionReady()) {
          return;
        }
        this.desktopLyricApplied = true;
        if (!this.desktopLyricEnabled) {
          this.scheduleDesktopLyricApply();
          return;
        }
        this.syncVisibility();
      } catch (error) {
        if (this.host.getSession() === session && this.host.isSessionReady() && this.desktopLyricEnabled) {
          this.desktopLyricVisibilityToken++;
          this.desktopLyricVisibilityRequested = undefined;
          this.desktopLyricEnabled = false;
          this.desktopLyricApplied = false;
          this.desktopLyricVisible = false;
          this.host.syncFormCard(true);
          this.notifyDesktopLyricApplyFailed(true);
        }
        const err = error as BusinessError;
        Logger.warn('Audio', `desktop lyric enable failed: ${err.code} ${err.message}`);
      }
      return;
    }
    await this.hideDesktopLyricForDisable(session);
    try {
      await session.enableDesktopLyric(false);
      if (this.host.getSession() !== session || !this.host.isSessionReady()) {
        return;
      }
      this.desktopLyricApplied = false;
      this.desktopLyricVisible = false;
      this.desktopLyricVisibilityRequested = undefined;
      this.desktopLyricVisibilityToken++;
      if (this.desktopLyricEnabled) {
        this.scheduleDesktopLyricApply();
      }
    } catch (error) {
      if (this.host.getSession() === session && this.host.isSessionReady() && !this.desktopLyricEnabled) {
        this.desktopLyricEnabled = true;
        this.desktopLyricApplied = true;
        this.desktopLyricVisibilityToken++;
        this.desktopLyricVisibilityRequested = undefined;
        this.host.syncFormCard(true);
        this.notifyDesktopLyricApplyFailed(false);
        this.syncVisibility();
      }
      const err = error as BusinessError;
      Logger.warn('Audio', `desktop lyric disable failed: ${err.code} ${err.message}`);
    }
  }

  /** 关闭流程单独隐藏，避免把 transient load/prepare 也当成用户关闭。 */
  private async hideDesktopLyricForDisable(session: avSession.AVSession): Promise<void> {
    this.desktopLyricVisibilityToken++;
    this.desktopLyricVisibilityRequested = undefined;
    this.desktopLyricHideGuardUntil = Date.now() + DESKTOP_LYRIC_VISIBILITY_GUARD_MS;
    if (!this.desktopLyricApplied && !this.desktopLyricVisible) {
      return;
    }
    try {
      await session.setDesktopLyricVisible(false);
      if (this.host.getSession() === session) {
        this.desktopLyricVisible = false;
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Audio', `desktop lyric hide failed: ${err.code} ${err.message}`);
    }
  }

  /** 桌面歌词可显示：正在播放/暂停，或冷启动展示歌曲的 idle 态。 */
  private desktopLyricShowable(): boolean {
    return isDesktopLyricShowable(this.host.hasSong(), this.host.getState(), this.desktopLyricDisplaySong);
  }

  /** 只在播放/暂停或冷启动展示歌曲时显示；隐藏由禁用、stop、release 显式触发。 */
  syncVisibility(): void {
    if (!this.desktopLyricEnabled || !this.desktopLyricApplied || !this.host.isSessionReady()) {
      return;
    }
    if (!this.desktopLyricShowable()) {
      return;
    }
    this.requestVisibility(true);
  }

  /** 串行化可见性请求，并用 token 防止旧 Promise 覆盖新状态。 */
  requestVisibility(visible: boolean): void {
    if (!this.host.isSessionReady()) {
      return;
    }
    const session: avSession.AVSession | undefined = this.host.getSession();
    if (session === undefined) {
      return;
    }
    if (visible && (!this.desktopLyricEnabled || !this.desktopLyricApplied)) {
      return;
    }
    if (!visible && !this.desktopLyricApplied && !this.desktopLyricVisible) {
      return;
    }
    if (this.desktopLyricVisibilityRequested === visible) {
      return;
    }
    if (this.desktopLyricVisibilityRequested === undefined && visible === this.desktopLyricVisible) {
      return;
    }
    this.desktopLyricVisibilityRequested = visible;
    const token: number = ++this.desktopLyricVisibilityToken;
    if (!visible) {
      this.desktopLyricHideGuardUntil = Date.now() + DESKTOP_LYRIC_VISIBILITY_GUARD_MS;
    }
    session.setDesktopLyricVisible(visible).then(() => {
      if (token !== this.desktopLyricVisibilityToken) {
        return;
      }
      this.desktopLyricVisible = visible;
      this.desktopLyricVisibilityRequested = undefined;
    }).catch((err: BusinessError) => {
      if (token !== this.desktopLyricVisibilityToken) {
        return;
      }
      this.desktopLyricVisibilityRequested = undefined;
      Logger.warn('Audio', `desktop lyric visible failed: ${err.code} ${err.message}`);
    });
  }

  private async bindDesktopLyricController(session: avSession.AVSession): Promise<void> {
    try {
      const controller: avSession.AVSessionController = await session.getController();
      if (this.host.getSession() !== session || !this.host.isSessionReady()) {
        await controller.destroy();
        return;
      }
      this.unbindController();
      this.desktopLyricController = controller;
      controller.onDesktopLyricEnabled(this.desktopLyricEnabledCallback);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Audio', `desktop lyric controller bind failed: ${err.code} ${err.message}`);
    }
  }

  unbindController(): void {
    const controller: avSession.AVSessionController | undefined = this.desktopLyricController;
    this.desktopLyricController = undefined;
    if (controller === undefined) {
      return;
    }
    try {
      controller.offDesktopLyricEnabled(this.desktopLyricEnabledCallback);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Audio', `desktop lyric controller off failed: ${err.code} ${err.message}`);
    }
    controller.destroy().catch((err: BusinessError) => {
      Logger.warn('Audio', `desktop lyric controller destroy failed: ${err.code} ${err.message}`);
    });
  }

  isApplied(): boolean {
    return this.desktopLyricApplied;
  }

  /** release：解除会话上的可见性回调（同步）。 */
  unwatchVisibility(lyricSession: avSession.AVSession): void {
    try {
      lyricSession.offDesktopLyricVisibilityChanged(this.desktopLyricVisibilityCallback);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Audio', `desktop lyric visibility unwatch failed: ${err.code} ${err.message}`);
    }
  }

  /** release：已应用时隐藏气泡；仅在 isApplied() 时由调用方 await。 */
  async hideForRelease(lyricSession: avSession.AVSession): Promise<void> {
    try {
      await lyricSession.setDesktopLyricVisible(false);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Audio', `desktop lyric hide on release failed: ${err.code} ${err.message}`);
    }
  }

  /** release 末尾：作废在途可见性请求并清空已应用/可见状态（保留用户开关）。 */
  resetAfterRelease(): void {
    this.desktopLyricVisibilityToken++;
    this.desktopLyricVisibilityRequested = undefined;
    this.desktopLyricApplied = false;
    this.desktopLyricVisible = false;
  }

  private onDesktopLyricEnabledFromSystem(enabled: boolean): void {
    if (this.desktopLyricEnabled === enabled && this.desktopLyricApplied === enabled) {
      return;
    }
    this.desktopLyricEnabled = enabled;
    this.desktopLyricApplied = enabled;
    if (!enabled) {
      this.desktopLyricVisibilityToken++;
      this.desktopLyricVisibilityRequested = undefined;
      this.desktopLyricHideGuardUntil = Date.now() + DESKTOP_LYRIC_VISIBILITY_GUARD_MS;
      const wasVisible: boolean = this.desktopLyricVisible;
      this.desktopLyricVisible = false;
      const session: avSession.AVSession | undefined = this.host.getSession();
      if (wasVisible && session !== undefined) {
        session.setDesktopLyricVisible(false).catch((err: BusinessError) => {
          Logger.warn('Audio', `desktop lyric hide failed: ${err.code} ${err.message}`);
        });
      }
    } else {
      this.syncVisibility();
    }
    this.host.syncFormCard(true);
    this.host.onEnabledChanged(enabled);
  }

  private onDesktopLyricVisibilityChanged(visible: boolean): void {
    Logger.info('Audio', `desktop lyric visibility cb visible=${visible} ` +
      `requested=${this.desktopLyricVisibilityRequested} local=${this.desktopLyricVisible} ` +
      `fg=${this.appForeground} enabled=${this.desktopLyricEnabled} applied=${this.desktopLyricApplied} ` +
      `state=${this.host.getState()}`);
    if (this.desktopLyricVisibilityRequested === visible) {
      this.desktopLyricVisible = visible;
      this.desktopLyricVisibilityRequested = undefined;
      return;
    }
    // 有应用请求在途时，系统回调可能来自上一轮 hide/show，先忽略。
    if (this.desktopLyricVisibilityRequested !== undefined) {
      return;
    }
    if (visible === this.desktopLyricVisible) {
      return;
    }
    this.desktopLyricVisible = visible;
    if (visible) {
      return;
    }
    // 只保护应用自身 hide 的回调；气泡已显示后收到 false 视为用户关闭，后台同样生效。
    if (Date.now() < this.desktopLyricHideGuardUntil) {
      return;
    }
    if (!this.desktopLyricEnabled || !this.desktopLyricApplied || !this.desktopLyricShowable()) {
      return;
    }
    // 前台或后台无应用请求时收到 false，视为用户关闭系统歌词气泡。
    Logger.info('Audio', 'desktop lyric closed by user, disabling');
    this.desktopLyricVisibilityToken++;
    this.desktopLyricVisibilityRequested = undefined;
    this.desktopLyricEnabled = false;
    this.desktopLyricApplied = false;
    this.desktopLyricVisible = false;
    this.host.syncFormCard(true);
    const session: avSession.AVSession | undefined = this.host.getSession();
    if (session !== undefined) {
      session.enableDesktopLyric(false).catch((err: BusinessError) => {
        Logger.warn('Audio', `desktop lyric disable after close failed: ${err.code} ${err.message}`);
      });
    }
    this.host.onEnabledChanged(false);
  }
}
