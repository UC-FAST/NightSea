import { UIContext } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { CoverCacheHit, getCoverAccess } from './CoverAccess';
import { quantizeCoverDecodeSize } from './CoverSizes';
import { Logger } from './Logger';

/** 将指定解码档位（物理像素）的封面预解码进内存缓存，供跟手切歌预览同步命中。 */
export function preloadCoverForDisplay(path: string, decodeSizePx: number): void {
  if (path.length === 0 || !Number.isFinite(decodeSizePx) || decodeSizePx <= 0) {
    return;
  }
  const access = getCoverAccess();
  if (access === undefined) {
    return;
  }
  const hit: CoverCacheHit | undefined = access.getCachedCoverHit(path, decodeSizePx);
  if (hit !== undefined && hit.pixelMap !== undefined && hit.size >= decodeSizePx) {
    return;
  }
  access.loadCover(path, decodeSizePx).catch((err: BusinessError): void => {
    Logger.warn('Cover', `preload cover failed: ${err.message}`);
  });
}

/** 按与 CoverArt.targetSize 相同的规则（vp2px → 向上取整 → 档位量化）预加载封面。 */
export function preloadCoverForVp(path: string, decodeSizeVp: number, uiContext: UIContext): void {
  if (path.length === 0 || !Number.isFinite(decodeSizeVp) || decodeSizeVp <= 0) {
    return;
  }
  const decodeSizePx: number = quantizeCoverDecodeSize(Math.ceil(uiContext.vp2px(decodeSizeVp)));
  preloadCoverForDisplay(path, decodeSizePx);
}
