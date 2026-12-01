import { LengthMetrics } from '@kit.ArkUI';
import { Theme } from '../common/Theme';
import { REFRESH_HINT_MIN_HEIGHT, SURFACE_FADE_LENGTH } from '../common/LayoutConstants';

const PADDING_OFFSET_COMMIT_MS: number = 16;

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
  @Param paddingAnimationMs: number = 0;
  @Param contentEndOffset: number = 0;
  @Param refreshing: boolean = false;
  @Event onRefresh: () => void = () => {
  };
  @Event onScrollIndex: (start: number) => void = () => {
  };

  @Local private paddingLeftValue: number = Theme.PAGE_PADDING;
  @Local private paddingRightValue: number = Theme.PAGE_PADDING;
  @Local private offsetX: number = 0;
  private offsetTimer: number = -1;

  @BuilderParam content: () => void = this.EmptyContent;

  aboutToAppear(): void {
    this.paddingLeftValue = this.paddingLeft;
    this.paddingRightValue = this.paddingRight;
    this.offsetX = 0;
  }

  aboutToDisappear(): void {
    this.clearOffsetTimer();
  }

  private clearOffsetTimer(): void {
    if (this.offsetTimer >= 0) {
      clearTimeout(this.offsetTimer);
      this.offsetTimer = -1;
    }
  }

  @Monitor('paddingLeft')
  onPaddingLeftChanged(): void {
    if (this.paddingAnimationMs <= 0) {
      this.paddingLeftValue = this.paddingLeft;
      this.paddingRightValue = this.paddingRight;
      this.offsetX = 0;
      this.clearOffsetTimer();
      return;
    }
    const delta: number = this.paddingLeft - this.paddingLeftValue;
    this.paddingLeftValue = this.paddingLeft;
    this.paddingRightValue = this.paddingRight;
    if (Math.abs(delta) < 0.5) {
      return;
    }
    this.offsetX = -delta;
    this.clearOffsetTimer();
    this.offsetTimer = setTimeout(() => {
      this.offsetTimer = -1;
      this.getUIContext().animateTo({
        duration: this.paddingAnimationMs,
        curve: Theme.EASE
      }, () => {
        this.offsetX = 0;
      });
    }, PADDING_OFFSET_COMMIT_MS);
  }

  @Monitor('paddingRight')
  onPaddingRightChanged(): void {
    this.paddingRightValue = this.paddingRight;
  }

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
      .padding({ left: this.paddingLeftValue, right: this.paddingRightValue, top: this.paddingTop })
      .translate({ x: this.offsetX })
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
