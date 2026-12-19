import { Theme } from '../common/Theme';

const OVERLAY_MARGIN: number = 8;

/**
 * 卡片右上角勾选遮罩，与更多按钮同位置、同尺寸（Theme.BADGE_SIZE_CARD）。
 * 复用与歌曲行/歌单行一致的官方圆形 Checkbox，并在父级 TopEnd Stack 中用 margin 定位；
 * 自身不响应事件，选中切换由卡片点击统一处理。
 */
@ComponentV2
export struct SelectOverlay {
  @Param selected: boolean = false;
  /** 遮罩圆直径；默认与卡片右上角更多按钮/歌曲网格复选框一致。 */
  @Param overlaySize: number = Theme.BADGE_SIZE_CARD;

  build() {
    Checkbox({ name: 'card-select' })
      .select(this.selected)
      .selectedColor(Theme.ACCENT)
      .unselectedColor(Theme.TEXT_1)
      .shape(CheckBoxShape.CIRCLE)
      .width(this.overlaySize)
      .height(this.overlaySize)
      .padding(0)
      .margin(OVERLAY_MARGIN)
      .hitTestBehavior(HitTestMode.None)
      // 勾选状态由卡片统一朗读，遮罩不参与焦点。
      .accessibilityLevel('no')
  }
}
