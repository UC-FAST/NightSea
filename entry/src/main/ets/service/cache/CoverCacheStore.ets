import { image } from '@kit.ImageKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { taskpool } from '@kit.ArkTS';
import { Logger } from '../../common/Logger';
import { fileIo } from '@kit.CoreFileKit';
import { isCompletePngFile } from '../../common/CoverPng';
import { CoverCacheHit } from '../../common/CoverAccess';
import { DefaultCoverService } from '../DefaultCoverService';
import { decodeCoverTask } from './CoverDecodeTask';
import {
  CoverDecodeCandidate, CoverDecodeQueue, CoverOwnerLedger, CoverRequestOwners
} from './CoverDecodeQueue';

const FULL_COVER_DECODE_SIZE: number = 1024;
const COVER_THUMB_MAX_SIZE: number = 256;
const COVER_THUMB_MAX_COUNT: number = 512;
const COVER_THUMB_MAX_BYTES: number = 48 * 1024 * 1024;
const COVER_LARGE_MAX_COUNT: number = 64;
const COVER_LARGE_MAX_BYTES: number = 128 * 1024 * 1024;
const MAX_CONCURRENT_COVER_DECODES: number = 4;
const COVER_PRIORITY_BACKGROUND: number = 0;
const COVER_PRIORITY_VISIBLE: number = 2;
const COVER_REQUEST_QUEUED: number = 0;
const COVER_REQUEST_ACTIVE: number = 1;

/** 单个封面内存池：Map 插入顺序即 LRU 顺序，命中时移到末尾。 */
class CoverCachePool {
  private entries: Map<string, image.PixelMap> = new Map<string, image.PixelMap>();
  private byteSizes: Map<string, number> = new Map<string, number>();
  private totalBytes: number = 0;
  private countLimit: number = 0;
  private byteLimit: number = 0;

  constructor(countLimit: number, byteLimit: number) {
    this.countLimit = countLimit;
    this.byteLimit = byteLimit;
  }

  count(): number {
    return this.entries.size;
  }

  bytes(): number {
    return this.totalBytes;
  }

  maxCount(): number {
    return this.countLimit;
  }

  maxBytes(): number {
    return this.byteLimit;
  }

  peek(key: string): image.PixelMap | undefined {
    return this.entries.get(key);
  }

  get(key: string): image.PixelMap | undefined {
    const value: image.PixelMap | undefined = this.entries.get(key);
    if (value === undefined) {
      return undefined;
    }
    this.entries.delete(key);
    this.entries.set(key, value);
    return value;
  }

  put(key: string, pixelMap: image.PixelMap, bytes: number): void {
    this.delete(key);
    this.entries.set(key, pixelMap);
    this.byteSizes.set(key, bytes);
    this.totalBytes += bytes;
  }

  delete(key: string): void {
    const bytes: number | undefined = this.byteSizes.get(key);
    if (bytes !== undefined) {
      this.totalBytes = Math.max(0, this.totalBytes - bytes);
      this.byteSizes.delete(key);
    }
    this.entries.delete(key);
  }

  oldestKey(): string {
    // Map 迭代顺序即插入顺序：只取第一个 key，避免淘汰时遍历整个池。
    for (const key of this.entries.keys()) {
      return key;
    }
    return '';
  }

  clear(): void {
    this.entries.clear();
    this.byteSizes.clear();
    this.totalBytes = 0;
  }
}

/** 一条封面解码请求：owner 计数、取消状态与队列字段。 */
class CoverDecodeRequest extends CoverDecodeCandidate {
  path: string = '';
  size: number = 0;
  cancellable: boolean = true;
  state: number = COVER_REQUEST_QUEUED;
  owners: CoverRequestOwners = new CoverRequestOwners();
  resolve: (value: image.PixelMap | undefined) => void = () => {
  };
}

/** 封面 PixelMap 内存缓存：按 path@size 去重，限制并发解码与总字节数。 */
export class CoverCacheStore {
  private thumbPool: CoverCachePool =
    new CoverCachePool(COVER_THUMB_MAX_COUNT, COVER_THUMB_MAX_BYTES);
  private largePool: CoverCachePool =
    new CoverCachePool(COVER_LARGE_MAX_COUNT, COVER_LARGE_MAX_BYTES);
  private coverLoads: Map<string, Promise<image.PixelMap | undefined>> =
    new Map<string, Promise<image.PixelMap | undefined>>();
  private coverPendingRequests: Map<string, CoverDecodeRequest> =
    new Map<string, CoverDecodeRequest>();
  private coverDecodeQueue: CoverDecodeQueue<CoverDecodeRequest> =
    new CoverDecodeQueue<CoverDecodeRequest>();
  private coverOwnerLedger: CoverOwnerLedger = new CoverOwnerLedger();
  private coverRequestSeq: number = 0;
  private coverDecodeActive: number = 0;
  /** TaskPool 基础设施异常后本会话禁用，避免每次解码都抛异常刷日志。 */
  private taskPoolDecodeDisabled: boolean = false;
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
    const hit: CoverCacheHit | undefined = this.getCachedCoverHit(path, preferredSize);
    return hit !== undefined ? hit.pixelMap : undefined;
  }

  /**
   * 读取缓存命中结果：优先精确尺寸；否则返回同路径最大尺寸版本及其 size。
   * CoverArt 用 size 判断是否需要继续做精确尺寸升级。
   */
  getCachedCoverHit(path: string, preferredSize: number = 0): CoverCacheHit | undefined {
    if (path.length === 0) {
      return undefined;
    }
    const targetSize: number = preferredSize > 0 ? preferredSize : FULL_COVER_DECODE_SIZE;
    const exactKey: string = this.coverCacheKey(path, targetSize);
    const exact: image.PixelMap | undefined = this.getCachedExact(exactKey);
    if (exact !== undefined) {
      const hit: CoverCacheHit = new CoverCacheHit();
      hit.pixelMap = exact;
      hit.size = targetSize;
      return hit;
    }
    let bestSize: number = -1;
    let bestKey: string = '';
    const keys: Set<string> | undefined = this.coverCacheKeysByPath.get(path);
    if (keys !== undefined) {
      keys.forEach((key: string) => {
        const size: number = this.coverKeySize(path, key);
        if (size <= bestSize) {
          return;
        }
        const value: image.PixelMap | undefined = this.peekCached(key);
        if (value === undefined) {
          return;
        }
        bestSize = size;
        bestKey = key;
      });
    }
    if (bestKey.length === 0) {
      return undefined;
    }
    const value: image.PixelMap | undefined = this.getCachedExact(bestKey);
    if (value === undefined) {
      return undefined;
    }
    const hit: CoverCacheHit = new CoverCacheHit();
    hit.pixelMap = value;
    hit.size = bestSize;
    return hit;
  }

  /** 读取封面。size > 0 时按缩略图解码；0 表示原图上限。 */
  async loadCover(path: string, size: number = 0): Promise<image.PixelMap | undefined> {
    if (path.length === 0) {
      return undefined;
    }
    const decodeSize: number = size > 0 ? size : FULL_COVER_DECODE_SIZE;
    const key: string = this.coverCacheKey(path, decodeSize);
    const cached: image.PixelMap | undefined = this.getCachedExact(key);
    if (cached !== undefined) {
      return cached;
    }
    const pending: CoverDecodeRequest | undefined = this.coverPendingRequests.get(key);
    if (pending !== undefined) {
      // Background / AudioMetadataWriter 等调用方不能被列表行的 release 取消。
      pending.cancellable = false;
      const promise: Promise<image.PixelMap | undefined> | undefined = this.coverLoads.get(key);
      if (promise !== undefined) {
        return promise;
      }
      this.coverPendingRequests.delete(key);
      this.coverDecodeQueue.remove(key);
    }
    return this.enqueueCoverRequest(path, decodeSize, COVER_PRIORITY_BACKGROUND, false, -1);
  }

  /**
   * 列表可见行使用的可取消请求。
   * 同一 path@size 被多个 owner 共享；全部 owner 释放后才取消。
   */
  async acquireCover(path: string, size: number, owner: number,
    priority: number = COVER_PRIORITY_VISIBLE): Promise<image.PixelMap | undefined> {
    if (path.length === 0) {
      return undefined;
    }
    const decodeSize: number = size > 0 ? size : FULL_COVER_DECODE_SIZE;
    const key: string = this.coverCacheKey(path, decodeSize);
    const cached: image.PixelMap | undefined = this.getCachedExact(key);
    if (cached !== undefined) {
      return cached;
    }
    const pending: CoverDecodeRequest | undefined = this.coverPendingRequests.get(key);
    if (pending !== undefined) {
      if (pending.owners.add(owner)) {
        this.coverOwnerLedger.add(owner, key);
      }
      if (pending.cancelled) {
        pending.cancelled = false;
      }
      const promise: Promise<image.PixelMap | undefined> | undefined = this.coverLoads.get(key);
      if (promise !== undefined) {
        return promise;
      }
      this.coverPendingRequests.delete(key);
      this.coverDecodeQueue.remove(key);
    }
    return this.enqueueCoverRequest(path, decodeSize, priority, true, owner);
  }

  /** 释放一个组件实例持有的全部封面请求。 */
  releaseCover(owner: number): void {
    const keys: string[] = this.coverOwnerLedger.take(owner);
    for (let i = 0; i < keys.length; i++) {
      const key: string = keys[i];
      const request: CoverDecodeRequest | undefined = this.coverPendingRequests.get(key);
      if (request === undefined) {
        continue;
      }
      if (!request.owners.remove(owner)) {
        continue;
      }
      if (request.owners.count() === 0 && request.cancellable) {
        this.cancelCoverRequest(request);
      }
    }
  }

  peekDefaultArtwork(): image.PixelMap | undefined {
    return this.defaultArtwork;
  }

  async loadDefaultArtwork(): Promise<image.PixelMap | undefined> {
    if (this.defaultArtwork !== undefined) {
      return this.defaultArtwork;
    }
    this.defaultArtwork = await DefaultCoverService.getInstance().loadPixelMap();
    return this.defaultArtwork;
  }

  clearMemory(): void {
    this.thumbPool.clear();
    this.largePool.clear();
    this.coverCacheKeysByPath.clear();
    this.coverCachePathByKey.clear();
  }

  private coverCacheKey(path: string, size: number): string {
    return size > 0 ? `${path}@${size}` : path;
  }

  private coverKeySize(path: string, key: string): number {
    if (key.length <= path.length + 1) {
      return 0;
    }
    const parsed: number = Number(key.substring(path.length + 1));
    return Number.isNaN(parsed) ? 0 : parsed;
  }

  private getCachedExact(key: string): image.PixelMap | undefined {
    const thumb: image.PixelMap | undefined = this.thumbPool.get(key);
    if (thumb !== undefined) {
      return thumb;
    }
    return this.largePool.get(key);
  }

  private peekCached(key: string): image.PixelMap | undefined {
    const thumb: image.PixelMap | undefined = this.thumbPool.peek(key);
    if (thumb !== undefined) {
      return thumb;
    }
    return this.largePool.peek(key);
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
    this.thumbPool.delete(key);
    this.largePool.delete(key);
  }

  private putCoverCacheEntry(key: string, path: string, size: number,
    pixelMap: image.PixelMap): void {
    this.dropCoverCacheEntry(key);
    const bytes: number = pixelMap.getPixelBytesNumber();
    const pool: CoverCachePool =
      size <= COVER_THUMB_MAX_SIZE ? this.thumbPool : this.largePool;
    pool.put(key, pixelMap, bytes);
    this.trackCoverCacheKey(key, path);
    this.trimCoverCache(pool);
  }

  private trimCoverCache(pool: CoverCachePool): void {
    while (pool.count() > pool.maxCount() || pool.bytes() > pool.maxBytes()) {
      const oldestKey: string = pool.oldestKey();
      if (oldestKey.length === 0) {
        return;
      }
      this.dropCoverCacheEntry(oldestKey);
    }
  }

  private enqueueCoverRequest(path: string, decodeSize: number, priority: number,
    cancellable: boolean, owner: number): Promise<image.PixelMap | undefined> {
    const key: string = this.coverCacheKey(path, decodeSize);
    let resolveFn: (value: image.PixelMap | undefined) => void = () => {
    };
    const promise: Promise<image.PixelMap | undefined> =
      new Promise<image.PixelMap | undefined>((resolve: (value: image.PixelMap | undefined) => void) => {
        resolveFn = resolve;
      });
    const request: CoverDecodeRequest = new CoverDecodeRequest();
    request.key = key;
    request.path = path;
    request.size = decodeSize;
    request.priority = priority;
    request.seq = ++this.coverRequestSeq;
    request.cancellable = cancellable;
    request.state = COVER_REQUEST_QUEUED;
    request.cancelled = false;
    request.resolve = resolveFn;
    if (owner >= 0) {
      request.owners.add(owner);
      this.coverOwnerLedger.add(owner, key);
    }
    this.coverPendingRequests.set(key, request);
    this.coverLoads.set(key, promise);
    this.coverDecodeQueue.enqueue(request);
    this.pumpCoverDecodeQueue();
    return promise;
  }

  private pumpCoverDecodeQueue(): void {
    while (this.coverDecodeActive < MAX_CONCURRENT_COVER_DECODES &&
      this.coverDecodeQueue.size() > 0) {
      const request: CoverDecodeRequest | undefined = this.coverDecodeQueue.takeNext();
      if (request === undefined) {
        return;
      }
      if (request.cancelled) {
        continue;
      }
      request.state = COVER_REQUEST_ACTIVE;
      this.coverDecodeActive++;
      this.decodeCover(request)
        .then((pixelMap: image.PixelMap | undefined) => {
          request.resolve(pixelMap);
        })
        .catch((err: BusinessError) => {
          Logger.warn('Cache', `cover decode failed: ${err.message}`);
          request.resolve(undefined);
        })
        .finally(() => {
          this.coverDecodeActive = Math.max(0, this.coverDecodeActive - 1);
          this.pumpCoverDecodeQueue();
        });
    }
  }

  private cancelCoverRequest(request: CoverDecodeRequest): void {
    request.cancelled = true;
    if (request.state !== COVER_REQUEST_QUEUED) {
      // 已进入 TaskPool 的请求无法中断；结果仍写缓存，只是不再有 UI 消费者。
      return;
    }
    this.coverDecodeQueue.remove(request.key);
    if (this.coverPendingRequests.get(request.key) === request) {
      this.coverPendingRequests.delete(request.key);
      this.coverLoads.delete(request.key);
    }
    request.resolve(undefined);
    this.releaseRequestOwners(request);
  }

  private releaseRequestOwners(request: CoverDecodeRequest): void {
    request.owners.forEach((owner: number) => {
      this.coverOwnerLedger.remove(owner, request.key);
    });
    request.owners.clear();
  }

  private async decodeCover(request: CoverDecodeRequest): Promise<image.PixelMap | undefined> {
    try {
      const pixelMap: image.PixelMap | undefined =
        await this.createCoverPixelMap(request.path, request.size);
      if (pixelMap === undefined) {
        this.removeFile(request.path);
        return undefined;
      }
      if (request.path.toLowerCase().endsWith('.png')) {
        this.validatedCoverPaths.add(request.path);
      }
      this.putCoverCacheEntry(request.key, request.path, request.size, pixelMap);
      return pixelMap;
    } catch (err) {
      Logger.warn('Cache', `load cover failed: ${(err as BusinessError).message}`);
      this.removeFile(request.path);
      return undefined;
    } finally {
      if (this.coverPendingRequests.get(request.key) === request) {
        this.coverPendingRequests.delete(request.key);
        this.coverLoads.delete(request.key);
      }
      this.releaseRequestOwners(request);
    }
  }

  /** 封面在 TaskPool 解码后转移 PixelMap 回主线程；解码失败或基础设施异常时回退本地。 */
  private async createCoverPixelMap(path: string, decodeSize: number): Promise<image.PixelMap | undefined> {
    if (!this.taskPoolDecodeDisabled) {
      const validatePng: boolean = path.toLowerCase().endsWith('.png') &&
        !this.validatedCoverPaths.has(path);
      try {
        const output: image.PixelMap | undefined =
          await taskpool.execute<[string, number, boolean], image.PixelMap | undefined>(
            decodeCoverTask, path, decodeSize, validatePng);
        if (output !== undefined && output !== null) {
          return output;
        }
        if (validatePng && !isCompletePngFile(path)) {
          // worker 已拒绝且主线程确认不完整：直接按损坏文件处理，避免本地解码器宽容解出半张图。
          Logger.warn('Cover', `incomplete cover file removed: ${path}`);
          return undefined;
        }
      } catch (err) {
        this.taskPoolDecodeDisabled = true;
        Logger.warn('Cache', `taskpool cover decode failed: ${(err as BusinessError).message}`);
      }
    }
    if (path.toLowerCase().endsWith('.png') && !this.validatedCoverPaths.has(path)) {
      if (!isCompletePngFile(path)) {
        Logger.warn('Cover', `incomplete cover file removed: ${path}`);
        return undefined;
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
