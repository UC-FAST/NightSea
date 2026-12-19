import { common } from '@kit.AbilityKit';
import { unifiedDataChannel } from '@kit.ArkData';
import { fileUri } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { CoverArt } from '../../../components/CoverArt';
import { CoverCacheHit, getCoverAccess } from '../../../common/CoverAccess';
import { fileExists } from '../../../common/FileUtil';
import { Logger } from '../../../common/Logger';
import { DefaultCoverService } from '../../../service/DefaultCoverService';

@ComponentV2
export struct RootOverlayView {
  @Param pageIndex: number = 0;
  @Param morphActive: boolean = false;
  @Param openProgress: number = -1;
  @Param returnProgress: number = -1;
  @Param hasCurrent: boolean = false;
  @Param playerCoverSize: number = 0;
  @Param miniCoverSize: number = 0;
  @Param coverPath: string = '';
  @Param coverDimension: number = 0;
  @Param coverDecodeDimension: number = 0;
  @Param coverRadius: number = 0;
  @Param coverScale: number = 1;
  @Param coverX: number = 0;
  @Param coverY: number = 0;
  @Param coverHiddenOnCompactLyrics: boolean = false;
  /** 封面版本：云端/联网封面落盘后驱动共享封面重建。 */
  @Param coverVersion: number = 0;
  /** 播放页稳定态启用共享封面切歌推拉；其它转场/歌词页关闭。 */
  @Param slideOnPathChange: boolean = false;
  @Param slideDirection: number = 1;
  @Param foregroundSyncSeq: number = 0;
  @Event onCoverClick: () => void = () => {
  };

  /** 播放页点封面进歌词页，歌词页点封面回播放页。 */
  private coverAccessibilityLabel(): string {
    return this.pageIndex === 2 ? I18n.t('open_player_a11y') : I18n.t('open_lyrics_a11y');
  }

  /** 仅播放页稳定态允许长按封面拖拽；英雄/滑动转场与歌词页禁用。 */
  private coverDragEnabled(): boolean {
    return this.pageIndex === 1 && !this.morphActive &&
      this.openProgress < 0 && this.returnProgress < 0;
  }

  private coverDragFilePath(): string {
    if (this.coverPath.length > 0 && fileExists(this.coverPath)) {
      return this.coverPath;
    }
    const context: common.Context | undefined =
      this.getUIContext().getHostContext() as common.Context | undefined;
    if (context === undefined) {
      return '';
    }
    const defaultPath: string = DefaultCoverService.defaultPngPath(context);
    return fileExists(defaultPath) ? defaultPath : '';
  }

  private coverDragPreview(): image.PixelMap | undefined {
    const access = getCoverAccess();
    if (access === undefined) {
      return undefined;
    }
    if (this.coverPath.length > 0) {
      const hit: CoverCacheHit | undefined = access.getCachedCoverHit(this.coverPath, 0);
      if (hit !== undefined && hit.pixelMap !== undefined) {
        return hit.pixelMap;
      }
    }
    return access.peekDefaultArtwork();
  }

  private buildCoverDragData(): unifiedDataChannel.UnifiedData | undefined {
    const path: string = this.coverDragFilePath();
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

  private startCoverDrag(event: DragEvent): DragItemInfo {
    const data: unifiedDataChannel.UnifiedData | undefined = this.buildCoverDragData();
    if (data !== undefined) {
      try {
        event.setData(data);
        event.dragBehavior = DragBehavior.COPY;
      } catch (err) {
        Logger.warn('Player', `set cover drag data failed: ${(err as BusinessError).message}`);
      }
    }
    const preview: image.PixelMap | undefined = this.coverDragPreview();
    const info: DragItemInfo = {};
    if (preview !== undefined) {
      info.pixelMap = preview;
    }
    return info;
  }

  build() {
    Stack() {
      if (this.hasCurrent &&
        (this.playerCoverSize > 0 || (this.openProgress >= 0 && this.miniCoverSize > 0)) &&
        (this.pageIndex > 0 || this.returnProgress >= 0 || this.openProgress >= 0)) {
        Stack() {
          CoverArt({
            path: this.coverPath,
            dimension: this.coverDimension,
            decodeDimension: this.coverDecodeDimension,
            radius: 0,
            showBorder: false,
            contentScale: this.coverScale,
            contentScaleAnimMs: Theme.D_TRANSITION,
            fillParent: true,
            version: this.coverVersion,
            slideOnPathChange: this.slideOnPathChange,
            slideDirection: this.slideDirection,
            foregroundSyncSeq: this.foregroundSyncSeq
          })
        }
        .width(this.coverDimension)
        .height(this.coverDimension)
        .borderRadius(this.coverRadius)
        .border({
          width: Theme.HAIRLINE_WIDTH,
          color: Theme.STROKE,
          radius: this.coverRadius
        })
        .clip(true)
        .position({ x: this.coverX, y: this.coverY })
        .visibility(!this.coverHiddenOnCompactLyrics &&
          (this.pageIndex >= 1 || this.morphActive || this.openProgress >= 0 ||
          this.returnProgress >= 0) ? Visibility.Visible : Visibility.Hidden)
        .transition(TransitionEffect.IDENTITY)
        .hitTestBehavior(HitTestMode.Transparent)
        .draggable(this.coverDragEnabled())
        .onDragStart((event: DragEvent): DragItemInfo => this.startCoverDrag(event))
        .accessibilityText(this.coverAccessibilityLabel())
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityLevel('yes')
        .onClick(() => {
          this.onCoverClick();
        })
        .zIndex(2)
      }
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
    .zIndex(2)
  }
}
