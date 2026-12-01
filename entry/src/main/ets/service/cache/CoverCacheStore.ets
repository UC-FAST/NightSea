import { image } from '@kit.ImageKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { taskpool } from '@kit.ArkTS';
import { Logger } from '../../common/Logger';
import { fileIo } from '@kit.CoreFileKit';
import { isCompletePngFile } from '../../common/CoverPng';
import { DefaultCoverService } from '../DefaultCoverService';
import { decodeCoverTask } from './CoverDecodeTask';

/** 封面解码队列项：限制并发，避免切标签时同时解码过多封面。 */
class CoverDecodeRequest {
  key: string = '';
  path: string = '';
  size: number = 0;
  resolve: (value: image.PixelMap | undefined) => void = () => {
  };
}

/** 封面 PixelMap 内存缓存：按 path@size 去重，限制并发解码与总字节数。 */
export class CoverCacheStore {
  private static readonly COVER_CACHE_MAX: number = 256;
  private static readonly FULL_COVER_DECODE_SIZE: number = 1024;
  private static readonly COVER_CACHE_BYTE_LIMIT: number = 256 * 1024 * 1024;
  private static readonly MAX_CONCURRENT_COVER_DECODES: number = 4;

  private coverCache: Map<string, image.PixelMap> = new Map<string, image.PixelMap>();
  private coverLoads: Map<string, Promise<image.PixelMap | undefined>> =
    new Map<string, Promise<image.PixelMap | undefined>>();
  private coverDecodeQueue: CoverDecodeRequest[] = [];
  private coverDecodeActive: number = 0;
  /** TaskPool 基础设施异常后本会话禁用，避免每次解码都抛异常刷日志。 */
  private taskPoolDecodeDisabled: boolean = false;
  private coverCacheSizes: Map<string, number> = new Map<string, number>();
  private coverCacheBytes: number = 0;
  private coverCacheKeysByPath: Map<string, Set<string>> = new Map<string, Set<string>>();
  private coverCachePathByKey: Map<string, string> = new Map<string, string>();
  private defaultArtwork: image.PixelMap | undefined = undefined;
  /** 本会话已确认完整的封面文件，避免每次解码都读文件头尾。 */
  private validatedCoverPaths: Set<string> = new Set<string>();

  deleteByPath(path: string): void {
    this.validatedCoverPaths.delete(path);
    const keys: Set<string> | undefined = this.coverCacheKeysByPath.get(path);
    if (keys === undefined) {
      return;
    }
    const list: string[] = [];
    keys.forEach((key: string) => {
      list.push(key);
    });
    for (let i = 0; i < list.length; i++) {
      this.dropCoverCacheEntry(list[i]);
    }
  }

  /** 同步读取封面内存缓存，供布局切换时首帧直接显示。 */
  getCachedCover(path: string, preferredSize: number = 0): image.PixelMap | undefined {
    if (path.length === 0) {
      return undefined;
    }
    const targetSize: number = preferredSize > 0 ? preferredSize : CoverCacheStore.FULL_COVER_DECODE_SIZE;
    const exactKey: string = this.coverCacheKey(path, targetSize);
    let foundKey: string = '';
    let found: image.PixelMap | undefined = this.coverCache.get(exactKey);
    if (found !== undefined) {
      foundKey = exactKey;
    }
    if (found === undefined) {
      let bestSize: number = -1;
      const keys: Set<string> | undefined = this.coverCacheKeysByPath.get(path);
      if (keys !== undefined) {
        keys.forEach((key: string) => {
          const value: image.PixelMap | undefined = this.coverCache.get(key);
          if (value === undefined) {
            return;
          }
          let size: number = 0;
          if (key.length > path.length) {
            const parsed: number = Number(key.substring(path.length + 1));
            if (!Number.isNaN(parsed)) {
              size = parsed;
            }
          }
          if (size > bestSize) {
            bestSize = size;
            foundKey = key;
            found = value;
          }
        });
      }
    }
    if (found === undefined || foundKey.length === 0) {
      return undefined;
    }
    this.coverCache.delete(foundKey);
    this.coverCache.set(foundKey, found);
    return found;
  }

  /** 读取封面。size > 0 时按缩略图解码；0 表示原图上限。 */
  async loadCover(path: string, size: number = 0): Promise<image.PixelMap | undefined> {
    if (path.length === 0) {
      return undefined;
    }
    const decodeSize: number = size > 0 ? size : CoverCacheStore.FULL_COVER_DECODE_SIZE;
    const key: string = this.coverCacheKey(path, decodeSize);
    const cached: image.PixelMap | undefined = this.coverCache.get(key);
    if (cached !== undefined) {
      this.coverCache.delete(key);
      this.coverCache.set(key, cached);
      return cached;
    }
    const pending: Promise<image.PixelMap | undefined> | undefined = this.coverLoads.get(key);
    if (pending !== undefined) {
      return pending;
    }
    const task: Promise<image.PixelMap | undefined> =
      new Promise<image.PixelMap | undefined>((resolve: (value: image.PixelMap | undefined) => void) => {
        this.coverDecodeQueue.push({
          key: key,
          path: path,
          size: decodeSize,
          resolve: resolve
        });
        this.pumpCoverDecodeQueue();
      });
    this.coverLoads.set(key, task);
    return task;
  }

  async loadDefaultArtwork(): Promise<image.PixelMap | undefined> {
    if (this.defaultArtwork !== undefined) {
      return this.defaultArtwork;
    }
    this.defaultArtwork = await DefaultCoverService.getInstance().loadPixelMap();
    return this.defaultArtwork;
  }

  clearMemory(): void {
    this.coverCache.clear();
    this.coverCacheSizes.clear();
    this.coverCacheKeysByPath.clear();
    this.coverCachePathByKey.clear();
    this.coverCacheBytes = 0;
  }

  private coverCacheKey(path: string, size: number): string {
    return size > 0 ? `${path}@${size}` : path;
  }

  private trackCoverCacheKey(key: string, path: string): void {
    this.coverCachePathByKey.set(key, path);
    let keys: Set<string> | undefined = this.coverCacheKeysByPath.get(path);
    if (keys === undefined) {
      keys = new Set<string>();
      this.coverCacheKeysByPath.set(path, keys);
    }
    keys.add(key);
  }

  private dropCoverCacheEntry(key: string): void {
    const bytes: number | undefined = this.coverCacheSizes.get(key);
    if (bytes !== undefined) {
      this.coverCacheBytes = Math.max(0, this.coverCacheBytes - bytes);
      this.coverCacheSizes.delete(key);
    }
    const path: string | undefined = this.coverCachePathByKey.get(key);
    if (path !== undefined) {
      const keys: Set<string> | undefined = this.coverCacheKeysByPath.get(path);
      if (keys !== undefined) {
        keys.delete(key);
        if (keys.size === 0) {
          this.coverCacheKeysByPath.delete(path);
        }
      }
      this.coverCachePathByKey.delete(key);
    }
    this.coverCache.delete(key);
  }

  private trimCoverCache(): void {
    while (this.coverCache.size > CoverCacheStore.COVER_CACHE_MAX ||
      this.coverCacheBytes > CoverCacheStore.COVER_CACHE_BYTE_LIMIT) {
      let oldestKey: string = '';
      this.coverCache.forEach((value: image.PixelMap, key: string) => {
        if (oldestKey.length === 0) {
          oldestKey = key;
        }
      });
      if (oldestKey.length === 0) {
        return;
      }
      this.dropCoverCacheEntry(oldestKey);
    }
  }

  private pumpCoverDecodeQueue(): void {
    while (this.coverDecodeActive < CoverCacheStore.MAX_CONCURRENT_COVER_DECODES &&
      this.coverDecodeQueue.length > 0) {
      const request: CoverDecodeRequest | undefined = this.coverDecodeQueue.shift();
      if (request === undefined) {
        return;
      }
      this.coverDecodeActive++;
      this.decodeCover(request.path, request.key, request.size)
        .then((pixelMap: image.PixelMap | undefined) => {
          request.resolve(pixelMap);
        })
        .finally(() => {
          this.coverDecodeActive = Math.max(0, this.coverDecodeActive - 1);
          this.pumpCoverDecodeQueue();
        });
    }
  }

  private async decodeCover(path: string, key: string,
    decodeSize: number): Promise<image.PixelMap | undefined> {
    try {
      // 截断 PNG 可能被解码器宽容地解出上半部分，提前剔除避免显示半张封面。
      if (path.toLowerCase().endsWith('.png') && !this.validatedCoverPaths.has(path)) {
        if (!isCompletePngFile(path)) {
          Logger.warn('Cover', `incomplete cover file removed: ${path}`);
          this.removeFile(path);
          return undefined;
        }
        this.validatedCoverPaths.add(path);
      }
      const pixelMap: image.PixelMap | undefined = await this.createCoverPixelMap(path, decodeSize);
      if (pixelMap === undefined) {
        this.removeFile(path);
        return undefined;
      }
      this.coverCache.set(key, pixelMap);
      this.coverCacheSizes.set(key, pixelMap.getPixelBytesNumber());
      this.trackCoverCacheKey(key, path);
      this.coverCacheBytes += pixelMap.getPixelBytesNumber();
      this.trimCoverCache();
      return pixelMap;
    } catch (err) {
      Logger.warn('Cache', `load cover failed: ${(err as BusinessError).message}`);
      this.removeFile(path);
      return undefined;
    } finally {
      this.coverLoads.delete(key);
    }
  }

  /** 封面在 TaskPool 解码后转移 PixelMap 回主线程；解码失败或基础设施异常时回退本地。 */
  private async createCoverPixelMap(path: string, decodeSize: number): Promise<image.PixelMap | undefined> {
    if (!this.taskPoolDecodeDisabled) {
      try {
        const output: image.PixelMap | undefined =
          await taskpool.execute<[string, number], image.PixelMap | undefined>(
            decodeCoverTask, path, decodeSize);
        if (output !== undefined && output !== null) {
          return output;
        }
      } catch (err) {
        this.taskPoolDecodeDisabled = true;
        Logger.warn('Cache', `taskpool cover decode failed: ${(err as BusinessError).message}`);
      }
    }
    return await this.createCoverPixelMapLocal(path, decodeSize);
  }

  private async createCoverPixelMapLocal(path: string,
    decodeSize: number): Promise<image.PixelMap | undefined> {
    let source: image.ImageSource | undefined = undefined;
    try {
      source = image.createImageSource(path);
      const options: image.DecodingOptions = {
        desiredSize: { width: decodeSize, height: decodeSize }
      };
      return await source.createPixelMap(options);
    } finally {
      if (source !== undefined) {
        try {
          await source.release();
        } catch (err) { // silent-ok: 释放图像源失败不影响已解码结果
        }
      }
    }
  }

  private removeFile(path: string): void {
    if (path.length === 0) {
      return;
    }
    this.validatedCoverPaths.delete(path);
    try {
      if (fileIo.accessSync(path)) {
        fileIo.unlinkSync(path);
      }
    } catch (err) {
      Logger.warn('Cache', `remove file failed: ${(err as BusinessError).message}`);
    }
  }
}
