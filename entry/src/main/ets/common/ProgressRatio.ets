/** 进度比例（0..1）：value 或 total 非法、total <= 0 时返回 0；超出范围裁剪到 [0, 1]。 */
export function progressRatio(value: number, total: number): number {
  if (!Number.isFinite(value) || !Number.isFinite(total) || total <= 0) {
    return 0;
  }
  return Math.max(0, Math.min(1, value / total));
}
