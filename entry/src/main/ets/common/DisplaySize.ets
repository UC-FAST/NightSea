import { display } from '@kit.ArkUI';
import { Theme } from './Theme';

const FALLBACK_WIDTH_PX: number = 360;
const FALLBACK_HEIGHT_PX: number = 640;
const MIN_COVER_VP: number = 190;
const MIN_WIDE_COVER_VP: number = 150;
const MIN_COMPACT_COVER_VP: number = 120;
const WIDE_COVER_GAP: number = 24;
const COMPACT_COVER_HEIGHT_RATIO: number = 0.46;

export const PLAYER_COMPACT_HEIGHT_VP: number = 480;
/** 外屏/小窗口短屏阈值（vp）：Pura X 外屏约 327vp，内屏约 707vp。 */
export const SCREEN_COMPACT_HEIGHT_VP: number = 520;

export function displayWidthPx(): number {
  try {
    return display.getDefaultDisplaySync().width;
  } catch (err) {
    return FALLBACK_WIDTH_PX;
  }
}

export function displayHeightPx(): number {
  try {
    return display.getDefaultDisplaySync().height;
  } catch (err) {
    return FALLBACK_HEIGHT_PX;
  }
}

export function coverDimensionVp(widthVp: number, heightVp: number, wide: boolean): number {
  if (wide) {
    const compact: boolean = heightVp < PLAYER_COMPACT_HEIGHT_VP;
    const minSize: number = compact ? MIN_COMPACT_COVER_VP : MIN_WIDE_COVER_VP;
    const heightRatio: number = compact ? COMPACT_COVER_HEIGHT_RATIO : Theme.PLAYER_COVER_WIDE_HEIGHT_RATIO;
    return Math.max(minSize,
      Math.min(widthVp * Theme.PLAYER_COVER_WIDE_WIDTH_RATIO - Theme.PAGE_PADDING * 2 - WIDE_COVER_GAP,
        heightVp * heightRatio));
  }
  return Math.max(MIN_COVER_VP,
    Math.min(widthVp - Theme.PAGE_PADDING * 2, heightVp * Theme.PLAYER_COVER_RATIO));
}
