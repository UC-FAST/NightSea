import { LengthMetrics } from '@kit.ArkUI';
import { Theme } from '../common/Theme';
import { SURFACE_FADE_LENGTH } from '../common/LayoutConstants';
import { PaddingSlideAnimator, PaddingSlideState } from './PaddingSlideState';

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
  @Event onScrollIndex: (start: number) => void = () => {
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

  build() {
    List({ space: 0, scroller: this.scroller }) {
      this.content()
    }
    .width('100%')
    .height('100%')
    .padding({
      left: this.paddingSlide.leftValue,
      right: this.paddingSlide.rightValue
    })
    .translate({ x: this.paddingSlide.offsetX })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .fadingEdge(true, { fadingEdgeLength: LengthMetrics.vp(SURFACE_FADE_LENGTH) })
    .onScrollIndex((start: number) => {
      this.onScrollIndex(start);
    })
  }
}
