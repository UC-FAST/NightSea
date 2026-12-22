import { common } from '@kit.AbilityKit';
import { KeyboardAvoidMode, UIContext, window } from '@kit.ArkUI';
import { applySystemBars } from '../../common/WindowChrome';
import { Theme } from '../../common/Theme';
import { Logger } from '../../common/Logger';
import { safeAreaEdgeVp } from '../../common/SafeAreaRules';
import {
  isCompactWindow,
  isLandscapeWindow,
  isWideWindow,
  resolveWindowHeightVp,
  resolveWindowWidthVp,
  SIDE_BY_SIDE_MIN_HEIGHT_VP
} from '../../common/WindowMetrics';

/** 窗口尺寸/方向切换后延迟复读避让区，等待系统安全区收敛。 */
const SAFE_AREA_REFRESH_DELAY_MS: number = 120;

export interface IndexWindowHost {
  getUIContext: () => UIContext;
  getRootWidth: () => number;
  setRootWidth: (width: number) => void;
  getWindowHeightVp: () => number;
  setWindowHeightVp: (height: number) => void;
  getIsWide: () => boolean;
  setIsWide: (wide: boolean) => void;
  getIsLandscape: () => boolean;
  setIsLandscape: (landscape: boolean) => void;
  getIsCompactScreen: () => boolean;
  setIsCompactScreen: (compact: boolean) => void;
  bumpLayoutEpoch: () => void;
  getFoldExpanded: () => boolean;
  setSafeTop: (top: number) => void;
  getSafeBottom: () => number;
  setSafeBottom: (bottom: number) => void;
  setKeyboardHeight: (height: number) => void;
  onSideBySideChanged: () => void;
}

/** Index 的窗口尺寸、安全区、键盘监听与系统栏外壳。 */
export class IndexWindowController {
  private host: IndexWindowHost;
  private mainWindow: window.Window | undefined = undefined;
  private disposed: boolean = false;
  private avoidAreaListener: ((options: window.AvoidAreaOptions) => void) | undefined = undefined;
  private safeAreaRefreshTimer: number = -1;
  private systemBottomVp: number = 0;
  private indicatorBottomVp: number = 0;

  constructor(host: IndexWindowHost) {
    this.host = host;
  }

  /** 根布局尺寸变化：窗口内容区是列表、播放页与弹窗的唯一尺寸来源。 */
  applyWindowSize(widthVp: number, heightVp: number): void {
    const sideBySideBefore: boolean = this.sideBySide();
    let widthChanged: boolean = false;
    if (widthVp > 0 && Math.abs(widthVp - this.host.getRootWidth()) > 0.5) {
      this.host.setRootWidth(widthVp);
      widthChanged = true;
    }
    if (heightVp > 0 && Math.abs(heightVp - this.host.getWindowHeightVp()) > 0.5) {
      this.host.setWindowHeightVp(heightVp);
    }
    const wide: boolean = isWideWindow(this.host.getRootWidth());
    if (wide !== this.host.getIsWide()) {
      this.host.setIsWide(wide);
    }
    const landscape: boolean = isLandscapeWindow(this.host.getRootWidth(), this.host.getWindowHeightVp());
    if (landscape !== this.host.getIsLandscape()) {
      this.host.setIsLandscape(landscape);
    }
    const compact: boolean = isCompactWindow(this.host.getWindowHeightVp());
    if (compact !== this.host.getIsCompactScreen()) {
      this.host.setIsCompactScreen(compact);
    }
    if (widthChanged) {
      this.host.bumpLayoutEpoch();
    }
    if (sideBySideBefore !== this.sideBySide()) {
      this.host.onSideBySideChanged();
    }
  }

  layoutWidthVp(): number {
    return resolveWindowWidthVp(this.host.getRootWidth(), this.host.getUIContext());
  }

  layoutHeightVp(): number {
    return resolveWindowHeightVp(this.host.getWindowHeightVp(), this.host.getUIContext());
  }

  /** 双列：平板横屏，或大折叠展开（宽度需达到 isWide）。*/
  sideBySide(): boolean {
    return this.host.getIsWide() && (this.host.getIsLandscape() || this.host.getFoldExpanded()) &&
      this.layoutHeightVp() >= SIDE_BY_SIDE_MIN_HEIGHT_VP;
  }

  applyThemeMode(): void {
    // 外观固定深色：应用已在 EntryAbility 中屏蔽浅色模式，这里兜底，避免系统配置回调把主题切浅。
    Theme.applyMode(true);
    this.updateSystemBars(true);
  }

  /** 监听软键盘高度与系统避让区变化，用于把弹层顶到键盘上方并修正顶部安全区。*/
  initKeyboardWatcher(): void {
    try {
      window.getLastWindow(this.host.getUIContext().getHostContext() as common.Context)
        .then((win: window.Window) => {
          if (this.disposed) {
            return;
          }
          this.mainWindow = win;
          this.updateSystemBars(true);
          this.updateSafeTop(win);
          this.updateWindowMetricsFallback(win);
          win.on('keyboardHeightChange', (height: number) => {
            this.host.setKeyboardHeight(Math.max(0, this.toVp(height)));
          });
          win.on('windowSizeChange', () => {
            this.updateSafeTop(win);
            this.updateWindowMetricsFallback(win);
            this.scheduleSafeAreaRefresh(win);
          });
          this.bindAvoidAreaWatcher(win);
          this.scheduleSafeAreaRefresh(win);
        }).catch(() => { // silent-ok: 拿不到窗口时保持默认安全区
        });
    } catch (err) { // silent-ok: 拿不到窗口时保持默认安全区
    }
  }

  /** 读取状态栏高度，避免各页写死 44vp 在不同设备上偏高或偏低。*/
  initSafeTop(): void {
    try {
      window.getLastWindow(this.host.getUIContext().getHostContext() as common.Context)
        .then((win: window.Window) => {
          if (this.disposed) {
            return;
          }
          this.updateSafeTop(win);
        }).catch(() => {
          if (!this.disposed) {
            this.host.setSafeTop(44);
          }
        });
    } catch (err) {
      this.host.setSafeTop(44);
    }
  }

  /** 页面重新可见或方向/全屏状态可能变化时主动复读系统避让区。 */
  refreshSafeArea(): void {
    if (this.disposed) {
      return;
    }
    const win: window.Window | undefined = this.mainWindow;
    if (win !== undefined) {
      this.updateSafeTop(win);
      this.scheduleSafeAreaRefresh(win);
      return;
    }
    this.initSafeTop();
  }

  dispose(): void {
    this.disposed = true;
    if (this.safeAreaRefreshTimer >= 0) {
      clearTimeout(this.safeAreaRefreshTimer);
      this.safeAreaRefreshTimer = -1;
    }
    if (this.mainWindow !== undefined) {
      try {
        this.mainWindow.off('keyboardHeightChange');
        this.mainWindow.off('windowSizeChange');
        if (this.avoidAreaListener !== undefined) {
          this.mainWindow.off('avoidAreaChange', this.avoidAreaListener);
        }
      } catch (err) { // silent-ok: 页面销毁阶段取消窗口监听失败无需处理
      }
    }
    this.avoidAreaListener = undefined;
    this.host.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.OFFSET);
  }

  private bindAvoidAreaWatcher(win: window.Window): void {
    if (this.avoidAreaListener !== undefined) {
      return;
    }
    const listener: (options: window.AvoidAreaOptions) => void =
      (options: window.AvoidAreaOptions): void => {
        if (this.disposed) {
          return;
        }
        this.applyAvoidArea(options.type, options.area, 'avoidArea');
      };
    try {
      win.on('avoidAreaChange', listener);
      this.avoidAreaListener = listener;
    } catch (err) {
      Logger.warn('Window', 'register avoidAreaChange failed');
    }
  }

  private scheduleSafeAreaRefresh(win: window.Window): void {
    if (this.safeAreaRefreshTimer >= 0) {
      clearTimeout(this.safeAreaRefreshTimer);
    }
    this.safeAreaRefreshTimer = setTimeout(() => {
      this.safeAreaRefreshTimer = -1;
      if (this.disposed) {
        return;
      }
      this.updateSafeTop(win);
    }, SAFE_AREA_REFRESH_DELAY_MS);
  }

  /** 首帧用窗口矩形兜底；内容区 onAreaChange 之后以实测值为准。 */
  private updateWindowMetricsFallback(win: window.Window): void {
    const rootWidth: number = this.host.getRootWidth();
    if (rootWidth > 0 && this.host.getWindowHeightVp() > 0) {
      return;
    }
    try {
      const rect: window.Rect = win.getWindowProperties().windowRect;
      const widthVp: number = rootWidth > 0 ? rootWidth : this.toVp(rect.width);
      const heightVp: number = this.host.getWindowHeightVp() > 0
        ? this.host.getWindowHeightVp() : this.toVp(rect.height);
      this.applyWindowSize(widthVp, heightVp);
    } catch (err) { // silent-ok: 窗口矩形兜底失败时等 onAreaChange 实测值
    }
  }

  /** 状态栏/导航条内容色跟随明暗切换。*/
  private updateSystemBars(dark: boolean): void {
    applySystemBars(this.mainWindow, dark);
  }

  private updateSafeTop(win: window.Window): void {
    try {
      const area: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      this.applySystemArea(area, 'query');
    } catch (err) { // silent-ok: 避让区读取失败时保持默认安全区
    }
    try {
      const indicator: window.AvoidArea =
        win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      this.applyIndicatorArea(indicator, 'query');
    } catch (err) { // silent-ok: 导航条避让区读取失败时保持默认安全区
    }
  }

  private applyAvoidArea(type: window.AvoidAreaType, area: window.AvoidArea, source: string): void {
    if (type === window.AvoidAreaType.TYPE_SYSTEM) {
      this.applySystemArea(area, source);
      return;
    }
    if (type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
      this.applyIndicatorArea(area, source);
    }
  }

  private applySystemArea(area: window.AvoidArea, source: string): void {
    const topVp: number = safeAreaEdgeVp(area.visible, area.topRect.height,
      (px: number): number => this.toVp(px));
    const bottomVp: number = safeAreaEdgeVp(area.visible, area.bottomRect.height,
      (px: number): number => this.toVp(px));
    this.systemBottomVp = bottomVp;
    const mergedBottom: number = Math.max(this.systemBottomVp, this.indicatorBottomVp);
    this.host.setSafeTop(topVp);
    this.host.setSafeBottom(mergedBottom);
    Logger.info('Window', `safe area ${source} type=system visible=${area.visible} ` +
      `topPx=${area.topRect.height} top=${topVp.toFixed(1)} bottom=${mergedBottom.toFixed(1)}`);
  }

  private applyIndicatorArea(area: window.AvoidArea, source: string): void {
    const bottomVp: number = safeAreaEdgeVp(area.visible, area.bottomRect.height,
      (px: number): number => this.toVp(px));
    this.indicatorBottomVp = bottomVp;
    const mergedBottom: number = Math.max(this.systemBottomVp, this.indicatorBottomVp);
    this.host.setSafeBottom(mergedBottom);
    Logger.info('Window', `safe area ${source} type=indicator visible=${area.visible} ` +
      `bottomPx=${area.bottomRect.height} bottom=${mergedBottom.toFixed(1)}`);
  }

  private toVp(value: number): number {
    try {
      return this.host.getUIContext().px2vp(value);
    } catch (err) {
      return value;
    }
  }
}
