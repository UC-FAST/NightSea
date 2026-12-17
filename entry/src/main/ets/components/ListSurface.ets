import { LengthMetrics } from '@kit.ArkUI';
import { Theme } from '../common/Theme';
import { SURFACE_FADE_LENGTH } from '../common/LayoutConstants';
import { PaddingSlideAnimator, PaddingSlideState } from './PaddingSlideState';

/** 保留一个正常的下拉刷新阈值，避免零高度提示导致轻拉即刷新。 */
const REFRESH_TRIGGER_OFFSET: number = 64;
/** 下拉刷新头的可见高度。 */
const REFRESH_INDICATOR_HEIGHT: number = 44;

/**
 * 统一列表容器：List 内边距、边缘渐隐和滚动回调。
 * 索引条由调用方作为 Stack 的兄弟节点叠加。
 */
@ComponentV2
export struct ListSurface {
  @Param scroller: Scroller = new Scroller();
  @Param paddingLeft: number = Theme.PAGE_PADDING;
  @Param paddingRight: number = Theme.PAGE_PADDING;
  @Param paddingAnimationMs: number = 0;
  @Param pullToRefresh: boolean = false;
  @Param refreshing: boolean = false;
  /** 下拉刷新时是否显示可见加载图标；默认 false 保持静默刷新。 */
  @Param showRefreshIndicator: boolean = false;
  @Param contentEndOffset: number = 0;
  @Param space: number = 0;
  @Event onScrollIndex: (start: number) => void = () => {
  };
  @Event onRefresh: () => void = () => {
  };
  @BuilderParam content: () => void = this.EmptyContent;

  private paddingSlide: PaddingSlideState = new PaddingSlideState();

  aboutToAppear(): void {
    this.paddingSlide.initialize(this.paddingLeft, this.paddingRight);
  }

  aboutToDisappear(): void {
    this.paddingSlide.dispose();
  }

  private animatePadding: PaddingSlideAnimator = (durationMs: number, apply: () => void): void => {
    this.getUIContext().animateTo({
      duration: durationMs,
      curve: Theme.EASE
    }, apply);
  };

  @Monitor('paddingLeft')
  onPaddingLeftChanged(): void {
    this.paddingSlide.applyLeft(this.paddingLeft, this.paddingRight, this.paddingAnimationMs,
      this.animatePadding);
  }

  @Monitor('paddingRight')
  onPaddingRightChanged(): void {
    this.paddingSlide.applyRight(this.paddingRight);
  }

  @Builder
  EmptyContent() {
  }

  @Builder
  RefreshHint() {
    if (this.showRefreshIndicator) {
      Row() {
        LoadingProgress()
          .width(Theme.SPINNER_SIZE_MEDIUM)
          .height(Theme.SPINNER_SIZE_MEDIUM)
          .color(Theme.ACCENT)
      }
      .width('100%')
      .height(REFRESH_INDICATOR_HEIGHT)
      .justifyContent(FlexAlign.Center)
    } else {
      Row()
        .width('100%')
        .height(0)
    }
  }

  @Builder
  ListBody() {
    List({ space: this.space, scroller: this.scroller }) {
      this.content()
    }
    .width('100%')
    .height('100%')
    .padding({
      left: this.paddingSlide.leftValue,
      right: this.paddingSlide.rightValue
    })
    .translate({ x: this.paddingSlide.offsetX })
    .contentEndOffset(this.contentEndOffset)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .fadingEdge(true, { fadingEdgeLength: LengthMetrics.vp(SURFACE_FADE_LENGTH) })
    .onScrollIndex((start: number) => {
      this.onScrollIndex(start);
    })
  }

  build() {
    if (this.pullToRefresh) {
      Refresh({ refreshing: this.refreshing, builder: this.RefreshHint() }) {
        this.ListBody()
      }
      .width('100%')
      .height('100%')
      .pullToRefresh(true)
      .refreshOffset(REFRESH_TRIGGER_OFFSET)
      .onRefreshing(() => {
        this.onRefresh();
      })
    } else {
      this.ListBody()
    }
  }
}
