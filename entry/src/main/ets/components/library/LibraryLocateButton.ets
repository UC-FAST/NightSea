import { getPreferenceAccess } from '../../common/PreferenceAccess';
import { I18n } from '../../common/I18n';
import { resolveWindowHeightVp, resolveWindowWidthVp } from '../../common/WindowMetrics';
import { Theme } from '../../common/Theme';
import { TapButton } from '../TapButton';
import { locateFadeGeometry, LocateFadeGeometry } from '../../common/library/LibraryLocateGeometry';
import {
  DOCK_REVEAL_SHIFT_X, LOCATE_BOTTOM_INSET, LOCATE_DRAG_SLOP, LOCATE_LEFT_INSET, LOCATE_POS_KEY_X,
  LOCATE_POS_KEY_Y, LOCATE_POS_SIDE_KEY, LOCATE_RIGHT_INSET
} from '../../common/library/LibraryConstants';

const GRIP_CROSSFADE_MS: number = 250;

enum LocateSide {
  UNKNOWN = 0,
  LEFT = 1,
  RIGHT = 2
}

@ComponentV2
export struct LibraryLocateButton {
  @Param dockReveal: number = 0;
  @Param rootOriginX: number = 0;
  @Param rootOriginY: number = 0;
  @Param safeTop: number = 44;
  /** 当前窗口宽高（vp）：持久化坐标需要限制在当前窗口内。 */
  @Param windowWidthVp: number = 0;
  @Param windowHeightVp: number = 0;
  @Param holdingSide: number = 0;
  @Event onLocate: () => void = () => {};

  @Local private locateX: number = -1;
  @Local private locateY: number = -1;
  @Local private locateDragging: boolean = false;
  @Local private appliedSide: number = LocateSide.UNKNOWN;
  @Local private gripFadeActive: boolean = false;
  @Local private gripFade: number = 0;
  @Local private gripGhostX: number = 0;
  @Local private gripGhostY: number = 0;
  private gripFadeToken: number = 0;
  private locateSuppressTap: boolean = false;
  private locateLongPressTimer: number = -1;
  private locateDownX: number = 0;
  private locateDownY: number = 0;
  private locateStartX: number = 0;
  private locateStartY: number = 0;
  private locateMoved: boolean = false;
  private hasCustomPosition: boolean = false;

  aboutToAppear(): void {
    this.loadPosition();
    this.syncInitialHoldingSide();
  }

  aboutToDisappear(): void {
    this.clearTimer();
    this.gripFadeToken++;
    this.gripFadeActive = false;
    this.gripFade = 0;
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

  private fadeFromX(): number {
    return this.gripFadeActive ? this.gripGhostX : this.displayX();
  }

  private fadeFromY(): number {
    return this.gripFadeActive ? this.gripGhostY : this.displayY();
  }

  private fadeGeometry(): LocateFadeGeometry {
    return locateFadeGeometry(this.fadeFromX(), this.fadeFromY(),
      this.displayX(), this.displayY(), Theme.HIT_SIZE_LARGE);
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
    if (this.locateDragging || this.gripFadeActive) {
      return;
    }
    this.mirrorTo(side);
  }

  /** 左右手切换：旧位置幽灵淡出、新位置主按钮淡入，不再横穿屏幕滑动。 */
  private mirrorTo(nextSide: number): void {
    const oldX: number = this.displayX();
    const oldY: number = this.displayY();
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

    this.gripGhostX = oldX;
    this.gripGhostY = oldY;
    this.gripFadeActive = true;
    this.gripFade = 0;
    if (this.hasCustomPosition) {
      this.locateX = mirroredX;
    }
    this.appliedSide = nextSide;
    if (this.hasCustomPosition) {
      this.savePosition();
    } else {
      this.saveSide();
    }

    const token: number = ++this.gripFadeToken;
    this.getUIContext().animateTo({
      duration: GRIP_CROSSFADE_MS,
      curve: Theme.EASE,
      onFinish: () => {
        if (token !== this.gripFadeToken) {
          return;
        }
        this.gripFadeActive = false;
        this.gripFade = 0;
      }
    }, () => {
      this.gripFade = 1;
    });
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

  @Builder
  MainButton() {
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
      .position({ x: this.fadeGeometry().mainX, y: this.fadeGeometry().mainY })
      .scale({ x: this.locateDragging ? 1.1 : 1, y: this.locateDragging ? 1.1 : 1 })
      .opacity(this.gripFadeActive ? this.gripFade : 1)
      .hitTestBehavior(this.gripFadeActive ? HitTestMode.None : HitTestMode.Default)
      .accessibilityLevel(this.gripFadeActive ? 'no' : 'yes')
      .onTouch((event: TouchEvent) => {
        this.handleTouch(event);
      })
  }

  @Builder
  GhostButton() {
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
      onTap: () => {
      }
    })
      .position({ x: this.fadeGeometry().ghostX, y: this.fadeGeometry().ghostY })
      .opacity(1 - this.gripFade)
      .hitTestBehavior(HitTestMode.None)
      .accessibilityLevel('no')
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.gripFadeActive) {
        this.GhostButton()
      }
      this.MainButton()
    }
      .width(this.fadeGeometry().width)
      .height(this.fadeGeometry().height)
      .position({ x: this.fadeGeometry().rootX, y: this.fadeGeometry().rootY })
      .translate({ x: -this.dockReveal * DOCK_REVEAL_SHIFT_X })
      .opacity(1 - this.dockReveal)
      .visibility(this.dockReveal < 0.999 ? Visibility.Visible : Visibility.Hidden)
      .hitTestBehavior(this.dockReveal < 0.1 ? HitTestMode.Default : HitTestMode.None)
      .zIndex(3)
  }
}
