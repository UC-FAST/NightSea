import { UIContext } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { CoverCacheHit, getCoverAccess } from './CoverAccess';
import { quantizeCoverDecodeSize } from './CoverSizes';
import { Logger } from './Logger';

/** 与 CoverCacheStore 可见封面请求一致的最高排队优先级。 */
const PRELOAD_PRIORITY_VISIBLE: number = 2;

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

/**
 * 拖动中紧急预取（可见优先级）：用无 owner 的 acquireCover 把同一 path@size 的排队请求升级到最高优先级，
 * 避免后台预取被列表/详情请求饿死；owner 传 -1 不进入取消账本。
 */
export function preloadCoverForDisplayUrgent(path: string, decodeSizePx: number): void {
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
  access.acquireCover(path, decodeSizePx, -1, PRELOAD_PRIORITY_VISIBLE).catch((err: BusinessError): void => {
    Logger.warn('Cover', `urgent preload cover failed: ${err.message}`);
  });
}

/** 按与 CoverArt.targetSize 相同的规则（vp2px → 向上取整 → 档位量化）预加载封面。 */
export function preloadCoverForVp(path: string, decodeSizeVp: number, uiContext: UIContext,
  urgent: boolean = false): void {
  if (path.length === 0 || !Number.isFinite(decodeSizeVp) || decodeSizeVp <= 0) {
    return;
  }
  const decodeSizePx: number = quantizeCoverDecodeSize(Math.ceil(uiContext.vp2px(decodeSizeVp)));
  if (urgent) {
    preloadCoverForDisplayUrgent(path, decodeSizePx);
  } else {
    preloadCoverForDisplay(path, decodeSizePx);
  }
}
