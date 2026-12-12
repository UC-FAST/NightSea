import { AudioTagInfo } from './AudioTagModels';
import {
  applyFlacPicture, FlacPictureData, parseFlacPicture, parseVorbisComments
} from './VorbisCommentParsing';

const FLAC_MAGIC_0: number = 0x66;
const FLAC_MAGIC_1: number = 0x4C;
const FLAC_MAGIC_2: number = 0x61;
const FLAC_MAGIC_3: number = 0x43;
const BLOCK_STREAMINFO: number = 0;
const BLOCK_VORBIS_COMMENT: number = 4;
const BLOCK_PICTURE: number = 6;
const STREAMINFO_LENGTH: number = 34;
const MS_PER_SECOND: number = 1000;

/** FLAC 解析结果；incomplete 时 requiredBytes 指向第一个未读完整的块末尾。 */
export class FlacMetadataResult {
  info: AudioTagInfo | undefined = undefined;
  complete: boolean = false;
  requiredBytes: number = 0;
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

function hasInfo(info: AudioTagInfo): boolean {
  return info.title.length > 0 || info.artist.length > 0 || info.album.length > 0 ||
    info.durationMs > 0 || info.cover !== undefined;
}

function applyStreamInfo(bytes: Uint8Array, start: number, end: number,
  info: AudioTagInfo): void {
  if (end - start < STREAMINFO_LENGTH) {
    return;
  }
  const sampleRate: number = (bytes[start + 10] << 12) | (bytes[start + 11] << 4) |
    (bytes[start + 12] >> 4);
  const totalSamples: number = (bytes[start + 13] & 0x0F) * 4294967296 +
    readUint32Be(bytes, start + 14);
  if (sampleRate <= 0 || totalSamples <= 0) {
    return;
  }
  const duration: number = Math.round(totalSamples * MS_PER_SECOND / sampleRate);
  if (duration > 0) {
    info.durationMs = duration;
  }
}

/**
 * 解析 FLAC metadata block 区。
 * 只处理 STREAMINFO/VORBIS_COMMENT/PICTURE；其他块按长度跳过。
 */
export function parseFlacMetadata(bytes: Uint8Array): FlacMetadataResult {
  const result: FlacMetadataResult = new FlacMetadataResult();
  if (bytes.length < 4 || bytes[0] !== FLAC_MAGIC_0 || bytes[1] !== FLAC_MAGIC_1 ||
    bytes[2] !== FLAC_MAGIC_2 || bytes[3] !== FLAC_MAGIC_3) {
    result.complete = true;
    return result;
  }
  const info: AudioTagInfo = new AudioTagInfo();
  let offset: number = 4;
  while (true) {
    if (offset + 4 > bytes.length) {
      result.info = hasInfo(info) ? info : undefined;
      result.complete = false;
      result.requiredBytes = offset + 4;
      return result;
    }
    const header: number = bytes[offset];
    const lastBlock: boolean = (header & 0x80) !== 0;
    const blockType: number = header & 0x7F;
    const blockLength: number = readUint24Be(bytes, offset + 1);
    const bodyStart: number = offset + 4;
    const bodyEnd: number = bodyStart + blockLength;
    if (bodyEnd > bytes.length) {
      result.info = hasInfo(info) ? info : undefined;
      result.complete = false;
      result.requiredBytes = bodyEnd;
      return result;
    }
    if (blockType === BLOCK_STREAMINFO) {
      applyStreamInfo(bytes, bodyStart, bodyEnd, info);
    } else if (blockType === BLOCK_VORBIS_COMMENT) {
      parseVorbisComments(bytes, bodyStart, bodyEnd, info);
    } else if (blockType === BLOCK_PICTURE) {
      const picture: FlacPictureData | undefined =
        parseFlacPicture(bytes, bodyStart, bodyEnd);
      if (picture !== undefined) {
        applyFlacPicture(info, picture);
      }
    }
    offset = bodyEnd;
    if (lastBlock) {
      result.info = hasInfo(info) ? info : undefined;
      result.complete = true;
      return result;
    }
  }
}
