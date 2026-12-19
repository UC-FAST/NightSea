import {
  forEachCustomInfo, id3TagSize, isId3Tag, matchesAsciiKey, parseDecimalValue
} from './AudioTagBytes';

/** 头部扫描上限：覆盖 ID3/FLAC/Vorbis 注释区域；ID3 标签更大时会按标签大小扩展。 */
export const HEAD_SCAN_BYTES: number = 1024 * 1024;
/** 尾部扫描上限：覆盖 MP4 moov 与 APE 标签。 */
export const TAIL_SCAN_BYTES: number = 1024 * 1024;
/** 音轨号通常位于标签前部，使用更小的读取上限降低回填成本。 */
export const TRACK_HEAD_SCAN_BYTES: number = 256 * 1024;
export const TRACK_TAIL_SCAN_BYTES: number = 256 * 1024;
/** ID3v2 标签读取上限，避免超大封面拖慢导入。 */
export const ID3_MAX_BYTES: number = 8 * 1024 * 1024;
const GAIN_MIN_DB: number = -90;
const GAIN_MAX_DB: number = 24;
const R128_DIVISOR: number = 256;

const KEY_TRACK: string = 'REPLAYGAIN_TRACK_GAIN';
const KEY_ALBUM: string = 'REPLAYGAIN_ALBUM_GAIN';
const KEY_R128_TRACK: string = 'R128_TRACK_GAIN';
const KEY_R128_ALBUM: string = 'R128_ALBUM_GAIN';
const KEY_TRACK_PEAK: string = 'REPLAYGAIN_TRACK_PEAK';
const KEY_ALBUM_PEAK: string = 'REPLAYGAIN_ALBUM_PEAK';
const KEY_R128_TRACK_PEAK: string = 'R128_TRACK_PEAK';
const KEY_R128_ALBUM_PEAK: string = 'R128_ALBUM_PEAK';
const PEAK_MAX: number = 4;

/** 解析到的响度增益与线性峰值。 */
export class LoudnessTagInfo {
  gainDb: number = 0;
  /** 线性峰值；0 表示标签没有提供或解析失败。 */
  peak: number = 0;
  source: string = '';
}

/** 优先使用 AVMetadataExtractor 的 customInfo（MP4/M4A）解析 ReplayGain / R128 标签。 */
export function readCustomLoudnessTag(customInfo: Record<string, string> | undefined):
  LoudnessTagInfo | undefined {
  if (customInfo === undefined) {
    return undefined;
  }
  const priority: string[] = [KEY_TRACK, KEY_ALBUM, KEY_R128_TRACK, KEY_R128_ALBUM];
  for (let p = 0; p < priority.length; p++) {
    const target: string = priority[p].toLowerCase();
    const isR128: boolean = priority[p] === KEY_R128_TRACK || priority[p] === KEY_R128_ALBUM;
    let found: LoudnessTagInfo | undefined = undefined;
    forEachCustomInfo(customInfo, (key: string, value: string): boolean => {
      if (found !== undefined) {
        return true;
      }
      if (!key.toLowerCase().includes(target)) {
        return false;
      }
      const gain: number | undefined = parseLoudnessGainText(value, isR128);
      if (gain === undefined) {
        return false;
      }
      const info: LoudnessTagInfo = new LoudnessTagInfo();
      info.gainDb = gain;
      info.source = priority[p];
      info.peak = readCustomPeak(customInfo, info.source);
      found = info;
      return true;
    });
    if (found !== undefined) {
      return found;
    }
  }
  return undefined;
}

/** 在文件头/尾字节中扫描 ReplayGain / R128 标签（与主线程实现共用同一纯函数）。 */
export function scanLoudnessTagBytes(bytes: Uint8Array): LoudnessTagInfo | undefined {
  const track: LoudnessTagInfo | undefined = findGain(bytes, KEY_TRACK, false);
  if (track !== undefined) {
    return withPeak(bytes, track);
  }
  const album: LoudnessTagInfo | undefined = findGain(bytes, KEY_ALBUM, false);
  if (album !== undefined) {
    return withPeak(bytes, album);
  }
  const r128Track: LoudnessTagInfo | undefined = findGain(bytes, KEY_R128_TRACK, true);
  if (r128Track !== undefined) {
    return withPeak(bytes, r128Track);
  }
  const r128Album: LoudnessTagInfo | undefined = findGain(bytes, KEY_R128_ALBUM, true);
  if (r128Album !== undefined) {
    return withPeak(bytes, r128Album);
  }
  return undefined;
}

function withPeak(bytes: Uint8Array, info: LoudnessTagInfo): LoudnessTagInfo {
  info.peak = findPeak(bytes, peakKeyForSource(info.source));
  return info;
}

function peakKeyForSource(source: string): string {
  const upper: string = source.toUpperCase();
  if (upper === KEY_TRACK) {
    return KEY_TRACK_PEAK;
  }
  if (upper === KEY_ALBUM) {
    return KEY_ALBUM_PEAK;
  }
  if (upper === KEY_R128_TRACK) {
    return KEY_R128_TRACK_PEAK;
  }
  if (upper === KEY_R128_ALBUM) {
    return KEY_R128_ALBUM_PEAK;
  }
  return '';
}

function readCustomPeak(customInfo: Record<string, string>, source: string): number {
  const peakKey: string = peakKeyForSource(source);
  if (peakKey.length === 0) {
    return 0;
  }
  const target: string = peakKey.toLowerCase();
  let peak: number = 0;
  forEachCustomInfo(customInfo, (key: string, value: string): boolean => {
    if (!key.toLowerCase().includes(target)) {
      return false;
    }
    const parsed: number = parseLoudnessPeakText(value);
    if (parsed > 0) {
      peak = parsed;
      return true;
    }
    return false;
  });
  return peak;
}

function findGain(bytes: Uint8Array, key: string, isR128: boolean): LoudnessTagInfo | undefined {
  const first: number = key.charCodeAt(0);
  const lowerFirst: number = first >= 65 && first <= 90 ? first + 32 : first;
  let upperFrom: number = 0;
  let lowerFrom: number = 0;
  while (true) {
    const upperIndex: number = bytes.indexOf(first, upperFrom);
    const lowerIndex: number = lowerFirst === first ? -1 : bytes.indexOf(lowerFirst, lowerFrom);
    let index: number = -1;
    if (upperIndex < 0) {
      index = lowerIndex;
    } else if (lowerIndex < 0) {
      index = upperIndex;
    } else {
      index = Math.min(upperIndex, lowerIndex);
    }
    if (index < 0 || index + key.length >= bytes.length) {
      break;
    }
    if (matchesAsciiKey(bytes, index, key)) {
      const value: number | undefined = parseDecimalValue(bytes, index + key.length);
      if (value !== undefined) {
        const gain: number = isR128 ? value / R128_DIVISOR : value;
        if (gain >= GAIN_MIN_DB && gain <= GAIN_MAX_DB) {
          const info: LoudnessTagInfo = new LoudnessTagInfo();
          info.gainDb = Math.round(gain * 10) / 10;
          info.source = key;
          return info;
        }
      }
    }
    if (upperIndex === index) {
      upperFrom = index + 1;
    }
    if (lowerIndex === index) {
      lowerFrom = index + 1;
    }
  }
  return undefined;
}

function findPeak(bytes: Uint8Array, key: string): number {
  if (key.length === 0) {
    return 0;
  }
  const first: number = key.charCodeAt(0);
  const lowerFirst: number = first >= 65 && first <= 90 ? first + 32 : first;
  let upperFrom: number = 0;
  let lowerFrom: number = 0;
  while (true) {
    const upperIndex: number = bytes.indexOf(first, upperFrom);
    const lowerIndex: number = lowerFirst === first ? -1 : bytes.indexOf(lowerFirst, lowerFrom);
    let index: number = -1;
    if (upperIndex < 0) {
      index = lowerIndex;
    } else if (lowerIndex < 0) {
      index = upperIndex;
    } else {
      index = Math.min(upperIndex, lowerIndex);
    }
    if (index < 0 || index + key.length >= bytes.length) {
      break;
    }
    if (matchesAsciiKey(bytes, index, key)) {
      const value: number | undefined = parseDecimalValue(bytes, index + key.length);
      if (value !== undefined && value > 0 && value <= PEAK_MAX) {
        return Math.round(value * 1000000) / 1000000;
      }
    }
    if (upperIndex === index) {
      upperFrom = index + 1;
    }
    if (lowerIndex === index) {
      lowerFrom = index + 1;
    }
  }
  return 0;
}

export function parseLoudnessGainText(raw: string, isR128: boolean): number | undefined {
  let text: string = raw.trim();
  if (text.toUpperCase().endsWith('DB')) {
    text = text.substring(0, text.length - 2).trim();
  }
  const value: number = Number(text);
  if (Number.isNaN(value)) {
    return undefined;
  }
  const gain: number = isR128 ? value / R128_DIVISOR : value;
  if (gain < GAIN_MIN_DB || gain > GAIN_MAX_DB) {
    return undefined;
  }
  return Math.round(gain * 10) / 10;
}

export function parseLoudnessPeakText(raw: string): number {
  const value: number = Number(raw.trim());
  if (!Number.isFinite(value) || value <= 0 || value > PEAK_MAX) {
    return 0;
  }
  return Math.round(value * 1000000) / 1000000;
}

/** TaskPool 结果编码：`source|gainDb|peak`；空串表示无标签/读取失败。 */
export function encodeLoudnessTagInfo(info: LoudnessTagInfo | undefined): string {
  if (info === undefined || info.source.length === 0) {
    return '';
  }
  return `${info.source}|${info.gainDb}|${info.peak}`;
}

/** 解析 TaskPool 返回的编码结果；格式非法或越界返回 undefined。 */
export function decodeLoudnessTagInfo(encoded: string): LoudnessTagInfo | undefined {
  if (encoded.length === 0) {
    return undefined;
  }
  const first: number = encoded.indexOf('|');
  if (first <= 0) {
    return undefined;
  }
  const second: number = encoded.indexOf('|', first + 1);
  if (second < 0) {
    return undefined;
  }
  const source: string = encoded.substring(0, first);
  const gain: number = Number(encoded.substring(first + 1, second));
  const peak: number = Number(encoded.substring(second + 1));
  if (!Number.isFinite(gain) || gain < GAIN_MIN_DB || gain > GAIN_MAX_DB) {
    return undefined;
  }
  if (!Number.isFinite(peak) || peak < 0 || peak > PEAK_MAX) {
    return undefined;
  }
  const info: LoudnessTagInfo = new LoudnessTagInfo();
  info.source = source;
  info.gainDb = gain;
  info.peak = peak;
  return info;
}

/** 供主线程回退实现复用：按 ID3 标签大小扩展头部读取范围。 */
export function expandedHeadLength(head: Uint8Array, size: number): number {
  if (!isId3Tag(head)) {
    return head.length;
  }
  const tagSize: number = id3TagSize(head);
  return Math.min(size, Math.min(ID3_MAX_BYTES, tagSize + 10));
}
