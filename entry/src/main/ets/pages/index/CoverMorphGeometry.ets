/** 英雄转场进度限制在 [0,1]，防止动画基线异常时坐标向屏幕外外推。 */
export function clampHeroProgress(progress: number): number {
  return Math.min(1, Math.max(0, progress));
}

/** 英雄转场数值插值（位置/尺寸/内容缩放），进度先夹取。 */
export function heroLerp(from: number, to: number, progress: number): number {
  const t: number = clampHeroProgress(progress);
  return from + (to - from) * t;
}

/** 英雄转场圆角：圆角比与尺寸分别插值后相乘，与共享封面既有圆角公式一致。 */
export function heroCoverRadius(fromRatio: number, toRatio: number,
  fromSize: number, toSize: number, progress: number): number {
  const t: number = clampHeroProgress(progress);
  const size: number = fromSize + (toSize - fromSize) * t;
  const ratio: number = fromRatio + (toRatio - fromRatio) * t;
  return ratio * size;
}
