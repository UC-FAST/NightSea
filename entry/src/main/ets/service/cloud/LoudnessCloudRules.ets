import { Song } from '../../model/Song';
import { SongMetaRow } from '../../model/SongMetaRow';
import {
  canonicalGainFromLufs, hasTrustedLoudness, LOUDNESS_CANONICAL_TARGET_LUFS, loudnessSourceKind,
  LoudnessSourceKind, tagReferenceLufs
} from '../audio/AudioLoudnessMath';

/** 本地采用云端响度时使用的规范测量来源（仅本地标记，不写入云端）。 */
const CLOUD_MEASURED_LOCAL_SOURCE: string = 'measured-v3';
const MIN_VALID_LUFS: number = -70;
const MAX_VALID_LUFS: number = 0;

/** 云端响度两列合并后的结果。 */
export class CloudLoudnessValues {
  ready: boolean = false;
  lufs: number = 0;
  peak: number = 0;
}

function isTagKind(kind: LoudnessSourceKind): boolean {
  return kind === LoudnessSourceKind.REPLAYGAIN_TRACK ||
    kind === LoudnessSourceKind.REPLAYGAIN_ALBUM ||
    kind === LoudnessSourceKind.R128_TRACK ||
    kind === LoudnessSourceKind.R128_ALBUM;
}

/** 可信且允许上云的响度来源：内嵌 ReplayGain/R128 标签与全曲测量；历史 measured-v2/legacy 视为未校准。 */
export function isSyncableLoudnessSource(source: string): boolean {
  const kind: LoudnessSourceKind = loudnessSourceKind(source);
  return isTagKind(kind) || kind === LoudnessSourceKind.MEASURED_V3;
}

export function isValidCloudLufs(lufs: number): boolean {
  return Number.isFinite(lufs) && lufs > MIN_VALID_LUFS && lufs <= MAX_VALID_LUFS;
}

export function isValidCloudPeak(peak: number): boolean {
  return Number.isFinite(peak) && peak >= 0;
}

/**
 * 把本地可信响度还原为云端存储的原始综合响度 LUFS。
 * 标签按参考响度（ReplayGain -18 / R128 -23）反算；全曲测量按规范目标 -14 反算。
 */
export function cloudLufsForSong(gainDb: number, source: string): number | undefined {
  if (!Number.isFinite(gainDb)) {
    return undefined;
  }
  const kind: LoudnessSourceKind = loudnessSourceKind(source);
  let lufs: number = 0;
  if (isTagKind(kind)) {
    lufs = tagReferenceLufs(source) - gainDb;
  } else if (kind === LoudnessSourceKind.MEASURED_V3) {
    lufs = LOUDNESS_CANONICAL_TARGET_LUFS - gainDb;
  } else {
    return undefined;
  }
  return isValidCloudLufs(lufs) ? lufs : undefined;
}

export function cloudPeakForSong(peak: number): number {
  return isValidCloudPeak(peak) ? peak : 0;
}

export function localSongHasTrustedLoudness(song: Song): boolean {
  return hasTrustedLoudness(song.loudnessReady, song.loudnessGainDb, song.loudnessPeak,
    song.loudnessSource);
}

function resetMetaLoudness(row: SongMetaRow): void {
  row.loudnessReady = false;
  row.loudnessLufs = 0;
  row.loudnessPeak = 0;
}

/** 按本地上传规则填写 cloud songmeta 响度：仅可信来源写入 LUFS/峰值，V2/缺失写空（NULL）。 */
export function applySongLoudnessToMetaRow(row: SongMetaRow, song: Song): void {
  if (!localSongHasTrustedLoudness(song)) {
    resetMetaLoudness(row);
    return;
  }
  const lufs: number | undefined = cloudLufsForSong(song.loudnessGainDb, song.loudnessSource);
  if (lufs === undefined) {
    resetMetaLoudness(row);
    return;
  }
  row.loudnessReady = true;
  row.loudnessLufs = lufs;
  row.loudnessPeak = cloudPeakForSong(song.loudnessPeak);
}

/** 云端响度两列是否都有有效值。 */
export function hasCloudLoudness(meta: SongMetaRow): boolean {
  return meta.loudnessReady &&
    isValidCloudLufs(meta.loudnessLufs) &&
    isValidCloudPeak(meta.loudnessPeak);
}

/**
 * 把云端 LUFS/峰值在本机换算为规范增益并写入本地歌曲。
 * 仅本地无可信响度（未就绪或历史 measured-v2/legacy 未校准）时采用云端值；本地已有标签或全曲测量不覆盖。
 */
export function applyCloudLoudnessToLocalSong(song: Song, meta: SongMetaRow): boolean {
  if (!hasCloudLoudness(meta) || localSongHasTrustedLoudness(song)) {
    return false;
  }
  const gainDb: number | undefined = canonicalGainFromLufs(meta.loudnessLufs);
  if (gainDb === undefined) {
    return false;
  }
  song.loudnessGainDb = gainDb;
  song.loudnessPeak = cloudPeakForSong(meta.loudnessPeak);
  song.loudnessReady = true;
  song.loudnessSource = CLOUD_MEASURED_LOCAL_SOURCE;
  return true;
}

/** 写入 songmeta 时合并云端响度：传入为空不得清空云端已有值。 */
export function mergeCloudLoudnessOnMetaWrite(incomingReady: boolean, incomingLufs: number,
  incomingPeak: number, existingReady: boolean, existingLufs: number,
  existingPeak: number): CloudLoudnessValues {
  const result: CloudLoudnessValues = new CloudLoudnessValues();
  if (incomingReady && isValidCloudLufs(incomingLufs) && isValidCloudPeak(incomingPeak)) {
    result.ready = true;
    result.lufs = incomingLufs;
    result.peak = incomingPeak;
    return result;
  }
  if (existingReady && isValidCloudLufs(existingLufs) && isValidCloudPeak(existingPeak)) {
    result.ready = true;
    result.lufs = existingLufs;
    result.peak = existingPeak;
  }
  return result;
}

/** 接续候选等场景：本地无可靠响度时复制另一条可信歌曲条目的响度字段。 */
export function adoptTrustedLoudnessFromSong(target: Song, source: Song): boolean {
  if (localSongHasTrustedLoudness(target) || !localSongHasTrustedLoudness(source)) {
    return false;
  }
  target.loudnessGainDb = source.loudnessGainDb;
  target.loudnessPeak = source.loudnessPeak;
  target.loudnessReady = source.loudnessReady;
  target.loudnessSource = source.loudnessSource;
  return true;
}

/** 云下载完成后是否需要本地解析响度（云端/本地均无可信值）。 */
export function needsCloudLoudnessResolve(song: Song): boolean {
  return !localSongHasTrustedLoudness(song);
}
