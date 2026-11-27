import { curves } from '@kit.ArkUI';
import { Theme } from '../common/Theme';
import { Icon } from '../common/Icons';

const APPEAR_OVERSHOOT: number = 1.1;
const APPEAR_MS: number = 150;
const SETTLE_MS: number = 100;
const DISAPPEAR_MS: number = 140;
const DISAPPEAR_CURVE: curves.ICurve = curves.cubicBezierCurve(0.4, 0, 1, 1);
const ICON_SWITCH_MS: number = 160;
const ICON_SWITCH_SCALE: number = 0.72;

@Component
export struct PlayingBadge {
  @Prop @Watch('onVisibleChanged') visible: boolean = false;
  @Prop @Watch('onPlayingChanged') playing: boolean = false;
  @Prop badgeSize: number = 18;
  @Prop iconSize: number = 11;
  @Prop left: number = 0;
  @Prop top: number = 0;

  @State private badgeScale: number = 0;
  @State private badgeOpacity: number = 0;
  @State private showPause: boolean = false;

  aboutToAppear(): void {
    this.badgeScale = this.visible ? 1 : 0;
    this.badgeOpacity = this.visible ? 1 : 0;
    this.showPause = this.playing;
  }

  private onPlayingChanged(): void {
    this.showPause = this.playing;
  }

  private onVisibleChanged(): void {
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
        duration: APPEAR_MS,
        curve: Theme.EASE,
        event: () => {
          this.badgeScale = APPEAR_OVERSHOOT;
          this.badgeOpacity = 1;
        }
      },
      {
        duration: SETTLE_MS,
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
        duration: DISAPPEAR_MS,
        curve: DISAPPEAR_CURVE,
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
