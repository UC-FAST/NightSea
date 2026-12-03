/**
 * 预埋倍速：与 media.PlaybackSpeed 的七档一一对应。
 * 七个值均可被二进制精确表示，持久化后可直接用 === 校验。
 */
export const PLAYBACK_SPEEDS: number[] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
export const DEFAULT_PLAYBACK_SPEED: number = 1.0;
/** 滑块范围与步进：与七档一一对应。 */
export const PLAYBACK_SPEED_MIN: number = 0.5;
export const PLAYBACK_SPEED_MAX: number = 2.0;
export const PLAYBACK_SPEED_STEP: number = 0.25;

/** 是否为应用支持的固定倍速档位。 */
export function isPlaybackSpeedSupported(speed: number): boolean {
  for (let i = 0; i < PLAYBACK_SPEEDS.length; i++) {
    if (PLAYBACK_SPEEDS[i] === speed) {
      return true;
    }
  }
  return false;
}

/** 把滑块值吸附到最近的合法档位，避免浮点尾差落到未支持值。 */
export function snapPlaybackSpeed(speed: number): number {
  const index: number = Math.round((speed - PLAYBACK_SPEED_MIN) / PLAYBACK_SPEED_STEP);
  const clamped: number = Math.max(0, Math.min(PLAYBACK_SPEEDS.length - 1, index));
  return PLAYBACK_SPEEDS[clamped];
}

/** 倍速展示文案，固定一位/两位小数，保证 1.0x 而不是 1x。 */
export function playbackSpeedLabel(speed: number): string {
  if (speed === 0.5) {
    return '0.5x';
  }
  if (speed === 0.75) {
    return '0.75x';
  }
  if (speed === 1.25) {
    return '1.25x';
  }
  if (speed === 1.5) {
    return '1.5x';
  }
  if (speed === 1.75) {
    return '1.75x';
  }
  if (speed === 2.0) {
    return '2.0x';
  }
  return '1.0x';
}
