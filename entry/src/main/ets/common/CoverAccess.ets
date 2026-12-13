import { image } from '@kit.ImageKit';

/** 内存缓存命中结果：pixelMap + 命中档位尺寸。 */
export class CoverCacheHit {
  pixelMap: image.PixelMap | undefined = undefined;
  size: number = 0;
}

export interface CoverAccess {
  loadCover(path: string, size?: number): Promise<image.PixelMap | undefined>;
  getCachedCover(path: string, preferredSize?: number): image.PixelMap | undefined;
  getCachedCoverHit(path: string, preferredSize?: number): CoverCacheHit | undefined;
  acquireCover(path: string, size: number, owner: number, priority?: number): Promise<image.PixelMap | undefined>;
  releaseCover(owner: number): void;
  loadDefaultArtwork(): Promise<image.PixelMap | undefined>;
}

let coverAccess: CoverAccess | undefined = undefined;

export function setCoverAccess(access: CoverAccess): void {
  coverAccess = access;
}

export function getCoverAccess(): CoverAccess | undefined {
  return coverAccess;
}
