/**
 * 定位当前歌曲的滚动计划。
 *
 * scrollToIndex(smooth=true) 会加载并布局动画经过的每一项；长距离平滑滚动会在一帧里
 * 构建大量歌曲行，表现为点击定位后长时间卡住。做法与官方 FAQ「长列表使用 scrollToIndex
 * 卡顿问题」一致：远距离先无动画跳到目标附近（约一屏外），再平滑居中，动画最多只经过约一屏多。
 */
export class LocateScrollPlan {
  /** 需要先无动画跳转的索引；-1 表示目标已在附近，直接平滑居中。 */
  preJumpIndex: number = -1;
  /** true：预跳转按 END 对齐（目标在当前位置上方）；false：按 START 对齐（目标在下方）。 */
  preJumpAlignEnd: boolean = false;
}

/** 可见范围未知或过小时使用的最小「一屏」条目数。 */
export const LOCATE_MIN_SPAN: number = 8;

/**
 * @param target 目标条目索引
 * @param first 当前首个可见索引（未知时传 -1）
 * @param last 当前末个可见索引（未知时传 -1）
 * @param total 条目总数
 */
export function planLocateScroll(target: number, first: number, last: number, total: number): LocateScrollPlan {
  const plan: LocateScrollPlan = new LocateScrollPlan();
  if (target < 0 || total <= 0 || target >= total) {
    return plan;
  }
  const knownRange: boolean = first >= 0 && last >= first;
  const span: number = knownRange ? Math.max(LOCATE_MIN_SPAN, last - first + 1) : LOCATE_MIN_SPAN;
  const visibleFirst: number = knownRange ? first : 0;
  const visibleLast: number = knownRange ? last : span - 1;
  if (target > visibleLast + span) {
    // 目标在下方很远：把「目标前一屏」顶到视口顶部，目标随后位于视口底部附近。
    plan.preJumpIndex = Math.max(0, target - span);
    plan.preJumpAlignEnd = false;
    return plan;
  }
  if (target < visibleFirst - span) {
    // 目标在上方很远：把「目标后一屏」贴到视口底部，目标随后位于视口顶部附近。
    plan.preJumpIndex = Math.min(total - 1, target + span);
    plan.preJumpAlignEnd = true;
    return plan;
  }
  return plan;
}
