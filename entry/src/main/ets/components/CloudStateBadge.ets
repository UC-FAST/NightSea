import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { iconFontWeight, iconSymbol, iconTranslateX, iconTranslateY } from '../common/Icons';
import {
  CloudSyncBadgeState, cloudSyncBadgeIconName, cloudSyncBadgeLabelKey
} from '../model/CloudSyncBadgeState';

const BADGE_ICON_WEIGHT: FontWeight = iconFontWeight(Theme.ICON_STROKE_BOLD);

@ComponentV2
export struct CloudStateBadge {
  @Param state: number = CloudSyncBadgeState.HIDDEN;
  /** 非空时覆盖云状态图标（如 NAS 来源/下载），即使 state 为 HIDDEN 也保持可见。 */
  @Param overrideIconName: string = '';
  @Param overrideAccessibilityText: string = '';
  @Param badgeSize: number = Theme.BADGE_SIZE_SMALL;
  @Param iconSize: number = Theme.BADGE_ICON_SMALL;
  @Param left: number = 0;
  @Param top: number = 0;

  @Local private displayState: number = CloudSyncBadgeState.HIDDEN;
  @Local private displayOverrideIcon: string = '';
  @Local private displayOverrideText: string = '';
  @Local private badgeScale: number = 0;
  @Local private badgeOpacity: number = 0;
  private disappearing: boolean = false;

  private targetVisible(): boolean {
    return this.overrideIconName.length > 0 || this.state !== CloudSyncBadgeState.HIDDEN;
  }

  private targetIcon(): string {
    return this.overrideIconName.length > 0
      ? this.overrideIconName : cloudSyncBadgeIconName(this.state);
  }

  private displayVisible(): boolean {
    return this.displayOverrideIcon.length > 0 || this.displayState !== CloudSyncBadgeState.HIDDEN;
  }

  private displayIcon(): string {
    return this.displayOverrideIcon.length > 0
      ? this.displayOverrideIcon : cloudSyncBadgeIconName(this.displayState);
  }

  private applyTarget(): void {
    this.displayState = this.state;
    this.displayOverrideIcon = this.overrideIconName;
    this.displayOverrideText = this.overrideAccessibilityText;
  }

  private clearDisplay(): void {
    this.displayState = CloudSyncBadgeState.HIDDEN;
    this.displayOverrideIcon = '';
    this.displayOverrideText = '';
  }

  aboutToAppear(): void {
    if (this.targetVisible()) {
      this.applyTarget();
      this.badgeScale = 1;
      this.badgeOpacity = 1;
    }
  }

  @Monitor('state', 'overrideIconName', 'overrideAccessibilityText')
  private onStateChanged(mon?: IMonitor): void {
    if (!this.targetVisible()) {
      if (!this.displayVisible()) {
        return;
      }
      if (this.badgeScale <= 0 && this.badgeOpacity <= 0) {
        this.clearDisplay();
        return;
      }
      this.playDisappear();
      return;
    }
    if (!this.displayVisible() || this.badgeScale <= 0) {
      this.applyTarget();
      this.playAppear();
      return;
    }
    if (this.displayIcon() !== this.targetIcon()) {
      this.playDisappear();
      return;
    }
    this.applyTarget();
  }

  private playAppear(): void {
    this.disappearing = false;
    const keyframes: KeyframeState[] = [
      {
        duration: 0,
        event: () => {
          this.badgeScale = 0;
          this.badgeOpacity = 0;
        }
      },
      {
        duration: Theme.BADGE_APPEAR_MS,
        curve: Theme.EASE,
        event: () => {
          this.badgeScale = Theme.BADGE_OVERSHOOT;
          this.badgeOpacity = 1;
        }
      },
      {
        duration: Theme.BADGE_SETTLE_MS,
        curve: Theme.EASE,
        event: () => {
          this.badgeScale = 1;
          this.badgeOpacity = 1;
        }
      }
    ];
    this.getUIContext().keyframeAnimateTo({}, keyframes);
  }

  private playDisappear(): void {
    if (this.disappearing) {
      return;
    }
    this.disappearing = true;
    const keyframes: KeyframeState[] = [
      {
        duration: Theme.BADGE_DISAPPEAR_MS,
        curve: Theme.BADGE_DISAPPEAR_CURVE,
        event: () => {
          this.badgeScale = 0;
          this.badgeOpacity = 0;
        }
      }
    ];
    const param: KeyframeAnimateParam = {
      onFinish: () => {
        this.disappearing = false;
        this.badgeScale = 0;
        this.badgeOpacity = 0;
        if (!this.targetVisible()) {
          this.clearDisplay();
          return;
        }
        this.applyTarget();
        this.playAppear();
      }
    };
    this.getUIContext().keyframeAnimateTo(param, keyframes);
  }

  private cloudStateLabel(): string {
    if (this.displayOverrideIcon.length > 0) {
      return this.displayOverrideText;
    }
    const key: string = cloudSyncBadgeLabelKey(this.displayState);
    return key.length > 0 ? I18n.t(key) : '';
  }

  private accessibilityLevelForDisplay(): string {
    if (!this.displayVisible()) {
      return 'no';
    }
    if (this.displayOverrideIcon.length > 0) {
      return this.displayOverrideText.length > 0 ? 'auto' : 'no';
    }
    return 'auto';
  }

  build() {
    Row() {
      // 隐藏态不构建图标：未登录/NAS 等场景每行少一个图标节点；出现时先写 display 再播动画。
      if (this.displayVisible()) {
        SymbolGlyph(iconSymbol(this.displayIcon()))
          .fontSize(`${this.iconSize}vp`)
          .fontWeight(BADGE_ICON_WEIGHT)
          .fontColor([Theme.ON_ACCENT])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
          .width(this.iconSize)
          .height(this.iconSize)
          .translate({
            x: iconTranslateX(this.displayIcon(), this.iconSize),
            y: iconTranslateY(this.displayIcon())
          })
          .accessibilityLevel('no')
      }
    }
    .width(this.badgeSize)
    .height(this.badgeSize)
    .justifyContent(FlexAlign.Center)
    .borderRadius(this.badgeSize / 2)
    .backgroundColor(Theme.ACCENT)
    .position({ x: this.left, y: this.top })
    .scale({ x: this.badgeScale, y: this.badgeScale })
    .opacity(this.badgeOpacity)
    .hitTestBehavior(HitTestMode.None)
    .accessibilityText(this.cloudStateLabel())
    .accessibilityLevel(this.accessibilityLevelForDisplay())
  }
}
