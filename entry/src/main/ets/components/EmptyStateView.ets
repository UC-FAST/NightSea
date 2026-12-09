import { Theme } from '../common/Theme';
import { Icon } from '../common/Icons';

const COMPACT_GAP: number = 12;
const REGULAR_GAP: number = 14;
const COMPACT_ICON_SIZE: number = 40;
const REGULAR_ICON_SIZE: number = 46;
const ACTION_ICON_SIZE: number = 20;
const ACTION_VERTICAL_PADDING: number = 11;
const ACTION_ICON_GAP: number = 6;
const COMPACT_ACTION_SIDE_PADDING: number = 16;
const COMPACT_ACTION_VERTICAL_PADDING: number = 8;
const REGULAR_ACTION_SIDE_PADDING: number = 20;
const EMPTY_STATE_BOTTOM_PADDING: number = 24;

/**
 * 统一空状态：图标 + 标题 + 副标题 + 可选操作。
 * compact 用于搜索无结果等次级空态；普通模式用于整页空库/空歌单。
 */
@ComponentV2
export struct EmptyStateView {
  @Param iconName: string = 'music';
  @Param title: string = '';
  @Param actionLabel: string = '';
  @Param actionIcon: string = '';
  @Param compact: boolean = false;
  /** 主操作：compact 操作默认使用；非紧凑空态可通过该参数显式开启。 */
  @Param primaryAction: boolean = false;
  @Param fill: boolean = true;
  @Param topPadding: number = 0;
  @Param iconColor: string = Theme.TEXT_3;
  @Param titleColor: string = Theme.TEXT_1;
  /** 负值使用 compact/regular 的默认间距。 */
  @Param gap: number = -1;
  @Param showIcon: boolean = true;

  @Event onAction: () => void = () => {
  };

  @Local private pressed: boolean = false;

  private isPrimaryAction(): boolean {
    return this.primaryAction || this.compact;
  }

  private actionContentColor(): string {
    return this.isPrimaryAction() ? Theme.ON_ACCENT : Theme.TEXT_1;
  }

  build() {
    Column({ space: this.gap >= 0 ? this.gap : (this.compact ? COMPACT_GAP : REGULAR_GAP) }) {
      if (this.showIcon) {
        Icon({
          name: this.iconName,
          iconSize: this.compact ? COMPACT_ICON_SIZE : REGULAR_ICON_SIZE,
          color: this.iconColor,
          strokeWidth: Theme.ICON_STROKE_THIN
        })
          .accessibilityLevel('no')
      }
      Text(this.title)
        .fontSize(this.compact ? Theme.F_LIST_TITLE : Theme.F_SONG)
        .fontColor(this.titleColor)
        .textAlign(TextAlign.Center)

      if (this.actionLabel.length > 0) {
        Row() {
          if (this.actionIcon.length > 0) {
            Icon({
              name: this.actionIcon,
              iconSize: ACTION_ICON_SIZE,
              color: this.actionContentColor()
            })
          }
          Text(this.actionLabel)
            .fontSize(Theme.F_SECONDARY)
            .fontColor(this.actionContentColor())
            .margin({ left: this.actionIcon.length > 0 ? ACTION_ICON_GAP : 0 })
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
          angle: 160,
          colors: this.isPrimaryAction()
            ? [[Theme.ACCENT, 0.0], [Theme.ACCENT, 1.0]]
            : [[Theme.GLASS_L2, 0.0], [Theme.GLASS_L1, 1.0]]
        })
        .border({
          width: this.isPrimaryAction() ? 0 : Theme.HAIRLINE_WIDTH,
          color: this.isPrimaryAction() ? Theme.TRANSPARENT : Theme.STROKE
        })
        .scale({ x: this.pressed ? Theme.PRESS_CONTROL : 1, y: this.pressed ? Theme.PRESS_CONTROL : 1 })
        .animation({ duration: Theme.D_PRESS, curve: Theme.EASE })
        .accessibilityText(this.actionLabel)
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
          this.onAction();
        })
      }
    }
    .width('100%')
    .layoutWeight(this.fill ? 1 : 0)
    .justifyContent(this.fill ? FlexAlign.Center : FlexAlign.Start)
    .padding({ top: this.topPadding, bottom: this.fill ? EMPTY_STATE_BOTTOM_PADDING : 0 })
  }
}
