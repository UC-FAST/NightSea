import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { MS_PER_SECOND } from '../common/Constants';
import { id3TagSize, isId3Tag, readUint32Le } from '../common/AudioTagBytes';
import { fileExtension, fileNameOf } from '../common/FolderPath';
import { AudioMetadataSession } from './audio/AudioMetadataSession';

/** 歌曲文件技术信息；读取失败时保留默认值，由界面显示未知。 */
export class SongFileTechnicalInfo {
  sampleRate: number = 0;
  mimeType: string = '';
  durationMs: number = 0;
  fileSize: number = 0;
  modifiedAt: number = 0;
}

export class SongFileInfoService {
  private static cache: Map<string, SongFileTechnicalInfo> = new Map<string, SongFileTechnicalInfo>();

  /** 仅当缓存的文件大小与修改时间仍与磁盘一致时返回，否则返回 undefined。 */
  static getValid(filePath: string): SongFileTechnicalInfo | undefined {
    const cached: SongFileTechnicalInfo | undefined = SongFileInfoService.cache.get(filePath);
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
      SongFileInfoService.cache.delete(filePath);
    }
  }

  static async load(filePath: string): Promise<SongFileTechnicalInfo> {
    const info: SongFileTechnicalInfo = new SongFileTechnicalInfo();
    if (filePath.length === 0) {
      return info;
    }
    let metadataOk: boolean = true;
    try {
      const stat: fileIo.Stat = fileIo.statSync(filePath);
      const modifiedAt: number = stat.mtime * MS_PER_SECOND;
      const cached: SongFileTechnicalInfo | undefined = SongFileInfoService.cache.get(filePath);
      if (cached !== undefined && cached.fileSize === stat.size && cached.modifiedAt === modifiedAt) {
        return cached;
      }
      info.fileSize = stat.size;
      info.modifiedAt = modifiedAt;
      const headerRate: number = SongFileInfoService.readSampleRateFromHeader(filePath);
      if (headerRate > 0) {
        info.sampleRate = headerRate;
      }
      const session: AudioMetadataSession | undefined = await AudioMetadataSession.open(filePath);
      if (session === undefined) {
        metadataOk = false;
      } else {
        try {
          const meta = await session.metadata(3000);
          if (meta === undefined) {
            if (session.metadataFailed()) {
              metadataOk = false;
            } else {
              SongFileInfoService.cache.set(filePath, info);
            }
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
        } finally {
          await session.release();
        }
      }
    } catch (error) {
      metadataOk = false;
      Logger.warn('SongFileInfo', `metadata failed: ${(error as BusinessError).message}`);
    }
    if (metadataOk) {
      SongFileInfoService.cache.set(filePath, info);
    }
    return info;
  }

  /** 从路径或 URI 中取文件名；解码失败时保留原字符。 */
  static fileName(path: string): string {
    return fileNameOf(path);
  }

  /** 从文件名取大写扩展名；无扩展名时返回空串。 */
  static extension(path: string): string {
    return fileExtension(path).toUpperCase();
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
      const size: number = readUint32Le(bytes, offset + 4);
      if (bytes[offset] === 0x66 && bytes[offset + 1] === 0x6D &&
        bytes[offset + 2] === 0x74 && bytes[offset + 3] === 0x20) {
        return readUint32Le(bytes, offset + 12);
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
    if (isId3Tag(bytes)) {
      offset = 10 + id3TagSize(bytes);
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
    const bytes: Uint8Array | undefined = SongFileInfoService.readBytes(filePath, 65536);
    if (bytes === undefined) {
      return 0;
    }
    let rate: number = SongFileInfoService.flacSampleRate(bytes);
    if (rate > 0) {
      return rate;
    }
    rate = SongFileInfoService.wavSampleRate(bytes);
    if (rate > 0) {
      return rate;
    }
    return SongFileInfoService.mp3SampleRate(bytes);
  }
}
