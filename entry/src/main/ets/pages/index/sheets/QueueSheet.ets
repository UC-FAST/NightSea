import { LengthMetrics } from '@kit.ArkUI';
import { I18n } from '../../../common/I18n';
import { showConfirmDialog } from '../../../common/Dialog';
import { Theme } from '../../../common/Theme';
import { VisualLevel } from '../../../common/VisualLevel';
import { Song } from '../../../model/Song';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { GripState, gripState } from '../../../viewmodel/GripState';
import { ArrayDataSource } from '../../../common/ArrayDataSource';
import { SheetHeader } from '../../../components/SheetHeader';
import { TapButton } from '../../../components/TapButton';
import { SongActionRow } from '../../../components/SongActionRow';
import { EmptyStateView } from '../../../components/EmptyStateView';
import {
  SHEET_HEADER_BOTTOM_GAP_LARGE, SHEET_SIDE_PADDING, SHEET_TOP_PADDING, SURFACE_FADE_LENGTH
} from '../../../common/LayoutConstants';
import { SHEET_INITIAL_SCROLL_DELAY_MS } from '../../../common/UiTiming';
import {
  INDEX_SLIDE_MS, INDEX_SLIDE_SETTLE_MS, QUEUE_ITEM_GAP, QUEUE_LIST_MIN_HEIGHT
} from '../../../common/library/LibraryConstants';

/** 悬浮半透明页头模糊参数，与设置主页/NAS 面板一致。 */
const QUEUE_HEADER_BLUR_FALLBACK_FRACTION: number = 0.12;
const QUEUE_HEADER_BLUR_MIN_FRACTION: number = 0.02;
const QUEUE_HEADER_BLUR_MAX_FRACTION: number = 0.9;
const QUEUE_HEADER_BLUR_MID_RATIO: number = 0.55;
const QUEUE_HEADER_BLUR_MID_DEGREE: number = 0.55;
/** 右下角悬浮按钮：48vp 热区包 40vp 视觉圆（四边各 4vp 内缩）与 20vp 图标。 */
const QUEUE_FLOATING_ACTION_SIZE: number = 48;
const QUEUE_FLOATING_ACTION_VISUAL_SIZE: number = 40;
const QUEUE_FLOATING_ACTION_ICON_SIZE: number = 20;
const QUEUE_FLOATING_ACTION_GAP: number = 12;
/** 热区距右 16vp（视觉圆距右 20vp，与列表内容对齐）、距底 60vp（视觉圆距底 64vp）。 */
const QUEUE_FLOATING_ACTION_SIDE_INSET: number = 16;
const QUEUE_FLOATING_ACTION_BOTTOM_INSET: number = 60;
/** 列表末尾留白：热区高度 + 底部边距 + 按钮上方额外间距，保证末项可滚到按钮上方。 */
const QUEUE_FLOATING_ACTION_CLEARANCE: number =
  QUEUE_FLOATING_ACTION_SIZE + QUEUE_FLOATING_ACTION_BOTTOM_INSET + 12;
/** 换侧时额外越界距离，保证双按钮整行完全滑出屏幕边缘。 */
const QUEUE_FLOATING_ACTION_SLIDE_GAP: number = 16;
const QUEUE_FLOATING_ACTION_SLIDE_DISTANCE: number =
  QUEUE_FLOATING_ACTION_SIZE * 2 + QUEUE_FLOATING_ACTION_GAP +
  QUEUE_FLOATING_ACTION_SIDE_INSET + QUEUE_FLOATING_ACTION_SLIDE_GAP;
const LEFT_QUEUE_ACTIONS_TRANSITION: TransitionEffect =
  TransitionEffect.translate({ x: -QUEUE_FLOATING_ACTION_SLIDE_DISTANCE })
    .combine(TransitionEffect.OPACITY)
    .animation({ duration: INDEX_SLIDE_MS, curve: Theme.EASE });
const RIGHT_QUEUE_ACTIONS_TRANSITION: TransitionEffect =
  TransitionEffect.translate({ x: QUEUE_FLOATING_ACTION_SLIDE_DISTANCE })
    .combine(TransitionEffect.OPACITY)
    .animation({ duration: INDEX_SLIDE_MS, curve: Theme.EASE });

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
  @Local private grip: GripState = gripState;
  @Local private actionsOnLeftSide: boolean = false;
  @Local private showLeftActions: boolean = false;
  @Local private showRightActions: boolean = false;
  @Local private actionsSwitching: boolean = false;
  private source: ArrayDataSource<Song> = new ArrayDataSource<Song>();
  private listScroller: Scroller = new Scroller();
  private didInitialScroll: boolean = false;
  private initialScrollTimer: number = -1;
  private actionsSwitchTimer: number = -1;
  private actionsSwitchToken: number = 0;

  aboutToAppear(): void {
    this.onQueueVersionChanged();
    const onLeft: boolean = this.grip.isLeft();
    this.actionsOnLeftSide = onLeft;
    this.showLeftActions = onLeft;
    this.showRightActions = !onLeft;
    this.actionsSwitching = false;
  }

  aboutToDisappear(): void {
    if (this.initialScrollTimer >= 0) {
      clearTimeout(this.initialScrollTimer);
      this.initialScrollTimer = -1;
    }
    this.actionsSwitchToken++;
    this.actionsSwitching = false;
    if (this.actionsSwitchTimer >= 0) {
      clearTimeout(this.actionsSwitchTimer);
      this.actionsSwitchTimer = -1;
    }
  }

  @Monitor('grip.holdingSide')
  onGripSideChanged(mon?: IMonitor): void {
    this.syncActionsSide();
  }

  private syncActionsSide(): void {
    const target: boolean = this.grip.isLeft();
    if (this.actionsSwitching || target === this.actionsOnLeftSide) {
      return;
    }
    this.startActionsSwitch(target);
  }

  private startActionsSwitch(target: boolean): void {
    if (this.actionsSwitching || target === this.actionsOnLeftSide) {
      return;
    }
    this.actionsSwitching = true;
    this.actionsOnLeftSide = target;
    this.showLeftActions = target;
    this.showRightActions = !target;
    this.scheduleActionsSettle(++this.actionsSwitchToken);
  }

  private scheduleActionsSettle(token: number): void {
    this.actionsSwitchTimer = setTimeout(() => {
      if (token !== this.actionsSwitchToken) {
        return;
      }
      this.actionsSwitchTimer = -1;
      this.actionsSwitching = false;
      const target: boolean = this.grip.isLeft();
      if (target !== this.actionsOnLeftSide) {
        this.startActionsSwitch(target);
      }
    }, INDEX_SLIDE_MS + INDEX_SLIDE_SETTLE_MS);
  }

  @Monitor('vm.queueIds', 'vm.nasQueueVersion', 'vm.libraryVersion', 'vm.blocklistIds', 'vm.cloudBadge',
    'vm.cloudAudioDownloadingIds', 'vm.cloudLibraryAvailable')
  onQueueVersionChanged(mon?: IMonitor): void {
    const songs: Song[] = this.vm.currentQueueSongs();
    this.queueCountValue = songs.length;
    this.source.setItemsIfChanged(songs);
  }

  /** 空态与计数读取镜像值，同时建立队列版本依赖。 */
  private queueCount(): number {
    this.vm.queueIds;
    this.vm.nasQueueVersion;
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
    TapButton({
      iconName: 'add-songlist',
      hitSize: QUEUE_FLOATING_ACTION_SIZE,
      visualSize: QUEUE_FLOATING_ACTION_VISUAL_SIZE,
      iconSize: QUEUE_FLOATING_ACTION_ICON_SIZE,
      color: Theme.ON_ACCENT,
      bg: Theme.TRANSPARENT,
      strokeWidth: Theme.ICON_STROKE_DEFAULT,
      accessibilityLabel: I18n.t('save_to_playlist'),
      onTap: () => {
        this.onSaveToPlaylist();
      }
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
    TapButton({
      iconName: 'trash',
      hitSize: QUEUE_FLOATING_ACTION_SIZE,
      visualSize: QUEUE_FLOATING_ACTION_VISUAL_SIZE,
      iconSize: QUEUE_FLOATING_ACTION_ICON_SIZE,
      color: Theme.DANGER,
      bg: Theme.TRANSPARENT,
      strokeWidth: Theme.ICON_STROKE_DEFAULT,
      accessibilityLabel: I18n.t('clear_queue'),
      onTap: () => {
        this.confirmClearQueue();
      }
    })
  }

  private showSaveAction(): boolean {
    return !this.vm.isNasPlayback() && this.queueCount() > 0;
  }

  @Builder
  FloatingActionsLayer() {
    Stack() {
      if (this.showLeftActions) {
        Row({ space: QUEUE_FLOATING_ACTION_GAP }) {
          this.ClearAction()
          if (this.showSaveAction()) {
            this.SaveAction()
          }
        }
        .position({
          left: QUEUE_FLOATING_ACTION_SIDE_INSET,
          bottom: QUEUE_FLOATING_ACTION_BOTTOM_INSET
        })
        .transition(LEFT_QUEUE_ACTIONS_TRANSITION)
        .hitTestBehavior(this.actionsSwitching ? HitTestMode.None : HitTestMode.Default)
      }
      if (this.showRightActions) {
        Row({ space: QUEUE_FLOATING_ACTION_GAP }) {
          if (this.showSaveAction()) {
            this.SaveAction()
          }
          this.ClearAction()
        }
        .position({
          right: QUEUE_FLOATING_ACTION_SIDE_INSET,
          bottom: QUEUE_FLOATING_ACTION_BOTTOM_INSET
        })
        .transition(RIGHT_QUEUE_ACTIONS_TRANSITION)
        .hitTestBehavior(this.actionsSwitching ? HitTestMode.None : HitTestMode.Default)
      }
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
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
