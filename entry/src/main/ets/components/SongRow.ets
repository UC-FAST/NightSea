import { Theme } from '../common/Theme';
import { FavoritePopAnimator } from '../common/FavoritePop';
import { I18n } from '../common/I18n';
import { Icon, iconFontWeight, iconSymbol } from '../common/Icons';
import { CoverArt } from './CoverArt';
import { MediaRow } from './MediaRow';
import { PlayingBadge } from './PlayingBadge';
import { CloudStateBadge } from './CloudStateBadge';
import { DownloadingOverlay } from './DownloadingOverlay';
import { CoverDownloadRing } from './CoverDownloadRing';
import { CloudSyncBadgeState } from '../model/CloudSyncBadgeState';
import { songPlayingBadgeVisible, songSubtitle, songTextHighlighted } from '../common/MediaText';
import {
  favoriteActionA11yLabel, longPressCustomActions, selectionStateText, songA11yLabel
} from '../common/MediaA11y';
import { ROW_COVER_TRAILING_GAP } from '../common/LayoutConstants';
import { COVER_PROGRESS_RING_STROKE } from '../common/library/LibraryConstants';

const ACTION_ICON_SIZE: number = 22;
const ACTION_ICON_WEIGHT: FontWeight = iconFontWeight(Theme.ICON_STROKE_THIN);
const MORE_ICON_SYMBOL: Resource = iconSymbol('more');
const SELECT_LEADING_GAP: number = 8;
const MORE_ACTION_GAP: number = 4;
/** 更多按钮右侧内边距：比左侧间距更小，使操作组整体靠右。 */
const MORE_ACTION_RIGHT_INSET: number = 4;

@ComponentV2
export struct SongRow {
  @Param title: string = '';
  @Param artist: string = '';
  @Param album: string = '';
  /** 仅文件名命中时的副标题兜底（文件名）；空串沿用歌手 - 专辑。 */
  @Param subtitleOverride: string = '';
  /** 已归一化的搜索词：非空时高亮标题/副标题中的命中片段。 */
  @Param highlightQuery: string = '';
  @Param coverPath: string = '';
  @Param coverVersion: number = 0;
  /** 非空时用图标替代封面，用于远端文件夹等无封面行。 */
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
  /** 非空时为整行暴露读屏自定义动作（长按更多操作）。 */
  @Param longPressActionLabel: string = '';

  @Event onTap: () => void = () => {
  };
  @Event onLongPress: () => void = () => {
  };
  @Event onFavorite: () => void = () => {
  };
  @Event onMore: () => void = () => {
  };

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
    return songTextHighlighted(this.isCurrent, this.selectable, this.highlighted);
  }

  private subtitle(): string {
    return this.subtitleOverride.length > 0 ? this.subtitleOverride : songSubtitle(this.artist, this.album);
  }

  private accessibilityLabel(): string {
    return songA11yLabel(this.title, this.subtitle(), this.cloudState, this.remoteOnly);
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

  private isUploadRing(): boolean {
    return !this.hasNasDownloadOverlay() && this.hasUploadOverlay();
  }

  /** 上传环使用外圈 3vp（同迷你播放器）；下载/导入保持原内缩参数。 */
  private coverRingSize(): number {
    return this.isUploadRing()
      ? Theme.ROW_COVER + COVER_PROGRESS_RING_STROKE * 2
      : Theme.ROW_COVER;
  }

  private coverRingStrokeWidth(): number {
    return this.isUploadRing() ? COVER_PROGRESS_RING_STROKE : 2;
  }

  @Builder
  Leading() {
    if (this.leadingIcon.length > 0) {
      Row() {
        Icon({
          name: this.leadingIcon,
          iconSize: 22,
          color: Theme.TEXT_2,
          strokeWidth: Theme.ICON_STROKE_THIN
        })
      }
      .width(Theme.ROW_COVER)
      .height(Theme.ROW_COVER)
      .justifyContent(FlexAlign.Center)
      .borderRadius(Theme.ROW_COVER / 2)
      .backgroundColor(Theme.WHITE_08)
      .margin({ right: ROW_COVER_TRAILING_GAP })
      .accessibilityLevel('no')
    } else {
      // badge 均由 position 定位；居中可避免覆盖层子节点超框时整层偏移。
      Stack({ alignContent: Alignment.Center }) {
        CoverArt({
          path: this.coverPath,
          dimension: Theme.ROW_COVER,
          radius: Theme.ROW_COVER / 2,
          version: this.coverVersion,
          revealAnimation: false,
          deferLoad: true
        })
          .hitTestBehavior(HitTestMode.None)
          .accessibilityLevel('no')

        if (this.hasCoverProgressOverlay()) {
          CoverDownloadRing({
            coverDimension: Theme.ROW_COVER,
            coverRadius: Theme.ROW_COVER / 2,
            progress: this.coverOverlayProgress(),
            queued: this.coverOverlayQueued(),
            importing: this.coverOverlayImporting(),
            completed: this.coverOverlayCompleted(),
            ringSize: this.coverRingSize(),
            ringStrokeWidth: this.coverRingStrokeWidth(),
            queuedIconName: this.coverOverlayQueuedIcon()
          })
            .transition(TransitionEffect.asymmetric(
              TransitionEffect.OPACITY.animation({ duration: 200, curve: Theme.EASE }),
              TransitionEffect.OPACITY.animation({ duration: 160, curve: Theme.EASE })
            ))
        } else if (this.downloading || this.uploading) {
          DownloadingOverlay({
            coverDimension: Theme.ROW_COVER,
            coverRadius: Theme.ROW_COVER / 2,
            spinnerSize: 28
          })
        }

        PlayingBadge({
          visible: songPlayingBadgeVisible(this.isCurrent, this.selectable),
          playing: this.playing,
          badgeSize: Theme.BADGE_SIZE_SMALL,
          iconSize: Theme.BADGE_ICON_SMALL,
          left: 0,
          top: Theme.ROW_COVER - Theme.BADGE_SIZE_SMALL
        })

        CloudStateBadge({
          state: this.cloudState,
          overrideIconName: this.remoteOnly
            ? (this.hasActiveNasDownload() ? 'download' : 'externaldrive-3')
            : '',
          overrideAccessibilityText: this.remoteOnly && this.hasActiveNasDownload()
            ? I18n.t('nas_downloading') : '',
          badgeSize: Theme.BADGE_SIZE_SMALL,
          iconSize: Theme.BADGE_ICON_SMALL,
          left: Theme.ROW_COVER - Theme.BADGE_SIZE_SMALL,
          top: Theme.ROW_COVER - Theme.BADGE_SIZE_SMALL
        })
      }
      .width(Theme.ROW_COVER)
      .height(Theme.ROW_COVER)
      .margin({ right: ROW_COVER_TRAILING_GAP })
    }
  }

  @Builder
  Trailing() {
    if (this.selectable) {
      Stack() {
        Checkbox({ name: 'song-select' })
          .select(this.selected)
          .selectedColor(Theme.ACCENT)
          .unselectedColor(Theme.TEXT_3)
          .shape(CheckBoxShape.CIRCLE)
          .width(Theme.CHECK_SIZE)
          .height(Theme.CHECK_SIZE)
          .hitTestBehavior(HitTestMode.None)
          // 勾选框只做视觉，选中状态由整行朗读与点击处理。
          .accessibilityLevel('no')
      }
      .width(Theme.HIT_SIZE_LARGE)
      .height(Theme.HIT_SIZE_LARGE)
      .alignContent(Alignment.Center)
      .margin({ left: SELECT_LEADING_GAP })
    } else if (this.showActions) {
      if (this.showFavorite) {
        Button({ type: ButtonType.Normal, stateEffect: false }) {
          // 直接使用 SymbolGlyph：每行少一个自定义组件，快速滚动时降低行创建开销。
          SymbolGlyph(iconSymbol(this.isFavorite ? 'heart-fill' : 'heart'))
            .fontSize(`${ACTION_ICON_SIZE}vp`)
            .fontWeight(ACTION_ICON_WEIGHT)
            .fontColor([this.isFavorite ? Theme.ACCENT : Theme.TEXT_2])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
            .width(ACTION_ICON_SIZE)
            .height(ACTION_ICON_SIZE)
            .accessibilityLevel('no')
            .scale({ x: this.favoriteScale, y: this.favoriteScale })
        }
        .width(Theme.HIT_SIZE)
        .height('100%')
        .padding(0)
        .backgroundColor(Color.Transparent)
        .borderRadius(Theme.R_FULL)
        .accessibilityText(favoriteActionA11yLabel(this.isFavorite))
        .accessibilityLevel('yes')
        .onClick(() => {
          this.playFavoritePop();
          this.onFavorite();
        })
      }

      Button({ type: ButtonType.Normal, stateEffect: false }) {
        SymbolGlyph(MORE_ICON_SYMBOL)
          .fontSize(`${ACTION_ICON_SIZE}vp`)
          .fontWeight(ACTION_ICON_WEIGHT)
          .fontColor([Theme.TEXT_2])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
          .width(ACTION_ICON_SIZE)
          .height(ACTION_ICON_SIZE)
          .accessibilityLevel('no')
      }
      .width(Theme.HIT_SIZE)
      .height('100%')
      .padding(0)
      .backgroundColor(Color.Transparent)
      .borderRadius(Theme.R_FULL)
      .margin({ left: MORE_ACTION_GAP, right: MORE_ACTION_RIGHT_INSET })
      .accessibilityText(I18n.t('more_actions_a11y'))
      .accessibilityLevel('yes')
      .onClick(() => {
        this.onMore();
      })
    }
  }

  build() {
    MediaRow({
      title: I18n.displaySongTitle(this.title),
      subtitle: this.subtitle(),
      highlight: this.highlightCurrent(),
      highlightQuery: this.highlightQuery,
      accessibilityLabelOverride: this.accessibilityLabel(),
      accessibilityStateText: selectionStateText(this.selectable, this.selected),
      customActions: longPressCustomActions(this.longPressActionLabel, () => {
        this.onLongPress();
      }),
      onTap: () => {
        this.onTap();
      },
      onLongPress: () => {
        this.onLongPress();
      },
      leading: (): void => {
        this.Leading()
      },
      trailing: (): void => {
        this.Trailing()
      }
    })
  }
}
