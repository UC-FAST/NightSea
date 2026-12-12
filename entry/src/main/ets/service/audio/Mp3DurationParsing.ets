const FRAME_SCAN_LIMIT: number = 64 * 1024;
const MS_PER_SECOND: number = 1000;
const MAX_DURATION_MS: number = 24 * 60 * 60 * 1000;

function readUint32Be(bytes: Uint8Array, index: number): number {
  if (index < 0 || index + 3 >= bytes.length) {
    return 0;
  }
  return ((bytes[index] << 24) | (bytes[index + 1] << 16) |
    (bytes[index + 2] << 8) | bytes[index + 3]) >>> 0;
}

function isXingTag(bytes: Uint8Array, index: number): boolean {
  if (index + 4 > bytes.length) {
    return false;
  }
  return bytes[index] === 0x58 && bytes[index + 1] === 0x69 &&
    bytes[index + 2] === 0x6E && bytes[index + 3] === 0x67;
}

function isInfoTag(bytes: Uint8Array, index: number): boolean {
  if (index + 4 > bytes.length) {
    return false;
  }
  return bytes[index] === 0x49 && bytes[index + 1] === 0x6E &&
    bytes[index + 2] === 0x66 && bytes[index + 3] === 0x6F;
}

function bitrateKbps(version: number, bitrateIndex: number): number {
  if (version === 3) {
    const table: number[] = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0];
    return table[bitrateIndex];
  }
  const table: number[] = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, 0];
  return table[bitrateIndex];
}

function sampleRate(version: number, sampleIndex: number): number {
  const mpeg1: number[] = [44100, 48000, 32000, 0];
  const mpeg2: number[] = [22050, 24000, 16000, 0];
  const mpeg25: number[] = [11025, 12000, 8000, 0];
  if (version === 3) {
    return mpeg1[sampleIndex];
  }
  if (version === 2) {
    return mpeg2[sampleIndex];
  }
  return mpeg25[sampleIndex];
}

function samplesPerFrame(version: number): number {
  return version === 3 ? 1152 : 576;
}

/**
 * 用首帧 MPEG 头估算 MP3 时长。
 * 有 Xing/Info 帧数时按帧数计算；否则按首帧码率对剩余字节做 CBR 估算。
 */
export function estimateMp3DurationMs(bytes: Uint8Array, fileSize: number,
  audioStart: number): number {
  if (bytes.length < 4 || fileSize <= audioStart) {
    return 0;
  }
  const limit: number = Math.min(bytes.length - 4, FRAME_SCAN_LIMIT);
  for (let i = 0; i <= limit; i++) {
    if (bytes[i] !== 0xFF || (bytes[i + 1] & 0xE0) !== 0xE0) {
      continue;
    }
    const versionBits: number = (bytes[i + 1] >> 3) & 0x03;
    const layerBits: number = (bytes[i + 1] >> 1) & 0x03;
    if (versionBits === 1 || layerBits !== 1) {
      continue;
    }
    const bitrateIndex: number = (bytes[i + 2] >> 4) & 0x0F;
    const sampleIndex: number = (bytes[i + 2] >> 2) & 0x03;
    if (bitrateIndex === 0 || bitrateIndex === 15 || sampleIndex === 3) {
      continue;
    }
    const bitrate: number = bitrateKbps(versionBits, bitrateIndex);
    const rate: number = sampleRate(versionBits, sampleIndex);
    if (bitrate <= 0 || rate <= 0) {
      continue;
    }
    const channelMode: number = (bytes[i + 3] >> 6) & 0x03;
    const sideInfoLength: number = versionBits === 3
      ? (channelMode === 3 ? 17 : 32)
      : (channelMode === 3 ? 9 : 17);
    const xingOffset: number = i + 4 + sideInfoLength;
    if (isXingTag(bytes, xingOffset) || isInfoTag(bytes, xingOffset)) {
      const flags: number = readUint32Be(bytes, xingOffset + 4);
      if ((flags & 0x01) !== 0) {
        const frames: number = readUint32Be(bytes, xingOffset + 8);
        if (frames > 0) {
          const duration: number = Math.round(frames * samplesPerFrame(versionBits) *
            MS_PER_SECOND / rate);
          return duration > 0 && duration <= MAX_DURATION_MS ? duration : 0;
        }
      }
    }
    const audioBytes: number = fileSize - audioStart;
    const duration: number = Math.round(audioBytes * 8 * MS_PER_SECOND / (bitrate * 1000));
    return duration > 0 && duration <= MAX_DURATION_MS ? duration : 0;
  }
  return 0;
}

/** 估算帧长度，供测试或后续校验使用。 */
export function mp3FrameLength(version: number, bitrateIndex: number, sampleIndex: number,
  padding: boolean): number {
  if (version !== 2 && version !== 3) {
    return 0;
  }
  const bitrate: number = bitrateKbps(version, bitrateIndex);
  const rate: number = sampleRate(version, sampleIndex);
  if (bitrate <= 0 || rate <= 0) {
    return 0;
  }
  const base: number = version === 3 ? 144 : 72;
  return Math.floor(base * bitrate * 1000 / rate) + (padding ? 1 : 0);
}
