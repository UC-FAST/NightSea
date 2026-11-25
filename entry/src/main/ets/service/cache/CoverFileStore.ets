import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { media } from '@kit.MediaKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { SongKey } from '../../common/SongKey';
import { Song } from '../../model/Song';
import { CoverFileRow } from '../../model/CoverFileRow';
import { CoverCacheStore } from './CoverCacheStore';
import { CoverMetadataStore } from './CoverMetadataStore';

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
    if (song.coverPath.length > 0 && this.fileExists(song.coverPath)) {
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
    if (filePath.length === 0 || !this.fileExists(filePath)) {
      return '';
    }
    let extractor: media.AVMetadataExtractor | undefined = undefined;
    try {
      extractor = await media.createAVMetadataExtractor();
      const file = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY);
      try {
        const stat: fileIo.Stat = fileIo.statSync(filePath);
        extractor.fdSrc = { fd: file.fd, offset: 0, length: stat.size };
        const pixelMap: image.PixelMap = await extractor.fetchAlbumCover();
        try {
          return await this.saveCover(id, pixelMap);
        } finally {
          try {
            await pixelMap.release();
          } catch (err) {
          }
        }
      } finally {
        fileIo.closeSync(file);
      }
    } catch (err) {
      return '';
    } finally {
      if (extractor !== undefined) {
        try {
          await extractor.release();
        } catch (err) {
          Logger.warn('Cache', `release extractor failed: ${(err as BusinessError).message}`);
        }
      }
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
      if (png === undefined || png.byteLength === 0) {
        return undefined;
      }
      const fileName: string = `${CoverFileStore.hash(songKey)}.png`;
      const cloudPath: string = `covers/${fileName}`;
      const dir: string = `${context.cloudFileDir}/covers`;
      this.ensureDir(dir);
      const target: string = `${dir}/${fileName}`;
      if (!this.fileExists(target)) {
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
    if (CoverFileStore.isPng(data)) {
      return await this.saveCoverBytesAsync(songId, data, 'cloud', row.cloudPath);
    }
    return await this.saveCoverFromData(songId, data, 'cloud', row.cloudPath);
  }

  removeCoverFile(path: string): void {
    if (path.length === 0 || !path.startsWith(`${this.coverDir}/`)) {
      return;
    }
    this.removeFile(path);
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
        this.removeFile(path);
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

  private async saveCoverBuffer(id: string, buffer: ArrayBuffer | undefined,
    sourceType: string, sourceDetail: string): Promise<string> {
    if (buffer === undefined || buffer.byteLength === 0) {
      Logger.warn('Cache', 'empty cover data');
      return '';
    }
    const hash: string = CoverFileStore.hashBytes(buffer);
    const path: string = `${this.coverDir}/${CoverFileStore.COVER_FILE_PREFIX}${hash}.png`;
    if (this.fileExists(path)) {
      this.coverMetadataStore.setSource(id, sourceType, sourceDetail);
      this.coverMetadataStore.clearMissed(id);
      return path;
    }
    const temp: string = `${path}.${id}.tmp`;
    try {
      const file = fileIo.openSync(temp,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      let written: number = 0;
      try {
        written = fileIo.writeSync(file.fd, buffer);
      } finally {
        fileIo.closeSync(file);
      }
      if (written <= 0) {
        this.removeFile(temp);
        return '';
      }
      if (this.fileExists(path)) {
        this.removeFile(temp);
      } else {
        try {
          fileIo.renameSync(temp, path);
        } catch (renameErr) {
          if (this.fileExists(path)) {
            this.removeFile(temp);
          } else {
            throw new Error((renameErr as BusinessError).message);
          }
        }
      }
    } catch (err) {
      Logger.warn('Cache', `save cover failed: ${(err as BusinessError).message}`);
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
    const hash: string = CoverFileStore.hashBytes(buffer);
    const path: string = `${this.coverDir}/${CoverFileStore.COVER_FILE_PREFIX}${hash}.png`;
    if (await this.fileExistsAsync(path)) {
      this.coverMetadataStore.setSource(id, sourceType, sourceDetail);
      this.coverMetadataStore.clearMissed(id);
      return path;
    }
    const temp: string = `${path}.${id}.tmp`;
    try {
      if (await this.fileExistsAsync(temp)) {
        this.removeFile(temp);
      }
      if (!(await this.writeFileBytesAsync(temp, buffer))) {
        this.removeFile(temp);
        return '';
      }
      if (await this.fileExistsAsync(path)) {
        this.removeFile(temp);
      } else {
        try {
          await fileIo.rename(temp, path);
        } catch (renameErr) {
          if (await this.fileExistsAsync(path)) {
            this.removeFile(temp);
          } else {
            this.removeFile(temp);
            return '';
          }
        }
      }
    } catch (err) {
      Logger.warn('Cache', `save cover bytes failed: ${(err as BusinessError).message}`);
      this.removeFile(temp);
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
      packer = await image.createImagePacker();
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

  private static isPng(data: ArrayBuffer): boolean {
    if (data.byteLength < 8) {
      return false;
    }
    const bytes: Uint8Array = new Uint8Array(data, 0, 8);
    return bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4E && bytes[3] === 0x47 &&
      bytes[4] === 0x0D && bytes[5] === 0x0A && bytes[6] === 0x1A && bytes[7] === 0x0A;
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

  private fileExists(path: string): boolean {
    if (path.length === 0) {
      return false;
    }
    try {
      return fileIo.accessSync(path);
    } catch (err) {
      return false;
    }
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
    try {
      file = fileIo.openSync(path,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      return fileIo.writeSync(file.fd, data) > 0;
    } catch (err) {
      Logger.warn('Cache', `write file bytes failed: ${(err as BusinessError).message}`);
      this.removeFile(path);
      return false;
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

  private async writeFileBytesAsync(path: string, data: ArrayBuffer): Promise<boolean> {
    let file: fileIo.File | undefined = undefined;
    try {
      file = await fileIo.open(path,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      return await fileIo.write(file.fd, data) > 0;
    } catch (err) {
      Logger.warn('Cache', `write file bytes async failed: ${(err as BusinessError).message}`);
      this.removeFile(path);
      return false;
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

  private removeFile(path: string): void {
    if (path.length === 0) {
      return;
    }
    try {
      if (fileIo.accessSync(path)) {
        fileIo.unlinkSync(path);
      }
    } catch (err) {
      Logger.warn('Cache', `remove file failed: ${(err as BusinessError).message}`);
    }
  }

  private ensureDir(path: string): void {
    try {
      if (!fileIo.accessSync(path)) {
        fileIo.mkdirSync(path, true);
      }
    } catch (err) {
      Logger.error('Cache', `mkdir failed: ${(err as BusinessError).message}`);
    }
  }
}
