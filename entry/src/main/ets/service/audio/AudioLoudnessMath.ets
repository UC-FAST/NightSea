import { MS_PER_SECOND } from '../../common/Constants';
import { LOUDNESS_TARGET_STANDARD } from '../../model/LoudnessTarget';
import { Song } from '../../model/Song';

/** 规范目标：已测量增益统一存储为相对该目标的增益，播放时再按用户档位换算。 */
export const LOUDNESS_CANONICAL_TARGET_LUFS: number = LOUDNESS_TARGET_STANDARD;
/** ReplayGain 2.0 参考响度。 */
export const LOUDNESS_TAG_REPLAYGAIN_REFERENCE_LUFS: number = -18;
/** EBU R128 参考响度。 */
export const LOUDNESS_TAG_R128_REFERENCE_LUFS: number = -23;
/** 采样峰值上限；留约 0.5dB 给 true peak/重采样余量。 */
export const LOUDNESS_PEAK_CEILING_DB: number = -1.5;
/** 峰值未知时允许的最大正增益，避免无依据 Boost 削波。 */
export const LOUDNESS_UNKNOWN_PEAK_MAX_GAIN_DB: number = 3;
export const LOUDNESS_GAIN_MIN_DB: number = -24;
export const LOUDNESS_GAIN_MAX_DB: number = 12;
export const LOUDNESS_MIN_SAMPLES: number = 8;
export const LOUDNESS_MIN_PLAY_MS: number = 6000;
export const LOUDNESS_MAX_WAIT_MS: number = 45000;
export const LOUDNESS_SILENCE_DB: number = -50;
export const LOUDNESS_SAMPLE_LIMIT: number = 300;
export const LOUDNESS_RAMP_MAX_STEPS: number = 10;
export const LOUDNESS_RAMP_MIN_STEPS: number = 3;
export const LOUDNESS_RAMP_DB_PER_STEP: number = 0.5;
export const LOUDNESS_RAMP_DB_PER_SECOND: number = 6;
export const LOUDNESS_RAMP_MIN_MS: number = 240;
export const LOUDNESS_RAMP_MIN_STEP_MS: number = 80;
export const LOUDNESS_RAMP_MAX_STEP_MS: number = 200;
/** 峰值与短时响度之间的经验波峰因数；没有 PCM 时只能用固定值近似。 */
export const LOUDNESS_CREST_FACTOR_DB: number = 9.5;
/** BS.1770 绝对门限的近似：低于 -70 LUFS 的短时样本丢弃。 */
export const LOUDNESS_ABSOLUTE_GATE_LUFS: number = -70;
/** BS.1770 相对门限：低于未门限响度 10LU 的样本丢弃。 */
export const LOUDNESS_RELATIVE_GATE_LU: number = 10;

export enum LoudnessSourceKind {
  NONE = 0,
  REPLAYGAIN_TRACK = 1,
  REPLAYGAIN_ALBUM = 2,
  R128_TRACK = 3,
  R128_ALBUM = 4,
  MEASURED_V2 = 5,
  LEGACY_MEASURED = 6
}

export function loudnessSourceKind(source: string): LoudnessSourceKind {
  const normalized: string = source.trim().toUpperCase();
  if (normalized.startsWith('REPLAYGAIN_TRACK')) {
    return LoudnessSourceKind.REPLAYGAIN_TRACK;
  }
  if (normalized.startsWith('REPLAYGAIN_ALBUM')) {
    return LoudnessSourceKind.REPLAYGAIN_ALBUM;
  }
  if (normalized.startsWith('R128_TRACK')) {
    return LoudnessSourceKind.R128_TRACK;
  }
  if (normalized.startsWith('R128_ALBUM')) {
    return LoudnessSourceKind.R128_ALBUM;
  }
  if (normalized === 'MEASURED-V2' || normalized.startsWith('MEASURED-V2')) {
    return LoudnessSourceKind.MEASURED_V2;
  }
  if (normalized === 'MEASURED' || normalized.startsWith('MEASURED')) {
    return LoudnessSourceKind.LEGACY_MEASURED;
  }
  return LoudnessSourceKind.NONE;
}

export function isTagSource(source: string): boolean {
  const kind: LoudnessSourceKind = loudnessSourceKind(source);
  return kind === LoudnessSourceKind.REPLAYGAIN_TRACK ||
    kind === LoudnessSourceKind.REPLAYGAIN_ALBUM ||
    kind === LoudnessSourceKind.R128_TRACK ||
    kind === LoudnessSourceKind.R128_ALBUM;
}

export function isCalibratedSource(source: string): boolean {
  return isTagSource(source) || loudnessSourceKind(source) === LoudnessSourceKind.MEASURED_V2;
}

/** 只有已校准且来源为 ReplayGain/R128 标签的歌曲才跳过重新测量。 */
export function hasLoudnessTagGain(song: Song): boolean {
  return song.loudnessReady && isTagSource(song.loudnessSource);
}

export function tagReferenceLufs(source: string): number {
  const kind: LoudnessSourceKind = loudnessSourceKind(source);
  if (kind === LoudnessSourceKind.R128_TRACK || kind === LoudnessSourceKind.R128_ALBUM) {
    return LOUDNESS_TAG_R128_REFERENCE_LUFS;
  }
  return LOUDNESS_TAG_REPLAYGAIN_REFERENCE_LUFS;
}

/** 标签增益换算到用户目标；标签本身存的是相对其参考响度的原始增益。 */
export function tagGainForTarget(rawGainDb: number, source: string, targetLufs: number): number {
  return rawGainDb + (targetLufs - tagReferenceLufs(source));
}

/** 已测增益存的是相对规范目标的增益，按用户目标平移。 */
export function measuredGainForTarget(canonicalGainDb: number, targetLufs: number): number {
  return canonicalGainDb + (targetLufs - LOUDNESS_CANONICAL_TARGET_LUFS);
}

export function clampLoudnessGain(gainDb: number): number {
  if (!Number.isFinite(gainDb)) {
    return 0;
  }
  let gain: number = gainDb;
  if (gain < LOUDNESS_GAIN_MIN_DB) {
    gain = LOUDNESS_GAIN_MIN_DB;
  } else if (gain > LOUDNESS_GAIN_MAX_DB) {
    gain = LOUDNESS_GAIN_MAX_DB;
  }
  return Math.round(gain * 10) / 10;
}

/** 按已知采样峰值限幅；峰值未知时只允许小幅正增益。 */
export function peakLimitedGain(gainDb: number, peakLinear: number): number {
  let gain: number = gainDb;
  if (Number.isFinite(peakLinear) && peakLinear > 0) {
    const peakDb: number = 20 * Math.log10(peakLinear);
    const maxGain: number = LOUDNESS_PEAK_CEILING_DB - peakDb;
    if (gain > maxGain) {
      gain = maxGain;
    }
  } else if (gain > LOUDNESS_UNKNOWN_PEAK_MAX_GAIN_DB) {
    gain = LOUDNESS_UNKNOWN_PEAK_MAX_GAIN_DB;
  }
  return clampLoudnessGain(gain);
}

/** 单曲最终应用增益：来源换算 + 峰值限幅。 */
export function appliedGain(gainDb: number, source: string, peakLinear: number, targetLufs: number): number {
  if (!isCalibratedSource(source)) {
    return 0;
  }
  const base: number = loudnessSourceKind(source) === LoudnessSourceKind.MEASURED_V2
    ? measuredGainForTarget(gainDb, targetLufs)
    : tagGainForTarget(gainDb, source, targetLufs);
  return peakLimitedGain(base, peakLinear);
}

export function appliedGainForSong(song: Song, targetLufs: number): number {
  if (!song.loudnessReady) {
    return 0;
  }
  return appliedGain(song.loudnessGainDb, song.loudnessSource, song.loudnessPeak, targetLufs);
}

function meanLufs(values: number[]): number {
  let energy: number = 0;
  for (let i = 0; i < values.length; i++) {
    energy += Math.pow(10, values[i] / 10);
  }
  return 10 * Math.log10(energy / values.length);
}

/**
 * 用 amplitudeUpdate 的峰值样本估算整曲响度。
 * 短时响度按“峰值 - 经验波峰因数”近似，再做绝对/相对门限；这不是 BS.1770 精确实现。
 */
export function estimateLoudnessLufs(peaksDb: number[]): number | undefined {
  const gated: number[] = [];
  for (let i = 0; i < peaksDb.length; i++) {
    const peakDb: number = peaksDb[i];
    if (!Number.isFinite(peakDb) || peakDb < LOUDNESS_SILENCE_DB) {
      continue;
    }
    const shortTermLufs: number = peakDb - LOUDNESS_CREST_FACTOR_DB;
    if (shortTermLufs > LOUDNESS_ABSOLUTE_GATE_LUFS) {
      gated.push(shortTermLufs);
    }
  }
  if (gated.length < LOUDNESS_MIN_SAMPLES) {
    return undefined;
  }
  const ungatedLufs: number = meanLufs(gated);
  const relativeThreshold: number = ungatedLufs - LOUDNESS_RELATIVE_GATE_LU;
  const above: number[] = [];
  for (let i = 0; i < gated.length; i++) {
    if (gated[i] >= relativeThreshold) {
      above.push(gated[i]);
    }
  }
  if (above.length === 0) {
    return undefined;
  }
  return meanLufs(above);
}

/** 相对规范目标的增益；样本不足返回 undefined。 */
export function computeCanonicalGain(peaksDb: number[]): number | undefined {
  const lufs: number | undefined = estimateLoudnessLufs(peaksDb);
  if (lufs === undefined) {
    return undefined;
  }
  return clampLoudnessGain(LOUDNESS_CANONICAL_TARGET_LUFS - lufs);
}

/** 兼容旧调用；样本不足时返回 0。 */
export function computeLoudnessGain(samples: number[]): number {
  const gain: number | undefined = computeCanonicalGain(samples);
  return gain === undefined ? 0 : gain;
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
