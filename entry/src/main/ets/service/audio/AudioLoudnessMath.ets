import { MS_PER_SECOND } from '../../common/Constants';
import { Song } from '../../model/Song';

export const LOUDNESS_TARGET_PEAK_DB: number = -9;
export const LOUDNESS_GAIN_MIN_DB: number = -18;
export const LOUDNESS_GAIN_MAX_DB: number = 12;
export const LOUDNESS_MIN_SAMPLES: number = 8;
export const LOUDNESS_MIN_PLAY_MS: number = 6000;
export const LOUDNESS_MAX_WAIT_MS: number = 20000;
export const LOUDNESS_SILENCE_DB: number = -50;
export const LOUDNESS_SAMPLE_LIMIT: number = 120;
export const LOUDNESS_RAMP_MAX_STEPS: number = 10;
export const LOUDNESS_RAMP_MIN_STEPS: number = 3;
export const LOUDNESS_RAMP_DB_PER_STEP: number = 0.5;
export const LOUDNESS_RAMP_DB_PER_SECOND: number = 6;
export const LOUDNESS_RAMP_MIN_MS: number = 240;
export const LOUDNESS_RAMP_MIN_STEP_MS: number = 80;
export const LOUDNESS_RAMP_MAX_STEP_MS: number = 200;

/** 只有已校准且来源为 ReplayGain/R128 标签的歌曲才跳过重新测量。 */
export function hasLoudnessTagGain(song: Song): boolean {
  if (!song.loudnessReady) {
    return false;
  }
  const source: string = song.loudnessSource.toUpperCase();
  return source.startsWith('REPLAYGAIN') || source.startsWith('R128');
}

/** 取 75 分位电平，目标峰值 -9dB，限制在 [-18, 12]，保留 1 位小数。 */
export function computeLoudnessGain(samples: number[]): number {
  const sorted: number[] = samples.slice();
  sorted.sort((a: number, b: number) => a - b);
  const index: number = Math.floor((sorted.length - 1) * 0.75);
  const levelDb: number = sorted[index];
  let gain: number = LOUDNESS_TARGET_PEAK_DB - levelDb;
  if (gain < LOUDNESS_GAIN_MIN_DB) {
    gain = LOUDNESS_GAIN_MIN_DB;
  } else if (gain > LOUDNESS_GAIN_MAX_DB) {
    gain = LOUDNESS_GAIN_MAX_DB;
  }
  return Math.round(gain * 10) / 10;
}

export function loudnessRampSteps(delta: number): number {
  return Math.max(LOUDNESS_RAMP_MIN_STEPS,
    Math.min(LOUDNESS_RAMP_MAX_STEPS, Math.ceil(delta / LOUDNESS_RAMP_DB_PER_STEP)));
}

export function loudnessRampStepMs(delta: number, steps: number): number {
  const targetDurationMs: number = Math.max(LOUDNESS_RAMP_MIN_MS,
    delta / LOUDNESS_RAMP_DB_PER_SECOND * MS_PER_SECOND);
  return Math.max(LOUDNESS_RAMP_MIN_STEP_MS,
    Math.min(LOUDNESS_RAMP_MAX_STEP_MS, targetDurationMs / Math.max(1, steps - 1)));
}
