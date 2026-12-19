import { Theme } from '../common/Theme';
import { Icon } from '../common/Icons';

const ACTION_ICON_SIZE: number = 20;
const ACTION_ICON_GAP: number = 6;
const COMPACT_ACTION_SIDE_PADDING: number = 16;
const COMPACT_ACTION_VERTICAL_PADDING: number = 8;
const REGULAR_ACTION_SIDE_PADDING: number = 20;
const ACTION_VERTICAL_PADDING: number = 11;

/** 空态与歌词重试共用的绿色实心胶囊按钮。 */
@ComponentV2
export struct PillActionButton {
  @Param label: string = '';
  @Param iconName: string = '';
  @Param compact: boolean = false;
  @Event onTap: () => void = () => {
  };

  build() {
    Button({ type: ButtonType.Capsule, stateEffect: true }) {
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
      .alignItems(VerticalAlign.Center)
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
    .backgroundColor(Theme.ACCENT)
    .accessibilityText(this.label)
    .accessibilityLevel('yes')
    .onClick(() => {
      this.onTap();
    })
  }
}
