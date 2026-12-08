/** AVSession 投播判定与起始位置的纯函数，避免 UI/服务层重复魔法值。 */

/** avSession.AVCastCategory.CATEGORY_REMOTE 的数值；本机/蓝牙 A2DP 为 CATEGORY_LOCAL。 */
export const CAST_CATEGORY_REMOTE: number = 1;

export function isRemoteCastCategory(category: number): boolean {
  return category === CAST_CATEGORY_REMOTE;
}

export function clampCastStartPosition(positionMs: number, durationMs: number): number {
  if (!Number.isFinite(positionMs) || positionMs <= 0) {
    return 0;
  }
  if (durationMs > 0) {
    return Math.min(positionMs, durationMs);
  }
  return positionMs;
}
