import { Theme } from '../common/Theme';
import { Icon } from '../common/Icons';

/** 封面右下角 NAS 在线来源徽标。 */
@ComponentV2
export struct NasBadge {
  @Param badgeSize: number = Theme.BADGE_SIZE_SMALL;
  @Param iconSize: number = Theme.BADGE_ICON_SMALL;
  @Param left: number = 0;
  @Param top: number = 0;

  build() {
    Row() {
      Icon({
        name: 'externaldrive-3',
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
    .hitTestBehavior(HitTestMode.None)
    .accessibilityLevel('no')
  }
}
