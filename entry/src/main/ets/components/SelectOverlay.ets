import { Theme } from '../common/Theme';
import { Icon } from '../common/Icons';

const OVERLAY_SIZE: number = 32;
const OVERLAY_MARGIN: number = 8;
const CHECK_ICON_SIZE: number = 16;
const RING_WIDTH: number = 1.5;

/**
 * 卡片右上角勾选遮罩，与更多按钮同位置、同尺寸。
 * 遮罩自身不响应事件，选中切换由卡片点击统一处理。
 */
@ComponentV2
export struct SelectOverlay {
  @Param selected: boolean = false;
  /** 封面边长，用于把遮罩定位到封面右上角。 */
  @Param coverSize: number = 0;
  /** 遮罩圆直径；SongCard 传入与“更多”按钮一致的尺寸。 */
  @Param overlaySize: number = OVERLAY_SIZE;
  /** 勾选图标尺寸。 */
  @Param iconSize: number = CHECK_ICON_SIZE;

  private overlayX(): number {
    return Math.max(OVERLAY_MARGIN, this.coverSize - this.overlaySize - OVERLAY_MARGIN);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.selected) {
        Row() {
          Icon({ name: 'check', iconSize: this.iconSize, color: Theme.ON_ACCENT, strokeWidth: Theme.ICON_STROKE_BOLD })
        }
        .width(this.overlaySize)
        .height(this.overlaySize)
        .justifyContent(FlexAlign.Center)
        .borderRadius(this.overlaySize / 2)
        .backgroundColor(Theme.ACCENT)
      } else {
        Row()
          .width(this.overlaySize)
          .height(this.overlaySize)
          .borderRadius(this.overlaySize / 2)
          .backgroundColor(Theme.MASK_52)
          .border({ width: RING_WIDTH, color: Theme.TEXT_1 })
      }
    }
    .width(this.overlaySize)
    .height(this.overlaySize)
    .position({ x: this.overlayX(), y: OVERLAY_MARGIN })
    .hitTestBehavior(HitTestMode.None)
    // 勾选状态由卡片/行统一朗读，遮罩及其子节点不参与焦点。
    .accessibilityLevel('no-hide-descendants')
  }
}
