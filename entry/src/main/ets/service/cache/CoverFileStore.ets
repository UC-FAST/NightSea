import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { SongKey } from '../../common/SongKey';
import { CLOUD_COVER_DIR_NAME, CLOUD_COVER_PATH_PREFIX } from '../../common/CloudConstants';
import { ensureDir, fileExists, removeFile } from '../../common/FileUtil';
import { isCompletePngBuffer, isPngBuffer } from '../../common/CoverPng';
import { Song } from '../../model/Song';
import { CoverFileRow } from '../../model/CoverFileRow';
import { CoverCacheStore } from './CoverCacheStore';
import { CoverMetadataStore } from './CoverMetadataStore';
import { AudioMetadataSession } from '../audio/AudioMetadataSession';

/** 待上传的本地封面副本（统一 PNG，每首歌独立云路径）。 */
export class CloudCoverFile {
  songKey: string = '';
  cloudPath: string = '';
  sizeBytes: number = 0;
  updatedAt: number = 0;
}

/** 封面文件落盘、内嵌封面提取、云封面准备/恢复与来源标记。 */
export class CoverFileStore {
  private static readonly COVER_FILE_PREFIX: string = 'cv_';
  private coverDir: string = '';
  private coverCacheStore: CoverCacheStore;
  private coverMetadataStore: CoverMetadataStore;

  constructor(coverCacheStore: CoverCacheStore, coverMetadataStore: CoverMetadataStore) {
    this.coverCacheStore = coverCacheStore;
    this.coverMetadataStore = coverMetadataStore;
  }

  initDir(coverDir: string): void {
    this.coverDir = coverDir;
  }

  /** 封面有效性：只认歌曲记录的内容 hash 路径。 */
  resolveCoverPath(song: Song): string {
    if (song.coverPath.length > 0 && fileExists(song.coverPath)) {
      return song.coverPath;
    }
    return '';
  }

  /** 网络/云端图片统一解码后转 PNG，再按内容 hash 去重。 */
  async saveCoverFromData(id: string, data: ArrayBuffer, sourceType: string = '',
    sourceDetail: string = ''): Promise<string> {
    const png: ArrayBuffer | undefined = await this.decodeImageDataPng(data);
    return await this.saveCoverBuffer(id, png, sourceType, sourceDetail);
  }

  /** 从本地音频文件提取内嵌封面并缓存为 <id>.png；没有内嵌封面时返回空串。 */
  async extractEmbeddedCover(filePath: string, id: string): Promise<string> {
    if (filePath.length === 0 || !fileExists(filePath)) {
      return '';
    }
    const session: AudioMetadataSession | undefined = await AudioMetadataSession.open(filePath);
    if (session === undefined) {
      return '';
    }
    try {
      const pixelMap: image.PixelMap | undefined = await session.albumCover();
      if (pixelMap === undefined) {
        return '';
      }
      try {
        return await this.saveCover(id, pixelMap);
      } finally {
        await AudioMetadataSession.releaseCover(pixelMap);
      }
    } finally {
      await session.release();
    }
  }

  /** 把本地封面统一转 PNG 后复制到云文件目录；每首歌独立路径。 */
  async prepareCloudCoverFile(context: common.UIAbilityContext,
    song: Song): Promise<CloudCoverFile | undefined> {
    const source: string = this.resolveCoverPath(song);
    const songKey: string = SongKey.of(song);
    if (source.length === 0 || songKey.length === 0 || context.cloudFileDir.length === 0) {
      return undefined;
    }
    try {
      const data: ArrayBuffer | undefined = this.readFileBytes(source);
      if (data === undefined) {
        return undefined;
      }
      const png: ArrayBuffer | undefined = await this.decodeImageDataPng(data);
      if (png === undefined || !isCompletePngBuffer(png)) {
        return undefined;
      }
      const fileName: string = `${CoverFileStore.hash(songKey)}.png`;
      const cloudPath: string = `${CLOUD_COVER_PATH_PREFIX}${fileName}`;
      const dir: string = `${context.cloudFileDir}/${CLOUD_COVER_DIR_NAME}`;
      ensureDir(dir);
      const target: string = `${dir}/${fileName}`;
      if (!fileExists(target)) {
        if (!this.writeFileBytes(target, png)) {
          return undefined;
        }
      }
      const targetStat: fileIo.Stat = fileIo.statSync(target);
      const result: CloudCoverFile = new CloudCoverFile();
      result.songKey = songKey;
      result.cloudPath = cloudPath;
      result.sizeBytes = targetStat.size;
      result.updatedAt = Math.max(song.modifiedAt, song.addedAt);
      return result;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cover', `prepare cloud cover failed: ${err.code} ${err.message}`);
      return undefined;
    }
  }

  /** 从云文件目录恢复封面；PNG 直接落盘，异常格式才回退解码转码。 */
  async restoreCloudCoverFile(context: common.UIAbilityContext, songId: string,
    row: CoverFileRow): Promise<string> {
    if (row.cloudPath.length === 0 || songId.length === 0 || context.cloudFileDir.length === 0) {
      return '';
    }
    const source: string = `${context.cloudFileDir}/${row.cloudPath}`;
    if (!(await this.fileExistsAsync(source))) {
      Logger.info('Cover', `cloud cover file not ready: ${source}`);
      return '';
    }
    const data: ArrayBuffer | undefined = await this.readFileBytesAsync(source);
    if (data === undefined) {
      return '';
    }
    const png: boolean = isPngBuffer(data);
    if (png && !isCompletePngBuffer(data)) {
      Logger.info('Cover', `cloud cover incomplete, retry later: ${row.cloudPath}`);
      return '';
    }
    if (!png && row.sizeBytes > 0 && data.byteLength < row.sizeBytes) {
      Logger.info('Cover', `cloud cover size mismatch, retry later: ${row.cloudPath}`);
      return '';
    }
    if (png) {
      return await this.saveCoverBytesAsync(songId, data, 'cloud', row.cloudPath);
    }
    return await this.saveCoverFromData(songId, data, 'cloud', row.cloudPath);
  }

  removeCoverFile(path: string): void {
    if (path.length === 0 || !path.startsWith(`${this.coverDir}/`)) {
      return;
    }
    removeFile(path);
    this.coverCacheStore.deleteByPath(path);
  }

  getCoverCacheSize(): number {
    let total: number = 0;
    try {
      const names: string[] = fileIo.listFileSync(this.coverDir);
      for (let i = 0; i < names.length; i++) {
        try {
          total += fileIo.statSync(`${this.coverDir}/${names[i]}`).size;
        } catch (err) {
          Logger.warn('Cache', `stat cover failed: ${(err as BusinessError).message}`);
        }
      }
    } catch (err) {
      Logger.warn('Cache', `list covers failed: ${(err as BusinessError).message}`);
    }
    return total;
  }

  clearCovers(): number {
    let freed: number = 0;
    try {
      const names: string[] = fileIo.listFileSync(this.coverDir);
      for (let i = 0; i < names.length; i++) {
        const path: string = `${this.coverDir}/${names[i]}`;
        try {
          freed += fileIo.statSync(path).size;
        } catch (err) {
          Logger.warn('Cache', `stat cover failed: ${(err as BusinessError).message}`);
        }
        removeFile(path);
      }
    } catch (err) {
      Logger.warn('Cache', `list covers failed: ${(err as BusinessError).message}`);
    }
    this.coverCacheStore.clearMemory();
    this.coverMetadataStore.clearMisses();
    return freed;
  }

  /** 导入/移动解析内嵌封面时调用。 */
  async saveCover(id: string, pixelMap: image.PixelMap): Promise<string> {
    const buffer: ArrayBuffer | undefined = await this.encodePixelMapPng(pixelMap);
    return await this.saveCoverBuffer(id, buffer, 'local', 'embedded');
  }

  /** 远端在线条目的临时封面：落盘复用内容哈希，但不写入封面来源索引。 */
  async saveTransientCover(id: string, pixelMap: image.PixelMap): Promise<string> {
    const buffer: ArrayBuffer | undefined = await this.encodePixelMapPng(pixelMap);
    return await this.saveCoverBuffer(id, buffer, '', '');
  }

  /** 临时文件名只允许文件系统安全字符，避免远端 songId 中的 : / 生成非法路径。 */
  private static safeTempToken(id: string): string {
    let token: string = '';
    for (let i = 0; i < id.length && token.length < 64; i++) {
      const code: number = id.charCodeAt(i);
      const safe: boolean = (code >= 0x30 && code <= 0x39) || (code >= 0x41 && code <= 0x5A) ||
        (code >= 0x61 && code <= 0x7A) || code === 0x5F || code === 0x2D;
      token += safe ? id.charAt(i) : '_';
    }
    return token.length > 0 ? token : 'cover';
  }

  private async saveCoverBuffer(id: string, buffer: ArrayBuffer | undefined,
    sourceType: string, sourceDetail: string): Promise<string> {
    if (buffer === undefined || buffer.byteLength === 0) {
      Logger.warn('Cache', 'empty cover data');
      return '';
    }
    if (!isCompletePngBuffer(buffer)) {
      Logger.warn('Cache', 'incomplete cover png, skip save');
      return '';
    }
    const hash: string = CoverFileStore.hashBytes(buffer);
    const path: string = `${this.coverDir}/${CoverFileStore.COVER_FILE_PREFIX}${hash}.png`;
    if (fileExists(path)) {
      this.coverMetadataStore.setSource(id, sourceType, sourceDetail);
      this.coverMetadataStore.clearMissed(id);
      return path;
    }
    const temp: string = `${path}.${CoverFileStore.safeTempToken(id)}-${Date.now()}.tmp`;
    try {
      const file = fileIo.openSync(temp,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      let written: number = 0;
      try {
        written = fileIo.writeSync(file.fd, buffer);
      } finally {
        fileIo.closeSync(file);
      }
      if (written !== buffer.byteLength) {
        Logger.warn('Cache', `cover write incomplete: ${written}/${buffer.byteLength}`);
        removeFile(temp);
        return '';
      }
      if (fileExists(path)) {
        removeFile(temp);
      } else {
        try {
          fileIo.renameSync(temp, path);
        } catch (renameErr) {
          if (fileExists(path)) {
            removeFile(temp);
          } else {
            throw new Error((renameErr as BusinessError).message);
          }
        }
      }
    } catch (err) {
      Logger.warn('Cache', `save cover failed: ${(err as BusinessError).message}`);
      removeFile(temp);
      return '';
    }
    this.coverCacheStore.deleteByPath(path);
    this.coverMetadataStore.setSource(id, sourceType, sourceDetail);
    this.coverMetadataStore.clearMissed(id);
    return path;
  }

  private async saveCoverBytesAsync(id: string, buffer: ArrayBuffer,
    sourceType: string, sourceDetail: string): Promise<string> {
    if (buffer.byteLength === 0) {
      Logger.warn('Cache', 'empty cover data');
      return '';
    }
    if (!isCompletePngBuffer(buffer)) {
      Logger.warn('Cache', 'incomplete cover png bytes, skip save');
      return '';
    }
    const hash: string = CoverFileStore.hashBytes(buffer);
    const path: string = `${this.coverDir}/${CoverFileStore.COVER_FILE_PREFIX}${hash}.png`;
    if (await this.fileExistsAsync(path)) {
      this.coverMetadataStore.setSource(id, sourceType, sourceDetail);
      this.coverMetadataStore.clearMissed(id);
      return path;
    }
    const temp: string = `${path}.${CoverFileStore.safeTempToken(id)}-${Date.now()}.tmp`;
    try {
      if (await this.fileExistsAsync(temp)) {
        removeFile(temp);
      }
      if (!(await this.writeFileBytesAsync(temp, buffer))) {
        removeFile(temp);
        return '';
      }
      if (await this.fileExistsAsync(path)) {
        removeFile(temp);
      } else {
        try {
          await fileIo.rename(temp, path);
        } catch (renameErr) {
          if (await this.fileExistsAsync(path)) {
            removeFile(temp);
          } else {
            removeFile(temp);
            return '';
          }
        }
      }
    } catch (err) {
      Logger.warn('Cache', `save cover bytes failed: ${(err as BusinessError).message}`);
      removeFile(temp);
      return '';
    }
    this.coverCacheStore.deleteByPath(path);
    this.coverMetadataStore.setSource(id, sourceType, sourceDetail);
    this.coverMetadataStore.clearMissed(id);
    return path;
  }

  private async encodePixelMapPng(pixelMap: image.PixelMap): Promise<ArrayBuffer | undefined> {
    let packer: image.ImagePacker | undefined = undefined;
    try {
      packer = image.createImagePacker();
      const option: image.PackingOption = { format: 'image/png', quality: 100 };
      const buffer: ArrayBuffer = await packer.packToData(pixelMap, option);
      return buffer.byteLength > 0 ? buffer : undefined;
    } catch (err) {
      Logger.warn('Cover', `encode png failed: ${(err as BusinessError).message}`);
      return undefined;
    } finally {
      if (packer !== undefined) {
        try {
          await packer.release();
        } catch (err) {
          Logger.warn('Cover', `release packer failed: ${(err as BusinessError).message}`);
        }
      }
    }
  }

  private async decodeImageDataPng(data: ArrayBuffer): Promise<ArrayBuffer | undefined> {
    if (data.byteLength === 0) {
      return undefined;
    }
    let source: image.ImageSource | undefined = undefined;
    let pixelMap: image.PixelMap | undefined = undefined;
    try {
      source = image.createImageSource(data);
      pixelMap = await source.createPixelMap();
      return await this.encodePixelMapPng(pixelMap);
    } catch (err) {
      Logger.warn('Cover', `decode cover failed: ${(err as BusinessError).message}`);
      return undefined;
    } finally {
      if (pixelMap !== undefined) {
        try {
          pixelMap.release();
        } catch (err) {
          Logger.warn('Cover', `release pixel map failed: ${(err as BusinessError).message}`);
        }
      }
      if (source !== undefined) {
        try {
          source.release();
        } catch (err) {
          Logger.warn('Cover', `release image source failed: ${(err as BusinessError).message}`);
        }
      }
    }
  }

  private static hashBytes(data: ArrayBuffer): string {
    const bytes: Uint8Array = new Uint8Array(data);
    let value: number = 0x811c9dc5;
    for (let i = 0; i < bytes.length; i++) {
      value = value ^ bytes[i];
      value = Math.imul(value, 0x01000193) >>> 0;
    }
    return `${value.toString(16)}_${bytes.length.toString(16)}`;
  }

  private static hash(text: string): string {
    let value: number = 0x811c9dc5;
    for (let i = 0; i < text.length; i++) {
      value = value ^ text.charCodeAt(i);
      value = Math.imul(value, 0x01000193) >>> 0;
    }
    return `${value.toString(16)}_${text.length.toString(16)}`;
  }

  private async fileExistsAsync(path: string): Promise<boolean> {
    if (path.length === 0) {
      return false;
    }
    try {
      return await fileIo.access(path);
    } catch (err) {
      return false;
    }
  }

  private readFileBytes(path: string): ArrayBuffer | undefined {
    let file: fileIo.File | undefined = undefined;
    try {
      const stat: fileIo.Stat = fileIo.statSync(path);
      if (stat.size <= 0) {
        return undefined;
      }
      const buffer: ArrayBuffer = new ArrayBuffer(stat.size);
      file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
      const readLen: number = fileIo.readSync(file.fd, buffer);
      if (readLen !== stat.size) {
        return undefined;
      }
      return buffer;
    } catch (err) {
      Logger.warn('Cache', `read file bytes failed: ${(err as BusinessError).message}`);
      return undefined;
    } finally {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (err) {
          Logger.warn('Cache', `close file failed: ${(err as BusinessError).message}`);
        }
      }
    }
  }

  private async readFileBytesAsync(path: string): Promise<ArrayBuffer | undefined> {
    let file: fileIo.File | undefined = undefined;
    try {
      file = await fileIo.open(path, fileIo.OpenMode.READ_ONLY);
      const stat: fileIo.Stat = await fileIo.stat(file.fd);
      if (stat.size <= 0) {
        return undefined;
      }
      const buffer: ArrayBuffer = new ArrayBuffer(stat.size);
      const readLen: number = await fileIo.read(file.fd, buffer);
      if (readLen !== stat.size) {
        return undefined;
      }
      return buffer;
    } catch (err) {
      Logger.warn('Cache', `read file bytes async failed: ${(err as BusinessError).message}`);
      return undefined;
    } finally {
      if (file !== undefined) {
        try {
          await fileIo.close(file);
        } catch (err) {
          Logger.warn('Cache', `close file failed: ${(err as BusinessError).message}`);
        }
      }
    }
  }

  private writeFileBytes(path: string, data: ArrayBuffer): boolean {
    let file: fileIo.File | undefined = undefined;
    let success: boolean = false;
    try {
      file = fileIo.openSync(path,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      const written: number = fileIo.writeSync(file.fd, data);
      success = written === data.byteLength;
      if (!success) {
        Logger.warn('Cache', `write file bytes incomplete: ${written}/${data.byteLength}`);
      }
    } catch (err) {
      Logger.warn('Cache', `write file bytes failed: ${(err as BusinessError).message}`);
    } finally {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (err) {
          Logger.warn('Cache', `close file failed: ${(err as BusinessError).message}`);
        }
      }
    }
    if (!success) {
      removeFile(path);
    }
    return success;
  }

  private async writeFileBytesAsync(path: string, data: ArrayBuffer): Promise<boolean> {
    let file: fileIo.File | undefined = undefined;
    let success: boolean = false;
    try {
      file = await fileIo.open(path,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      const written: number = await fileIo.write(file.fd, data);
      success = written === data.byteLength;
      if (!success) {
        Logger.warn('Cache', `write file bytes async incomplete: ${written}/${data.byteLength}`);
      }
    } catch (err) {
      Logger.warn('Cache', `write file bytes async failed: ${(err as BusinessError).message}`);
    } finally {
      if (file !== undefined) {
        try {
          await fileIo.close(file);
        } catch (err) {
          Logger.warn('Cache', `close file failed: ${(err as BusinessError).message}`);
        }
      }
    }
    if (!success) {
      removeFile(path);
    }
    return success;
  }

}
