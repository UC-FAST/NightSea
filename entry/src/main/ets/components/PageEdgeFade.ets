import { Theme } from '../common/Theme';

/** 顶部渐隐的基础高度（不含安全区）。 */
export const EDGE_FADE_TOP_BASE: number = 160;
/** 顶部渐隐越过歌名/歌手底部后继续覆盖的余量。 */
export const EDGE_FADE_INFO_TAIL: number = 24;

/**
 * 播放页/歌词页共用的上下深色渐隐层。
 * 仅负责视觉遮罩，命中测试穿透，放在歌词/背景之上、标题/封面/控件之下。
 * 调用方通常传入相同的顶部/底部高度；默认值仅作为无参兜底。
 */
@ComponentV2
export struct PageEdgeFade {
  @Param topHeight: number = EDGE_FADE_TOP_BASE;
  @Param bottomHeight: number = EDGE_FADE_TOP_BASE;
  @Param color: string = Theme.BG_BASE;

  build() {
    Column() {
      Column()
        .width('100%')
        .height(this.topHeight)
        .linearGradient({
          angle: 180,
          colors: [[this.color, 0.0], [Theme.TRANSPARENT, 1.0]]
        })

      Column()
        .width('100%')
        .height(this.bottomHeight)
        .linearGradient({
          angle: 180,
          colors: [[Theme.TRANSPARENT, 0.0], [this.color, 1.0]]
        })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.SpaceBetween)
    .hitTestBehavior(HitTestMode.None)
  }
}
