import { id3TagSize, isId3Tag, readUint32Le } from '../../common/AudioTagBytes';
import { OggTagInfo, parseOggMetadata } from './OggMetadataParsing';

export class AudioStreamSpec {
  sampleRate: number = 0;
  channels: number = 0;
  bitDepth: number = 0;
}

class Mp4BoxRange {
  found: boolean = false;
  start: number = 0;
  end: number = 0;
}

class Mp4AudioEntrySpec {
  sampleRate: number = 0;
  channels: number = 0;
  bitDepth: number = 0;
}

const MP3_SCAN_WINDOW: number = 64 * 1024;
const MAX_SAMPLE_RATE: number = 768000;
const MAX_CHANNELS: number = 64;
const MAX_BIT_DEPTH: number = 64;
const ADTS_SAMPLE_RATES: number[] = [
  96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350
];
const MPEG1_SAMPLE_RATES: number[] = [44100, 48000, 32000];
const MPEG2_SAMPLE_RATES: number[] = [22050, 24000, 16000];
const MPEG25_SAMPLE_RATES: number[] = [11025, 12000, 8000];
const MP4_TOP_LEVEL_TYPES: string[] = ['ftyp', 'moov', 'mdat', 'free', 'wide', 'skip', 'pnot'];

function isValidSampleRate(rate: number): boolean {
  return Number.isFinite(rate) && rate > 0 && rate <= MAX_SAMPLE_RATE;
}

function isValidChannels(channels: number): boolean {
  return Number.isFinite(channels) && channels >= 1 && channels <= MAX_CHANNELS;
}

function isValidBitDepth(bitDepth: number): boolean {
  return Number.isFinite(bitDepth) && bitDepth >= 1 && bitDepth <= MAX_BIT_DEPTH;
}

function readUint16Le(bytes: Uint8Array, index: number): number {
  if (index < 0 || index + 1 >= bytes.length) {
    return 0;
  }
  return bytes[index] | (bytes[index + 1] << 8);
}

function readUint16Be(bytes: Uint8Array, index: number): number {
  if (index < 0 || index + 1 >= bytes.length) {
    return 0;
  }
  return (bytes[index] << 8) | bytes[index + 1];
}

function readUint32Be(bytes: Uint8Array, index: number): number {
  if (index < 0 || index + 3 >= bytes.length) {
    return 0;
  }
  return ((bytes[index] << 24) | (bytes[index + 1] << 16) |
    (bytes[index + 2] << 8) | bytes[index + 3]) >>> 0;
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

function readFourCc(bytes: Uint8Array, index: number): string {
  if (index < 0 || index + 3 >= bytes.length) {
    return '';
  }
  return String.fromCharCode(bytes[index], bytes[index + 1], bytes[index + 2], bytes[index + 3]);
}

export function parseFlacStreamSpec(bytes: Uint8Array): AudioStreamSpec {
  const spec: AudioStreamSpec = new AudioStreamSpec();
  if (bytes.length < 22 || !asciiAt(bytes, 0, 'fLaC')) {
    return spec;
  }
  if ((bytes[4] & 0x7F) !== 0) {
    return spec;
  }
  const sampleRate: number = (bytes[18] << 12) | (bytes[19] << 4) | (bytes[20] >> 4);
  const channels: number = ((bytes[20] >> 1) & 0x07) + 1;
  const bitDepth: number = (((bytes[20] & 0x01) << 4) | (bytes[21] >> 4)) + 1;
  if (isValidSampleRate(sampleRate)) {
    spec.sampleRate = sampleRate;
  }
  if (isValidChannels(channels)) {
    spec.channels = channels;
  }
  if (isValidBitDepth(bitDepth)) {
    spec.bitDepth = bitDepth;
  }
  return spec;
}

export function parseWavStreamSpec(bytes: Uint8Array): AudioStreamSpec {
  const spec: AudioStreamSpec = new AudioStreamSpec();
  if (bytes.length < 12 || !asciiAt(bytes, 0, 'RIFF') || !asciiAt(bytes, 8, 'WAVE')) {
    return spec;
  }
  let offset: number = 12;
  while (offset + 8 <= bytes.length) {
    const chunkSize: number = readUint32Le(bytes, offset + 4);
    const dataStart: number = offset + 8;
    if (asciiAt(bytes, offset, 'fmt ')) {
      if (chunkSize < 16 || dataStart + 16 > bytes.length) {
        return spec;
      }
      const formatTag: number = readUint16Le(bytes, dataStart);
      let bitDepth: number = readUint16Le(bytes, dataStart + 14);
      if (formatTag === 0xFFFE && chunkSize >= 40 && dataStart + 40 <= bytes.length) {
        const cbSize: number = readUint16Le(bytes, dataStart + 16);
        if (cbSize >= 22) {
          const validBits: number = readUint16Le(bytes, dataStart + 18);
          if (validBits > 0 && validBits <= bitDepth) {
            bitDepth = validBits;
          }
        }
      }
      const channels: number = readUint16Le(bytes, dataStart + 2);
      const sampleRate: number = readUint32Le(bytes, dataStart + 4);
      if (isValidSampleRate(sampleRate)) {
        spec.sampleRate = sampleRate;
      }
      if (isValidChannels(channels)) {
        spec.channels = channels;
      }
      if (isValidBitDepth(bitDepth)) {
        spec.bitDepth = bitDepth;
      }
      return spec;
    }
    if (chunkSize <= 0) {
      return spec;
    }
    const next: number = dataStart + chunkSize + (chunkSize & 1);
    if (next <= offset) {
      return spec;
    }
    offset = next;
  }
  return spec;
}

export function parseOggStreamSpec(bytes: Uint8Array): AudioStreamSpec {
  const spec: AudioStreamSpec = new AudioStreamSpec();
  const info: OggTagInfo | undefined = parseOggMetadata(bytes).info;
  if (info === undefined) {
    return spec;
  }
  if (isValidSampleRate(info.sampleRate)) {
    spec.sampleRate = info.sampleRate;
  }
  if (isValidChannels(info.channels)) {
    spec.channels = info.channels;
  }
  return spec;
}

function isAdtsSync(bytes: Uint8Array, index: number): boolean {
  return index + 1 < bytes.length && bytes[index] === 0xFF &&
    (bytes[index + 1] & 0xF6) === 0xF0;
}

export function parseAdtsStreamSpec(bytes: Uint8Array): AudioStreamSpec {
  const spec: AudioStreamSpec = new AudioStreamSpec();
  if (bytes.length < 4 || !isAdtsSync(bytes, 0)) {
    return spec;
  }
  const rateIndex: number = (bytes[2] >> 2) & 0x0F;
  if (rateIndex >= ADTS_SAMPLE_RATES.length) {
    return spec;
  }
  const sampleRate: number = ADTS_SAMPLE_RATES[rateIndex];
  if (!isValidSampleRate(sampleRate)) {
    return spec;
  }
  const channelConfig: number = ((bytes[2] & 0x01) << 2) | ((bytes[3] >> 6) & 0x03);
  spec.sampleRate = sampleRate;
  const channels: number = channelConfig === 7 ? 8 : channelConfig;
  if (isValidChannels(channels)) {
    spec.channels = channels;
  }
  return spec;
}

export function parseMp3StreamSpec(bytes: Uint8Array): AudioStreamSpec {
  const spec: AudioStreamSpec = new AudioStreamSpec();
  let offset: number = 0;
  if (isId3Tag(bytes)) {
    offset = 10 + id3TagSize(bytes);
  }
  const limit: number = Math.min(bytes.length - 4, offset + MP3_SCAN_WINDOW);
  for (let i: number = offset; i <= limit; i++) {
    if (bytes[i] !== 0xFF || (bytes[i + 1] & 0xE0) !== 0xE0) {
      continue;
    }
    const version: number = (bytes[i + 1] >> 3) & 0x03;
    const layer: number = (bytes[i + 1] >> 1) & 0x03;
    const rateIndex: number = (bytes[i + 2] >> 2) & 0x03;
    if (version === 1 || layer === 0 || rateIndex === 3) {
      continue;
    }
    const rates: number[] = version === 3 ? MPEG1_SAMPLE_RATES
      : (version === 2 ? MPEG2_SAMPLE_RATES : MPEG25_SAMPLE_RATES);
    const sampleRate: number = rates[rateIndex];
    if (!isValidSampleRate(sampleRate)) {
      continue;
    }
    const channelMode: number = (bytes[i + 3] >> 6) & 0x03;
    spec.sampleRate = sampleRate;
    spec.channels = channelMode === 3 ? 1 : 2;
    return spec;
  }
  return spec;
}

export function isMp4Header(bytes: Uint8Array): boolean {
  if (bytes.length < 8) {
    return false;
  }
  const type: string = readFourCc(bytes, 4);
  for (let i: number = 0; i < MP4_TOP_LEVEL_TYPES.length; i++) {
    if (type === MP4_TOP_LEVEL_TYPES[i]) {
      return true;
    }
  }
  return false;
}

export function parseAudioStreamSpec(bytes: Uint8Array): AudioStreamSpec {
  if (asciiAt(bytes, 0, 'fLaC')) {
    return parseFlacStreamSpec(bytes);
  }
  if (asciiAt(bytes, 0, 'RIFF')) {
    return parseWavStreamSpec(bytes);
  }
  if (asciiAt(bytes, 0, 'OggS')) {
    return parseOggStreamSpec(bytes);
  }
  const adtsSpec: AudioStreamSpec = parseAdtsStreamSpec(bytes);
  if (adtsSpec.sampleRate > 0 || adtsSpec.channels > 0) {
    return adtsSpec;
  }
  return parseMp3StreamSpec(bytes);
}

function readBoxSize(bytes: Uint8Array, pos: number, end: number): number {
  if (pos + 8 > end) {
    return 0;
  }
  const size32: number = readUint32Be(bytes, pos);
  if (size32 === 1) {
    if (pos + 16 > end) {
      return 0;
    }
    const high: number = readUint32Be(bytes, pos + 8);
    const low: number = readUint32Be(bytes, pos + 12);
    if (high !== 0 || low < 16) {
      return 0;
    }
    return low;
  }
  if (size32 === 0) {
    return end - pos;
  }
  return size32 >= 8 ? size32 : 0;
}

function forEachBox(bytes: Uint8Array, start: number, end: number,
  visit: (type: string, payloadStart: number, payloadEnd: number) => boolean): void {
  const limit: number = Math.min(end, bytes.length);
  let pos: number = start;
  while (pos + 8 <= limit) {
    const size32: number = readUint32Be(bytes, pos);
    const size: number = readBoxSize(bytes, pos, limit);
    if (size < 8 || pos + size > limit) {
      return;
    }
    const headerSize: number = size32 === 1 ? 16 : 8;
    const payloadStart: number = pos + headerSize;
    const payloadEnd: number = pos + size;
    if (payloadStart > payloadEnd) {
      return;
    }
    if (visit(readFourCc(bytes, pos + 4), payloadStart, payloadEnd)) {
      return;
    }
    pos += size;
  }
}

function findBox(bytes: Uint8Array, start: number, end: number, type: string): Mp4BoxRange {
  const range: Mp4BoxRange = new Mp4BoxRange();
  forEachBox(bytes, start, end, (boxType: string, payloadStart: number, payloadEnd: number): boolean => {
    if (boxType === type) {
      range.found = true;
      range.start = payloadStart;
      range.end = payloadEnd;
      return true;
    }
    return false;
  });
  return range;
}

function pickMp4SampleRate(entryRate: number, timescale: number): number {
  if (timescale >= 8000 && timescale <= MAX_SAMPLE_RATE) {
    return timescale;
  }
  if (entryRate >= 8000 && entryRate <= 192000) {
    return entryRate;
  }
  return 0;
}

function parseMp4Stsd(bytes: Uint8Array, start: number, end: number,
  timescale: number): Mp4AudioEntrySpec {
  const result: Mp4AudioEntrySpec = new Mp4AudioEntrySpec();
  if (start + 16 > end) {
    return result;
  }
  const entryCount: number = readUint32Be(bytes, start + 4);
  if (entryCount <= 0) {
    return result;
  }
  const entryStart: number = start + 8;
  const entrySize: number = readUint32Be(bytes, entryStart);
  if (entrySize < 36) {
    return result;
  }
  const entryEnd: number = entryStart + entrySize;
  if (entryEnd > end) {
    return result;
  }
  const format: string = readFourCc(bytes, entryStart + 4);
  const payload: number = entryStart + 8;
  if (payload + 28 > entryEnd) {
    return result;
  }
  const version: number = readUint16Be(bytes, payload + 8);
  const entryChannels: number = readUint16Be(bytes, payload + 16);
  const sampleSize: number = readUint16Be(bytes, payload + 18);
  const entryRate: number = readUint16Be(bytes, payload + 24);
  let extraSize: number = 0;
  if (version === 1) {
    extraSize = 16;
  } else if (version === 2) {
    extraSize = 36;
  }
  const childStart: number = payload + 28 + extraSize;
  let alacRate: number = 0;
  let alacChannels: number = 0;
  let alacBits: number = 0;
  if (childStart + 8 <= entryEnd) {
    forEachBox(bytes, childStart, entryEnd,
      (type: string, payloadStart: number, payloadEnd: number): boolean => {
        if (type === 'alac') {
          const config: number = payloadStart + 4;
          if (payloadEnd - config >= 24) {
            const bits: number = bytes[config + 5];
            const channels: number = bytes[config + 9];
            const rate: number = readUint32Be(bytes, config + 20);
            if (isValidBitDepth(bits)) {
              alacBits = bits;
            }
            if (isValidChannels(channels)) {
              alacChannels = channels;
            }
            if (isValidSampleRate(rate)) {
              alacRate = rate;
            }
          }
          return true;
        }
        return false;
      });
  }
  if (format === 'alac') {
    result.bitDepth = alacBits > 0 ? alacBits : (isValidBitDepth(sampleSize) ? sampleSize : 0);
    result.channels = alacChannels > 0 ? alacChannels
      : (isValidChannels(entryChannels) ? entryChannels : 0);
    const fallbackRate: number = pickMp4SampleRate(entryRate, timescale);
    result.sampleRate = alacRate > 0 ? alacRate : fallbackRate;
  } else {
    result.channels = isValidChannels(entryChannels) ? entryChannels : 0;
    result.sampleRate = pickMp4SampleRate(entryRate, timescale);
    result.bitDepth = 0;
  }
  return result;
}

function parseMp4AudioTrak(bytes: Uint8Array, start: number, end: number,
  result: AudioStreamSpec): boolean {
  const mdia: Mp4BoxRange = findBox(bytes, start, end, 'mdia');
  if (!mdia.found) {
    return false;
  }
  let handler: string = '';
  let timescale: number = 0;
  let stsd: Mp4BoxRange = new Mp4BoxRange();
  forEachBox(bytes, mdia.start, mdia.end,
    (type: string, payloadStart: number, payloadEnd: number): boolean => {
      if (type === 'hdlr') {
        if (payloadEnd - payloadStart >= 12) {
          handler = readFourCc(bytes, payloadStart + 8);
        }
        return false;
      }
      if (type === 'mdhd') {
        if (payloadEnd - payloadStart >= 4) {
          const version: number = bytes[payloadStart];
          if (version === 1) {
            if (payloadEnd - payloadStart >= 24) {
              timescale = readUint32Be(bytes, payloadStart + 20);
            }
          } else if (payloadEnd - payloadStart >= 16) {
            timescale = readUint32Be(bytes, payloadStart + 12);
          }
        }
        return false;
      }
      if (type === 'minf') {
        const stbl: Mp4BoxRange = findBox(bytes, payloadStart, payloadEnd, 'stbl');
        if (stbl.found) {
          stsd = findBox(bytes, stbl.start, stbl.end, 'stsd');
        }
        return false;
      }
      return false;
    });
  if (handler !== 'soun' || !stsd.found) {
    return false;
  }
  const entry: Mp4AudioEntrySpec = parseMp4Stsd(bytes, stsd.start, stsd.end, timescale);
  if (entry.sampleRate <= 0 && entry.channels <= 0) {
    return false;
  }
  result.sampleRate = entry.sampleRate;
  result.channels = entry.channels;
  result.bitDepth = entry.bitDepth;
  return true;
}

export function parseMp4MoovSpec(moov: Uint8Array): AudioStreamSpec {
  const spec: AudioStreamSpec = new AudioStreamSpec();
  if (moov.length < 8 || readFourCc(moov, 4) !== 'moov') {
    return spec;
  }
  const headerSize: number = readUint32Be(moov, 0) === 1 ? 16 : 8;
  if (headerSize > moov.length) {
    return spec;
  }
  forEachBox(moov, headerSize, moov.length,
    (type: string, payloadStart: number, payloadEnd: number): boolean => {
      if (type !== 'trak') {
        return false;
      }
      const trakSpec: AudioStreamSpec = new AudioStreamSpec();
      if (!parseMp4AudioTrak(moov, payloadStart, payloadEnd, trakSpec)) {
        return false;
      }
      spec.sampleRate = trakSpec.sampleRate;
      spec.channels = trakSpec.channels;
      spec.bitDepth = trakSpec.bitDepth;
      return true;
    });
  return spec;
}
