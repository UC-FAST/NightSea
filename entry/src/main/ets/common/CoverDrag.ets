import { common } from '@kit.AbilityKit';
import { UIContext } from '@kit.ArkUI';
import { unifiedDataChannel } from '@kit.ArkData';
import { fileUri } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { CoverCacheHit, getCoverAccess } from './CoverAccess';
import { fileExists } from './FileUtil';
import { Logger } from './Logger';
import { DefaultCoverService } from '../service/DefaultCoverService';

function coverDragFilePath(coverPath: string, uiContext: UIContext): string {
  if (coverPath.length > 0 && fileExists(coverPath)) {
    return coverPath;
  }
  const context: common.Context | undefined =
    uiContext.getHostContext() as common.Context | undefined;
  if (context === undefined) {
    return '';
  }
  const defaultPath: string = DefaultCoverService.defaultPngPath(context);
  return fileExists(defaultPath) ? defaultPath : '';
}

function coverDragPreview(coverPath: string): image.PixelMap | undefined {
  const access = getCoverAccess();
  if (access === undefined) {
    return undefined;
  }
  if (coverPath.length > 0) {
    const hit: CoverCacheHit | undefined = access.getCachedCoverHit(coverPath, 0);
    if (hit !== undefined && hit.pixelMap !== undefined) {
      return hit.pixelMap;
    }
  }
  return access.peekDefaultArtwork();
}

function buildCoverDragData(coverPath: string,
  uiContext: UIContext): unifiedDataChannel.UnifiedData | undefined {
  const path: string = coverDragFilePath(coverPath, uiContext);
  if (path.length === 0) {
    return undefined;
  }
  try {
    const uri: string = path.startsWith('file://') ? path : fileUri.getUriFromPath(path);
    const record: unifiedDataChannel.Image = new unifiedDataChannel.Image();
    record.imageUri = uri;
    record.uri = uri;
    record.uriAuthorizationPolicies = [unifiedDataChannel.UriPermission.READ];
    const data: unifiedDataChannel.UnifiedData = new unifiedDataChannel.UnifiedData(record);
    data.properties.shareOptions = unifiedDataChannel.ShareOptions.CROSS_APP;
    data.properties.uriAuthorizationPolicies = [unifiedDataChannel.UriPermission.READ];
    return data;
  } catch (err) {
    Logger.warn('Player', `build cover drag data failed: ${(err as BusinessError).message}`);
    return undefined;
  }
}

/** 构造封面拖拽数据与预览，供共享封面与播放页下半封面占位共用；调用方负责先复位切歌状态。 */
export function beginCoverShareDrag(event: DragEvent, coverPath: string, uiContext: UIContext): DragItemInfo {
  const data: unifiedDataChannel.UnifiedData | undefined = buildCoverDragData(coverPath, uiContext);
  if (data !== undefined) {
    try {
      event.setData(data);
      event.dragBehavior = DragBehavior.COPY;
    } catch (err) {
      Logger.warn('Player', `set cover drag data failed: ${(err as BusinessError).message}`);
    }
  }
  const preview: image.PixelMap | undefined = coverDragPreview(coverPath);
  const info: DragItemInfo = {};
  if (preview !== undefined) {
    info.pixelMap = preview;
  }
  return info;
}
