import { image } from '@kit.ImageKit';

export interface CoverAccess {
  loadCover(path: string, size?: number): Promise<image.PixelMap | undefined>;
  getCachedCover(path: string, preferredSize?: number): image.PixelMap | undefined;
  loadDefaultArtwork(): Promise<image.PixelMap | undefined>;
}

let coverAccess: CoverAccess | undefined = undefined;

export function setCoverAccess(access: CoverAccess): void {
  coverAccess = access;
}

export function getCoverAccess(): CoverAccess | undefined {
  return coverAccess;
}
