/** 将系统避让区边长（px）按可见性转换为 vp；不可见、非正值或转换异常返回 0。 */
export function safeAreaEdgeVp(visible: boolean, lengthPx: number,
  convertToVp: (px: number) => number): number {
  if (!visible || !(lengthPx > 0)) {
    return 0;
  }
  try {
    const converted: number = convertToVp(lengthPx);
    if (!Number.isFinite(converted) || converted <= 0) {
      return 0;
    }
    return converted;
  } catch (err) {
    return 0;
  }
}
