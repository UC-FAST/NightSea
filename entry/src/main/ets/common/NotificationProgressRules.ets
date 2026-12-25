/** 通知进度百分比：0~100 整数；total<=0 或非法输入返回 0。 */
export function notificationProgressPercent(completed: number, total: number): number {
  if (!Number.isFinite(total) || total <= 0 || !Number.isFinite(completed) || completed <= 0) {
    return 0;
  }
  if (completed >= total) {
    return 100;
  }
  const percent: number = Math.round(completed * 100 / total);
  return Math.max(0, Math.min(100, percent));
}
