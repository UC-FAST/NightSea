/** 把 padding 变化提交到动画器；由 surface 组件注入 animateTo。 */
export type PaddingSlideAnimator = (durationMs: number, apply: () => void) => void;

const PADDING_OFFSET_COMMIT_MS: number = 16;
const PADDING_DELTA_EPSILON: number = 0.5;

/**
 * 列表/网格左右 padding 切换时的位移补偿状态。
 *
 * 每个 surface 持有独立实例；@Trace 字段必须在 build 中直接读取，
 * 16ms 后再提交动画，避免列表因 padding 突变而整页跳动。
 */
@ObservedV2
export class PaddingSlideState {
  @Trace leftValue: number = 0;
  @Trace rightValue: number = 0;
  @Trace offsetX: number = 0;
  private offsetTimer: number = -1;

  initialize(left: number, right: number): void {
    this.leftValue = left;
    this.rightValue = right;
    this.offsetX = 0;
    this.clearTimer();
  }

  applyLeft(left: number, right: number, animationMs: number, animate: PaddingSlideAnimator): void {
    if (animationMs <= 0) {
      this.leftValue = left;
      this.rightValue = right;
      this.offsetX = 0;
      this.clearTimer();
      return;
    }
    const delta: number = left - this.leftValue;
    this.leftValue = left;
    this.rightValue = right;
    if (Math.abs(delta) < PADDING_DELTA_EPSILON) {
      return;
    }
    this.offsetX = -delta;
    this.clearTimer();
    this.offsetTimer = setTimeout(() => {
      this.offsetTimer = -1;
      animate(animationMs, () => {
        this.offsetX = 0;
      });
    }, PADDING_OFFSET_COMMIT_MS);
  }

  applyRight(right: number): void {
    this.rightValue = right;
  }

  /** 取消尚未提交的 padding 位移动画，并立即回到无偏移状态。 */
  cancelPendingSlide(): void {
    this.clearTimer();
    this.offsetX = 0;
  }

  dispose(): void {
    this.clearTimer();
  }

  private clearTimer(): void {
    if (this.offsetTimer >= 0) {
      clearTimeout(this.offsetTimer);
      this.offsetTimer = -1;
    }
  }
}
