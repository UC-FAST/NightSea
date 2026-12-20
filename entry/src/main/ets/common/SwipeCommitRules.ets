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
