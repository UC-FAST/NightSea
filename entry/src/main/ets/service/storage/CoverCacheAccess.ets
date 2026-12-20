import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { CoverAccess } from '../../common/CoverAccess';
import { Song } from '../../model/Song';
import { CoverFileRow } from '../../model/CoverFileRow';
import { CoverSource } from './CoverMetadataStore';
import { CloudCoverFile } from './CoverFileStore';

/**
 * 封面文件、未命中标记与来源元数据；内存 PixelMap 缓存部分复用 CoverAccess。
 * 由 LibraryStorageService 暴露的领域访问对象实现。
 */
export interface CoverCacheAccess extends CoverAccess {
  markCoverMissed(id: string): void;
  clearCoverMissed(id: string): void;
  isCoverMissed(id: string): boolean;
  /** 远端在线条目的临时封面：不写入本地封面来源索引。 */
  saveNasCover(id: string, pixelMap: image.PixelMap): Promise<string>;
  saveCoverFromData(id: string, data: ArrayBuffer, sourceType?: string,
    sourceDetail?: string): Promise<string>;
  resolveCoverPath(song: Song): string;
  cloudCoverPath(songKey: string): string;
  prepareCloudCoverFile(context: common.UIAbilityContext,
    song: Song): Promise<CloudCoverFile | undefined>;
  restoreCloudCoverFile(context: common.UIAbilityContext, songId: string,
    row: CoverFileRow): Promise<string>;
  removeCoverFile(path: string): void;
  extractEmbeddedCover(filePath: string, id: string): Promise<string>;
  getCoverCacheSize(): number;
  clearCovers(): number;
  getCoverSource(id: string): CoverSource;
  setCoverSource(id: string, sourceType: string, sourceDetail: string): void;
  flushCoverSources(): void;
}
