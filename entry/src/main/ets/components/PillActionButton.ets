import { Theme } from '../common/Theme';
import { Icon } from '../common/Icons';

const ACTION_ICON_SIZE: number = 20;
const ACTION_ICON_GAP: number = 6;
const COMPACT_ACTION_SIDE_PADDING: number = 16;
const COMPACT_ACTION_VERTICAL_PADDING: number = 8;
const REGULAR_ACTION_SIDE_PADDING: number = 20;
const ACTION_VERTICAL_PADDING: number = 11;
const ACTION_GRADIENT_ANGLE: number = 160;

/** 空态与歌词重试共用的绿色实心胶囊按钮。 */
@ComponentV2
export struct PillActionButton {
  @Param label: string = '';
  @Param iconName: string = '';
  @Param compact: boolean = false;
  @Event onTap: () => void = () => {
  };

  @Local private pressed: boolean = false;

  build() {
    Row() {
      if (this.iconName.length > 0) {
        Icon({
          name: this.iconName,
          iconSize: ACTION_ICON_SIZE,
          color: Theme.ON_ACCENT
        })
      }
      Text(this.label)
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.ON_ACCENT)
        .margin({ left: this.iconName.length > 0 ? ACTION_ICON_GAP : 0 })
    }
    .padding(this.compact
      ? {
        left: COMPACT_ACTION_SIDE_PADDING,
        right: COMPACT_ACTION_SIDE_PADDING,
        top: COMPACT_ACTION_VERTICAL_PADDING,
        bottom: COMPACT_ACTION_VERTICAL_PADDING
      }
      : {
        left: REGULAR_ACTION_SIDE_PADDING,
        right: REGULAR_ACTION_SIDE_PADDING,
        top: ACTION_VERTICAL_PADDING,
        bottom: ACTION_VERTICAL_PADDING
      })
    .borderRadius(Theme.R_FULL)
    .linearGradient({
      angle: ACTION_GRADIENT_ANGLE,
      colors: [[Theme.ACCENT, 0.0], [Theme.ACCENT, 1.0]]
    })
    .scale({ x: this.pressed ? Theme.PRESS_CONTROL : 1, y: this.pressed ? Theme.PRESS_CONTROL : 1 })
    .animation({ duration: Theme.D_PRESS, curve: Theme.EASE })
    .accessibilityText(this.label)
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityLevel('yes')
    .accessibilityGroup(true)
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.pressed = true;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.pressed = false;
      }
    })
    .onClick(() => {
      this.onTap();
    })
  }
}
