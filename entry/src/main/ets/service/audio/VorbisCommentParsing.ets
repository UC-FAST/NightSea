import { AudioCoverData, AudioTagInfo } from './AudioTagModels';

const FRONT_COVER_TYPE: number = 3;

/** FLAC PICTURE 块解析结果；pictureType 用于优先选择 front cover。 */
export class FlacPictureData extends AudioCoverData {
  pictureType: number = 0;
}

function readUint32Le(bytes: Uint8Array, index: number): number {
  if (index < 0 || index + 3 >= bytes.length) {
    return 0;
  }
  return (bytes[index] | (bytes[index + 1] << 8) | (bytes[index + 2] << 16) |
    (bytes[index + 3] << 24)) >>> 0;
}

function readUint32Be(bytes: Uint8Array, index: number): number {
  if (index < 0 || index + 3 >= bytes.length) {
    return 0;
  }
  return ((bytes[index] << 24) | (bytes[index + 1] << 16) |
    (bytes[index + 2] << 8) | bytes[index + 3]) >>> 0;
}

function trimText(raw: string): string {
  let text: string = raw;
  const nul: number = text.indexOf('\u0000');
  if (nul >= 0) {
    text = text.substring(0, nul);
  }
  return text.trim();
}

function decodeUtf8(bytes: Uint8Array, start: number, end: number): string {
  let text: string = '';
  let index: number = start;
  while (index < end) {
    const first: number = bytes[index];
    index++;
    if (first < 0x80) {
      text += String.fromCharCode(first);
      continue;
    }
    if (first >= 0xC2 && first <= 0xDF) {
      if (index >= end || (bytes[index] & 0xC0) !== 0x80) {
        text += '\uFFFD';
        continue;
      }
      const second: number = bytes[index];
      index++;
      text += String.fromCharCode(((first & 0x1F) << 6) | (second & 0x3F));
      continue;
    }
    if (first >= 0xE0 && first <= 0xEF) {
      if (index + 1 >= end || (bytes[index] & 0xC0) !== 0x80 ||
        (bytes[index + 1] & 0xC0) !== 0x80) {
        text += '\uFFFD';
        continue;
      }
      const second: number = bytes[index];
      const third: number = bytes[index + 1];
      index += 2;
      const code: number = ((first & 0x0F) << 12) | ((second & 0x3F) << 6) |
        (third & 0x3F);
      if (code < 0x800 || (code >= 0xD800 && code <= 0xDFFF)) {
        text += '\uFFFD';
      } else {
        text += String.fromCharCode(code);
      }
      continue;
    }
    if (first >= 0xF0 && first <= 0xF4) {
      if (index + 2 >= end || (bytes[index] & 0xC0) !== 0x80 ||
        (bytes[index + 1] & 0xC0) !== 0x80 || (bytes[index + 2] & 0xC0) !== 0x80) {
        text += '\uFFFD';
        continue;
      }
      const second: number = bytes[index];
      const third: number = bytes[index + 1];
      const fourth: number = bytes[index + 2];
      index += 3;
      let code: number = ((first & 0x07) << 18) | ((second & 0x3F) << 12) |
        ((third & 0x3F) << 6) | (fourth & 0x3F);
      if (code < 0x10000 || code > 0x10FFFF) {
        text += '\uFFFD';
      } else {
        code -= 0x10000;
        text += String.fromCharCode(0xD800 + (code >> 10), 0xDC00 + (code & 0x3FF));
      }
      continue;
    }
    text += '\uFFFD';
  }
  return trimText(text);
}

/** Vorbis Comment 固定使用 UTF-8；本地解码保证单测环境与设备一致。 */
export function decodeVorbisText(bytes: Uint8Array, start: number, end: number): string {
  if (start < 0 || start >= end || end > bytes.length) {
    return '';
  }
  return decodeUtf8(bytes, start, end);
}

function base64Value(code: number): number {
  if (code >= 0x41 && code <= 0x5A) {
    return code - 0x41;
  }
  if (code >= 0x61 && code <= 0x7A) {
    return code - 0x61 + 26;
  }
  if (code >= 0x30 && code <= 0x39) {
    return code - 0x30 + 52;
  }
  if (code === 0x2B) {
    return 62;
  }
  if (code === 0x2F) {
    return 63;
  }
  return -1;
}

/** 纯函数 Base64 解码；单测环境也能稳定工作，非法字符返回 undefined。 */
function decodeBase64(text: string): Uint8Array | undefined {
  if (text.length === 0) {
    return undefined;
  }
  const capacity: number = Math.floor(text.length * 3 / 4);
  if (capacity <= 0) {
    return undefined;
  }
  const output: Uint8Array = new Uint8Array(capacity);
  let written: number = 0;
  let accumulator: number = 0;
  let bits: number = 0;
  for (let i = 0; i < text.length; i++) {
    const code: number = text.charCodeAt(i);
    if (code === 0x20 || code === 0x09 || code === 0x0A || code === 0x0D) {
      continue;
    }
    if (code === 0x3D) {
      break;
    }
    const value: number = base64Value(code);
    if (value < 0) {
      return undefined;
    }
    accumulator = (accumulator << 6) | value;
    bits += 6;
    while (bits >= 8) {
      bits -= 8;
      output[written] = (accumulator >> bits) & 0xFF;
      written++;
      accumulator &= bits > 0 ? (1 << bits) - 1 : 0;
    }
  }
  if (written === 0) {
    return undefined;
  }
  return written === capacity ? output : output.slice(0, written);
}

/** 解析从 picture type 开始的 FLAC PICTURE 数据；也用于 METADATA_BLOCK_PICTURE。 */
export function parseFlacPicture(bytes: Uint8Array, start: number, end: number,
  mimeOverride: string = ''): FlacPictureData | undefined {
  if (start < 0 || start + 4 > end || end > bytes.length) {
    return undefined;
  }
  let cursor: number = start;
  const pictureType: number = readUint32Be(bytes, cursor);
  cursor += 4;
  if (cursor + 4 > end) {
    return undefined;
  }
  const mimeLength: number = readUint32Be(bytes, cursor);
  cursor += 4;
  if (mimeLength > end - cursor) {
    return undefined;
  }
  const mime: string = decodeVorbisText(bytes, cursor, cursor + mimeLength);
  cursor += mimeLength;
  if (cursor + 4 > end) {
    return undefined;
  }
  const descriptionLength: number = readUint32Be(bytes, cursor);
  cursor += 4;
  if (descriptionLength > end - cursor) {
    return undefined;
  }
  cursor += descriptionLength;
  if (cursor + 16 > end) {
    return undefined;
  }
  cursor += 16;
  if (cursor + 4 > end) {
    return undefined;
  }
  const dataLength: number = readUint32Be(bytes, cursor);
  cursor += 4;
  if (dataLength <= 0 || dataLength > end - cursor) {
    return undefined;
  }
  const cover: FlacPictureData = new FlacPictureData();
  cover.pictureType = pictureType;
  cover.mimeType = mimeOverride.length > 0 ? mimeOverride : mime.trim();
  cover.data = bytes.slice(cursor, cursor + dataLength);
  return cover;
}

/** 多张图片时优先 front cover，否则保留第一张。 */
export function applyFlacPicture(info: AudioTagInfo, picture: FlacPictureData): void {
  const current: AudioCoverData | undefined = info.cover;
  if (current === undefined) {
    info.cover = picture;
    return;
  }
  if (current instanceof FlacPictureData && current.pictureType === FRONT_COVER_TYPE) {
    return;
  }
  if (picture.pictureType === FRONT_COVER_TYPE) {
    info.cover = picture;
  }
}

function applyText(info: AudioTagInfo, key: string, value: string): void {
  if (value.length === 0) {
    return;
  }
  if (key === 'TITLE' || key === 'TIT2') {
    if (info.title.length === 0) {
      info.title = value;
    }
    return;
  }
  if (key === 'ARTIST' || key === 'TPE1') {
    if (info.artist.length === 0) {
      info.artist = value;
    }
    return;
  }
  if (key === 'ALBUM' || key === 'TALB') {
    if (info.album.length === 0) {
      info.album = value;
    }
  }
}

/**
 * 解析 Vorbis Comment body（不含 vendor 长度前的容器标识）。
 * 返回 false 表示 comment 长度越过 buffer，调用方可扩大读取范围后重试。
 */
export function parseVorbisComments(bytes: Uint8Array, start: number, end: number,
  info: AudioTagInfo): boolean {
  if (start < 0 || start + 4 > end || end > bytes.length) {
    return false;
  }
  let cursor: number = start;
  const vendorLength: number = readUint32Le(bytes, cursor);
  cursor += 4;
  if (vendorLength > end - cursor) {
    return false;
  }
  cursor += vendorLength;
  if (cursor + 4 > end) {
    return false;
  }
  const count: number = readUint32Le(bytes, cursor);
  cursor += 4;
  let albumArtist: string = '';
  let legacyCoverMime: string = '';
  let legacyCoverData: Uint8Array | undefined = undefined;

  for (let i = 0; i < count; i++) {
    if (cursor + 4 > end) {
      return false;
    }
    const length: number = readUint32Le(bytes, cursor);
    cursor += 4;
    if (length > end - cursor) {
      return false;
    }
    const entryEnd: number = cursor + length;
    let equals: number = -1;
    for (let j = cursor; j < entryEnd; j++) {
      if (bytes[j] === 0x3D) {
        equals = j;
        break;
      }
    }
    if (equals > cursor) {
      const key: string = decodeVorbisText(bytes, cursor, equals).toUpperCase();
      const value: string = decodeVorbisText(bytes, equals + 1, entryEnd);
      if (key === 'ALBUMARTIST') {
        if (albumArtist.length === 0) {
          albumArtist = value;
        }
      } else if (key === 'METADATA_BLOCK_PICTURE') {
        const pictureBytes: Uint8Array | undefined = decodeBase64(value);
        if (pictureBytes !== undefined) {
          const picture: FlacPictureData | undefined =
            parseFlacPicture(pictureBytes, 0, pictureBytes.length);
          if (picture !== undefined) {
            applyFlacPicture(info, picture);
          }
        }
      } else if (key === 'COVERART') {
        if (legacyCoverData === undefined) {
          legacyCoverData = decodeBase64(value);
        }
      } else if (key === 'COVERARTMIME') {
        legacyCoverMime = value;
      } else {
        applyText(info, key, value);
      }
    }
    cursor = entryEnd;
  }

  if (info.artist.length === 0 && albumArtist.length > 0) {
    info.artist = albumArtist;
  }
  if (info.cover === undefined && legacyCoverData !== undefined &&
    legacyCoverData.length > 0) {
    const legacyCover: AudioCoverData = new AudioCoverData();
    legacyCover.mimeType = legacyCoverMime.trim();
    legacyCover.data = legacyCoverData;
    info.cover = legacyCover;
  }
  return true;
}
