import { motion } from '@kit.MultimodalAwarenessKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { getPreferenceAccess } from '../../common/PreferenceAccess';
import { I18n } from '../../common/I18n';
import { Logger } from '../../common/Logger';
import { resolveWindowHeightVp, resolveWindowWidthVp } from '../../common/WindowMetrics';
import { Theme } from '../../common/Theme';
import { TapButton } from '../TapButton';
import {
  DOCK_REVEAL_SHIFT_X, LOCATE_BOTTOM_INSET, LOCATE_DRAG_SLOP, LOCATE_LEFT_INSET, LOCATE_POS_KEY_X,
  LOCATE_POS_KEY_Y, LOCATE_POS_SIDE_KEY, LOCATE_RIGHT_INSET
} from '../../common/library/LibraryConstants';

const GRIP_MIRROR_ANIM_MS: number = 260;

enum LocateSide {
  UNKNOWN = 0,
  LEFT = 1,
  RIGHT = 2
}

@Component
export struct LibraryLocateButton {
  @Prop dockReveal: number = 0;
  @Prop rootOriginX: number = 0;
  @Prop rootOriginY: number = 0;
  @Prop safeTop: number = 44;
  /** 当前窗口宽高（vp）：持久化坐标需要限制在当前窗口内。 */
  @Prop windowWidthVp: number = 0;
  @Prop windowHeightVp: number = 0;
  onLocate: () => void = () => {};

  @State private locateX: number = -1;
  @State private locateY: number = -1;
  @State private locateDragging: boolean = false;
  @State private appliedSide: number = LocateSide.UNKNOWN;
  private locateSuppressTap: boolean = false;
  private locateLongPressTimer: number = -1;
  private locateDownX: number = 0;
  private locateDownY: number = 0;
  private locateStartX: number = 0;
  private locateStartY: number = 0;
  private locateMoved: boolean = false;
  private hasCustomPosition: boolean = false;
  private holdingHandWatching: boolean = false;
  private holdingHandCallback: (status: motion.HoldingHandStatus) => void =
    (status: motion.HoldingHandStatus): void => {
      this.onHoldingHandChanged(status);
    };

  aboutToAppear(): void {
    this.loadPosition();
    this.startHoldingHandWatch();
  }

  aboutToDisappear(): void {
    this.clearTimer();
    this.stopHoldingHandWatch();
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

  private startHoldingHandWatch(): void {
    if (this.holdingHandWatching) {
      return;
    }
    if (!canIUse('SystemCapability.MultimodalAwareness.Motion')) {
      return;
    }
    try {
      motion.on('holdingHandChanged', this.holdingHandCallback);
      this.holdingHandWatching = true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Motion', `holding hand watch failed: ${err.code} ${err.message}`);
    }
  }

  private stopHoldingHandWatch(): void {
    if (!this.holdingHandWatching) {
      return;
    }
    this.holdingHandWatching = false;
    try {
      motion.off('holdingHandChanged', this.holdingHandCallback);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Motion', `holding hand unwatch failed: ${err.code} ${err.message}`);
    }
  }

  private onHoldingHandChanged(status: motion.HoldingHandStatus): void {
    if (status !== motion.HoldingHandStatus.LEFT_HAND_HELD &&
      status !== motion.HoldingHandStatus.RIGHT_HAND_HELD) {
      return;
    }
    const nextSide: number = status === motion.HoldingHandStatus.LEFT_HAND_HELD
      ? LocateSide.LEFT : LocateSide.RIGHT;
    if (this.appliedSide === LocateSide.UNKNOWN) {
      this.appliedSide = nextSide;
      this.saveSide();
      return;
    }
    if (nextSide === this.appliedSide) {
      return;
    }
    this.mirrorTo(nextSide);
  }

  /** 左右手切换：以可移动范围中心线为轴镜像当前 X，Y 保持不变。 */
  private mirrorTo(nextSide: number): void {
    const mirroredX: number = this.clampX(this.minX() + this.maxX() - this.displayX());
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

  private startDrag(): void {
    if (this.locateDragging) {
      return;
    }
    this.locateSuppressTap = true;
    this.getUIContext().animateTo({ duration: Theme.D_PRESS, curve: Theme.EASE }, () => {
      this.locateDragging = true;
    });
  }

  private handleTouch(event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      this.clearTimer();
      this.locateSuppressTap = false;
      this.locateDragging = false;
      this.locateMoved = false;
      this.locateStartX = this.displayX();
      this.locateStartY = this.displayY();
      if (event.touches.length > 0) {
        this.locateDownX = event.touches[0].windowX - this.rootOriginX;
        this.locateDownY = event.touches[0].windowY - this.rootOriginY;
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
      if (!this.locateDragging) {
        if (Math.abs(x - this.locateDownX) > LOCATE_DRAG_SLOP ||
          Math.abs(y - this.locateDownY) > LOCATE_DRAG_SLOP) {
          this.clearTimer();
        }
        return;
      }
      this.locateMoved = true;
      this.hasCustomPosition = true;
      this.locateX = this.clampX(this.locateStartX + (x - this.locateDownX));
      this.locateY = this.clampY(this.locateStartY + (y - this.locateDownY));
    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      this.clearTimer();
      if (this.locateDragging) {
        this.getUIContext().animateTo({ duration: Theme.D_PRESS, curve: Theme.EASE }, () => {
          this.locateDragging = false;
        });
        if (this.locateMoved) {
          this.hasCustomPosition = true;
          this.savePosition();
        }
      }
    }
  }

  build() {
    TapButton({
      iconName: 'locate',
      hitSize: Theme.HIT_SIZE_LARGE,
      visualSize: Theme.CONTROL_VISUAL_SIZE,
      bg: Theme.ACCENT,
      iconSize: 22,
      color: Theme.ON_ACCENT,
      strokeWidth: 1.5,
      useMaterial: false,
      blurBackdrop: false,
      accessibilityLabel: I18n.t('locate_current'),
      onTap: () => {
        if (this.locateSuppressTap) {
          return;
        }
        this.onLocate();
      }
    })
      .position({ x: this.displayX(), y: this.displayY() })
      .scale({ x: this.locateDragging ? 1.1 : 1, y: this.locateDragging ? 1.1 : 1 })
      .zIndex(3)
      .translate({ x: -this.dockReveal * DOCK_REVEAL_SHIFT_X })
      .opacity(1 - this.dockReveal)
      .visibility(this.dockReveal < 0.999 ? Visibility.Visible : Visibility.Hidden)
      .hitTestBehavior(this.dockReveal < 0.1 ? HitTestMode.Default : HitTestMode.None)
      .onTouch((event: TouchEvent) => {
        this.handleTouch(event);
      })
  }
}
