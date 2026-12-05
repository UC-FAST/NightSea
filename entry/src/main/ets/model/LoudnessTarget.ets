/** 响度归一化目标档位（LUFS）。 */
export const LOUDNESS_TARGET_WEAK: number = -19;
export const LOUDNESS_TARGET_STANDARD: number = -14;
export const LOUDNESS_TARGET_STRONG: number = -11;
export const LOUDNESS_TARGETS: number[] = [
  LOUDNESS_TARGET_WEAK,
  LOUDNESS_TARGET_STANDARD,
  LOUDNESS_TARGET_STRONG
];

/** 取最近的目标档位；非法值回落到标准档。 */
export function clampLoudnessTarget(value: number): number {
  if (!Number.isFinite(value)) {
    return LOUDNESS_TARGET_STANDARD;
  }
  let best: number = LOUDNESS_TARGET_STANDARD;
  let bestDistance: number = Math.abs(value - best);
  for (let i = 0; i < LOUDNESS_TARGETS.length; i++) {
    const candidate: number = LOUDNESS_TARGETS[i];
    const distance: number = Math.abs(value - candidate);
    if (distance < bestDistance) {
      best = candidate;
      bestDistance = distance;
    }
  }
  return best;
}

/** 目标档位在 LOUDNESS_TARGETS 中的索引，供设置页下拉菜单使用。 */
export function loudnessTargetIndex(value: number): number {
  const target: number = clampLoudnessTarget(value);
  for (let i = 0; i < LOUDNESS_TARGETS.length; i++) {
    if (LOUDNESS_TARGETS[i] === target) {
      return i;
    }
  }
  return 1;
}

/** 设置页下拉菜单索引：0=关闭；1/2/3 对应弱/标准/强。 */
export function loudnessModeIndex(enabled: boolean, targetLufs: number): number {
  if (!enabled) {
    return 0;
  }
  return loudnessTargetIndex(targetLufs) + 1;
}

/** 下拉菜单索引对应的目标：0 返回 undefined（关闭）；1..3 返回对应 LUFS。 */
export function loudnessModeTarget(modeIndex: number): number | undefined {
  const index: number = modeIndex - 1;
  if (index < 0 || index >= LOUDNESS_TARGETS.length) {
    return undefined;
  }
  return LOUDNESS_TARGETS[index];
}
