import { Theme } from '../common/Theme';
import { FavoritePopAnimator } from '../common/FavoritePop';
import { swipeCommitThreshold } from '../common/SwipeCommitRules';
import { LyricsLine } from '../model/Lyrics';
import { Song } from '../model/Song';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';
import { coverSlideState } from '../viewmodel/CoverSlideState';
import { PageEdgeFade, EDGE_FADE_TOP_BASE, EDGE_FADE_INFO_TAIL } from '../components/PageEdgeFade';
import { playerDockHeightVp } from '../components/PlayerDock';
import { TapButton } from '../components/TapButton';
import { PillActionButton } from '../components/PillActionButton';
import { SCREEN_COMPACT_HEIGHT_VP } from '../common/DisplaySize';
import { resolveWindowHeightVp, resolveWindowWidthVp } from '../common/WindowMetrics';
import { LAYOUT_EPSILON, SURFACE_FADE_LENGTH, HEADER_ACTION_ICON_SIZE } from '../common/LayoutConstants';
import { I18n } from '../common/I18n';
import { hasLyricsTranslationContent, lyricsCopyrightText } from '../common/LyricsCopyright';
import { LengthMetrics } from '@kit.ArkUI';
import { LYRIC_RECENTER_DELAY_MS } from '../common/UiTiming';
import { ArrayDataSource } from '../common/ArrayDataSource';
import { LyricsFollowState } from '../common/LyricsFollowState';
import { LyricLineView } from './LyricLineView';

const LYRIC_FOCUS_LIFT: number = 96;
const LYRIC_FOCUS_LIFT_WIDE: number = 48;
const LYRIC_BLANK_RATIO_WIDE: number = 0.3;
const LYRIC_BLANK_MIN: number = 72;
const LYRIC_BLANK_MAX: number = 240;
const LYRIC_INITIAL_SCROLL_DELAY_MS: number = 60;
/** 仅歌词内容重载时需要等布局；普通换行立即滚动。 */
const LYRIC_RELOAD_SCROLL_DELAY_MS: number = 30;
/** 进入可见页直接定位的短延迟：等一次布局（约两帧）后非动画居中，不展示滚动过程。 */
const LYRIC_JUMP_SCROLL_DELAY_MS: number = 30;
const LYRIC_FOLLOW_RESUME_MS: number = 3000;
/** 后台切歌后的列表重建延迟：等视图挂载/首帧恢复后再卸载重挂。 */
const LYRIC_REBUILD_DELAY_MS: number = 300;
/** 卸载一帧再挂回，清掉 List/ForEach 缓存的旧行；间隔尽量短以减少可见空白。 */
const LYRIC_REMOUNT_DELAY_MS: number = 48;
const LYRIC_EMPTY_GAP: number = 14;
const LYRIC_EMPTY_ICON_SIZE: number = 34;
const LYRIC_COPYRIGHT_PADDING: number = 18;
const LYRIC_COPYRIGHT_LINE_HEIGHT: number = 18;
/** 歌词列表首部版权项占用的 List 下标数量（歌词行滚动下标需整体后移）。 */
const LYRIC_LIST_HEADER_ITEMS: number = 1;

const LYRIC_HEADER_COVER_GAP: number = 12;
const LYRIC_TITLE_GAP: number = 3;
const LYRIC_TEXT_SHADOW_RADIUS: number = 8;
const LYRIC_BOTTOM_PADDING: number = 18;
const LYRIC_MAX_TEXT_WIDTH: number = 620;
/** 外屏短屏：顶栏下缘（Theme.LYRIC_HEADER_SPACE，与 PlayerTopBar 高度同步）到控件层上缘之间全部作为歌词区。 */
const COMPACT_FADE_TAIL: number = 8;
const COMPACT_EMPTY_GAP: number = 10;
const COMPACT_EMPTY_ICON: number = 26;
const LYRIC_MENU_VISUAL: number = 36;
const LYRIC_MENU_DOCK_CLEARANCE: number = 2;
const LYRICS_MENU_PRESS_MS: number = 90;
const LYRICS_MENU_RETURN_MS: number = 150;
const LYRICS_MENU_PRESS_SCALE: number = 0.9;
const INFO_PRESS_MS: number = 90;
const INFO_RETURN_MS: number = 150;
const INFO_PRESS_SCALE: number = 0.94;
/** 歌词页顶部歌名/歌手名跟手滑动切歌：与迷你播放器文本滑动一致。 */
const HEADER_SWIPE_START_DISTANCE_VP: number = 24;
const HEADER_SWIPE_ANIM_MS: number = 180;
const HEADER_SWIPE_SETTLE_MS: number = 160;
const HEADER_SWIPE_FALLBACK_THRESHOLD: number = 60;
const HEADER_SWIPE_EPSILON: number = 0.01;
const HEADER_MARQUEE_EPSILON: number = 0.5;

/**
 * 歌词页：与播放页共用同一套背景和上下渐隐；歌词在渐隐下层，顶部歌曲信息与空状态在渐隐上层。
 * 同步策略：timeUpdate -> 二分查找 -> 索引变化才滚动；
 * 手动滑动暂停跟随，松手 3 秒后回到当前行；
 * 页面不可见时不滚动，进入可见页（active 变 true）后重新居中当前行。
 */
@ComponentV2
export struct LyricsPage {
  @Require @Param vm: PlayerViewModel;
  @Param songId: string = '';
  /** 歌词页是否为当前可见页：Swiper 切到歌词页或分栏嵌入时为 true。 */
  @Param active: boolean = true;
  @Param safeTop: number = 44;
  /** 宽屏：右侧让出播放控件竖栏。 */
  @Param wide: boolean = false;
  /** 横屏单页分栏：作为右栏只显示歌词，隐藏顶部歌曲信息。 */
  @Param embedded: boolean = false;
  /** 由 Index 根据歌词页顶部歌曲信息计算的统一渐隐高度。 */
  @Param edgeFadeHeight: number = 0;
  /** 外屏/短屏：隐藏头部，顶栏与控件层之间全部显示歌词。 */
  @Param compactScreen: boolean = false;
  /** 当前窗口宽度（vp）：歌词文本留白与嵌入分栏按窗口计算。 */
  @Param windowWidthVp: number = 0;
  /** 当前窗口高度（vp）：歌词空白区、聚焦位置与 Dock 预留按窗口计算。 */
  @Param windowHeightVp: number = 0;
  @Event onHeaderInfoBottom: (bottom: number) => void = () => {
  };
  @Event onOpenLyricsMenu: () => void = () => {
  };
  @Event onOpenSongMeta: () => void = () => {
  };
  @Local private blankHeight: number = 240;
  /** 紧凑模式可视区：顶栏下缘到控件层上缘，供歌词聚焦与空态居中。 */
  @Local private compactBandTop: number = 0;
  @Local private compactBandHeight: number = 0;
  @Local private compactTopBlank: number = 0;
  @Local private compactBottomBlank: number = 0;
  @Local private textSidePadding: number = Theme.LYRIC_SIDE_PADDING;
  /**
   * 歌词行本地镜像：普通前后台/页面刷新通过它就地更新；
   * 锁屏期间 List 节点可能不响应状态刷新，后台切歌的旧行由 lyricsRebuildSeq 卸载重挂处理。
   */
  @Local private lyricLines: LyricsLine[] = [];
  /** 当前歌词是否包含翻译；罗马音不声明著作权，不参与版权说明判断。 */
  @Local private lyricHasTranslation: boolean = false;
  private lyricsDataSource: ArrayDataSource<LyricsLine> = new ArrayDataSource<LyricsLine>();
  /** List 是否挂载：仅后台切歌后卸载重挂；普通回前台保持挂载，避免闪烁。 */
  @Local private listVisible: boolean = true;
  /** 顶部歌曲信息（封面 + 歌名/歌手）的底部，用于延长顶部渐隐。 */
  @Local private headerInfoBottomVp: number = 0;
  /** 歌曲信息行的实测高度，用于让歌词区顶部让位。 */
  @Local private headerInfoHeightVp: number = 0;
  @Local private favoriteScale: number = 1;
  @Local private lyricsMenuPressScale: number = 1;
  @Local private infoPressScale: number = 1;
  @Local private headerTextWidth: number = 0;
  @Local private headerSwipeOffsetX: number = 0;
  private headerSwipeAnimating: boolean = false;
  private favoritePop: FavoritePopAnimator = new FavoritePopAnimator();
  private scroller: Scroller = new Scroller();
  /** 自动跟随状态：仅手指按在歌词列表上时开始的滚动才算用户接管。 */
  private follow: LyricsFollowState = new LyricsFollowState(false);
  private followTimer: number = -1;
  private viewportTimer: number = -1;
  private initialScrollTimer: number = -1;
  private lyricsReloadTimer: number = -1;
  private rebuildTimer: number = -1;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.follow = new LyricsFollowState(this.active);
    this.refreshLyricLines();
    this.updateMetrics();
    if (this.active) {
      this.initialScrollTimer = setTimeout(() => {
        this.initialScrollTimer = -1;
        if (this.disposed) {
          return;
        }
        this.scrollToCurrent(false);
      }, LYRIC_INITIAL_SCROLL_DELAY_MS);
    }
  }

  aboutToDisappear(): void {
    this.favoritePop.cancel();
    this.resetHeaderSwipe();
    this.disposed = true;
    this.follow.reset();
    this.cancelFollowTimer();
    this.cancelViewportTimer();
    this.cancelScrollTimers();
    if (this.rebuildTimer >= 0) {
      clearTimeout(this.rebuildTimer);
      this.rebuildTimer = -1;
    }
  }

  /** 进入歌词页（Swiper 切到本页/分栏嵌入）后直接居中当前行（非动画）；离开时清掉接管态并作废定时器。 */
  @Monitor('active')
  onActiveChanged(mon?: IMonitor): void {
    const becameActive: boolean = this.follow.setActive(this.active);
    this.cancelFollowTimer();
    this.cancelInitialScrollTimer();
    this.cancelViewportTimer();
    if (!this.active) {
      return;
    }
    this.updateMetrics();
    if (becameActive) {
      this.scheduleJumpToCurrent();
    }
  }

  @Monitor('wide', 'embedded')
  onWideChange(mon?: IMonitor): void {
    this.updateMetrics();
    this.scheduleRecenter();
  }

  @Monitor('compactScreen')
  onCompactScreenChange(mon?: IMonitor): void {
    this.updateMetrics();
    this.scheduleRecenter();
  }

  @Monitor('windowWidthVp', 'windowHeightVp')
  onViewportChanged(mon?: IMonitor): void {
    this.updateMetrics();
    this.scheduleRecenter();
  }

  private viewportWidth(): number {
    return resolveWindowWidthVp(this.windowWidthVp, this.getUIContext());
  }

  private viewportHeight(): number {
    return resolveWindowHeightVp(this.windowHeightVp, this.getUIContext());
  }

  /** 缩放结束后把当前歌词重新居中，拖动过程中不反复触发滚动。 */
  private scheduleRecenter(): void {
    this.cancelViewportTimer();
    this.viewportTimer = setTimeout(() => {
      this.viewportTimer = -1;
      if (this.disposed || !this.follow.isActive()) {
        return;
      }
      this.scrollToCurrent();
    }, LYRIC_RECENTER_DELAY_MS);
  }

  /**
   * 页面进入可见/重新出现：作废待触发的平滑定位，短延迟后非动画跳到当前行，不展示滚动过程。
   * 用于进入歌词页、回前台/onPageShow、后台重建后重挂。
   */
  private scheduleJumpToCurrent(): void {
    this.cancelViewportTimer();
    this.cancelScrollTimers();
    this.viewportTimer = setTimeout(() => {
      this.viewportTimer = -1;
      if (this.disposed || !this.follow.isActive() || !this.follow.canFollow()) {
        return;
      }
      this.scrollToCurrent(false);
    }, LYRIC_JUMP_SCROLL_DELAY_MS);
  }

  private cancelViewportTimer(): void {
    if (this.viewportTimer >= 0) {
      clearTimeout(this.viewportTimer);
      this.viewportTimer = -1;
    }
  }

  /** 外屏短屏（非宽屏）：隐藏头部，歌词区为顶栏下缘到控件层上缘。 */
  private compactLyrics(): boolean {
    return this.compactScreen && !this.wide;
  }

  /** 普通竖屏歌词区顶部让出歌曲信息块；嵌入/紧凑模式不偏移。 */
  private lyricsTopInset(): number {
    if (this.embedded || this.compactLyrics()) {
      return 0;
    }
    const rowHeight: number = this.headerInfoHeightVp > 0
      ? this.headerInfoHeightVp : Theme.LYRIC_HEADER_COVER_SIZE;
    return this.safeTop + Theme.LYRIC_HEADER_SPACE + rowHeight + LYRIC_BOTTOM_PADDING;
  }

  /** 播放页与歌词页共用的渐隐高度。 */
  private sharedFadeHeight(): number {
    if (this.edgeFadeHeight > 0) {
      return this.edgeFadeHeight;
    }
    const base: number = this.safeTop + EDGE_FADE_TOP_BASE;
    const target: number = this.headerInfoBottomVp > 0
      ? this.headerInfoBottomVp + EDGE_FADE_INFO_TAIL
      : base;
    return Math.max(base, target);
  }

  /**
   * 顶部渐隐：紧凑模式只覆盖顶栏（safeTop + LYRIC_HEADER_SPACE + COMPACT_FADE_TAIL），
   * 避免外屏歌词区被大面积压暗；其余模式与播放页共用 sharedFadeHeight（典型 safeTop + 160vp）。
   * 普通竖屏歌词列表上边界为 lyricsTopInset（典型 safeTop + 114vp），
   * 因此顶部渐变会比列表顶部多延伸约 46vp，边界再由 List 的 20vp fadingEdge 软化。
   */
  private topFadeHeight(): number {
    if (this.compactLyrics()) {
      return this.safeTop + Theme.LYRIC_HEADER_SPACE + COMPACT_FADE_TAIL;
    }
    // 普通竖屏/嵌入：与播放页保持同一高度，嵌入模式原本就是共享值。
    return this.sharedFadeHeight();
  }

  /** 底部渐隐：紧凑模式只覆盖控件层高度，让歌词区不被压暗。 */
  private bottomFadeHeight(): number {
    if (this.compactLyrics()) {
      return playerDockHeightVp(this.viewportHeight(), true);
    }
    return this.sharedFadeHeight();
  }

  private lyricsMenuBottom(): number {
    return playerDockHeightVp(this.viewportHeight(), this.compactLyrics()) + LYRIC_MENU_DOCK_CLEARANCE;
  }

  /** 普通竖屏由 Dock 倍速行内的歌词按钮负责；这里只服务宽屏、嵌入与紧凑布局。 */
  private lyricsMenuTranslateY(): number {
    return this.lyricsMenuBottom() + Theme.HIT_SIZE_LARGE;
  }

  private lyricsButtonColor(): string {
    const noLyrics: boolean =
      (!this.vm.lyricsLoading || this.vm.lyricsCleared) && this.lyricLines.length === 0;
    return noLyrics ? Theme.TEXT_1 : Theme.TEXT_2;
  }

  private isFavorite(): boolean {
    return this.songId.length > 0 && this.vm.isFavoriteForUi(this.songId);
  }

  private toggleFavorite(): void {
    if (this.songId.length === 0) {
      return;
    }
    this.vm.toggleFavorite(this.songId);
    this.playFavoritePop();
  }

  private playFavoritePop(): void {
    this.favoritePop.play(this.getUIContext(), (scale: number) => {
      this.favoriteScale = scale;
    });
  }

  private lyricsMenuDown(): void {
    this.getUIContext().animateTo({
      duration: LYRICS_MENU_PRESS_MS,
      curve: Theme.EASE
    }, () => {
      this.lyricsMenuPressScale = LYRICS_MENU_PRESS_SCALE;
    });
  }

  private lyricsMenuUp(): void {
    this.getUIContext().animateTo({
      duration: LYRICS_MENU_RETURN_MS,
      curve: Theme.EASE
    }, () => {
      this.lyricsMenuPressScale = 1;
    });
  }

  private infoDown(): void {
    this.getUIContext().animateTo({
      duration: INFO_PRESS_MS,
      curve: Theme.EASE
    }, () => {
      this.infoPressScale = INFO_PRESS_SCALE;
    });
  }

  private infoUp(): void {
    this.getUIContext().animateTo({
      duration: INFO_RETURN_MS,
      curve: Theme.EASE
    }, () => {
      this.infoPressScale = 1;
    });
  }

  private previousHeaderSong(): Song | undefined {
    return this.vm.peekPreviousSong();
  }

  private nextHeaderSong(): Song | undefined {
    return this.vm.peekNextSong();
  }

  private previousHeaderTitle(): string {
    const song: Song | undefined = this.previousHeaderSong();
    return song !== undefined ? I18n.displaySongTitle(song.title) : '';
  }

  private previousHeaderArtist(): string {
    const song: Song | undefined = this.previousHeaderSong();
    return song !== undefined ? I18n.displayArtist(song.artist) : '';
  }

  private nextHeaderTitle(): string {
    const song: Song | undefined = this.nextHeaderSong();
    return song !== undefined ? I18n.displaySongTitle(song.title) : '';
  }

  private nextHeaderArtist(): string {
    const song: Song | undefined = this.nextHeaderSong();
    return song !== undefined ? I18n.displayArtist(song.artist) : '';
  }

  private hasHeaderTextWidth(): boolean {
    return this.headerTextWidth > 0 && !Number.isNaN(this.headerTextWidth);
  }

  private requestNextTrack(): void {
    coverSlideState.arm(1);
    this.vm.nextTrack();
  }

  private requestPreviousTrack(): void {
    coverSlideState.arm(-1);
    this.vm.previousTrack();
  }

  private resetHeaderSwipe(): void {
    this.headerSwipeOffsetX = 0;
    this.headerSwipeAnimating = false;
  }

  private updateHeaderSwipe(offsetX: number): void {
    if (this.headerSwipeAnimating) {
      return;
    }
    const limit: number = this.hasHeaderTextWidth() ? this.headerTextWidth : 10000;
    this.headerSwipeOffsetX = Math.max(-limit, Math.min(limit, offsetX));
  }

  private finishHeaderSwipe(): void {
    if (this.headerSwipeAnimating) {
      return;
    }
    const threshold: number = this.hasHeaderTextWidth()
      ? swipeCommitThreshold(this.headerTextWidth)
      : HEADER_SWIPE_FALLBACK_THRESHOLD;
    if (this.headerSwipeOffsetX <= -threshold) {
      this.commitHeaderSwipe(1);
      return;
    }
    if (this.headerSwipeOffsetX >= threshold) {
      this.commitHeaderSwipe(-1);
      return;
    }
    this.settleHeaderSwipe();
  }

  private settleHeaderSwipe(): void {
    if (this.headerSwipeAnimating) {
      return;
    }
    this.getUIContext().animateTo({
      duration: HEADER_SWIPE_SETTLE_MS,
      curve: Theme.EASE
    }, () => {
      this.headerSwipeOffsetX = 0;
    });
  }

  private commitHeaderSwipe(step: number): void {
    if (this.headerSwipeAnimating) {
      return;
    }
    if (!this.hasHeaderTextWidth()) {
      if (step > 0) {
        this.requestNextTrack();
      } else {
        this.requestPreviousTrack();
      }
      this.resetHeaderSwipe();
      return;
    }
    this.headerSwipeAnimating = true;
    const sourceSongId: string = this.songId;
    const target: number = step > 0 ? -this.headerTextWidth : this.headerTextWidth;
    this.getUIContext().animateTo({
      duration: HEADER_SWIPE_ANIM_MS,
      curve: Theme.EASE,
      onFinish: () => {
        if (this.songId !== sourceSongId) {
          this.resetHeaderSwipe();
          return;
        }
        if (step > 0) {
          this.requestNextTrack();
        } else {
          this.requestPreviousTrack();
        }
        this.resetHeaderSwipe();
      }
    }, () => {
      this.headerSwipeOffsetX = target;
    });
  }

  private updateMetrics(): void {
    const width: number = this.viewportWidth();
    const height: number = this.viewportHeight();
    const compact: boolean = this.compactLyrics();
    this.blankHeight = compact
      ? height * 0.32
      : (this.wide
        ? Math.min(LYRIC_BLANK_MAX, Math.max(LYRIC_BLANK_MIN, height * LYRIC_BLANK_RATIO_WIDE))
        : height * Theme.LYRIC_BLANK_RATIO);
    if (compact) {
      const dock: number = playerDockHeightVp(height, true);
      const bandTop: number = this.safeTop + Theme.LYRIC_HEADER_SPACE + COMPACT_FADE_TAIL;
      const bandBottom: number = Math.max(bandTop + 48, height - dock);
      const bandCenter: number = (bandTop + bandBottom) / 2;
      this.compactBandTop = bandTop;
      this.compactBandHeight = bandBottom - bandTop;
      this.compactTopBlank = bandCenter;
      this.compactBottomBlank = height - bandCenter;
    }
    const contentWidth: number = this.embedded
      ? width * 0.5
      : (this.wide ? width * (1 - Theme.DOCK_WIDTH_RATIO) : width);
    this.textSidePadding = Math.max(Theme.LYRIC_SIDE_PADDING, (contentWidth - LYRIC_MAX_TEXT_WIDTH) / 2);
  }

  /** 当前行聚焦位置：紧凑模式对齐可视区中心，其余沿用原抬升。 */
  private focusLift(): number {
    if (this.wide) {
      return LYRIC_FOCUS_LIFT_WIDE;
    }
    if (this.compactLyrics()) {
      const height: number = this.viewportHeight();
      const bandCenter: number = this.compactBandTop + this.compactBandHeight / 2;
      return height / 2 - bandCenter;
    }
    const height: number = this.viewportHeight();
    return height < SCREEN_COMPACT_HEIGHT_VP ? LYRIC_FOCUS_LIFT / 2 : LYRIC_FOCUS_LIFT;
  }

  private refreshLyricLines(): void {
    this.lyricLines = this.vm.lyricsLines.slice();
    this.lyricHasTranslation = hasLyricsTranslationContent(this.lyricLines);
    this.lyricsDataSource.setItemsIfChanged(this.lyricLines);
  }

  @Monitor('vm.currentLyricIndex')
  onLyricIndexChange(mon?: IMonitor): void {
    if (!this.follow.canFollow()) {
      return;
    }
    // 立即跟随：取消启动延迟，避免随后又补一次滚动
    this.cancelInitialScrollTimer();
    this.scrollToCurrent();
  }

  /** 播放/暂停切换时无论是否手动滑过歌词，都立即回到当前高亮行。 */
  @Monitor('vm.isPlaying')
  onPlayStateChange(mon?: IMonitor): void {
    this.follow.resumeFollow();
    this.cancelFollowTimer();
    this.scrollToCurrent();
  }

  /** 翻译/罗马音显示切换会改变行高：布局稳定后重新居中当前行。 */
  @Monitor('vm.lyricsTranslationEnabled')
  onLyricsTranslationChanged(mon?: IMonitor): void {
    this.scheduleRecenter();
  }

  @Monitor('vm.lyricsRomajiEnabled')
  onLyricsRomajiChanged(mon?: IMonitor): void {
    this.scheduleRecenter();
  }

  @Monitor('songId')
  onSongChanged(mon?: IMonitor): void {
    this.resetHeaderSwipe();
    this.follow.reset();
    this.cancelFollowTimer();
    // 瞬移回顶同样是程序化定位：不进入用户接管态
    this.scrollToTop();
  }

  /** 歌词行替换/清空（换歌、切换歌词源）后按当前播放位置重新定位。 */
  @Monitor('vm.lyricsLines')
  onLyricsContentChanged(mon?: IMonitor): void {
    this.refreshLyricLines();
    this.cancelScrollTimers();
    this.follow.reset();
    this.cancelFollowTimer();
    this.lyricsReloadTimer = setTimeout(() => {
      this.lyricsReloadTimer = -1;
      if (this.disposed) {
        return;
      }
      this.scrollToCurrentAfterReload();
    }, LYRIC_RELOAD_SCROLL_DELAY_MS);
  }

  /**
   * 回前台/锁屏解锁/切回歌词页：
   * 1. 刷新本地歌词镜像；
   * 2. 放弃手动跟随态，作废后台期间失效的滚动定时器；
   * 3. 布局恢复后重新居中当前播放行。
   * 后台切歌造成的旧行由 lyricsRebuildSeq 触发的卸载重挂处理。
   */
  @Monitor('vm.lyricsRecenterSeq')
  onPageVisibleRecenter(mon?: IMonitor): void {
    // 刷新本地镜像；普通回前台内容不变时 LazyForEach 条目不变，不会重建行。
    this.refreshLyricLines();
    this.follow.reset();
    this.cancelFollowTimer();
    this.cancelViewportTimer();
    // 后台期间安排的滚动可能已在不可渲染时失败，这里统一作废后重新居中。
    this.cancelScrollTimers();
    this.updateMetrics();
    this.scheduleJumpToCurrent();
  }

  /**
   * 后台期间歌词确实变化：等视图挂载后卸载/重挂歌词 List。
   * 普通回前台与页面切换不触发，因此不会闪烁；重挂间隔很短，只清掉 List/ForEach 缓存的旧行。
   */
  @Monitor('vm.lyricsRebuildSeq')
  onLyricsRebuild(mon?: IMonitor): void {
    this.refreshLyricLines();
    // 列表即将卸载重挂：清掉可能残留的触摸/接管态，避免抬手事件丢失后卡住跟随。
    this.follow.reset();
    if (this.disposed || this.rebuildTimer >= 0) {
      return;
    }
    this.rebuildTimer = setTimeout(() => {
      this.rebuildTimer = -1;
      if (this.disposed) {
        return;
      }
      this.listVisible = false;
      setTimeout(() => {
        if (this.disposed) {
          return;
        }
        this.listVisible = true;
        this.scheduleJumpToCurrent();
      }, LYRIC_REMOUNT_DELAY_MS);
    }, LYRIC_REBUILD_DELAY_MS);
  }

  /**
   * 定位到目标行；换行不改变数据源，可直接滚动，再由字号过渡微调。不可见页不滚动。
   * animated=false 用于进入可见页/重新出现：直接跳到目标行，不展示滚动过程。
   */
  private scrollToIndex(index: number, animated: boolean = true): void {
    if (this.disposed || !this.follow.isActive() || index < 0 || index >= this.lyricLines.length) {
      return;
    }
    try {
      this.scroller.scrollToIndex(index + LYRIC_LIST_HEADER_ITEMS, animated, ScrollAlign.CENTER, {
        extraOffset: LengthMetrics.vp(this.focusLift() + this.lyricsTopInset() / 2)
      });
    } catch (err) { // silent-ok: 列表尚未绑定或索引越界时忽略，下一行变化会重新滚动
      return;
    }
  }

  /** 回到列表顶部；仅在歌词页可见时执行，避免在不可见页发出无效的程序化滚动。 */
  private scrollToTop(): void {
    if (this.disposed || !this.follow.isActive()) {
      return;
    }
    try {
      this.scroller.scrollToIndex(0, false);
    } catch (err) { // silent-ok: 歌词列表尚未重建时忽略
      return;
    }
  }

  private cancelScrollTimers(): void {
    this.cancelInitialScrollTimer();
    if (this.lyricsReloadTimer >= 0) {
      clearTimeout(this.lyricsReloadTimer);
      this.lyricsReloadTimer = -1;
    }
  }

  private cancelInitialScrollTimer(): void {
    if (this.initialScrollTimer >= 0) {
      clearTimeout(this.initialScrollTimer);
      this.initialScrollTimer = -1;
    }
  }

  private scrollToCurrent(animated: boolean = true): void {
    if (!this.follow.isActive()) {
      return;
    }
    // 歌词行刚替换：布局仍是旧行，交给 onLyricsContentChanged 的延迟滚动统一处理
    if (this.lyricsReloadTimer >= 0) {
      return;
    }
    const index: number = this.vm.currentLyricIndex;
    if (index < 0 || index >= this.lyricLines.length) {
      return;
    }
    this.scrollToIndex(index, animated);
  }

  private scrollToCurrentAfterReload(): void {
    const count: number = this.lyricLines.length;
    if (count === 0) {
      return;
    }
    const index: number = this.vm.currentLyricIndex;
    this.scrollToIndex(index >= 0 && index < count ? index : 0);
  }

  private cancelFollowTimer(): void {
    if (this.followTimer >= 0) {
      clearTimeout(this.followTimer);
      this.followTimer = -1;
    }
  }

  private startFollowTimer(): void {
    this.cancelFollowTimer();
    this.followTimer = setTimeout(() => {
      this.followTimer = -1;
      this.follow.resumeFollow();
      this.scrollToCurrent();
    }, LYRIC_FOLLOW_RESUME_MS);
  }

  private onLineTap(index: number): void {
    const lines: LyricsLine[] = this.lyricLines;
    if (index < 0 || index >= lines.length) {
      return;
    }
    this.follow.resumeFollow();
    this.cancelFollowTimer();
    const previousIndex: number = this.vm.currentLyricIndex;
    this.vm.seekToLyricLine(index, lines[index].startTime);
    if (!this.vm.isPlaying) {
      this.vm.resume();
    }
    // 换行时 monitor 已经滚动；只有点的是当前行（行号未变）才需要补一次居中
    if (previousIndex === this.vm.currentLyricIndex) {
      this.scrollToCurrent();
    }
  }

  private copyrightText(): string {
    return lyricsCopyrightText(this.vm.lyricsCopyrightSourceName(), this.lyricHasTranslation);
  }

  @Builder
  CopyrightNotice() {
    Text(this.copyrightText())
      .width('100%')
      .padding({
        left: this.textSidePadding,
        right: this.textSidePadding,
        top: LYRIC_COPYRIGHT_PADDING,
        bottom: LYRIC_COPYRIGHT_PADDING
      })
      .fontSize(Theme.F_AUX)
      .fontColor(Theme.TEXT_3)
      .lineHeight(LYRIC_COPYRIGHT_LINE_HEIGHT)
      .textAlign(TextAlign.Center)
  }

  @Builder
  HeaderSwipeInfo(title: string, artist: string) {
    Column({ space: LYRIC_TITLE_GAP }) {
      Text(title)
        .width('100%')
        .fontSize(Theme.F_SONG)
        .fontWeight(FontWeight.Bold)
        .fontColor(Theme.TEXT_1)
        .textAlign(TextAlign.Start)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .textShadow({ radius: LYRIC_TEXT_SHADOW_RADIUS, color: Theme.TEXT_SHADOW, offsetX: 0, offsetY: 1 })
        .accessibilityLevel('no')
      Text(artist)
        .width('100%')
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_2)
        .textAlign(TextAlign.Start)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .textShadow({ radius: LYRIC_TEXT_SHADOW_RADIUS, color: Theme.TEXT_SHADOW, offsetX: 0, offsetY: 1 })
        .accessibilityLevel('no')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Stack() {
      // 歌词为空时卸载列表；后台切歌后通过 listVisible 卸载重挂，清掉缓存的旧行。
      if (this.listVisible && this.lyricLines.length > 0) {
        List({ scroller: this.scroller }) {
          ListItem() {
            this.CopyrightNotice()
          }
          LazyForEach(this.lyricsDataSource, (line: LyricsLine, index: number) => {
            ListItem() {
              LyricLineView({
                vm: this.vm,
                line: line,
                index: index,
                textSidePadding: this.textSidePadding,
                onTap: (targetIndex: number) => {
                  this.onLineTap(targetIndex);
                }
              })
            }
          }, (line: LyricsLine, index: number) =>
            `${this.songId}_${index}_${line.startTime}_${line.text}_${line.translation}_${line.romaji}`)
          ListItem() {
            this.CopyrightNotice()
          }
        }
        .width('100%')
        .height(this.viewportHeight() - this.lyricsTopInset())
        .position({ x: 0, y: this.lyricsTopInset() })
        .contentStartOffset(this.compactLyrics()
          ? this.compactTopBlank
          : Math.max(0, this.blankHeight - this.lyricsTopInset()))
        .contentEndOffset(this.compactLyrics() ? this.compactBottomBlank : this.blankHeight)
        .fadingEdge(true, { fadingEdgeLength: LengthMetrics.vp(SURFACE_FADE_LENGTH) })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .onScrollStart(() => {
          // 只有手指按在列表上时开始的滚动才算用户接管；程序化滚动（含延迟启动）不改状态
          if (this.follow.scrollStart()) {
            this.cancelFollowTimer();
          }
        })
        .onScrollStop(() => {
          // 只有用户确实接管过列表才回中；孤立的程序化 stop 不触发
          if (this.follow.scrollStop()) {
            this.startFollowTimer();
          }
        })
        .onTouch((event: TouchEvent) => {
          if (event.type === TouchType.Down) {
            // 用户一旦触摸即接管：即使程序化滚动尚未结束，也立即交还控制权
            this.follow.touchDown();
            this.cancelFollowTimer();
          } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
            if (this.follow.touchUp()) {
              this.startFollowTimer();
            }
          }
        })
      }

      // 歌词在渐隐下层；顶部信息、加载/空状态在渐隐上层
      PageEdgeFade({
        topHeight: this.topFadeHeight(),
        bottomHeight: this.bottomFadeHeight()
      })

      if (this.vm.lyricsLoading && !this.vm.lyricsCleared && this.lyricLines.length === 0) {
        Column() {
          LoadingProgress()
            .width(34)
            .height(34)
            .color(Theme.ACCENT)
        }
        .width('100%')
        .height(this.compactLyrics() ? this.compactBandHeight : '100%')
        .justifyContent(FlexAlign.Center)
        .position({ x: 0, y: this.compactLyrics() ? this.compactBandTop : 0 })
        .alignItems(HorizontalAlign.Center)
        .accessibilityText(I18n.t('lyrics_loading_a11y'))
        .accessibilityGroup(true)
        .accessibilityLevel('yes')
      }

      if ((!this.vm.lyricsLoading || this.vm.lyricsCleared) && this.lyricLines.length === 0) {
        Column({ space: this.compactLyrics() ? COMPACT_EMPTY_GAP : LYRIC_EMPTY_GAP }) {
          SymbolGlyph($r('sys.symbol.music_slash_fill'))
            .fontSize(`${this.compactLyrics() ? COMPACT_EMPTY_ICON : LYRIC_EMPTY_ICON_SIZE}vp`)
            .fontColor([Theme.TEXT_3])
            .accessibilityLevel('no')
          Text($r('app.string.no_lyrics'))
            .fontSize(Theme.F_LYRIC)
            .fontColor(Theme.TEXT_2)
          if (this.vm.lyricsFailed) {
            Text($r('app.string.lyrics_search_failed'))
              .fontSize(Theme.F_AUX)
              .fontColor(Theme.TEXT_3)
          }
          PillActionButton({
            label: I18n.t('lyrics_search_retry'),
            iconName: 'refresh',
            compact: this.compactLyrics(),
            onTap: () => {
              this.vm.lyrics.refreshLyrics();
            }
          })
        }
        .width('100%')
        .height(this.compactLyrics() ? this.compactBandHeight : '100%')
        .justifyContent(FlexAlign.Center)
        .position({ x: 0, y: this.compactLyrics() ? this.compactBandTop : 0 })
        .padding({ left: this.textSidePadding, right: this.textSidePadding })
      }

      // 顶部歌曲信息：封面与歌名/歌手两列排布（悬浮在歌词之上）；横屏右栏与外屏短屏只显示歌词
      if (!this.embedded && !this.compactLyrics()) {
        Column() {
          Row().height(Theme.LYRIC_HEADER_SPACE)

          Row({ space: LYRIC_HEADER_COVER_GAP }) {
            Row()
              .width(Theme.LYRIC_HEADER_COVER_SIZE)
              .height(Theme.LYRIC_HEADER_COVER_SIZE)

            Stack({ alignContent: Alignment.TopStart }) {
              if (this.hasHeaderTextWidth() && Math.abs(this.headerSwipeOffsetX) > HEADER_SWIPE_EPSILON) {
                Column() {
                  this.HeaderSwipeInfo(this.previousHeaderTitle(), this.previousHeaderArtist())
                }
                .width('100%')
                .translate({ x: -this.headerTextWidth + this.headerSwipeOffsetX })
                .accessibilityLevel('no')

                Column() {
                  this.HeaderSwipeInfo(this.nextHeaderTitle(), this.nextHeaderArtist())
                }
                .width('100%')
                .translate({ x: this.headerTextWidth + this.headerSwipeOffsetX })
                .accessibilityLevel('no')
              }

              Column({ space: LYRIC_TITLE_GAP }) {
                Text(I18n.displaySongTitle(this.vm.currentSong()?.title ?? ''))
                  .width('100%')
                  .fontSize(Theme.F_SONG)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Theme.TEXT_1)
                  .textAlign(TextAlign.Start)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.MARQUEE })
                  .marqueeOptions({
                    start: !this.headerSwipeAnimating &&
                      Math.abs(this.headerSwipeOffsetX) < HEADER_MARQUEE_EPSILON,
                    fadeout: true
                  })
                  .textShadow({ radius: LYRIC_TEXT_SHADOW_RADIUS, color: Theme.TEXT_SHADOW, offsetX: 0, offsetY: 1 })
                  .accessibilityLevel('no')
                Text(I18n.displayArtist(this.vm.currentSong()?.artist ?? ''))
                  .width('100%')
                  .fontSize(Theme.F_SECONDARY)
                  .fontColor(Theme.TEXT_2)
                  .textAlign(TextAlign.Start)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .textShadow({ radius: LYRIC_TEXT_SHADOW_RADIUS, color: Theme.TEXT_SHADOW, offsetX: 0, offsetY: 1 })
                  .accessibilityLevel('no')
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .translate({ x: this.headerSwipeOffsetX })
              .scale({
                x: this.infoPressScale,
                y: this.infoPressScale,
                centerX: '0%',
                centerY: '50%'
              })
            }
            .layoutWeight(1)
            .clip(true)
            // 阻塞祖先 Swiper 的横向手势，避免文字区域滑动被 Swiper 抢占；点击/按压/滑动均由 Stack 自身承担
            .hitTestBehavior(HitTestMode.Block)
            .onAreaChange((_oldArea: Area, newArea: Area) => {
              const measured: number = Number(newArea.width);
              if (!Number.isNaN(measured) && measured > 0) {
                this.headerTextWidth = measured;
                this.headerSwipeOffsetX = Math.max(-this.headerTextWidth,
                  Math.min(this.headerTextWidth, this.headerSwipeOffsetX));
              }
            })
            .onTouch((event: TouchEvent) => {
              if (event.type === TouchType.Down) {
                this.infoDown();
              } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                this.infoUp();
              }
            })
            .onClick(() => {
              this.onOpenSongMeta();
            })
            .accessibilityDescription(I18n.t('open_song_meta_a11y'))
            .accessibilityRole(AccessibilityRoleType.BUTTON)
            .accessibilityLevel('yes')
            .accessibilityGroup(true)
            .gesture(
              GestureGroup(GestureMode.Exclusive,
                PanGesture({ fingers: 1, direction: PanDirection.Left, distance: HEADER_SWIPE_START_DISTANCE_VP })
                  .onActionStart(() => {
                    this.infoUp();
                  })
                  .onActionUpdate((event: GestureEvent) => {
                    this.updateHeaderSwipe(event.offsetX);
                  })
                  .onActionEnd(() => {
                    this.finishHeaderSwipe();
                  })
                  .onActionCancel(() => {
                    this.settleHeaderSwipe();
                  }),
                PanGesture({ fingers: 1, direction: PanDirection.Right, distance: HEADER_SWIPE_START_DISTANCE_VP })
                  .onActionStart(() => {
                    this.infoUp();
                  })
                  .onActionUpdate((event: GestureEvent) => {
                    this.updateHeaderSwipe(event.offsetX);
                  })
                  .onActionEnd(() => {
                    this.finishHeaderSwipe();
                  })
                  .onActionCancel(() => {
                    this.settleHeaderSwipe();
                  })
              )
            )

            if (this.songId.length > 0 && !this.vm.isNasPlayback()) {
              TapButton({
                iconName: this.isFavorite() ? 'heart-fill' : 'heart',
                hitSize: Theme.HIT_SIZE_LARGE,
                visualSize: Theme.CONTROL_VISUAL_SIZE,
                bg: Theme.TRANSPARENT,
                edgeColor: Theme.TRANSPARENT,
                useMaterial: false,
                blurBackdrop: false,
                iconSize: HEADER_ACTION_ICON_SIZE,
                color: this.isFavorite() ? Theme.ACCENT : Theme.TEXT_2,
                strokeWidth: 1.8,
                accessibilityLabel: this.isFavorite() ? I18n.t('unfavorite_a11y') : I18n.t('favorite'),
                onTap: () => {
                  this.toggleFavorite();
                }
              })
                .scale({ x: this.favoriteScale, y: this.favoriteScale })
            }
          }
          .width('100%')
          .onAreaChange((oldArea: Area, newArea: Area) => {
            const height: number = Number(newArea.height);
            if (height > 0 && Math.abs(height - this.headerInfoHeightVp) > LAYOUT_EPSILON) {
              this.headerInfoHeightVp = height;
              this.scheduleRecenter();
            }
            const bottom: number = Number(newArea.globalPosition.y) + height;
            if (Math.abs(bottom - this.headerInfoBottomVp) > LAYOUT_EPSILON) {
              this.headerInfoBottomVp = bottom;
              this.onHeaderInfoBottom(bottom);
            }
          })
        }
        .width('100%')
        .padding({
          left: Theme.PAGE_PADDING,
          right: Theme.PAGE_PADDING,
          top: this.safeTop,
          bottom: LYRIC_BOTTOM_PADDING
        })
        .position({ x: 0, y: 0 })
        .hitTestBehavior(HitTestMode.None)

        // 歌词页顶部小封面由外层共享封面统一绘制，这里只保留占位布局。
        Column()
          .width(Theme.LYRIC_HEADER_COVER_SIZE)
          .height(Theme.LYRIC_HEADER_COVER_SIZE)
          .position({ x: Theme.PAGE_PADDING, y: this.safeTop + Theme.LYRIC_HEADER_SPACE })
      }

      // 普通竖屏与横屏分栏的歌词按钮在左栏 Dock 内，右侧歌词栏仅保留紧凑/非嵌入入口。
      if (this.vm.currentSong() !== undefined &&
        !this.embedded && (this.wide || this.compactLyrics())) {
        TapButton({
          iconName: 'lyrics',
          hitSize: Theme.HIT_SIZE_LARGE,
          visualSize: LYRIC_MENU_VISUAL,
          bg: Theme.TRANSPARENT,
          iconSize: HEADER_ACTION_ICON_SIZE,
          color: this.lyricsButtonColor(),
          strokeWidth: Theme.ICON_STROKE_THIN,
          accessibilityLabel: I18n.t('lyrics_menu'),
          onPressDown: () => {
            this.lyricsMenuDown();
          },
          onPressUp: () => {
            this.lyricsMenuUp();
          },
          onTap: () => {
            this.onOpenLyricsMenu();
          }
        })
          .position({ x: '100%', y: '100%' })
          .scale({ x: this.lyricsMenuPressScale, y: this.lyricsMenuPressScale })
          .translate({
            x: -(Theme.PAGE_PADDING + Theme.HIT_SIZE_LARGE -
              (Theme.HIT_SIZE_LARGE - LYRIC_MENU_VISUAL) / 2),
            y: -(this.lyricsMenuTranslateY())
          })
          .zIndex(2)
      }
    }
    .width('100%')
    .height('100%')
    .padding({
      right: this.wide && !this.embedded
        ? this.viewportWidth() * Theme.DOCK_WIDTH_RATIO : 0
    })
  }
}
