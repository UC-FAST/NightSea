/** 封面解码尺寸档位（物理像素）。档位稳定后，横竖屏/列宽变化可以复用同一份缓存。 */
const COVER_DECODE_SIZE_TIERS: number[] = [
  96, 128, 192, 256, 320, 384, 512, 640, 1024, 1280, 1536, 2048
];

/** 把物理像素向上取到最近的解码档位；非有限值按最小档处理。 */
export function quantizeCoverDecodeSize(px: number): number {
  if (!Number.isFinite(px) || px <= COVER_DECODE_SIZE_TIERS[0]) {
    return COVER_DECODE_SIZE_TIERS[0];
  }
  for (let i = 0; i < COVER_DECODE_SIZE_TIERS.length; i++) {
    if (px <= COVER_DECODE_SIZE_TIERS[i]) {
      return COVER_DECODE_SIZE_TIERS[i];
    }
  }
  return COVER_DECODE_SIZE_TIERS[COVER_DECODE_SIZE_TIERS.length - 1];
}

/** 封面内存缓存 key：`path@size`（size <= 0 时只用 path）。 */
export function coverCacheKey(path: string, size: number): string {
  return size > 0 ? `${path}@${size}` : path;
}

/** 从 coverCacheKey 解析尺寸；无后缀或非法值返回 0。 */
export function coverCacheKeySize(path: string, key: string): number {
  if (key.length <= path.length + 1) {
    return 0;
  }
  const parsed: number = Number(key.substring(path.length + 1));
  return Number.isNaN(parsed) ? 0 : parsed;
}
