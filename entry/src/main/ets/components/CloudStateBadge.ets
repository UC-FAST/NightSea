import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { Icon } from '../common/Icons';
import {
  CloudSyncBadgeState, cloudSyncBadgeIconName, cloudSyncBadgeLabelKey
} from '../model/CloudSyncBadgeState';

@ComponentV2
export struct CloudStateBadge {
  @Param state: number = CloudSyncBadgeState.HIDDEN;
  @Param badgeSize: number = Theme.BADGE_SIZE_SMALL;
  @Param iconSize: number = Theme.BADGE_ICON_SMALL;
  @Param left: number = 0;
  @Param top: number = 0;

  @Local private displayState: number = CloudSyncBadgeState.HIDDEN;
  @Local private badgeScale: number = 0;
  @Local private badgeOpacity: number = 0;
  private disappearing: boolean = false;

  aboutToAppear(): void {
    if (this.state !== CloudSyncBadgeState.HIDDEN) {
      this.displayState = this.state;
      this.badgeScale = 1;
      this.badgeOpacity = 1;
    }
  }

  @Monitor('state')
  private onStateChanged(mon?: IMonitor): void {
    if (this.state === CloudSyncBadgeState.HIDDEN) {
      if (this.displayState === CloudSyncBadgeState.HIDDEN) {
        return;
      }
      if (this.badgeScale <= 0 && this.badgeOpacity <= 0) {
        this.displayState = CloudSyncBadgeState.HIDDEN;
        return;
      }
      this.playDisappear();
      return;
    }
    if (this.displayState === CloudSyncBadgeState.HIDDEN || this.badgeScale <= 0) {
      this.displayState = this.state;
      this.playAppear();
      return;
    }
    if (this.displayState !== this.state) {
      this.playDisappear();
    }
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
        if (this.state === CloudSyncBadgeState.HIDDEN) {
          this.displayState = CloudSyncBadgeState.HIDDEN;
          return;
        }
        this.displayState = this.state;
        this.playAppear();
      }
    };
    this.getUIContext().keyframeAnimateTo(param, keyframes);
  }

  private cloudStateLabel(): string {
    const key: string = cloudSyncBadgeLabelKey(this.displayState);
    return key.length > 0 ? I18n.t(key) : '';
  }

  build() {
    Row() {
      Icon({
        name: cloudSyncBadgeIconName(this.displayState),
        iconSize: this.iconSize,
        color: Theme.ON_ACCENT,
        strokeWidth: Theme.ICON_STROKE_BOLD
      })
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
    .accessibilityLevel(this.displayState === CloudSyncBadgeState.HIDDEN ? 'no' : 'auto')
  }
}
