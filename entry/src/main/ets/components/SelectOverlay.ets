import { Theme } from '../common/Theme';

const OVERLAY_SIZE: number = 32;
const OVERLAY_MARGIN: number = 8;

/**
 * 卡片右上角勾选遮罩，与更多按钮同位置、同尺寸。
 * 复用与歌曲行/歌单行一致的官方圆形 Checkbox，并在父级 TopEnd Stack 中用 margin 定位；
 * 自身不响应事件，选中切换由卡片点击统一处理。
 */
@ComponentV2
export struct SelectOverlay {
  @Param selected: boolean = false;
  /** 遮罩圆直径；SongCard 传入与“更多”按钮一致的尺寸。 */
  @Param overlaySize: number = OVERLAY_SIZE;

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
