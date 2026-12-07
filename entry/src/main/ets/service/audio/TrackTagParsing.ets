/**
 * 音轨号标签解析纯函数。
 *
 * 与 LoudnessTagService 的 ReplayGain 扫描思路一致：在文件头部/尾部字节中
 * 查找常见音轨号键，再在有限窗口内取第一个正整数。这里不做完整 ID3 帧树解码，
 * 覆盖 ID3v2.2/2.3/2.4、Vorbis Comment、APE 与 MP4 ilst `trkn` 的常见布局。
 */
import {
  forEachCustomInfo, isAsciiDigit, isId3Tag, isKeyChar, lowerAscii, matchesAsciiKey,
  matchesAsciiText, parsePositiveIntInWindow, readUint16Be
} from '../../common/AudioTagBytes';

const TRACK_NO_MAX: number = 9999;
/** ID3v2.3/2.4 TRCK 帧：键后 4 字节大小 + 2 字节 flags + 1 字节编码。 */
const ID3_TRCK_VALUE_SKIP: number = 7;
/** ID3v2.2 TRK 帧：键后 3 字节大小 + 1 字节编码。 */
const ID3_TRK_VALUE_SKIP: number = 4;
const BYTE_ZERO: number = 0x00;
const BYTE_EQUALS: number = 0x3D;

function clampTrackNo(value: number): number {
  if (!Number.isFinite(value)) {
    return 0;
  }
  const rounded: number = Math.floor(value);
  return rounded > 0 && rounded <= TRACK_NO_MAX ? rounded : 0;
}

/** 解析 3/12、03 等文本中的前导音轨号；0 表示未知。 */
export function parseTrackText(raw: string): number {
  let value: number = 0;
  let digits: number = 0;
  let started: boolean = false;
  for (let i = 0; i < raw.length && digits < 4; i++) {
    const code: number = raw.charCodeAt(i);
    if (isAsciiDigit(code)) {
      started = true;
      value = value * 10 + (code - 0x30);
      digits++;
      continue;
    }
    if (started) {
      break;
    }
  }
  return digits > 0 ? clampTrackNo(value) : 0;
}

function findId3TrackNumber(bytes: Uint8Array, key: string, valueSkip: number): number {
  const lowerFirst: number = lowerAscii(key.charCodeAt(0));
  for (let i = 0; i + key.length <= bytes.length; i++) {
    if (lowerAscii(bytes[i]) !== lowerFirst) {
      continue;
    }
    if (!matchesAsciiKey(bytes, i, key)) {
      continue;
    }
    const value: number = parsePositiveIntInWindow(bytes, i + key.length + valueSkip);
    if (value > 0) {
      return value;
    }
  }
  return 0;
}

function findVorbisTrackNumber(bytes: Uint8Array): number {
  const key: string = 'TRACKNUMBER';
  for (let i = 0; i + key.length < bytes.length; i++) {
    if (i > 0 && isKeyChar(bytes[i - 1])) {
      continue;
    }
    if (!matchesAsciiKey(bytes, i, key)) {
      continue;
    }
    if (isKeyChar(bytes[i + key.length])) {
      continue;
    }
    let cursor: number = i + key.length;
    while (cursor < bytes.length && bytes[cursor] !== BYTE_EQUALS &&
      (bytes[cursor] === 0x20 || bytes[cursor] === 0x09)) {
      cursor++;
    }
    if (cursor >= bytes.length || bytes[cursor] !== BYTE_EQUALS) {
      continue;
    }
    const value: number = parsePositiveIntInWindow(bytes, cursor + 1);
    if (value > 0) {
      return value;
    }
  }
  return 0;
}

function findApeTrackNumber(bytes: Uint8Array): number {
  const key: string = 'Track';
  for (let i = 0; i + key.length < bytes.length; i++) {
    if (!matchesAsciiKey(bytes, i, key)) {
      continue;
    }
    if (bytes[i + key.length] !== BYTE_ZERO) {
      continue;
    }
    const value: number = parsePositiveIntInWindow(bytes, i + key.length + 1);
    if (value > 0) {
      return value;
    }
  }
  return 0;
}

/** 解析 MP4/M4A ilst 中的 trkn data atom（大端 16 位音轨号）。 */
export function parseTrackNumberFromMp4(bytes: Uint8Array): number {
  const key: string = 'trkn';
  for (let i = 0; i + 26 <= bytes.length; i++) {
    if (!matchesAsciiText(bytes, i, key)) {
      continue;
    }
    if (!matchesAsciiText(bytes, i + 8, 'data')) {
      continue;
    }
    const value: number = clampTrackNo(readUint16Be(bytes, i + 22));
    if (value > 0) {
      return value;
    }
  }
  return 0;
}

/** 从 AVMetadataExtractor.customInfo 中读取 MP4 常见的 trkn/track 字段。 */
export function parseTrackNumberFromCustomInfo(
  info: Record<string, string> | undefined): number {
  let value: number = 0;
  forEachCustomInfo(info, (key: string, raw: string): boolean => {
    const lower: string = key.toLowerCase();
    if (lower.includes('replaygain') || lower.includes('r128')) {
      return false;
    }
    const matched: boolean = lower.includes('trkn') || lower === 'track' ||
      lower === 'tracknumber' || lower === 'track_number' || lower === 'track no';
    if (!matched) {
      return false;
    }
    const parsed: number = parseTrackText(raw);
    if (parsed > 0) {
      value = parsed;
      return true;
    }
    return false;
  });
  return value;
}

/** 从原始标签字节中解析音轨号；未命中返回 0。 */
export function parseTrackNumberFromBytes(bytes: Uint8Array): number {
  if (bytes.length === 0) {
    return 0;
  }
  if (isId3Tag(bytes)) {
    const version: number = bytes[3];
    const id3Value: number = findId3TrackNumber(bytes, 'TRCK', ID3_TRCK_VALUE_SKIP);
    if (id3Value > 0) {
      return id3Value;
    }
    if (version === 2) {
      const v22Value: number = findId3TrackNumber(bytes, 'TRK', ID3_TRK_VALUE_SKIP);
      if (v22Value > 0) {
        return v22Value;
      }
    }
    // ID3 标签内不再扫描 Vorbis/APE/MP4 文本，避免歌词或封面字节误命中。
    return 0;
  }
  let value: number = findVorbisTrackNumber(bytes);
  if (value > 0) {
    return value;
  }
  value = findApeTrackNumber(bytes);
  if (value > 0) {
    return value;
  }
  return parseTrackNumberFromMp4(bytes);
}
