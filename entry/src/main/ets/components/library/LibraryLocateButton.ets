import { CacheService } from '../../service/CacheService';
import { I18n } from '../../common/I18n';
import { resolveWindowHeightVp, resolveWindowWidthVp } from '../../common/WindowMetrics';
import { Theme } from '../../common/Theme';
import { TapButton } from '../TapButton';
import {
  DOCK_REVEAL_SHIFT_X, LOCATE_BOTTOM_INSET, LOCATE_DRAG_SLOP, LOCATE_POS_KEY_X, LOCATE_POS_KEY_Y,
  LOCATE_RIGHT_INSET
} from '../../pages/index/LibraryConstants';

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
  private locateSuppressTap: boolean = false;
  private locateLongPressTimer: number = -1;
  private locateDownX: number = 0;
  private locateDownY: number = 0;
  private locateStartX: number = 0;
  private locateStartY: number = 0;
  private locateMoved: boolean = false;

  aboutToAppear(): void {
    this.loadPosition();
  }

  aboutToDisappear(): void {
    this.clearTimer();
  }

  private layoutWidthVp(): number {
    return resolveWindowWidthVp(this.windowWidthVp, this.getUIContext());
  }

  private layoutHeightVp(): number {
    return resolveWindowHeightVp(this.windowHeightVp, this.getUIContext());
  }

  private minX(): number {
    return Theme.PAGE_PADDING;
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
    return Math.max(Theme.PAGE_PADDING,
      this.layoutWidthVp() - LOCATE_RIGHT_INSET - Theme.HIT_SIZE_LARGE);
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
    return this.clampX(this.locateX >= 0 ? this.locateX : this.defaultX());
  }

  private displayY(): number {
    return this.clampY(this.locateY >= 0 ? this.locateY : this.defaultY());
  }

  private loadPosition(): void {
    const cache: CacheService = CacheService.getInstance();
    const savedX: number = cache.getNumber(LOCATE_POS_KEY_X, -1);
    const savedY: number = cache.getNumber(LOCATE_POS_KEY_Y, -1);
    this.locateX = savedX >= 0 ? this.clampX(savedX) : this.defaultX();
    this.locateY = savedY >= 0 ? this.clampY(savedY) : this.defaultY();
  }

  private savePosition(): void {
    const cache: CacheService = CacheService.getInstance();
    cache.putNumber(LOCATE_POS_KEY_X, Math.round(this.locateX));
    cache.putNumber(LOCATE_POS_KEY_Y, Math.round(this.locateY));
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
      this.locateX = this.clampX(this.locateStartX + (x - this.locateDownX));
      this.locateY = this.clampY(this.locateStartY + (y - this.locateDownY));
    } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
      this.clearTimer();
      if (this.locateDragging) {
        this.getUIContext().animateTo({ duration: Theme.D_PRESS, curve: Theme.EASE }, () => {
          this.locateDragging = false;
        });
        if (this.locateMoved) {
          this.savePosition();
        }
      }
    }
  }

  build() {
    TapButton({
      iconName: 'locate',
      hitSize: Theme.HIT_SIZE_LARGE,
      visualSize: 36,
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
