import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import {
  forEachCustomInfo, id3TagSize, isId3Tag, matchesAsciiKey, parseDecimalValue
} from '../common/AudioTagBytes';
import { parseTrackNumberFromBytes, parseTrackNumberFromCustomInfo } from './audio/TrackTagParsing';

/** 头部扫描上限：覆盖 ID3/FLAC/Vorbis 注释区域；ID3 标签更大时会按标签大小扩展。 */
const HEAD_SCAN_BYTES: number = 1024 * 1024;
/** 尾部扫描上限：覆盖 MP4 moov 与 APE 标签。 */
const TAIL_SCAN_BYTES: number = 1024 * 1024;
/** 音轨号通常位于标签前部，使用更小的读取上限降低回填成本。 */
const TRACK_HEAD_SCAN_BYTES: number = 256 * 1024;
const TRACK_TAIL_SCAN_BYTES: number = 256 * 1024;
/** ID3v2 标签读取上限，避免超大封面拖慢导入。 */
const ID3_MAX_BYTES: number = 8 * 1024 * 1024;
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
 * 读取音频文件中的 ReplayGain / R128 响度标签与内嵌音轨号。
 *
 * 优先使用 AVMetadataExtractor 的 customInfo（MP4/M4A），
 * 其余格式扫描文件头/尾的标签区域，兼容 ID3v2 TXXX、FLAC/OGG Vorbis Comment 与 MP4 ilst。
 * 解析失败返回 undefined/0，不影响导入。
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
      if (head !== undefined && isId3Tag(head)) {
        const tagSize: number = id3TagSize(head);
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

  /**
   * 读取内嵌标签中的音轨号；复用响度标签的 head/tail 读取骨架。
   * 找不到或解析失败返回 0，不抛异常。
   */
  static async readTrackNumber(filePath: string, customInfo?: Record<string, string>):
    Promise<number> {
    if (filePath.length === 0 || filePath.startsWith('cloud://')) {
      return 0;
    }
    const fromCustom: number = parseTrackNumberFromCustomInfo(customInfo);
    if (fromCustom > 0) {
      return fromCustom;
    }
    let file: fileIo.File | undefined = undefined;
    try {
      file = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY);
      const stat: fileIo.Stat = fileIo.statSync(file.fd);
      if (stat.size <= 0) {
        return 0;
      }
      const headLength: number = Math.min(stat.size, TRACK_HEAD_SCAN_BYTES);
      const head: Uint8Array | undefined = await LoudnessTagService.readAt(file.fd, 0, headLength);
      if (head !== undefined) {
        const value: number = parseTrackNumberFromBytes(head);
        if (value > 0) {
          return value;
        }
      }
      if (stat.size > headLength) {
        const tailLength: number = Math.min(stat.size, TRACK_TAIL_SCAN_BYTES);
        const tail: Uint8Array | undefined =
          await LoudnessTagService.readAt(file.fd, stat.size - tailLength, tailLength);
        if (tail !== undefined) {
          return parseTrackNumberFromBytes(tail);
        }
      }
      return 0;
    } catch (err) {
      Logger.warn('TrackNo', `tag read failed: ${(err as BusinessError).message}`);
      return 0;
    } finally {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (closeErr) { // silent-ok: 关闭只读音轨号文件句柄失败不影响结果
        }
      }
    }
  }

  private static readCustomInfo(customInfo: Record<string, string> | undefined): LoudnessTagInfo | undefined {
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
        const gain: number | undefined = LoudnessTagService.parseGainText(value, isR128);
        if (gain === undefined) {
          return false;
        }
        const info: LoudnessTagInfo = new LoudnessTagInfo();
        info.gainDb = gain;
        info.source = priority[p];
        info.peak = LoudnessTagService.readCustomPeak(customInfo, info.source);
        found = info;
        return true;
      });
      if (found !== undefined) {
        return found;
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
    const target: string = peakKey.toLowerCase();
    let peak: number = 0;
    forEachCustomInfo(customInfo, (key: string, value: string): boolean => {
      if (!key.toLowerCase().includes(target)) {
        return false;
      }
      const parsed: number = LoudnessTagService.parsePeakText(value);
      if (parsed > 0) {
        peak = parsed;
        return true;
      }
      return false;
    });
    return peak;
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
}
