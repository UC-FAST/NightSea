import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { MS_PER_SECOND } from '../common/Constants';
import { fileExtension } from '../common/FolderPath';
import { AudioMetadataSession } from './audio/AudioMetadataSession';
import {
  AudioStreamSpec, isMp4Header, parseAudioStreamSpec, parseMp4MoovSpec
} from './audio/AudioStreamSpecParsing';

const HEADER_SCAN_BYTES: number = 65536;
const MP4_MOOV_MAX_BYTES: number = 8 * 1024 * 1024;
const MP4_HEADER_READ_BYTES: number = 16;

/** 歌曲文件技术信息；读取失败时保留默认值，由界面显示未知。 */
export class SongFileTechnicalInfo {
  sampleRate: number = 0;
  channels: number = 0;
  bitDepth: number = 0;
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
      const headerSpec: AudioStreamSpec =
        SongFileInfoService.readStreamSpecFromHeader(filePath, stat.size);
      if (headerSpec.sampleRate > 0) {
        info.sampleRate = headerSpec.sampleRate;
      }
      if (headerSpec.channels > 0) {
        info.channels = headerSpec.channels;
      }
      if (headerSpec.bitDepth > 0) {
        info.bitDepth = headerSpec.bitDepth;
      }
      Logger.info('SongFileInfo',
        `header spec ext=${fileExtension(filePath)} size=${stat.size} sr=${headerSpec.sampleRate} ` +
          `ch=${headerSpec.channels} bits=${headerSpec.bitDepth}`);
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
            if (!Number.isNaN(rate) && rate > 0) {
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

  private static readBytes(filePath: string, length: number): Uint8Array | undefined {
    let file: fileIo.File | undefined = undefined;
    try {
      file = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY);
      const buffer: ArrayBuffer = new ArrayBuffer(length);
      const read: number = fileIo.readSync(file.fd, buffer);
      return new Uint8Array(buffer, 0, read);
    } catch (error) {
      Logger.warn('SongFileInfo', `read header failed: ${(error as BusinessError).message}`);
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

  private static readStreamSpecFromHeader(filePath: string, fileSize: number): AudioStreamSpec {
    const extension: string = fileExtension(filePath);
    if (extension === 'm4a' || extension === 'mp4' || extension === 'm4b') {
      return SongFileInfoService.readMp4StreamSpec(filePath, fileSize);
    }
    const bytes: Uint8Array | undefined = SongFileInfoService.readBytes(filePath, HEADER_SCAN_BYTES);
    if (bytes === undefined) {
      return new AudioStreamSpec();
    }
    if (isMp4Header(bytes)) {
      return SongFileInfoService.readMp4StreamSpec(filePath, fileSize);
    }
    const spec: AudioStreamSpec = parseAudioStreamSpec(bytes);
    if (spec.sampleRate === 0 && spec.channels === 0 && spec.bitDepth === 0) {
      Logger.warn('SongFileInfo',
        `header unsupported ext=${extension} bytes=${bytes.length} ` +
          `head=${SongFileInfoService.bytesHex(bytes, 16)}`);
    }
    return spec;
  }

  private static bytesHex(bytes: Uint8Array, maxLength: number): string {
    let text: string = '';
    const limit: number = Math.min(bytes.length, maxLength);
    for (let i: number = 0; i < limit; i++) {
      const hex: string = bytes[i].toString(16);
      text += hex.length < 2 ? `0${hex}` : hex;
    }
    return text;
  }

  private static readMp4StreamSpec(filePath: string, fileSize: number): AudioStreamSpec {
    const moov: Uint8Array | undefined = SongFileInfoService.readMp4Moov(filePath, fileSize);
    return moov !== undefined ? parseMp4MoovSpec(moov) : new AudioStreamSpec();
  }

  private static readMp4Moov(filePath: string, fileSize: number): Uint8Array | undefined {
    if (fileSize < 8) {
      return undefined;
    }
    let file: fileIo.File | undefined = undefined;
    try {
      file = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY);
      let offset: number = 0;
      while (offset + 8 <= fileSize) {
        const headerBuffer: ArrayBuffer = new ArrayBuffer(MP4_HEADER_READ_BYTES);
        const read: number = fileIo.readSync(file.fd, headerBuffer, {
          offset: offset,
          length: MP4_HEADER_READ_BYTES
        });
        if (read < 8) {
          return undefined;
        }
        const header: Uint8Array = new Uint8Array(headerBuffer, 0, read);
        const type: string = SongFileInfoService.boxType(header, 4);
        if (!SongFileInfoService.isValidBoxType(type)) {
          return undefined;
        }
        const size32: number = SongFileInfoService.readUint32Be(header, 0);
        let boxSize: number = size32;
        let headerSize: number = 8;
        if (size32 === 1) {
          if (read < 16) {
            return undefined;
          }
          const high: number = SongFileInfoService.readUint32Be(header, 8);
          const low: number = SongFileInfoService.readUint32Be(header, 12);
          if (high !== 0) {
            return undefined;
          }
          boxSize = low;
          headerSize = 16;
        } else if (size32 === 0) {
          boxSize = fileSize - offset;
        }
        if (boxSize < headerSize || offset + boxSize > fileSize) {
          return undefined;
        }
        if (type === 'moov') {
          if (boxSize > MP4_MOOV_MAX_BYTES) {
            return undefined;
          }
          const moovBuffer: ArrayBuffer = new ArrayBuffer(boxSize);
          const moovRead: number = fileIo.readSync(file.fd, moovBuffer, {
            offset: offset,
            length: boxSize
          });
          if (moovRead !== boxSize) {
            return undefined;
          }
          return new Uint8Array(moovBuffer, 0, moovRead);
        }
        offset += boxSize;
      }
    } catch (error) {
      return undefined;
    } finally {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (closeError) { // silent-ok: 关闭只读文件句柄失败不影响文件头读取
        }
      }
    }
    return undefined;
  }

  private static readUint32Be(bytes: Uint8Array, index: number): number {
    if (index < 0 || index + 3 >= bytes.length) {
      return 0;
    }
    return ((bytes[index] << 24) | (bytes[index + 1] << 16) |
      (bytes[index + 2] << 8) | bytes[index + 3]) >>> 0;
  }

  private static boxType(bytes: Uint8Array, index: number): string {
    if (index < 0 || index + 3 >= bytes.length) {
      return '';
    }
    return String.fromCharCode(bytes[index], bytes[index + 1], bytes[index + 2], bytes[index + 3]);
  }

  private static isValidBoxType(type: string): boolean {
    if (type.length !== 4) {
      return false;
    }
    for (let i: number = 0; i < 4; i++) {
      const code: number = type.charCodeAt(i);
      if (code < 0x20 || code > 0x7E) {
        return false;
      }
    }
    return true;
  }
}
