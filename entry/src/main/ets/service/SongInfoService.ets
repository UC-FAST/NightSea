import { media } from '@kit.MediaKit';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { MS_PER_SECOND } from '../common/Constants';

/** 歌曲文件技术信息；读取失败时保留默认值，由界面显示未知。 */
export class SongTechnicalInfo {
  sampleRate: number = 0;
  mimeType: string = '';
  durationMs: number = 0;
  fileSize: number = 0;
  modifiedAt: number = 0;
}

export class SongInfoService {
  private static cache: Map<string, SongTechnicalInfo> = new Map<string, SongTechnicalInfo>();

  /** 仅当缓存的文件大小与修改时间仍与磁盘一致时返回，否则返回 undefined。 */
  static getValid(filePath: string): SongTechnicalInfo | undefined {
    const cached: SongTechnicalInfo | undefined = SongInfoService.cache.get(filePath);
    if (cached === undefined || filePath.length === 0) {
      return undefined;
    }
    try {
      const stat: fileIo.Stat = fileIo.statSync(filePath);
      if (cached.fileSize === stat.size && cached.modifiedAt === stat.mtime * MS_PER_SECOND) {
        return cached;
      }
    } catch (err) {
      return undefined;
    }
    return undefined;
  }

  /** 主动失效某个文件的技术信息缓存。 */
  static invalidate(filePath: string): void {
    if (filePath.length > 0) {
      SongInfoService.cache.delete(filePath);
    }
  }

  static async load(filePath: string): Promise<SongTechnicalInfo> {
    const info: SongTechnicalInfo = new SongTechnicalInfo();
    if (filePath.length === 0) {
      return info;
    }
    let extractor: media.AVMetadataExtractor | undefined = undefined;
    let file: fileIo.File | undefined = undefined;
    let metadataOk: boolean = true;
    try {
      const stat: fileIo.Stat = fileIo.statSync(filePath);
      const modifiedAt: number = stat.mtime * MS_PER_SECOND;
      const cached: SongTechnicalInfo | undefined = SongInfoService.cache.get(filePath);
      if (cached !== undefined && cached.fileSize === stat.size && cached.modifiedAt === modifiedAt) {
        return cached;
      }
      info.fileSize = stat.size;
      info.modifiedAt = modifiedAt;
      const headerRate: number = SongInfoService.readSampleRateFromHeader(filePath);
      if (headerRate > 0) {
        info.sampleRate = headerRate;
      }
      extractor = await media.createAVMetadataExtractor();
      file = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY);
      extractor.fdSrc = { fd: file.fd, offset: 0, length: stat.size };
      const meta: media.AVMetadata | undefined = await extractor.fetchMetadataWithTimeout(3000);
      if (meta === undefined) {
        SongInfoService.cache.set(filePath, info);
        return info;
      }
      if (meta.sampleRate !== undefined) {
        const rate: number = Number(meta.sampleRate);
        if (!Number.isNaN(rate)) {
          info.sampleRate = rate;
        }
      }
      if (meta.mimeType !== undefined) {
        info.mimeType = meta.mimeType;
      }
      if (meta.duration !== undefined) {
        const duration: number = Number(meta.duration);
        if (!Number.isNaN(duration)) {
          info.durationMs = duration;
        }
      }
    } catch (error) {
      metadataOk = false;
      Logger.warn('SongInfo', `metadata failed: ${(error as BusinessError).message}`);
    } finally {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (error) { // silent-ok: 关闭只读文件句柄失败不影响元数据读取
        }
      }
      if (extractor !== undefined) {
        try {
          await extractor.release();
        } catch (error) { // silent-ok: 释放元数据解析器失败不影响元数据读取
        }
      }
    }
    if (metadataOk) {
      SongInfoService.cache.set(filePath, info);
    }
    return info;
  }

  /** 从路径或 URI 中取文件名；解码失败时保留原字符。 */
  static fileName(path: string): string {
    const clean: string = path.split('?')[0].split('#')[0];
    let name: string = clean.substring(clean.lastIndexOf('/') + 1);
    try {
      name = decodeURIComponent(name);
    } catch (error) {
      name = clean.substring(clean.lastIndexOf('/') + 1);
    }
    return name;
  }

  /** 从文件名取大写扩展名；无扩展名时返回空串。 */
  static extension(path: string): string {
    const name: string = SongInfoService.fileName(path);
    const dot: number = name.lastIndexOf('.');
    if (dot < 0 || dot === name.length - 1) {
      return '';
    }
    return name.substring(dot + 1).toUpperCase();
  }

  private static readBytes(filePath: string, length: number): Uint8Array | undefined {
    let file: fileIo.File | undefined = undefined;
    try {
      file = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY);
      const buffer: ArrayBuffer = new ArrayBuffer(length);
      const read: number = fileIo.readSync(file.fd, buffer);
      return new Uint8Array(buffer, 0, read);
    } catch (error) {
      return undefined;
    } finally {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (error) { // silent-ok: 关闭只读文件句柄失败不影响字节读取
        }
      }
    }
  }

  private static uint32LE(bytes: Uint8Array, offset: number): number {
    if (offset < 0 || offset + 3 >= bytes.length) {
      return 0;
    }
    return (bytes[offset] | (bytes[offset + 1] << 8) | (bytes[offset + 2] << 16) |
      (bytes[offset + 3] << 24)) >>> 0;
  }

  private static flacSampleRate(bytes: Uint8Array): number {
    if (bytes.length < 21 || bytes[0] !== 0x66 || bytes[1] !== 0x4C ||
      bytes[2] !== 0x61 || bytes[3] !== 0x43) {
      return 0;
    }
    if ((bytes[4] & 0x7F) !== 0) {
      return 0;
    }
    return (bytes[18] << 12) | (bytes[19] << 4) | (bytes[20] >> 4);
  }

  private static wavSampleRate(bytes: Uint8Array): number {
    if (bytes.length < 44 || bytes[0] !== 0x52 || bytes[1] !== 0x49 ||
      bytes[2] !== 0x46 || bytes[3] !== 0x46 ||
      bytes[8] !== 0x57 || bytes[9] !== 0x41 || bytes[10] !== 0x56 || bytes[11] !== 0x45) {
      return 0;
    }
    let offset: number = 12;
    while (offset + 8 <= bytes.length) {
      const size: number = SongInfoService.uint32LE(bytes, offset + 4);
      if (bytes[offset] === 0x66 && bytes[offset + 1] === 0x6D &&
        bytes[offset + 2] === 0x74 && bytes[offset + 3] === 0x20) {
        return SongInfoService.uint32LE(bytes, offset + 12);
      }
      if (size <= 0 || offset + 8 + size > bytes.length) {
        break;
      }
      offset += 8 + size + (size & 1);
    }
    return 0;
  }

  private static mp3SampleRate(bytes: Uint8Array): number {
    let offset: number = 0;
    if (bytes.length >= 10 && bytes[0] === 0x49 && bytes[1] === 0x44 && bytes[2] === 0x33) {
      offset = 10 + (((bytes[6] & 0x7F) << 21) | ((bytes[7] & 0x7F) << 14) |
        ((bytes[8] & 0x7F) << 7) | (bytes[9] & 0x7F));
    }
    const limit: number = Math.min(bytes.length - 4, offset + 65536);
    for (let i: number = offset; i < limit; i++) {
      if (bytes[i] !== 0xFF || (bytes[i + 1] & 0xE0) !== 0xE0) {
        continue;
      }
      const version: number = (bytes[i + 1] >> 3) & 0x03;
      const rateIndex: number = (bytes[i + 2] >> 2) & 0x03;
      if (version === 1 || rateIndex === 3) {
        continue;
      }
      const rates: number[] = version === 3 ? [44100, 48000, 32000]
        : (version === 2 ? [22050, 24000, 16000] : [11025, 12000, 8000]);
      return rates[rateIndex];
    }
    return 0;
  }

  /** 常见无损/有损格式的采样率可从文件头直接读取，作为系统元数据接口的兜底。 */
  static readSampleRateFromHeader(filePath: string): number {
    const bytes: Uint8Array | undefined = SongInfoService.readBytes(filePath, 65536);
    if (bytes === undefined) {
      return 0;
    }
    let rate: number = SongInfoService.flacSampleRate(bytes);
    if (rate > 0) {
      return rate;
    }
    rate = SongInfoService.wavSampleRate(bytes);
    if (rate > 0) {
      return rate;
    }
    return SongInfoService.mp3SampleRate(bytes);
  }
}
