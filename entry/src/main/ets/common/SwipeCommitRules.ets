/** 滑动切歌阈值比例：与迷你播放器共用，按滑动区域宽度计算。 */
export const SWIPE_COMMIT_RATIO: number = 0.39;
/** 播放页封面滑动切歌阈值比例：仅 RootOverlayView 封面手势使用。 */
export const PLAYER_COVER_SWIPE_COMMIT_RATIO: number = 0.26;
/** 滑动切歌最小触发距离（vp）。 */
export const SWIPE_MIN_THRESHOLD: number = 24;

function isValidSwipeSpan(span: number): boolean {
  return Number.isFinite(span) && span > 0;
}

function effectiveSwipeRatio(ratio: number): number {
  return Number.isFinite(ratio) && ratio > 0 ? ratio : SWIPE_COMMIT_RATIO;
}

/** 滑动切歌触发阈值：滑动区域宽度的指定比例（默认 39%），不小于 24vp。 */
export function swipeCommitThreshold(span: number, ratio: number = SWIPE_COMMIT_RATIO): number {
  if (!isValidSwipeSpan(span)) {
    return SWIPE_MIN_THRESHOLD;
  }
  return Math.max(SWIPE_MIN_THRESHOLD, span * effectiveSwipeRatio(ratio));
}

/** 将跟手位移限制在滑动区域宽度内。 */
export function clampSwipeOffset(offsetX: number, span: number): number {
  if (!Number.isFinite(offsetX) || !isValidSwipeSpan(span)) {
    return 0;
  }
  return Math.max(-span, Math.min(span, offsetX));
}

/** 位移方向：负值（左滑）返回 1 下一首，正值（右滑）返回 -1 上一首。 */
export function swipeDirectionFor(offsetX: number): number {
  if (!Number.isFinite(offsetX) || offsetX === 0) {
    return 0;
  }
  return offsetX < 0 ? 1 : -1;
}

/** 松手判定：达到负向阈值返回 1（下一首），达到正向阈值返回 -1（上一首），否则 0 回弹。 */
export function resolveSwipeStep(offsetX: number, span: number,
  ratio: number = SWIPE_COMMIT_RATIO): number {
  if (!Number.isFinite(offsetX) || !isValidSwipeSpan(span)) {
    return 0;
  }
  const threshold: number = swipeCommitThreshold(span, ratio);
  if (offsetX <= -threshold) {
    return 1;
  }
  if (offsetX >= threshold) {
    return -1;
  }
  return 0;
}

/** 封面拖拽 1:1 循环步进结果：每滑过一整张封面宽度循环推进一首，余量按阈值选中下一张。 */
export class CoverSwipeScrubState {
  /** +1 下一首（原始位移<0/左滑），-1 上一首（>0/右滑），0 无位移。 */
  direction: number = 0;
  /** 已越过的完整封面数（非负）。 */
  passedSteps: number = 0;
  /** 当前封面段内余量（vp，0 <= remainder < span）。 */
  remainder: number = 0;
  /** 基线封面层的视觉位移（vp，带符号；1:1 跟手）。 */
  visualOffsetX: number = 0;
  /** 当前段下一张封面可见宽度是否达到提交阈值。 */
  previewSelected: boolean = false;
  /** 松手提交步数（带符号；0=回弹不切，±k=切到相对当前第 k 首）。 */
  commitSteps: number = 0;
}

/**
 * 把封面拖拽累计位移解析为 1:1 循环步进状态。
 * 每越过 span 记一步（余量归零，上一张预览成为新基线）；余量 >= swipeCommitThreshold(span, ratio)
 * 视为下一张可见面积超过阈值，提交步数再 +1。非法输入或 span<=0 返回全零状态。
 */
export function resolveCoverSwipeScrub(rawOffsetX: number, span: number,
  ratio: number = SWIPE_COMMIT_RATIO): CoverSwipeScrubState {
  const state: CoverSwipeScrubState = new CoverSwipeScrubState();
  if (!Number.isFinite(rawOffsetX) || rawOffsetX === 0 || !isValidSwipeSpan(span)) {
    return state;
  }
  const direction: number = rawOffsetX < 0 ? 1 : -1;
  const abs: number = Math.abs(rawOffsetX);
  const passedSteps: number = Math.floor(abs / span);
  const remainder: number = abs - passedSteps * span;
  const threshold: number = swipeCommitThreshold(span, ratio);
  const previewSelected: boolean = remainder >= threshold;
  state.direction = direction;
  state.passedSteps = passedSteps;
  state.remainder = remainder;
  state.visualOffsetX = -direction * remainder;
  state.previewSelected = previewSelected;
  state.commitSteps = direction * (passedSteps + (previewSelected ? 1 : 0));
  return state;
}
