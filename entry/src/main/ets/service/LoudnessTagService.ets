import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';

/** 头部扫描上限：覆盖 ID3/FLAC/Vorbis 注释区域；ID3 标签更大时会按标签大小扩展。 */
const HEAD_SCAN_BYTES: number = 1024 * 1024;
/** 尾部扫描上限：覆盖 MP4 moov 与 APE 标签。 */
const TAIL_SCAN_BYTES: number = 1024 * 1024;
/** ID3v2 标签读取上限，避免超大封面拖慢导入。 */
const ID3_MAX_BYTES: number = 8 * 1024 * 1024;
/** 键名之后允许查找数值的窗口。 */
const VALUE_WINDOW: number = 64;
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

/**
 * 读取音频文件中的 ReplayGain / R128 响度标签。
 *
 * 优先使用 AVMetadataExtractor 的 customInfo（MP4/M4A），
 * 其余格式扫描文件头/尾的标签区域，兼容 ID3v2 TXXX、FLAC/OGG Vorbis Comment 与 MP4 ilst。
 * 解析失败返回 undefined，不影响导入。
 */
export class LoudnessTagService {
  static async readTrackGain(filePath: string, customInfo: Record<string, string> | undefined):
    Promise<LoudnessTagInfo | undefined> {
    if (filePath.length === 0) {
      return undefined;
    }
    const fromCustom: LoudnessTagInfo | undefined = LoudnessTagService.readCustomInfo(customInfo);
    if (fromCustom !== undefined) {
      return fromCustom;
    }
    let file: fileIo.File | undefined = undefined;
    try {
      file = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY);
      const stat: fileIo.Stat = fileIo.statSync(file.fd);
      if (stat.size <= 0) {
        return undefined;
      }
      let headLength: number = Math.min(stat.size, HEAD_SCAN_BYTES);
      let head: Uint8Array | undefined = await LoudnessTagService.readAt(file.fd, 0, headLength);
      if (head !== undefined && head.length >= 10 &&
        head[0] === 0x49 && head[1] === 0x44 && head[2] === 0x33) {
        const tagSize: number = LoudnessTagService.syncSafe(head, 6);
        const wanted: number = Math.min(stat.size, Math.min(ID3_MAX_BYTES, tagSize + 10));
        if (wanted > head.length) {
          head = await LoudnessTagService.readAt(file.fd, 0, wanted);
        }
      }
      if (head !== undefined) {
        const info: LoudnessTagInfo | undefined = LoudnessTagService.scanBytes(head);
        if (info !== undefined) {
          return info;
        }
      }
      const lowerPath: string = filePath.toLowerCase();
      if (lowerPath.endsWith('.flac') || lowerPath.endsWith('.ogg') ||
        lowerPath.endsWith('.opus') || lowerPath.endsWith('.wav') ||
        lowerPath.endsWith('.aac')) {
        return undefined;
      }
      if (stat.size > headLength) {
        const tailLength: number = Math.min(stat.size, TAIL_SCAN_BYTES);
        const tail: Uint8Array | undefined =
          await LoudnessTagService.readAt(file.fd, stat.size - tailLength, tailLength);
        if (tail !== undefined) {
          return LoudnessTagService.scanBytes(tail);
        }
      }
      return undefined;
    } catch (err) {
      Logger.warn('Loudness', `tag read failed: ${(err as BusinessError).message}`);
      return undefined;
    } finally {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (closeErr) { // silent-ok: 关闭只读文件句柄失败不影响标签解析
        }
      }
    }
  }

  private static readCustomInfo(customInfo: Record<string, string> | undefined): LoudnessTagInfo | undefined {
    if (customInfo === undefined) {
      return undefined;
    }
    const keys: string[] = Object.keys(customInfo);
    const priority: string[] = [KEY_TRACK, KEY_ALBUM, KEY_R128_TRACK, KEY_R128_ALBUM];
    for (let p = 0; p < priority.length; p++) {
      const target: string = priority[p].toLowerCase();
      for (let i = 0; i < keys.length; i++) {
        const key: string = keys[i];
        if (!key.toLowerCase().includes(target)) {
          continue;
        }
        const isR128: boolean = priority[p] === KEY_R128_TRACK || priority[p] === KEY_R128_ALBUM;
        const gain: number | undefined = LoudnessTagService.parseGainText(customInfo[key], isR128);
        if (gain !== undefined) {
          const info: LoudnessTagInfo = new LoudnessTagInfo();
          info.gainDb = gain;
          info.source = priority[p];
          info.peak = LoudnessTagService.readCustomPeak(customInfo, info.source);
          return info;
        }
      }
    }
    return undefined;
  }

  private static scanBytes(bytes: Uint8Array): LoudnessTagInfo | undefined {
    const track: LoudnessTagInfo | undefined =
      LoudnessTagService.findGain(bytes, KEY_TRACK, false);
    if (track !== undefined) {
      return LoudnessTagService.withPeak(bytes, track);
    }
    const album: LoudnessTagInfo | undefined =
      LoudnessTagService.findGain(bytes, KEY_ALBUM, false);
    if (album !== undefined) {
      return LoudnessTagService.withPeak(bytes, album);
    }
    const r128Track: LoudnessTagInfo | undefined =
      LoudnessTagService.findGain(bytes, KEY_R128_TRACK, true);
    if (r128Track !== undefined) {
      return LoudnessTagService.withPeak(bytes, r128Track);
    }
    const r128Album: LoudnessTagInfo | undefined =
      LoudnessTagService.findGain(bytes, KEY_R128_ALBUM, true);
    if (r128Album !== undefined) {
      return LoudnessTagService.withPeak(bytes, r128Album);
    }
    return undefined;
  }

  private static withPeak(bytes: Uint8Array, info: LoudnessTagInfo): LoudnessTagInfo {
    info.peak = LoudnessTagService.findPeak(bytes, LoudnessTagService.peakKeyForSource(info.source));
    return info;
  }

  private static peakKeyForSource(source: string): string {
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

  private static readCustomPeak(customInfo: Record<string, string>, source: string): number {
    const peakKey: string = LoudnessTagService.peakKeyForSource(source);
    if (peakKey.length === 0) {
      return 0;
    }
    const keys: string[] = Object.keys(customInfo);
    const target: string = peakKey.toLowerCase();
    for (let i = 0; i < keys.length; i++) {
      if (!keys[i].toLowerCase().includes(target)) {
        continue;
      }
      const peak: number = LoudnessTagService.parsePeakText(customInfo[keys[i]]);
      if (peak > 0) {
        return peak;
      }
    }
    return 0;
  }

  private static findGain(bytes: Uint8Array, key: string, isR128: boolean): LoudnessTagInfo | undefined {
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
      }
      else if (lowerIndex < 0) {
        index = upperIndex;
      }
      else {
        index = Math.min(upperIndex, lowerIndex);
      }
      if (index < 0 || index + key.length >= bytes.length) {
        break;
      }
      if (LoudnessTagService.matchesKey(bytes, index, key)) {
        const value: number | undefined = LoudnessTagService.parseValue(bytes, index + key.length);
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

  private static findPeak(bytes: Uint8Array, key: string): number {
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
      if (LoudnessTagService.matchesKey(bytes, index, key)) {
        const value: number | undefined = LoudnessTagService.parseValue(bytes, index + key.length);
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

  private static matchesKey(bytes: Uint8Array, offset: number, key: string): boolean {
    for (let k = 0; k < key.length; k++) {
      let b: number = bytes[offset + k];
      if (b >= 97 && b <= 122) {
        b -= 32;
      }
      if (b !== key.charCodeAt(k)) {
        return false;
      }
    }
    return true;
  }

  /** 从键名后解析数值；跳过分隔符与 UTF-16 中间的空字节。 */
  private static parseValue(bytes: Uint8Array, start: number): number | undefined {
    const limit: number = Math.min(bytes.length, start + VALUE_WINDOW);
    let i: number = start;
    while (i < limit) {
      const b: number = bytes[i];
      if (b === 0x2D || b === 0x2B || (b >= 0x30 && b <= 0x39)) {
        break;
      }
      i++;
    }
    if (i >= limit) {
      return undefined;
    }
    let negative: boolean = false;
    if (bytes[i] === 0x2D) {
      negative = true;
      i++;
    } else if (bytes[i] === 0x2B) {
      i++;
    }
    let intPart: number = 0;
    let fracPart: number = 0;
    let fracDiv: number = 1;
    let seen: boolean = false;
    let inFrac: boolean = false;
    let nullRun: number = 0;
    while (i < limit) {
      const b: number = bytes[i];
      if (b === 0) {
        nullRun++;
        if (nullRun >= 2) {
          break;
        }
        i++;
        continue;
      }
      nullRun = 0;
      if (b >= 0x30 && b <= 0x39) {
        const digit: number = b - 0x30;
        if (inFrac) {
          fracPart = fracPart * 10 + digit;
          fracDiv *= 10;
        } else {
          intPart = intPart * 10 + digit;
        }
        seen = true;
        i++;
        continue;
      }
      if (b === 0x2E && !inFrac) {
        inFrac = true;
        i++;
        continue;
      }
      break;
    }
    if (!seen) {
      return undefined;
    }
    const value: number = intPart + fracPart / fracDiv;
    return negative ? -value : value;
  }

  private static parseGainText(raw: string, isR128: boolean): number | undefined {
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

  private static parsePeakText(raw: string): number {
    const value: number = Number(raw.trim());
    if (!Number.isFinite(value) || value <= 0 || value > PEAK_MAX) {
      return 0;
    }
    return Math.round(value * 1000000) / 1000000;
  }

  private static async readAt(fd: number, offset: number, length: number): Promise<Uint8Array | undefined> {
    if (length <= 0) {
      return undefined;
    }
    try {
      const buffer: ArrayBuffer = new ArrayBuffer(length);
      const read: number = await fileIo.read(fd, buffer, { offset: offset, length: length });
      if (read <= 0) {
        return undefined;
      }
      return new Uint8Array(read === length ? buffer : buffer.slice(0, read));
    } catch (err) {
      Logger.warn('Loudness', `read failed: ${(err as BusinessError).message}`);
      return undefined;
    }
  }

  private static syncSafe(bytes: Uint8Array, start: number): number {
    return ((bytes[start] & 0x7F) << 21) |
      ((bytes[start + 1] & 0x7F) << 14) |
      ((bytes[start + 2] & 0x7F) << 7) |
      (bytes[start + 3] & 0x7F);
  }
}
