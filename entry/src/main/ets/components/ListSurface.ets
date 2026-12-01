import { LengthMetrics } from '@kit.ArkUI';
import { Theme } from '../common/Theme';
import { REFRESH_HINT_MIN_HEIGHT, SURFACE_FADE_LENGTH } from '../common/LayoutConstants';

/**
 * 统一列表容器：下拉刷新、List 内边距、底部留白、边缘渐隐和滚动回调。
 * 索引条由调用方作为 Stack 的兄弟节点叠加。
 */
@ComponentV2
export struct ListSurface {
  @Param scroller: Scroller = new Scroller();
  @Param pullToRefresh: boolean = false;
  @Param hintText: string = '';
  @Param paddingLeft: number = Theme.PAGE_PADDING;
  @Param paddingRight: number = Theme.PAGE_PADDING;
  @Param paddingTop: number = 0;
  @Param contentEndOffset: number = 0;
  @Param refreshing: boolean = false;
  @Event onRefresh: () => void = () => {
  };
  @Event onScrollIndex: (start: number) => void = () => {
  };

  @BuilderParam content: () => void = this.EmptyContent;

  @Builder
  EmptyContent() {
  }

  @Builder
  RefreshHint() {
    Row() {
      Text(this.hintText)
        .fontSize(Theme.F_AUX)
        .fontColor(Theme.TEXT_3)
        .maxLines(1)
    }
    .width('100%')
    .constraintSize({ minHeight: REFRESH_HINT_MIN_HEIGHT })
    .justifyContent(FlexAlign.Center)
  }

  build() {
    Refresh({ refreshing: this.refreshing, builder: this.RefreshHint() }) {
      List({ space: 0, scroller: this.scroller }) {
        this.content()
      }
      .width('100%')
      .height('100%')
      .padding({ left: this.paddingLeft, right: this.paddingRight, top: this.paddingTop })
      .contentEndOffset(this.contentEndOffset)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .fadingEdge(true, { fadingEdgeLength: LengthMetrics.vp(SURFACE_FADE_LENGTH) })
      .onScrollIndex((start: number) => {
        this.onScrollIndex(start);
      })
    }
    .width('100%')
    .height('100%')
    .pullToRefresh(this.pullToRefresh)
    .onRefreshing(() => {
      this.onRefresh();
    })
  }
}
