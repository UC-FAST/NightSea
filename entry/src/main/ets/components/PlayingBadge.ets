import { Theme } from '../common/Theme';
import { Icon } from '../common/Icons';

const ICON_SWITCH_MS: number = 160;
const ICON_SWITCH_SCALE: number = 0.72;

@ComponentV2
export struct PlayingBadge {
  @Param visible: boolean = false;
  @Param playing: boolean = false;
  @Param badgeSize: number = Theme.BADGE_SIZE_SMALL;
  @Param iconSize: number = Theme.BADGE_ICON_SMALL;
  @Param left: number = 0;
  @Param top: number = 0;

  @Local private badgeScale: number = 0;
  @Local private badgeOpacity: number = 0;
  @Local private showPause: boolean = false;

  aboutToAppear(): void {
    this.badgeScale = this.visible ? 1 : 0;
    this.badgeOpacity = this.visible ? 1 : 0;
    this.showPause = this.playing;
  }

  @Monitor('playing')
  private onPlayingChanged(mon?: IMonitor): void {
    this.showPause = this.playing;
  }

  @Monitor('visible')
  private onVisibleChanged(mon?: IMonitor): void {
    if (this.visible) {
      this.showPause = this.playing;
      this.playAppear();
    } else {
      this.playDisappear();
    }
  }

  private playAppear(): void {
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
    this.getUIContext().keyframeAnimateTo({}, keyframes);
  }

  build() {
    Row() {
      Stack({ alignContent: Alignment.Center }) {
        Stack({ alignContent: Alignment.Center }) {
          Icon({
            name: 'play',
            iconSize: this.iconSize,
            color: Theme.ON_ACCENT,
            strokeWidth: 2
          })
        }
        .width(this.badgeSize)
        .height(this.badgeSize)
        .opacity(this.showPause ? 0 : 1)
        .scale({
          x: this.showPause ? ICON_SWITCH_SCALE : 1,
          y: this.showPause ? ICON_SWITCH_SCALE : 1
        })
        .animation({ duration: ICON_SWITCH_MS, curve: Theme.EASE })

        Stack({ alignContent: Alignment.Center }) {
          Icon({
            name: 'pause',
            iconSize: this.iconSize,
            color: Theme.ON_ACCENT,
            strokeWidth: 2
          })
        }
        .width(this.badgeSize)
        .height(this.badgeSize)
        .opacity(this.showPause ? 1 : 0)
        .scale({
          x: this.showPause ? 1 : ICON_SWITCH_SCALE,
          y: this.showPause ? 1 : ICON_SWITCH_SCALE
        })
        .animation({ duration: ICON_SWITCH_MS, curve: Theme.EASE })
      }
      .width(this.badgeSize)
      .height(this.badgeSize)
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
    .accessibilityLevel('no')
  }
}
