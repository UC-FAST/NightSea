import { UIContext } from '@kit.ArkUI';
import { COMPACT_SCREEN_HEIGHT_VP, displayHeightPx, displayWidthPx } from './DisplaySize';

/** 宽屏断点：窗口宽度达到该值后使用宽屏网格与分栏策略。 */
export const WIDE_BREAKPOINT_VP: number = 600;
/** 左右分栏的最小窗口高度，避免矮窗口内容溢出。 */
export const SIDE_BY_SIDE_MIN_HEIGHT_VP: number = 520;

export function isWideWindow(widthVp: number): boolean {
  return widthVp >= WIDE_BREAKPOINT_VP;
}

export function isLandscapeWindow(widthVp: number, heightVp: number): boolean {
  return widthVp > 0 && heightVp > 0 && widthVp > heightVp;
}

export function isCompactWindow(heightVp: number): boolean {
  return heightVp > 0 && heightVp < COMPACT_SCREEN_HEIGHT_VP;
}

/** 首帧窗口尺寸尚未测量时，用物理显示尺寸兜底。 */
export function resolveWindowWidthVp(widthVp: number, ui: UIContext): number {
  if (widthVp > 0) {
    return widthVp;
  }
  try {
    return ui.px2vp(displayWidthPx());
  } catch (err) {
    return displayWidthPx();
  }
}

/** 首帧窗口尺寸尚未测量时，用物理显示尺寸兜底。 */
export function resolveWindowHeightVp(heightVp: number, ui: UIContext): number {
  if (heightVp > 0) {
    return heightVp;
  }
  try {
    return ui.px2vp(displayHeightPx());
  } catch (err) {
    return displayHeightPx();
  }
}
