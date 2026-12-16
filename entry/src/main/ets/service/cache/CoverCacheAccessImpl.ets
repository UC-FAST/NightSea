import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { CoverAccess, CoverCacheHit } from '../../common/CoverAccess';
import { CoverFileRow } from '../../model/CoverFileRow';
import { Song } from '../../model/Song';
import { CoverCacheAccess } from './CoverCacheAccess';
import { CoverCacheStore } from './CoverCacheStore';
import { CloudCoverFile, CoverFileStore } from './CoverFileStore';
import { CoverMetadataStore, CoverSource } from './CoverMetadataStore';

/** 封面内存缓存、文件与来源元数据访问实现。 */
export class CoverCacheAccessImpl implements CoverCacheAccess {
  private coverCacheStore: CoverCacheStore;
  private coverFileStore: CoverFileStore;
  private coverMetadataStore: CoverMetadataStore;

  constructor(coverCacheStore: CoverCacheStore, coverFileStore: CoverFileStore,
    coverMetadataStore: CoverMetadataStore) {
    this.coverCacheStore = coverCacheStore;
    this.coverFileStore = coverFileStore;
    this.coverMetadataStore = coverMetadataStore;
  }

  // ---------------- CoverAccess（内存 PixelMap 缓存） ----------------

  getCachedCover(path: string, preferredSize: number = 0): image.PixelMap | undefined {
    return this.coverCacheStore.getCachedCover(path, preferredSize);
  }

  getCachedCoverHit(path: string, preferredSize: number = 0): CoverCacheHit | undefined {
    return this.coverCacheStore.getCachedCoverHit(path, preferredSize);
  }

  async acquireCover(path: string, size: number, owner: number,
    priority: number = 2): Promise<image.PixelMap | undefined> {
    return this.coverCacheStore.acquireCover(path, size, owner, priority);
  }

  releaseCover(owner: number): void {
    this.coverCacheStore.releaseCover(owner);
  }

  async loadCover(path: string, size: number = 0): Promise<image.PixelMap | undefined> {
    return this.coverCacheStore.loadCover(path, size);
  }

  async loadDefaultArtwork(): Promise<image.PixelMap | undefined> {
    return this.coverCacheStore.loadDefaultArtwork();
  }

  peekDefaultArtwork(): image.PixelMap | undefined {
    return this.coverCacheStore.peekDefaultArtwork();
  }

  // ---------------- 封面文件 / 来源 ----------------

  markCoverMissed(id: string): void {
    this.coverMetadataStore.markMissed(id);
  }

  clearCoverMissed(id: string): void {
    this.coverMetadataStore.clearMissed(id);
  }

  isCoverMissed(id: string): boolean {
    return this.coverMetadataStore.isMissed(id);
  }

  async saveOnlineCover(id: string, pixelMap: image.PixelMap): Promise<string> {
    return this.coverFileStore.saveTransientCover(id, pixelMap);
  }

  async saveCoverFromData(id: string, data: ArrayBuffer, sourceType: string = '',
    sourceDetail: string = ''): Promise<string> {
    return this.coverFileStore.saveCoverFromData(id, data, sourceType, sourceDetail);
  }

  resolveCoverPath(song: Song): string {
    return this.coverFileStore.resolveCoverPath(song);
  }

  cloudCoverPath(songKey: string): string {
    return this.coverFileStore.cloudCoverPath(songKey);
  }

  async prepareCloudCoverFile(context: common.UIAbilityContext,
    song: Song): Promise<CloudCoverFile | undefined> {
    return this.coverFileStore.prepareCloudCoverFile(context, song);
  }

  async restoreCloudCoverFile(context: common.UIAbilityContext, songId: string,
    row: CoverFileRow): Promise<string> {
    return this.coverFileStore.restoreCloudCoverFile(context, songId, row);
  }

  removeCoverFile(path: string): void {
    this.coverFileStore.removeCoverFile(path);
  }

  async extractEmbeddedCover(filePath: string, id: string): Promise<string> {
    return this.coverFileStore.extractEmbeddedCover(filePath, id);
  }

  getCoverCacheSize(): number {
    return this.coverFileStore.getCoverCacheSize();
  }

  clearCovers(): number {
    return this.coverFileStore.clearCovers();
  }

  getCoverSource(id: string): CoverSource {
    return this.coverMetadataStore.getSource(id);
  }

  setCoverSource(id: string, sourceType: string, sourceDetail: string): void {
    this.coverMetadataStore.setSource(id, sourceType, sourceDetail);
  }

  flushCoverSources(): void {
    this.coverMetadataStore.flushSources();
  }
}
