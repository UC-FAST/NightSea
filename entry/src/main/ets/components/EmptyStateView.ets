import { Theme } from '../common/Theme';
import { Icon } from '../common/Icons';
import { PillActionButton } from './PillActionButton';

const COMPACT_GAP: number = 12;
const REGULAR_GAP: number = 14;
const COMPACT_ICON_SIZE: number = 40;
const REGULAR_ICON_SIZE: number = 46;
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
  @Param fill: boolean = true;
  @Param topPadding: number = 0;
  @Param iconColor: string = Theme.TEXT_3;
  @Param titleColor: string = Theme.TEXT_1;
  /** 负值使用 compact/regular 的默认间距。 */
  @Param gap: number = -1;
  @Param showIcon: boolean = true;

  @Event onAction: () => void = () => {
  };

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
        PillActionButton({
          label: this.actionLabel,
          iconName: this.actionIcon,
          compact: this.compact,
          onTap: () => {
            this.onAction();
          }
        })
      }
    }
    .width('100%')
    .layoutWeight(this.fill ? 1 : 0)
    .justifyContent(this.fill ? FlexAlign.Center : FlexAlign.Start)
    .padding({ top: this.topPadding, bottom: this.fill ? EMPTY_STATE_BOTTOM_PADDING : 0 })
  }
}
