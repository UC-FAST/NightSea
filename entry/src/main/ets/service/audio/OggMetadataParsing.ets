import { AudioTagInfo } from './AudioTagModels';
import { parseVorbisComments } from './VorbisCommentParsing';

const OGG_PAGE_HEADER_SIZE: number = 27;
const OGG_CAPTURE_0: number = 0x4F;
const OGG_CAPTURE_1: number = 0x67;
const OGG_CAPTURE_2: number = 0x67;
const OGG_CAPTURE_3: number = 0x53;
const OGG_FLAG_CONTINUED: number = 0x01;
const OGG_FLAG_BOS: number = 0x02;
const OPUS_GRANULE_RATE: number = 48000;
const MS_PER_SECOND: number = 1000;
const MAX_DURATION_MS: number = 24 * 60 * 60 * 1000;

/** OGG 标签结果，额外携带时长所需的流参数。 */
export class OggTagInfo extends AudioTagInfo {
  sampleRate: number = 0;
  channels: number = 0;
  preSkip: number = 0;
  serial: number = 0;
  isOpus: boolean = false;
}

export class OggMetadataResult {
  info: OggTagInfo | undefined = undefined;
  complete: boolean = false;
  requiredBytes: number = 0;
}

function readUint16Le(bytes: Uint8Array, index: number): number {
  if (index < 0 || index + 1 >= bytes.length) {
    return 0;
  }
  return bytes[index] | (bytes[index + 1] << 8);
}

function readUint32Le(bytes: Uint8Array, index: number): number {
  if (index < 0 || index + 3 >= bytes.length) {
    return 0;
  }
  return (bytes[index] | (bytes[index + 1] << 8) | (bytes[index + 2] << 16) |
    (bytes[index + 3] << 24)) >>> 0;
}

function readGranule(bytes: Uint8Array, index: number): number {
  if (index < 0 || index + 7 >= bytes.length) {
    return -1;
  }
  const low: number = readUint32Le(bytes, index);
  const high: number = readUint32Le(bytes, index + 4);
  if (low === 0xFFFFFFFF && high === 0xFFFFFFFF) {
    return -1;
  }
  if (high > 0x1FFFFF) {
    return -1;
  }
  return high * 4294967296 + low;
}

function isOggCapture(bytes: Uint8Array, index: number): boolean {
  return index >= 0 && index + 3 < bytes.length &&
    bytes[index] === OGG_CAPTURE_0 && bytes[index + 1] === OGG_CAPTURE_1 &&
    bytes[index + 2] === OGG_CAPTURE_2 && bytes[index + 3] === OGG_CAPTURE_3;
}

function asciiAt(bytes: Uint8Array, start: number, text: string): boolean {
  if (start < 0 || start + text.length > bytes.length) {
    return false;
  }
  for (let i = 0; i < text.length; i++) {
    if (bytes[start + i] !== text.charCodeAt(i)) {
      return false;
    }
  }
  return true;
}

function concatPacket(parts: Uint8Array[], length: number): Uint8Array {
  const packet: Uint8Array = new Uint8Array(length);
  let offset: number = 0;
  for (let i = 0; i < parts.length; i++) {
    packet.set(parts[i], offset);
    offset += parts[i].length;
  }
  return packet;
}

function parseIdentification(packet: Uint8Array, info: OggTagInfo): boolean {
  if (packet.length >= 16 && packet[0] === 0x01 && asciiAt(packet, 1, 'vorbis')) {
    const sampleRate: number = readUint32Le(packet, 12);
    if (sampleRate <= 0) {
      return false;
    }
    info.isOpus = false;
    info.sampleRate = sampleRate;
    info.channels = packet[11];
    return true;
  }
  if (packet.length >= 19 && asciiAt(packet, 0, 'OpusHead')) {
    info.isOpus = true;
    info.preSkip = readUint16Le(packet, 10);
    info.sampleRate = OPUS_GRANULE_RATE;
    info.channels = packet[9];
    return true;
  }
  return false;
}

function parseComment(packet: Uint8Array, info: OggTagInfo): boolean {
  let start: number = 0;
  if (packet.length >= 7 && packet[0] === 0x03 && asciiAt(packet, 1, 'vorbis')) {
    start = 7;
  } else if (packet.length >= 8 && asciiAt(packet, 0, 'OpusTags')) {
    start = 8;
  } else {
    return false;
  }
  parseVorbisComments(packet, start, packet.length, info);
  return true;
}

/**
 * 解析 OGG 的第一逻辑流：identification packet 与 comment packet。
 * 只读到 comment 结束，不遍历音频页；requiredBytes 主要用于截断的 page。
 */
export function parseOggMetadata(bytes: Uint8Array): OggMetadataResult {
  const result: OggMetadataResult = new OggMetadataResult();
  if (bytes.length < 4 || !isOggCapture(bytes, 0)) {
    result.complete = true;
    return result;
  }
  const info: OggTagInfo = new OggTagInfo();
  let offset: number = 0;
  let serial: number = 0;
  let packetIndex: number = 0;
  let parts: Uint8Array[] = [];
  let partLength: number = 0;

  while (offset < bytes.length) {
    if (offset + OGG_PAGE_HEADER_SIZE > bytes.length) {
      result.info = info.serial !== 0 ? info : undefined;
      result.complete = false;
      result.requiredBytes = offset + OGG_PAGE_HEADER_SIZE;
      return result;
    }
    if (!isOggCapture(bytes, offset)) {
      result.info = info.serial !== 0 ? info : undefined;
      result.complete = false;
      result.requiredBytes = offset + 4;
      return result;
    }
    const headerType: number = bytes[offset + 5];
    const pageSerial: number = readUint32Le(bytes, offset + 14);
    const segmentCount: number = bytes[offset + 26];
    const tableStart: number = offset + OGG_PAGE_HEADER_SIZE;
    const tableEnd: number = tableStart + segmentCount;
    if (tableEnd > bytes.length) {
      result.info = info.serial !== 0 ? info : undefined;
      result.complete = false;
      result.requiredBytes = tableEnd;
      return result;
    }
    let payloadLength: number = 0;
    for (let i = 0; i < segmentCount; i++) {
      payloadLength += bytes[tableStart + i];
    }
    const payloadStart: number = tableEnd;
    const pageEnd: number = payloadStart + payloadLength;
    if (pageEnd > bytes.length) {
      result.info = info.serial !== 0 ? info : undefined;
      result.complete = false;
      result.requiredBytes = pageEnd;
      return result;
    }
    if (serial === 0) {
      serial = pageSerial;
    }
    if (pageSerial !== serial) {
      result.info = info.serial !== 0 ? info : undefined;
      result.complete = true;
      return result;
    }
    if (offset === 0) {
      info.serial = serial;
      if ((headerType & OGG_FLAG_BOS) === 0) {
        result.complete = true;
        return result;
      }
    }
    if ((headerType & OGG_FLAG_CONTINUED) !== 0 && parts.length === 0 && packetIndex === 0) {
      result.info = info.serial !== 0 ? info : undefined;
      result.complete = true;
      return result;
    }

    let payloadCursor: number = payloadStart;
    for (let i = 0; i < segmentCount; i++) {
      const segmentLength: number = bytes[tableStart + i];
      if (segmentLength > 0) {
        parts.push(bytes.slice(payloadCursor, payloadCursor + segmentLength));
        partLength += segmentLength;
      }
      payloadCursor += segmentLength;
      if (segmentLength < 255) {
        const packet: Uint8Array = concatPacket(parts, partLength);
        parts = [];
        partLength = 0;
        packetIndex++;
        if (packetIndex === 1) {
          if (!parseIdentification(packet, info)) {
            result.complete = true;
            return result;
          }
        } else if (packetIndex === 2) {
          parseComment(packet, info);
          result.info = info;
          result.complete = true;
          return result;
        }
        if (packetIndex > 2) {
          result.info = info;
          result.complete = true;
          return result;
        }
      }
    }
    offset = pageEnd;
  }
  result.info = info.serial !== 0 ? info : undefined;
  result.complete = false;
  result.requiredBytes = 0;
  return result;
}

/** 从文件尾部页读取 Vorbis/Opus 总采样数并换算时长。 */
export function estimateOggDurationMs(tail: Uint8Array, sampleRate: number,
  preSkip: number, isOpus: boolean, serial: number): number {
  if (tail.length < OGG_PAGE_HEADER_SIZE) {
    return 0;
  }
  let offset: number = 0;
  let lastGranule: number = -1;
  while (offset < tail.length) {
    if (!isOggCapture(tail, offset)) {
      offset++;
      continue;
    }
    if (offset + OGG_PAGE_HEADER_SIZE > tail.length) {
      break;
    }
    const pageSerial: number = readUint32Le(tail, offset + 14);
    const segmentCount: number = tail[offset + 26];
    const tableStart: number = offset + OGG_PAGE_HEADER_SIZE;
    const tableEnd: number = tableStart + segmentCount;
    if (tableEnd > tail.length) {
      break;
    }
    let payloadLength: number = 0;
    for (let i = 0; i < segmentCount; i++) {
      payloadLength += tail[tableStart + i];
    }
    const pageEnd: number = tableEnd + payloadLength;
    if (pageEnd > tail.length) {
      break;
    }
    if (pageSerial === serial) {
      const granule: number = readGranule(tail, offset + 6);
      if (granule >= 0) {
        lastGranule = granule;
      }
    }
    offset = pageEnd;
  }
  if (lastGranule <= 0) {
    return 0;
  }
  const rate: number = isOpus ? OPUS_GRANULE_RATE : sampleRate;
  if (rate <= 0) {
    return 0;
  }
  const samples: number = isOpus ? Math.max(0, lastGranule - preSkip) : lastGranule;
  const duration: number = Math.round(samples * MS_PER_SECOND / rate);
  return duration > 0 && duration <= MAX_DURATION_MS ? duration : 0;
}
