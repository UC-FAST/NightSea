import { Theme } from '../common/Theme';
import { FavoritePopAnimator } from '../common/FavoritePop';
import { I18n } from '../common/I18n';
import { Icon } from '../common/Icons';
import { CoverArt } from './CoverArt';
import { SelectOverlay } from './SelectOverlay';
import { PlayingBadge } from './PlayingBadge';
import { CloudStateBadge } from './CloudStateBadge';
import { DownloadingOverlay } from './DownloadingOverlay';
import { CoverDownloadRing } from './CoverDownloadRing';
import { CloudSyncBadgeState } from '../model/CloudSyncBadgeState';
import { songSubtitle, songTextHighlighted, songPlayingBadgeVisible } from '../common/MediaText';
import { SearchHighlightSegment, searchHighlightSegments } from '../common/SearchHighlight';
import {
  favoriteActionA11yLabel, longPressCustomActions, selectionStateText, songA11yLabel
} from '../common/MediaA11y';
import {
  CARD_SUBTITLE_GAP, CARD_SUBTITLE_LINE_HEIGHT, CARD_SUBTITLE_ROW_MIN_HEIGHT, CARD_TITLE_GAP
} from '../common/LayoutConstants';

const ACTION_SIZE: number = CARD_SUBTITLE_ROW_MIN_HEIGHT;
const OVERLAY_MARGIN: number = 8;
const FAVORITE_ACTION_GAP: number = 4;

@ComponentV2
export struct SongCard {
  @Param title: string = '';
  @Param artist: string = '';
  @Param album: string = '';
  /** 仅文件名命中时的副标题兜底（文件名）；空串沿用歌手 - 专辑。 */
  @Param subtitleOverride: string = '';
  /** 已归一化的搜索词：非空时高亮标题/副标题中的命中片段。 */
  @Param highlightQuery: string = '';
  @Param coverPath: string = '';
  @Param coverVersion: number = 0;
  @Param coverSize: number = 160;
  /** 非空时用图标替代封面，用于远端文件夹等无封面卡片。 */
  @Param leadingIcon: string = '';
  @Param isCurrent: boolean = false;
  @Param playing: boolean = false;
  @Param highlighted: boolean = false;
  @Param selectable: boolean = false;
  @Param selected: boolean = false;
  @Param isFavorite: boolean = false;
  @Param showActions: boolean = false;
  @Param showFavorite: boolean = true;
  @Param cloudState: number = CloudSyncBadgeState.HIDDEN;
  /** NAS 在线歌曲：封面右下角显示外接盘来源徽标。 */
  @Param remoteOnly: boolean = false;
  @Param downloading: boolean = false;
  /** 正在上传到云端：封面显示遮罩 + loading（与云端下载一致）。 */
  @Param uploading: boolean = false;
  /** NAS 当前歌曲下载进度 0..1；-1 表示非当前下载项。 */
  @Param nasDownloadProgress: number = -1;
  /** NAS 下载队列中的等待状态。 */
  @Param nasDownloadQueued: boolean = false;
  /** NAS 下载完成、正在导入本地曲库。 */
  @Param nasDownloadImporting: boolean = false;
  /** NAS 下载与导入刚完成，短暂显示满环 + check。 */
  @Param nasDownloadCompleted: boolean = false;
  /** NAS 上传当前歌曲进度 0..1；-1 表示非当前上传项。 */
  @Param nasUploadProgress: number = -1;
  /** NAS 上传排队等待状态。 */
  @Param nasUploadQueued: boolean = false;
  /** NAS 上传刚完成，短暂显示满环 + check。 */
  @Param nasUploadCompleted: boolean = false;

  @Event onTap: () => void = () => {
  };
  @Event onLongPress: () => void = () => {
  };
  @Event onFavorite: () => void = () => {
  };
  @Event onMore: () => void = () => {
  };

  @Local private pressed: boolean = false;
  @Local private longPressed: boolean = false;
  @Local private favoriteScale: number = 1;
  private favoritePop: FavoritePopAnimator = new FavoritePopAnimator();

  aboutToDisappear(): void {
    this.favoritePop.cancel();
  }

  private playFavoritePop(): void {
    this.favoritePop.play(this.getUIContext(), (scale: number) => {
      this.favoriteScale = scale;
    });
  }

  private highlightCurrent(): boolean {
    return songPlayingBadgeVisible(this.isCurrent, this.selectable);
  }

  private isTextHighlighted(): boolean {
    return songTextHighlighted(this.isCurrent, this.selectable, this.highlighted);
  }

  private subtitle(): string {
    return this.subtitleOverride.length > 0 ? this.subtitleOverride : songSubtitle(this.artist, this.album);
  }

  private titleSegments(): SearchHighlightSegment[] {
    return searchHighlightSegments(I18n.displaySongTitle(this.title), this.highlightQuery);
  }

  private subtitleSegments(): SearchHighlightSegment[] {
    return searchHighlightSegments(this.subtitle(), this.highlightQuery);
  }

  /** 所有网格歌曲卡片保留统一副标题行最小高度，使普通/管理/无收藏卡片与集合网格行高一致。 */
  private subtitleMinHeight(): number {
    return CARD_SUBTITLE_ROW_MIN_HEIGHT;
  }

  private accessibilityLabel(): string {
    return songA11yLabel(this.title, this.subtitle(), this.cloudState, this.remoteOnly);
  }

  @Builder
  MoreButton() {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Icon({ name: 'more-grid', iconSize: Theme.BADGE_ICON_CARD, color: Theme.TEXT_1, strokeWidth: Theme.ICON_STROKE_THIN })
    }
    .width(Theme.BADGE_SIZE_CARD)
    .height(Theme.BADGE_SIZE_CARD)
    .padding(0)
    .borderRadius(Theme.BADGE_SIZE_CARD / 2)
    .backgroundColor(Theme.MASK_52)
    .margin(OVERLAY_MARGIN)
    .accessibilityText(I18n.t('more_actions_a11y'))
    .onClick(() => {
      this.onMore();
    })
  }

  @Builder
  FavoriteButton() {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Icon({
        name: this.isFavorite ? 'heart-fill' : 'heart',
        iconSize: Theme.ACTION_ICON,
        color: this.isFavorite ? Theme.ACCENT : Theme.TEXT_2,
        strokeWidth: Theme.ICON_STROKE_THIN
      })
        .scale({ x: this.favoriteScale, y: this.favoriteScale })
    }
    .width(ACTION_SIZE)
    .height(ACTION_SIZE)
    .padding(0)
    .borderRadius(ACTION_SIZE / 2)
    .backgroundColor(Color.Transparent)
    .margin({ left: FAVORITE_ACTION_GAP })
    .accessibilityText(favoriteActionA11yLabel(this.isFavorite))
    .onClick(() => {
      this.playFavoritePop();
      this.onFavorite();
    })
  }

  private setPressed(pressed: boolean): void {
    this.getUIContext().animateTo({
      duration: Theme.D_PRESS,
      curve: Theme.EASE
    }, () => {
      this.pressed = pressed;
    });
  }

  /** 卡片封面为圆角方形：进度环内缩，避免圆形外圈与圆角轮廓割裂。 */
  private downloadRingSize(): number {
    return Math.max(40, this.coverSize - 16);
  }

  private hasNasDownloadOverlay(): boolean {
    return this.nasDownloadProgress >= 0 || this.nasDownloadImporting ||
      this.nasDownloadQueued || this.nasDownloadCompleted;
  }

  private hasActiveNasDownload(): boolean {
    return this.nasDownloadProgress >= 0 || this.nasDownloadQueued || this.nasDownloadImporting;
  }

  private nasOverlayProgress(): number {
    return this.nasDownloadImporting || this.nasDownloadCompleted ? 1 : this.nasDownloadProgress;
  }

  private nasOverlayQueued(): boolean {
    return this.nasDownloadQueued && !this.nasDownloadImporting && !this.nasDownloadCompleted &&
      this.nasDownloadProgress < 0;
  }

  private nasOverlayCompleted(): boolean {
    return this.nasDownloadCompleted && !this.nasDownloadImporting && !this.nasDownloadQueued &&
      this.nasDownloadProgress < 0;
  }

  private hasUploadOverlay(): boolean {
    return this.nasUploadProgress >= 0 || this.nasUploadQueued || this.nasUploadCompleted;
  }

  private hasCoverProgressOverlay(): boolean {
    return this.hasNasDownloadOverlay() || this.hasUploadOverlay();
  }

  private coverOverlayProgress(): number {
    if (this.hasNasDownloadOverlay()) {
      return this.nasOverlayProgress();
    }
    return this.nasUploadCompleted ? 1 : this.nasUploadProgress;
  }

  private coverOverlayQueued(): boolean {
    if (this.hasNasDownloadOverlay()) {
      return this.nasOverlayQueued();
    }
    return this.nasUploadQueued && !this.nasUploadCompleted && this.nasUploadProgress < 0;
  }

  private coverOverlayImporting(): boolean {
    return this.hasNasDownloadOverlay() ? this.nasDownloadImporting : false;
  }

  private coverOverlayCompleted(): boolean {
    if (this.hasNasDownloadOverlay()) {
      return this.nasOverlayCompleted();
    }
    return this.nasUploadCompleted && !this.nasUploadQueued && this.nasUploadProgress < 0;
  }

  private coverOverlayQueuedIcon(): string {
    return this.hasNasDownloadOverlay() ? 'download' : 'upload';
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.TopEnd }) {
        if (this.leadingIcon.length > 0) {
          Row() {
            Icon({
              name: this.leadingIcon,
              iconSize: 40,
              color: Theme.TEXT_2,
              strokeWidth: Theme.ICON_STROKE_THIN
            })
          }
          .width(this.coverSize)
          .height(this.coverSize)
          .justifyContent(FlexAlign.Center)
          .borderRadius(Theme.R_CARD)
          .backgroundColor(Theme.WHITE_08)
          .accessibilityLevel('no')
        } else {
          CoverArt({
            path: this.coverPath,
            dimension: this.coverSize,
            radius: Theme.R_CARD,
            version: this.coverVersion,
            revealAnimation: false,
            deferLoad: true
          })
            .hitTestBehavior(HitTestMode.None)
            .accessibilityLevel('no')
        }

        if (this.hasCoverProgressOverlay()) {
          CoverDownloadRing({
            coverDimension: this.coverSize,
            coverRadius: Theme.R_CARD,
            progress: this.coverOverlayProgress(),
            queued: this.coverOverlayQueued(),
            importing: this.coverOverlayImporting(),
            completed: this.coverOverlayCompleted(),
            ringSize: this.downloadRingSize(),
            ringStrokeWidth: 4,
            ringTrackColor: Theme.WHITE_08,
            queuedIconName: this.coverOverlayQueuedIcon()
          })
            .transition(TransitionEffect.asymmetric(
              TransitionEffect.OPACITY.animation({ duration: 200, curve: Theme.EASE }),
              TransitionEffect.OPACITY.animation({ duration: 160, curve: Theme.EASE })
            ))
        } else if (this.downloading || this.uploading) {
          DownloadingOverlay({
            coverDimension: this.coverSize,
            coverRadius: Theme.R_CARD,
            spinnerSize: Theme.SPINNER_SIZE_LARGE
          })
        }

        if (this.selectable) {
          SelectOverlay({
            selected: this.selected,
            overlaySize: Theme.BADGE_SIZE_CARD
          })
        } else if (this.showActions) {
          this.MoreButton()
        }

        PlayingBadge({
          visible: this.highlightCurrent(),
          playing: this.playing,
          badgeSize: Theme.BADGE_SIZE_CARD,
          iconSize: Theme.BADGE_ICON_CARD,
          left: OVERLAY_MARGIN,
          top: this.coverSize - Theme.BADGE_SIZE_CARD - OVERLAY_MARGIN
        })

        CloudStateBadge({
          state: this.cloudState,
          overrideIconName: this.remoteOnly
            ? (this.hasActiveNasDownload() ? 'download' : 'externaldrive-3')
            : '',
          overrideAccessibilityText: this.remoteOnly && this.hasActiveNasDownload()
            ? I18n.t('nas_downloading') : '',
          badgeSize: Theme.BADGE_SIZE_CARD,
          iconSize: Theme.BADGE_ICON_CARD,
          left: this.coverSize - Theme.BADGE_SIZE_CARD - OVERLAY_MARGIN,
          top: this.coverSize - Theme.BADGE_SIZE_CARD - OVERLAY_MARGIN
        })
      }
      .width(this.coverSize)
      .height(this.coverSize)

      Row() {
        if (this.titleSegments().length > 0) {
          Text() {
            ForEach(this.titleSegments(), (segment: SearchHighlightSegment, index: number) => {
              if (segment.highlighted) {
                Span(segment.text)
                  .fontColor(Theme.SEARCH_HIT)
                  .fontWeight(FontWeight.Medium)
              } else {
                Span(segment.text)
              }
            }, (segment: SearchHighlightSegment, index: number) =>
              `${index}-${segment.highlighted ? 1 : 0}-${segment.text}`)
          }
          .layoutWeight(1)
          .fontSize(Theme.F_LIST_TITLE)
          .fontWeight(this.isTextHighlighted() ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.isTextHighlighted() ? Theme.ACCENT : Theme.TEXT_1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .accessibilityLevel('no')
        } else {
          Text(I18n.displaySongTitle(this.title))
            .layoutWeight(1)
            .fontSize(Theme.F_LIST_TITLE)
            .fontWeight(this.isTextHighlighted() ? FontWeight.Medium : FontWeight.Regular)
            .fontColor(this.isTextHighlighted() ? Theme.ACCENT : Theme.TEXT_1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .accessibilityLevel('no')
        }
      }
      .width('100%')
      .margin({ top: CARD_TITLE_GAP })

      Row() {
        if (this.subtitleSegments().length > 0) {
          Text() {
            ForEach(this.subtitleSegments(), (segment: SearchHighlightSegment, index: number) => {
              if (segment.highlighted) {
                Span(segment.text)
                  .fontColor(Theme.SEARCH_HIT)
                  .fontWeight(FontWeight.Medium)
              } else {
                Span(segment.text)
              }
            }, (segment: SearchHighlightSegment, index: number) =>
              `${index}-${segment.highlighted ? 1 : 0}-${segment.text}`)
          }
          .layoutWeight(1)
          .fontSize(Theme.F_SECONDARY)
          .fontColor(this.isTextHighlighted() ? Theme.ACCENT : Theme.TEXT_3)
          .lineHeight(CARD_SUBTITLE_LINE_HEIGHT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .accessibilityLevel('no')
        } else {
          Text(this.subtitle())
            .layoutWeight(1)
            .fontSize(Theme.F_SECONDARY)
            .fontColor(this.isTextHighlighted() ? Theme.ACCENT : Theme.TEXT_3)
            .lineHeight(CARD_SUBTITLE_LINE_HEIGHT)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .accessibilityLevel('no')
        }

        if (this.showFavorite && this.showActions && !this.selectable) {
          this.FavoriteButton()
        }
      }
      .width('100%')
      .constraintSize({ minHeight: this.subtitleMinHeight() })
      .alignItems(VerticalAlign.Center)
      .margin({ top: CARD_SUBTITLE_GAP })
    }
    .width(this.coverSize)
    .alignItems(HorizontalAlign.Start)
    .scale({ x: this.pressed ? Theme.PRESS_ROW : 1, y: this.pressed ? Theme.PRESS_ROW : 1 })
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.longPressed = false;
        this.setPressed(true);
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.setPressed(false);
      }
    })
    .onClick(() => {
      if (this.longPressed) {
        this.longPressed = false;
        return;
      }
      this.onTap();
    })
    .gesture(LongPressGesture({ repeat: false, duration: Theme.LONG_PRESS_MS })
      .onAction(() => {
        this.longPressed = true;
        this.setPressed(false);
        this.onLongPress();
      }))
    .accessibilityText(this.accessibilityLabel())
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityLevel('yes')
    .accessibilityStateDescription(selectionStateText(this.selectable, this.selected))
    .accessibilityCustomActions(longPressCustomActions(I18n.t('more_actions_a11y'), () => {
      this.onLongPress();
    }))
  }
}
