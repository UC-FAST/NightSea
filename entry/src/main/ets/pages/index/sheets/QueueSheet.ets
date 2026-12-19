import { LengthMetrics } from '@kit.ArkUI';
import { I18n } from '../../../common/I18n';
import { showConfirmDialog } from '../../../common/Dialog';
import { Theme } from '../../../common/Theme';
import { Icon } from '../../../common/Icons';
import { VisualLevel } from '../../../common/VisualLevel';
import { Song } from '../../../model/Song';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { ArrayDataSource } from '../../../common/ArrayDataSource';
import { SheetHeader } from '../../../components/SheetHeader';
import { SongActionRow } from '../../../components/SongActionRow';
import { EmptyStateView } from '../../../components/EmptyStateView';
import {
  SHEET_HEADER_BOTTOM_GAP_LARGE, SHEET_SIDE_PADDING, SHEET_TOP_PADDING, SURFACE_FADE_LENGTH
} from '../../../common/LayoutConstants';
import { SHEET_INITIAL_SCROLL_DELAY_MS } from '../../../common/Timing';
import { QUEUE_ITEM_GAP, QUEUE_LIST_MIN_HEIGHT } from '../../../common/library/LibraryConstants';

/** 悬浮半透明页头模糊参数，与设置主页/NAS 面板一致。 */
const QUEUE_HEADER_BLUR_FALLBACK_FRACTION: number = 0.12;
const QUEUE_HEADER_BLUR_MIN_FRACTION: number = 0.02;
const QUEUE_HEADER_BLUR_MAX_FRACTION: number = 0.9;
const QUEUE_HEADER_BLUR_MID_RATIO: number = 0.55;
const QUEUE_HEADER_BLUR_MID_DEGREE: number = 0.55;
/** 右下角悬浮圆形按钮尺寸、间距与距右/距下边距。 */
const QUEUE_FLOATING_ACTION_SIZE: number = 44;
const QUEUE_FLOATING_ACTION_GAP: number = 12;
const QUEUE_FLOATING_ACTION_INSET: number = 20;
/** 列表末尾留白：按钮高度 + 底部边距 + 按钮上方额外间距，保证末项可滚到按钮上方。 */
const QUEUE_FLOATING_ACTION_CLEARANCE: number =
  QUEUE_FLOATING_ACTION_SIZE + QUEUE_FLOATING_ACTION_INSET + 12;

@ComponentV2
export struct QueueSheet {
  @Require @Param vm: PlayerViewModel;
  @Param currentSongId: string = '';
  @Param listHeight: number = QUEUE_LIST_MIN_HEIGHT;
  @Param languageVersion: number = 0;
  @Event onClose: () => void = () => {};
  @Event onClear: () => void = () => {};
  @Event onSaveToPlaylist: () => void = () => {};
  @Event onPlay: (songId: string) => void = () => {};
  @Event onRemove: (song: Song) => void = () => {};
  @Local private queueCountValue: number = 0;
  @Local private headerHeightVp: number = 0;
  private source: ArrayDataSource<Song> = new ArrayDataSource<Song>();
  private listScroller: Scroller = new Scroller();
  private didInitialScroll: boolean = false;
  private initialScrollTimer: number = -1;

  aboutToAppear(): void {
    this.onQueueVersionChanged();
  }

  aboutToDisappear(): void {
    if (this.initialScrollTimer >= 0) {
      clearTimeout(this.initialScrollTimer);
      this.initialScrollTimer = -1;
    }
  }

  @Monitor('vm.queueIds', 'vm.onlineQueueVersion', 'vm.libraryVersion', 'vm.blockedIds', 'vm.cloudBadge',
    'vm.cloudAudioDownloadingIds', 'vm.cloudSourceFilterAvailable')
  onQueueVersionChanged(mon?: IMonitor): void {
    const songs: Song[] = this.vm.currentQueueSongs();
    this.queueCountValue = songs.length;
    this.source.setItemsIfChanged(songs);
  }

  /** 空态与计数读取镜像值，同时建立队列版本依赖。 */
  private queueCount(): number {
    this.vm.queueIds;
    this.vm.onlineQueueVersion;
    return this.queueCountValue;
  }

  private headerOverlayHeight(): number {
    if (this.headerHeightVp > 0) {
      return this.headerHeightVp;
    }
    return SHEET_TOP_PADDING + Theme.HIT_SIZE + SHEET_HEADER_BOTTOM_GAP_LARGE;
  }

  private viewportHeight(): number {
    return this.headerOverlayHeight() + this.listHeight;
  }

  private headerBlurFraction(): number {
    const viewport: number = this.viewportHeight();
    if (viewport <= 0) {
      return QUEUE_HEADER_BLUR_FALLBACK_FRACTION;
    }
    const raw: number = this.headerOverlayHeight() / viewport;
    return Math.min(QUEUE_HEADER_BLUR_MAX_FRACTION, Math.max(QUEUE_HEADER_BLUR_MIN_FRACTION, raw));
  }

  private headerBlurOptions(): LinearGradientBlurOptions {
    const end: number = this.headerBlurFraction();
    const top: FractionStop = [1, 0];
    const mid: FractionStop = [QUEUE_HEADER_BLUR_MID_DEGREE, end * QUEUE_HEADER_BLUR_MID_RATIO];
    const stop: FractionStop = [0, end];
    const tail: FractionStop = [0, 1];
    return {
      fractionStops: [top, mid, stop, tail],
      direction: GradientDirection.Bottom
    };
  }

  private scrollToCurrentOnOpen(): void {
    if (this.didInitialScroll || this.currentSongId.length === 0) {
      return;
    }
    const songs: Song[] = this.vm.currentQueueSongs();
    let index: number = -1;
    for (let i = 0; i < songs.length; i++) {
      if (songs[i].id === this.currentSongId) {
        index = i;
        break;
      }
    }
    if (index < 0) {
      return;
    }
    this.didInitialScroll = true;
    this.initialScrollTimer = setTimeout(() => {
      this.initialScrollTimer = -1;
      try {
        this.listScroller.scrollToIndex(index, false, ScrollAlign.CENTER);
      } catch (err) { // silent-ok: 首帧定位失败时保持列表默认位置
      }
    }, SHEET_INITIAL_SCROLL_DELAY_MS);
  }

  @Builder
  SaveAction() {
    Button({ type: ButtonType.Circle, stateEffect: true }) {
      Icon({
        name: 'add-songlist',
        iconSize: Theme.ICON_SIZE_SMALL,
        color: Theme.ON_ACCENT
      })
    }
    .width(QUEUE_FLOATING_ACTION_SIZE)
    .height(QUEUE_FLOATING_ACTION_SIZE)
    .padding(0)
    .backgroundColor(Theme.ACCENT)
    .accessibilityLevel('yes')
    .accessibilityText(I18n.t('save_to_playlist'))
    .onClick(() => {
      this.onSaveToPlaylist();
    })
  }

  /** 清空队列前二次确认，避免垃圾桶单击直接清空。 */
  private confirmClearQueue(): void {
    showConfirmDialog(this.getUIContext(), {
      title: I18n.t('clear_queue'),
      message: I18n.t('clear_queue_confirm_message'),
      confirmLabel: I18n.t('clear_queue_confirm_action'),
      cancelLabel: I18n.t('cancel'),
      onConfirm: () => {
        this.onClear();
      }
    });
  }

  @Builder
  ClearAction() {
    Button({ type: ButtonType.Circle, stateEffect: true }) {
      Icon({
        name: 'trash',
        iconSize: Theme.ICON_SIZE_SMALL,
        color: Theme.ON_ACCENT
      })
    }
    .width(QUEUE_FLOATING_ACTION_SIZE)
    .height(QUEUE_FLOATING_ACTION_SIZE)
    .padding(0)
    .backgroundColor(Theme.DANGER)
    .accessibilityLevel('yes')
    .accessibilityText(I18n.t('clear_queue'))
    .onClick(() => {
      this.confirmClearQueue();
    })
  }

  @Builder
  FloatingActionsLayer() {
    Row({ space: QUEUE_FLOATING_ACTION_GAP }) {
      if (!this.vm.isOnlinePlayback() && this.queueCount() > 0) {
        this.SaveAction()
      }
      this.ClearAction()
    }
    .position({ right: QUEUE_FLOATING_ACTION_INSET, bottom: QUEUE_FLOATING_ACTION_INSET })
    .zIndex(3)
  }

  @Builder
  QueueContent() {
    if (this.queueCount() === 0) {
      Column() {
        EmptyStateView({
          iconName: 'music',
          title: I18n.t('queue_empty'),
          compact: true,
          fill: true
        })
      }
      .width('100%')
      .height('100%')
      .padding({ top: this.headerOverlayHeight() })
    } else {
      List({ space: QUEUE_ITEM_GAP, scroller: this.listScroller }) {
        LazyForEach(this.source, (song: Song) => {
          ListItem() {
            SongActionRow({
              title: song.title,
              artist: song.artist,
              album: song.album,
              coverPath: song.coverPath,
              coverVersion: this.vm.coverVersion,
              isCurrent: song.id === this.currentSongId,
              playing: this.vm.isPlaying,
              actionAccessibility: I18n.t('remove_from_queue'),
              onTap: () => {
                if (song.id === this.currentSongId) {
                  this.vm.toggle();
                  return;
                }
                this.onPlay(song.id);
              },
              onAction: () => {
                this.onRemove(song);
              }
            })
          }
        }, (song: Song) => `${song.id}-${this.languageVersion}`)
      }
      .width('100%')
      .height('100%')
      .contentStartOffset(this.headerOverlayHeight())
      .contentEndOffset(QUEUE_FLOATING_ACTION_CLEARANCE)
      .onAppear(() => {
        this.scrollToCurrentOnOpen();
      })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .fadingEdge(true, { fadingEdgeLength: LengthMetrics.vp(SURFACE_FADE_LENGTH) })
    }
  }

  @Builder
  ContentLayer() {
    Column() {
      this.QueueContent()
    }
    .width('100%')
    .height('100%')
    .padding({ left: SHEET_SIDE_PADDING, right: SHEET_SIDE_PADDING })
    .linearGradientBlur(VisualLevel.glassBlur(), this.headerBlurOptions())
    .zIndex(0)
  }

  @Builder
  OverlayHeader() {
    Column() {
      SheetHeader({
        title: $r('app.string.play_queue_title'),
        subtitle: I18n.plural('queue_count', this.queueCount()),
        bottomGap: 0,
        actionColor: Theme.TEXT_1,
        onClose: () => {
          this.onClose();
        }
      })
    }
    .width('100%')
    .padding({
      left: SHEET_SIDE_PADDING,
      right: SHEET_SIDE_PADDING,
      top: SHEET_TOP_PADDING,
      bottom: SHEET_HEADER_BOTTOM_GAP_LARGE
    })
    .onAreaChange((oldValue: Area, newValue: Area) => {
      const measured: number = Number(newValue.height);
      if (measured > 0 && Math.abs(measured - this.headerHeightVp) > 0.5) {
        this.headerHeightVp = measured;
      }
    })
    .zIndex(2)
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      this.ContentLayer()
      this.OverlayHeader()
      this.FloatingActionsLayer()
    }
    .width('100%')
    .height(this.headerOverlayHeight() + this.listHeight)
  }
}
