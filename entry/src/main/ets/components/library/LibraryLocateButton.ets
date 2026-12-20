import { getPreferenceAccess } from '../../common/PreferenceAccess';
import { I18n } from '../../common/I18n';
import { LOCATE_FAIL_FEEDBACK_MS } from '../../common/UiTiming';
import { resolveWindowHeightVp, resolveWindowWidthVp } from '../../common/WindowMetrics';
import { Theme } from '../../common/Theme';
import { TapButton } from '../TapButton';
import { HEADER_ACTION_ICON_SIZE } from '../../common/LayoutConstants';
import {
  DOCK_REVEAL_SHIFT_X, LOCATE_APPEAR_MS, LOCATE_APPEAR_SCALE, LOCATE_BOTTOM_INSET, LOCATE_DISAPPEAR_MS,
  LOCATE_DISAPPEAR_SCALE, LOCATE_DRAG_SLOP, LOCATE_LEFT_INSET, LOCATE_POS_KEY_X, LOCATE_POS_KEY_Y,
  LOCATE_POS_SIDE_KEY, LOCATE_RIGHT_INSET
} from '../../common/library/LibraryConstants';

const GRIP_MIRROR_ANIM_MS: number = 260;
/** 与定位失败 Toast 共用时长，避免图标与提示消失时间不一致。 */
const LOCATE_FAIL_MARK_MS: number = LOCATE_FAIL_FEEDBACK_MS;
const LOCATE_TAP_PRESS_MS: number = 90;
const LOCATE_TAP_RETURN_MS: number = 150;
const LOCATE_TAP_PRESS_SCALE: number = 0.9;

enum LocateSide {
  UNKNOWN = 0,
  LEFT = 1,
  RIGHT = 2
}

@ComponentV2
export struct LibraryLocateButton {
  /** 是否满足可定位显示条件；组件始终挂载，通过内部动画淡入淡出。 */
  @Param visible: boolean = true;
  @Param dockReveal: number = 0;
  @Param rootOriginX: number = 0;
  @Param rootOriginY: number = 0;
  @Param safeTop: number = 44;
  /** 当前窗口宽高（vp）：持久化坐标需要限制在当前窗口内。 */
  @Param windowWidthVp: number = 0;
  @Param windowHeightVp: number = 0;
  @Param holdingSide: number = 0;
  /** 定位失败信号版本：由父级在失败时递增，按钮据此短暂显示失败图标。 */
  @Param locateFailureVersion: number = 0;
  @Event onLocate: () => void = () => {};

  @Local private locateX: number = -1;
  @Local private locateY: number = -1;
  @Local private locateDragging: boolean = false;
  @Local private locateFailed: boolean = false;
  @Local private locateTapScale: number = 1;
  @Local private appearProgress: number = 1;
  @Local private appearScale: number = 1;
  private locateTapAnimToken: number = 0;
  @Local private appliedSide: number = LocateSide.UNKNOWN;
  private locatePressing: boolean = false;
  private locateSuppressTap: boolean = false;
  private locateLongPressTimer: number = -1;
  private locateFailTimer: number = -1;
  private locateDownX: number = 0;
  private locateDownY: number = 0;
  private locatePointerX: number = 0;
  private locatePointerY: number = 0;
  private locateDragOriginX: number = 0;
  private locateDragOriginY: number = 0;
  private locateStartX: number = 0;
  private locateStartY: number = 0;
  private locateMoved: boolean = false;
  private hasCustomPosition: boolean = false;

  aboutToAppear(): void {
    this.loadPosition();
    this.syncInitialHoldingSide();
    this.appearProgress = this.visible ? 1 : 0;
    this.appearScale = this.visible ? 1 : LOCATE_APPEAR_SCALE;
  }

  @Monitor('visible')
  onVisibleChanged(): void {
    const show: boolean = this.visible;
    this.getUIContext().animateTo({
      duration: show ? LOCATE_APPEAR_MS : LOCATE_DISAPPEAR_MS,
      curve: Theme.EASE
    }, () => {
      this.appearProgress = show ? 1 : 0;
      this.appearScale = show ? 1 : LOCATE_DISAPPEAR_SCALE;
    });
  }

  aboutToDisappear(): void {
    this.locateTapAnimToken++;
    this.clearTimer();
    this.clearLocateFailTimer();
  }

  private layoutWidthVp(): number {
    return resolveWindowWidthVp(this.windowWidthVp, this.getUIContext());
  }

  private layoutHeightVp(): number {
    return resolveWindowHeightVp(this.windowHeightVp, this.getUIContext());
  }

  private minX(): number {
    return LOCATE_LEFT_INSET;
  }

  private maxX(): number {
    return Math.max(this.minX(), this.layoutWidthVp() - LOCATE_RIGHT_INSET - Theme.HIT_SIZE_LARGE);
  }

  private minY(): number {
    return this.safeTop + Theme.HEADER_HIT + Theme.PAGE_PADDING;
  }

  private maxY(): number {
    return Math.max(this.minY(), this.layoutHeightVp() - LOCATE_BOTTOM_INSET - Theme.HIT_SIZE_LARGE);
  }

  private defaultX(): number {
    if (this.appliedSide === LocateSide.LEFT) {
      return this.minX();
    }
    return this.maxX();
  }

  private defaultY(): number {
    return Math.max(this.minY(), this.layoutHeightVp() - LOCATE_BOTTOM_INSET - Theme.HIT_SIZE_LARGE);
  }

  private clampX(value: number): number {
    return Math.min(this.maxX(), Math.max(this.minX(), value));
  }

  private clampY(value: number): number {
    return Math.min(this.maxY(), Math.max(this.minY(), value));
  }

  private displayX(): number {
    return this.hasCustomPosition ? this.clampX(this.locateX) : this.defaultX();
  }

  private displayY(): number {
    return this.hasCustomPosition ? this.clampY(this.locateY) : this.defaultY();
  }

  private loadPosition(): void {
    const store = getPreferenceAccess();
    if (store === undefined) {
      this.appliedSide = LocateSide.UNKNOWN;
      this.hasCustomPosition = false;
      this.locateX = -1;
      this.locateY = -1;
      return;
    }
    const savedX: number = store.getNumber(LOCATE_POS_KEY_X, -1);
    const savedY: number = store.getNumber(LOCATE_POS_KEY_Y, -1);
    const savedSide: number = store.getNumber(LOCATE_POS_SIDE_KEY, LocateSide.UNKNOWN);
    this.appliedSide = savedSide === LocateSide.LEFT || savedSide === LocateSide.RIGHT
      ? savedSide : LocateSide.UNKNOWN;
    this.hasCustomPosition = savedX >= 0 && savedY >= 0;
    this.locateX = this.hasCustomPosition ? this.clampX(savedX) : -1;
    this.locateY = this.hasCustomPosition ? this.clampY(savedY) : -1;
  }

  private savePosition(): void {
    const store = getPreferenceAccess();
    if (store === undefined) {
      return;
    }
    if (!this.hasCustomPosition || this.locateX < 0 || this.locateY < 0) {
      store.putNumber(LOCATE_POS_SIDE_KEY, this.appliedSide);
      return;
    }
    store.putNumber(LOCATE_POS_KEY_X, Math.round(this.locateX));
    store.putNumber(LOCATE_POS_KEY_Y, Math.round(this.locateY));
    store.putNumber(LOCATE_POS_SIDE_KEY, this.appliedSide);
  }

  private saveSide(): void {
    const store = getPreferenceAccess();
    if (store !== undefined) {
      store.putNumber(LOCATE_POS_SIDE_KEY, this.appliedSide);
    }
  }

  private syncInitialHoldingSide(): void {
    const side: number = this.holdingSide;
    if (side !== LocateSide.LEFT && side !== LocateSide.RIGHT) {
      return;
    }
    if (this.appliedSide === LocateSide.UNKNOWN) {
      this.appliedSide = side;
      this.saveSide();
    }
  }

  @Monitor('holdingSide')
  onHoldingSideChanged(mon?: IMonitor): void {
    const side: number = this.holdingSide;
    if (side !== LocateSide.LEFT && side !== LocateSide.RIGHT) {
      return;
    }
    if (this.appliedSide === LocateSide.UNKNOWN) {
      this.appliedSide = side;
      this.saveSide();
      return;
    }
    if (side === this.appliedSide) {
      return;
    }
    if (this.locateDragging || this.locatePressing) {
      return;
    }
    this.mirrorTo(side);
  }

  /** 定位失败：短暂切换为带感叹号的定位图标，2s 后恢复。 */
  @Monitor('locateFailureVersion')
  onLocateFailureChanged(mon?: IMonitor): void {
    this.markLocateFailed();
  }

  /** 左右手切换：以可移动范围中心线为轴，按钮平滑滑到镜像位置（Y 不变）。 */
  private mirrorTo(nextSide: number): void {
    const oldX: number = this.displayX();
    const mirroredX: number = this.clampX(this.minX() + this.maxX() - oldX);

    if (Math.abs(mirroredX - oldX) < 0.5) {
      if (this.hasCustomPosition) {
        this.locateX = mirroredX;
      }
      this.appliedSide = nextSide;
      if (this.hasCustomPosition) {
        this.savePosition();
      } else {
        this.saveSide();
      }
      return;
    }

    this.getUIContext().animateTo({
      duration: GRIP_MIRROR_ANIM_MS,
      curve: Theme.EASE
    }, () => {
      if (this.hasCustomPosition) {
        this.locateX = mirroredX;
      }
      this.appliedSide = nextSide;
    });
    if (this.hasCustomPosition) {
      this.savePosition();
    } else {
      this.saveSide();
    }
  }

  private clearTimer(): void {
    if (this.locateLongPressTimer >= 0) {
      clearTimeout(this.locateLongPressTimer);
      this.locateLongPressTimer = -1;
    }
  }

  private clearLocateFailTimer(): void {
    if (this.locateFailTimer >= 0) {
      clearTimeout(this.locateFailTimer);
      this.locateFailTimer = -1;
    }
  }

  private markLocateFailed(): void {
    this.locateFailed = true;
    this.clearLocateFailTimer();
    this.locateFailTimer = setTimeout(() => {
      this.locateFailTimer = -1;
      this.locateFailed = false;
    }, LOCATE_FAIL_MARK_MS);
  }

  private startDrag(): void {
    if (this.locateDragging) {
      return;
    }
    this.locateTapAnimToken++;
    this.locateTapScale = 1;
    this.locateSuppressTap = true;
    this.locateStartX = this.displayX();
    this.locateStartY = this.displayY();
    this.locateDragOriginX = this.locatePointerX;
    this.locateDragOriginY = this.locatePointerY;
    this.getUIContext().animateTo({ duration: Theme.D_PRESS, curve: Theme.EASE }, () => {
      this.locateDragging = true;
    });
  }

  private playLocateTap(): void {
    const token: number = ++this.locateTapAnimToken;
    this.getUIContext().animateTo({
      duration: LOCATE_TAP_PRESS_MS,
      curve: Theme.EASE,
      onFinish: () => {
        if (token !== this.locateTapAnimToken) {
          return;
        }
        this.getUIContext().animateTo({
          duration: LOCATE_TAP_RETURN_MS,
          curve: Theme.EASE
        }, () => {
          this.locateTapScale = 1;
        });
      }
    }, () => {
      this.locateTapScale = LOCATE_TAP_PRESS_SCALE;
    });
  }

  private handleTouch(event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      this.clearTimer();
      this.locateSuppressTap = false;
      this.locateDragging = false;
      this.locateMoved = false;
      this.locatePressing = true;
      if (event.touches.length > 0) {
        this.locateDownX = event.touches[0].windowX - this.rootOriginX;
        this.locateDownY = event.touches[0].windowY - this.rootOriginY;
        this.locatePointerX = this.locateDownX;
        this.locatePointerY = this.locateDownY;
      }
      this.locateLongPressTimer = setTimeout(() => {
        this.locateLongPressTimer = -1;
        this.startDrag();
      }, Theme.LONG_PRESS_MS);
    } else if (event.type === TouchType.Move) {
      if (event.touches.length === 0) {
        return;
      }
      const x: number = event.touches[0].windowX - this.rootOriginX;
      const y: number = event.touches[0].windowY - this.rootOriginY;
      this.locatePointerX = x;
      this.locatePointerY = y;
      if (!this.locateDragging) {
        if (Math.abs(x - this.locateDownX) > LOCATE_DRAG_SLOP ||
          Math.abs(y - this.locateDownY) > LOCATE_DRAG_SLOP) {
          this.clearTimer();
        }
        return;
      }
      this.locateMoved = true;
      this.hasCustomPosition = true;
      this.locateX = this.clampX(this.locateStartX + (x - this.locateDragOriginX));
      this.locateY = this.clampY(this.locateStartY + (y - this.locateDragOriginY));
    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      this.clearTimer();
      this.locatePressing = false;
      if (this.locateDragging) {
        this.getUIContext().animateTo({ duration: Theme.D_PRESS, curve: Theme.EASE }, () => {
          this.locateDragging = false;
        });
        if (this.locateMoved) {
          this.hasCustomPosition = true;
          this.savePosition();
        }
      } else {
        const latest: number = this.holdingSide;
        if ((latest === LocateSide.LEFT || latest === LocateSide.RIGHT) &&
          latest !== this.appliedSide) {
          this.mirrorTo(latest);
        }
      }
    }
  }

  build() {
    TapButton({
      iconName: this.locateFailed ? 'locate-failed' : 'locate',
      hitSize: Theme.HIT_SIZE_LARGE,
      visualSize: Theme.CONTROL_VISUAL_SIZE,
      bg: Theme.ACCENT,
      iconSize: HEADER_ACTION_ICON_SIZE,
      color: Theme.ON_ACCENT,
      strokeWidth: Theme.ICON_STROKE_THIN,
      useMaterial: false,
      blurBackdrop: false,
      accessibilityLabel: I18n.t('locate_current'),
      onTap: () => {
        if (this.locateSuppressTap) {
          return;
        }
        this.playLocateTap();
        this.onLocate();
      }
    })
      .position({ x: this.displayX(), y: this.displayY() })
      .scale({
        x: (this.locateDragging ? 1.1 : 1) * this.locateTapScale * this.appearScale,
        y: (this.locateDragging ? 1.1 : 1) * this.locateTapScale * this.appearScale
      })
      .translate({ x: -this.dockReveal * DOCK_REVEAL_SHIFT_X })
      .opacity((1 - this.dockReveal) * this.appearProgress)
      .visibility(this.dockReveal < 0.999 && this.appearProgress > 0.001 ?
        Visibility.Visible : Visibility.Hidden)
      .hitTestBehavior(this.dockReveal < 0.1 && this.appearProgress > 0.9 ?
        HitTestMode.Default : HitTestMode.None)
      .zIndex(3)
      .onTouch((event: TouchEvent) => {
        this.handleTouch(event);
      })
  }
}
