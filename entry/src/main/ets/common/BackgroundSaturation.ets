/** 背景图片饱和度目标（1 保持原图，0 完全灰度）：应用内封面模糊背景与桌面卡片毛玻璃背景共用。 */
export const BACKGROUND_COVER_SATURATION: number = 0.75;

const LUMA_R: number = 0.2126;
const LUMA_G: number = 0.7152;
const LUMA_B: number = 0.0722;

/**
 * 生成 effectKit 颜色矩阵使用的 4x5 饱和度矩阵（20 个元素，行优先）：
 * 每行依次为 R/G/B/A 输入系数，第 5 列为常量偏移。
 * saturation 夹紧到 [0, 1]，非有限值按 1（保持原图）。
 */
export function saturationColorMatrix(saturation: number): Array<number> {
  let s: number = saturation;
  if (!Number.isFinite(s)) {
    s = 1;
  }
  if (s < 0) {
    s = 0;
  }
  if (s > 1) {
    s = 1;
  }
  const inv: number = 1 - s;
  return [
    inv * LUMA_R + s, inv * LUMA_G, inv * LUMA_B, 0, 0,
    inv * LUMA_R, inv * LUMA_G + s, inv * LUMA_B, 0, 0,
    inv * LUMA_R, inv * LUMA_G, inv * LUMA_B + s, 0, 0,
    0, 0, 0, 1, 0
  ];
}
