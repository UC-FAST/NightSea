/**
 * 折叠设备是否处于“完全展开”状态。
 * 数值对应 @ohos.display.FoldStatus：
 * 1  = FOLD_STATUS_EXPANDED（单折轴展开；双折轴设备为双屏 M 态）
 * 11 = FOLD_STATUS_EXPANDED_WITH_SECOND_EXPANDED（双折轴三屏 G 态）
 * 其余状态（FOLDED / HALF_FOLDED / 21 / 22 / 23 / 12 / 13）保持竖屏。
 */
const FOLD_STATUS_EXPANDED: number = 1;
const FOLD_STATUS_EXPANDED_WITH_SECOND_EXPANDED: number = 11;

export function isFoldFullyExpanded(status: number): boolean {
  return status === FOLD_STATUS_EXPANDED ||
    status === FOLD_STATUS_EXPANDED_WITH_SECOND_EXPANDED;
}
