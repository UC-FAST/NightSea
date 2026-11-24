import { curves } from '@kit.ArkUI';
import { Theme } from '../common/Theme';
import { Icon } from '../common/Icons';

const APPEAR_OVERSHOOT: number = 1.1;
const APPEAR_MS: number = 150;
const SETTLE_MS: number = 100;
const DISAPPEAR_MS: number = 140;
const DISAPPEAR_CURVE: curves.ICurve = curves.cubicBezierCurve(0.4, 0, 1, 1);

@Component
export struct PlayingBadge {
  @Prop @Watch('onVisibleChanged') visible: boolean = false;
  @Prop badgeSize: number = 18;
  @Prop iconSize: number = 11;
  @Prop left: number = 0;
  @Prop top: number = 0;

  @State private badgeScale: number = 0;
  @State private badgeOpacity: number = 0;

  aboutToAppear(): void {
    this.badgeScale = this.visible ? 1 : 0;
    this.badgeOpacity = this.visible ? 1 : 0;
  }

  private onVisibleChanged(): void {
    if (this.visible) {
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
      Icon({
        name: 'play',
        iconSize: this.iconSize,
        color: Theme.ON_ACCENT,
        strokeWidth: 2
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
    .accessibilityLevel('no')
  }
}
