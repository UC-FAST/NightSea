/**
 * 屏幕方向策略。
 * Pura X 不允许旋转：展开内屏也固定竖屏，这里按活动屏幕的物理逻辑尺寸识别（不按机型名白名单）。
 * 其余设备沿用现有策略：平板始终自动旋转，可折叠设备仅在完全展开时自动旋转。
 */
const VP_PER_INCH_REFERENCE: number = 160;
/** Pura X 内屏 1320x2120px @480dpi，按 densityDPI 换算约 440x706.7dp。 */
const PURA_X_SHORT_SIDE_MIN_DP: number = 420;
const PURA_X_SHORT_SIDE_MAX_DP: number = 460;
const PURA_X_LONG_SIDE_MIN_DP: number = 680;
const PURA_X_LONG_SIDE_MAX_DP: number = 735;

/**
 * 当前活动屏幕是否为 Pura X 内屏尺寸。
 * 使用宽高短边/长边判定，窗口旋转后宽高互换不影响结果；
 * 使用 densityDPI / 160 换算物理 dp，避免显示大小缩放影响识别。
 */
export function isPuraXInnerDisplay(widthPx: number, heightPx: number, densityDpi: number): boolean {
  if (!Number.isFinite(widthPx) || !Number.isFinite(heightPx) || !Number.isFinite(densityDpi)) {
    return false;
  }
  if (widthPx <= 0 || heightPx <= 0 || densityDpi <= 0) {
    return false;
  }
  const scale: number = densityDpi / VP_PER_INCH_REFERENCE;
  const shortDp: number = Math.min(widthPx, heightPx) / scale;
  const longDp: number = Math.max(widthPx, heightPx) / scale;
  return shortDp >= PURA_X_SHORT_SIDE_MIN_DP && shortDp <= PURA_X_SHORT_SIDE_MAX_DP &&
    longDp >= PURA_X_LONG_SIDE_MIN_DP && longDp <= PURA_X_LONG_SIDE_MAX_DP;
}

/**
 * 是否允许窗口跟随设备方向自动旋转。
 * Pura X 不允许旋转：只要命中 Pura X 屏幕尺寸就优先固定竖屏，即使设备上报为 tablet 或处于展开状态。
 * 其它设备：平板始终自动旋转；可折叠设备仅在展开时自动旋转；普通手机与无效尺寸保持竖屏。
 */
export function shouldAutoRotateOrientation(deviceType: string, foldExpanded: boolean,
  widthPx: number, heightPx: number, densityDpi: number): boolean {
  if (isPuraXInnerDisplay(widthPx, heightPx, densityDpi)) {
    return false;
  }
  return deviceType === 'tablet' || foldExpanded;
}
