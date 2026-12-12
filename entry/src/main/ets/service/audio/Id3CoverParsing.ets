import { util } from '@kit.ArkTS';
import { id3TagSize, isId3Tag, syncSafe } from '../../common/AudioTagBytes';
import { AudioCoverData } from './AudioTagModels';

const ID3_HEADER_SIZE: number = 10;
const ID3_V22_FRAME_HEADER: number = 6;
const ID3_FRAME_HEADER: number = 10;
const BYTE_ZERO: number = 0;
const TEXT_ISO_8859_1: number = 0;
const TEXT_UTF_16_BOM: number = 1;
const TEXT_UTF_16_BE: number = 2;
const TEXT_UTF_8: number = 3;

/** ID3 内嵌封面；继承通用封面模型，便于与 FLAC/OGG 共用保存逻辑。 */
export class Id3CoverData extends AudioCoverData {
}

/** ID3v2 常见文本标签与内嵌封面。 */
export class Id3TagInfo {
  title: string = '';
  artist: string = '';
  album: string = '';
  durationMs: number = 0;
  /** 标签结束后的音频起始偏移；用于无 TLEN 时估算时长。 */
  audioStart: number = 0;
  cover: Id3CoverData | undefined = undefined;
}

function readUint32Be(bytes: Uint8Array, index: number): number {
  if (index < 0 || index + 3 >= bytes.length) {
    return 0;
  }
  return ((bytes[index] << 24) | (bytes[index + 1] << 16) |
    (bytes[index + 2] << 8) | bytes[index + 3]) >>> 0;
}

function readUint24Be(bytes: Uint8Array, index: number): number {
  if (index < 0 || index + 2 >= bytes.length) {
    return 0;
  }
  return (bytes[index] << 16) | (bytes[index + 1] << 8) | bytes[index + 2];
}

function readAscii(bytes: Uint8Array, start: number, length: number): string {
  let text: string = '';
  const end: number = Math.min(bytes.length, start + length);
  for (let i = start; i < end; i++) {
    text += String.fromCharCode(bytes[i]);
  }
  return text;
}

function trimText(raw: string): string {
  let text: string = raw;
  const nul: number = text.indexOf('\u0000');
  if (nul >= 0) {
    text = text.substring(0, nul);
  }
  return text.trim();
}

function decodeId3Text(bytes: Uint8Array, encoding: number, start: number, end: number): string {
  if (start >= end) {
    return '';
  }
  if (encoding === TEXT_ISO_8859_1) {
    let text: string = '';
    for (let i = start; i < end; i++) {
      if (bytes[i] === BYTE_ZERO) {
        break;
      }
      text += String.fromCharCode(bytes[i]);
    }
    return trimText(text);
  }
  let payloadStart: number = start;
  let decoderName: string = 'utf-8';
  if (encoding === TEXT_UTF_16_BOM) {
    if (start + 1 < end && bytes[start] === 0xFF && bytes[start + 1] === 0xFE) {
      payloadStart = start + 2;
      decoderName = 'utf-16le';
    } else if (start + 1 < end && bytes[start] === 0xFE && bytes[start + 1] === 0xFF) {
      payloadStart = start + 2;
      decoderName = 'utf-16be';
    } else {
      decoderName = 'utf-16le';
    }
  } else if (encoding === TEXT_UTF_16_BE) {
    decoderName = 'utf-16be';
  } else if (encoding !== TEXT_UTF_8) {
    return '';
  }
  try {
    const data: Uint8Array = bytes.slice(payloadStart, end);
    return trimText(util.TextDecoder.create(decoderName, { ignoreBOM: true }).decodeToString(data));
  } catch (err) { // silent-ok: 标签文本编码非法时保留文件名兜底
    return '';
  }
}

function pictureMime(format: string): string {
  const upper: string = format.toUpperCase();
  if (upper === 'PNG') {
    return 'image/png';
  }
  if (upper === 'JPG' || upper === 'JPEG') {
    return 'image/jpeg';
  }
  return '';
}

function findTerminator(bytes: Uint8Array, start: number, bodyEnd: number,
  encoding: number): number {
  let index: number = start;
  if (encoding === 1 || encoding === 2) {
    while (index + 1 < bodyEnd) {
      if (bytes[index] === BYTE_ZERO && bytes[index + 1] === BYTE_ZERO) {
        return index + 2;
      }
      index += 2;
    }
    return bodyEnd;
  }
  while (index < bodyEnd) {
    if (bytes[index] === BYTE_ZERO) {
      return index + 1;
    }
    index++;
  }
  return bodyEnd;
}

function parseApicBody(bytes: Uint8Array, bodyStart: number, bodyEnd: number,
  v22: boolean): Id3CoverData | undefined {
  if (bodyStart >= bodyEnd) {
    return undefined;
  }
  const encoding: number = bytes[bodyStart];
  let cursor: number = bodyStart + 1;
  let mime: string = '';
  if (v22) {
    if (cursor + 3 > bodyEnd) {
      return undefined;
    }
    mime = pictureMime(readAscii(bytes, cursor, 3));
    cursor += 3;
  } else {
    const mimeStart: number = cursor;
    while (cursor < bodyEnd && bytes[cursor] !== BYTE_ZERO) {
      cursor++;
    }
    mime = readAscii(bytes, mimeStart, cursor - mimeStart).trim();
    if (cursor < bodyEnd) {
      cursor++;
    }
  }
  if (cursor >= bodyEnd) {
    return undefined;
  }
  cursor++;
  cursor = findTerminator(bytes, cursor, bodyEnd, encoding);
  if (cursor >= bodyEnd) {
    return undefined;
  }
  const image: Uint8Array = bytes.slice(cursor, bodyEnd);
  if (image.length === 0) {
    return undefined;
  }
  const result: Id3CoverData = new Id3CoverData();
  result.mimeType = mime;
  result.data = image;
  return result;
}

function isAllZero(bytes: Uint8Array, start: number, length: number): boolean {
  for (let i = start; i < start + length; i++) {
    if (bytes[i] !== BYTE_ZERO) {
      return false;
    }
  }
  return true;
}

function applyTextFrame(info: Id3TagInfo, frameId: string, text: string): void {
  if (frameId === 'TIT2' || frameId === 'TT2') {
    if (info.title.length === 0) {
      info.title = text;
    }
    return;
  }
  if (frameId === 'TPE1' || frameId === 'TP1') {
    if (info.artist.length === 0) {
      info.artist = text;
    }
    return;
  }
  if (frameId === 'TALB' || frameId === 'TAL') {
    if (info.album.length === 0) {
      info.album = text;
    }
    return;
  }
  if (frameId === 'TLEN' || frameId === 'TLE') {
    const value: number = Number(text);
    if (Number.isFinite(value) && value > 0) {
      info.durationMs = Math.round(value);
    }
  }
}

function isTextFrame(frameId: string): boolean {
  return frameId === 'TIT2' || frameId === 'TT2' || frameId === 'TPE1' || frameId === 'TP1' ||
    frameId === 'TALB' || frameId === 'TAL' || frameId === 'TLEN' || frameId === 'TLE';
}

/**
 * 从完整 ID3v2 标签字节中读取 TIT2/TPE1/TALB/TLEN 与 APIC/PIC 封面。
 * 仅解析未压缩、未加密的帧；用于系统 URL 元数据失败时的 MP3 兜底。
 */
export function parseId3Tag(bytes: Uint8Array): Id3TagInfo | undefined {
  if (!isId3Tag(bytes)) {
    return undefined;
  }
  const version: number = bytes[3];
  if (version !== 2 && version !== 3 && version !== 4) {
    return undefined;
  }
  const info: Id3TagInfo = new Id3TagInfo();
  const tagTotal: number = ID3_HEADER_SIZE + id3TagSize(bytes);
  info.audioStart = tagTotal;
  const tagEnd: number = Math.min(bytes.length, tagTotal);
  let offset: number = ID3_HEADER_SIZE;
  if (version >= 3 && (bytes[5] & 0x40) !== 0) {
    const extendedSize: number = version === 4 ? syncSafe(bytes, offset) : readUint32Be(bytes, offset);
    offset += version === 4 ? extendedSize : extendedSize + 4;
  }
  while (offset + ID3_V22_FRAME_HEADER <= tagEnd) {
    if (version === 2) {
      if (isAllZero(bytes, offset, 3)) {
        break;
      }
      const frameId: string = readAscii(bytes, offset, 3);
      const frameSize: number = readUint24Be(bytes, offset + 3);
      if (frameSize <= 0) {
        break;
      }
      const bodyStart: number = offset + ID3_V22_FRAME_HEADER;
      const bodyEnd: number = Math.min(tagEnd, bodyStart + frameSize);
      if (frameId === 'PIC') {
        if (info.cover === undefined) {
          info.cover = parseApicBody(bytes, bodyStart, bodyEnd, true);
        }
      } else if (isTextFrame(frameId) && bodyStart < bodyEnd) {
        applyTextFrame(info, frameId,
          decodeId3Text(bytes, bytes[bodyStart], bodyStart + 1, bodyEnd));
      }
      offset = bodyEnd;
      continue;
    }
    if (offset + ID3_FRAME_HEADER > tagEnd) {
      break;
    }
    if (isAllZero(bytes, offset, 4)) {
      break;
    }
    const frameId: string = readAscii(bytes, offset, 4);
    const frameSize: number = version === 4 ? syncSafe(bytes, offset + 4) : readUint32Be(bytes, offset + 4);
    const flags: number = (bytes[offset + 8] << 8) | bytes[offset + 9];
    if (frameSize <= 0) {
      break;
    }
    const bodyStart: number = offset + ID3_FRAME_HEADER;
    const bodyEnd: number = Math.min(tagEnd, bodyStart + frameSize);
    if (frameId === 'APIC' && (flags & 0x0040) === 0 && (flags & 0x0020) === 0) {
      if (info.cover === undefined) {
        info.cover = parseApicBody(bytes, bodyStart, bodyEnd, false);
      }
    } else if (isTextFrame(frameId) && bodyStart < bodyEnd) {
      applyTextFrame(info, frameId,
        decodeId3Text(bytes, bytes[bodyStart], bodyStart + 1, bodyEnd));
    }
    offset = bodyEnd;
  }
  if (info.title.length === 0 && info.artist.length === 0 && info.album.length === 0 &&
    info.durationMs === 0 && info.cover === undefined) {
    return undefined;
  }
  return info;
}

/** 兼容封面单测/旧调用：只返回封面。 */
export function parseId3Cover(bytes: Uint8Array): Id3CoverData | undefined {
  const info: Id3TagInfo | undefined = parseId3Tag(bytes);
  return info !== undefined ? info.cover : undefined;
}
