import { Theme } from '../common/Theme';
import { LyricsLine } from '../model/Lyrics';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';
import { PageEdgeFade, EDGE_FADE_TOP_BASE, EDGE_FADE_INFO_TAIL } from '../components/PageEdgeFade';
import { playerDockHeightVp } from '../components/PlayerDock';
import { TapButton } from '../components/TapButton';
import { PillActionButton } from '../components/PillActionButton';
import { COMPACT_SCREEN_HEIGHT_VP } from '../common/DisplaySize';
import { resolveWindowHeightVp, resolveWindowWidthVp } from '../common/WindowMetrics';
import { LAYOUT_EPSILON, SURFACE_FADE_LENGTH, HEADER_ACTION_ICON_SIZE } from '../common/LayoutConstants';
import { I18n } from '../common/I18n';
import { LengthMetrics } from '@kit.ArkUI';
import { LYRIC_RECENTER_DELAY_MS } from '../common/Timing';

const LYRIC_FOCUS_LIFT: number = 96;
const LYRIC_FOCUS_LIFT_WIDE: number = 48;
const LYRIC_BLANK_RATIO_WIDE: number = 0.3;
const LYRIC_BLANK_MIN: number = 72;
const LYRIC_BLANK_MAX: number = 240;
const LYRIC_INITIAL_SCROLL_DELAY_MS: number = 60;
/** 仅歌词内容重载时需要等布局；普通换行立即滚动。 */
const LYRIC_RELOAD_SCROLL_DELAY_MS: number = 30;
/** 兜底：零距离的程序化滚动不会触发 onScrollStop，避免 autoScrolling 永久为 true。 */
const LYRIC_SCROLL_FLAG_FALLBACK_MS: number = 1200;
/** 当前行高亮（字号/颜色）过渡时长：短促跟手。 */
const LYRIC_HIGHLIGHT_MS: number = 200;
const LYRIC_FOLLOW_RESUME_MS: number = 3000;
/** 后台切歌后的列表重建延迟：等视图挂载/首帧恢复后再卸载重挂。 */
const LYRIC_REBUILD_DELAY_MS: number = 300;
/** 卸载一帧再挂回，清掉 List/ForEach 缓存的旧行；间隔尽量短以减少可见空白。 */
const LYRIC_REMOUNT_DELAY_MS: number = 48;
const LYRIC_EMPTY_GAP: number = 14;
const LYRIC_EMPTY_ICON_SIZE: number = 34;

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
const FAVORITE_POP_UP_MS: number = 110;
const FAVORITE_POP_DOWN_MS: number = 140;
const FAVORITE_POP_SCALE: number = 1.18;

/**
 * 歌词页：与播放页共用同一套背景和上下渐隐；歌词在渐隐下层，顶部歌曲信息与空状态在渐隐上层。
 * 同步策略：timeUpdate -> 二分查找 -> 索引变化才滚动；
 * 手动滑动暂停跟随，松手 3 秒后回到当前行。
 */
@ComponentV2
export struct LyricsPage {
  @Require @Param vm: PlayerViewModel;
  @Param currentLyricIndex: number = -1;
  @Param songId: string = '';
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
  /** List 是否挂载：仅后台切歌后卸载重挂；普通回前台保持挂载，避免闪烁。 */
  @Local private listVisible: boolean = true;
  /** 顶部歌曲信息（封面 + 歌名/歌手）的底部，用于延长顶部渐隐。 */
  @Local private headerInfoBottomVp: number = 0;
  /** 歌曲信息行的实测高度，用于让歌词区顶部让位。 */
  @Local private headerInfoHeightVp: number = 0;
  @Local private favoriteScale: number = 1;
  @Local private lyricsMenuPressScale: number = 1;
  @Local private infoPressScale: number = 1;
  private favoriteAnimToken: number = 0;
  private lyricsMenuAnimToken: number = 0;
  private infoAnimToken: number = 0;
  private scroller: Scroller = new Scroller();
  private userScrolling: boolean = false;
  private autoScrolling: boolean = false;
  private followTimer: number = -1;
  private viewportTimer: number = -1;
  private initialScrollTimer: number = -1;
  private lyricsReloadTimer: number = -1;
  private scrollFallbackTimer: number = -1;
  private rebuildTimer: number = -1;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.userScrolling = false;
    this.autoScrolling = false;
    this.lyricLines = this.vm.lyricsLines.slice();
    this.updateMetrics();
    this.initialScrollTimer = setTimeout(() => {
      this.initialScrollTimer = -1;
      if (this.disposed) {
        return;
      }
      this.scrollToCurrent();
    }, LYRIC_INITIAL_SCROLL_DELAY_MS);
  }

  aboutToDisappear(): void {
    this.favoriteAnimToken++;
    this.lyricsMenuAnimToken++;
    this.infoAnimToken++;
    this.disposed = true;
    this.userScrolling = false;
    this.autoScrolling = false;
    this.cancelFollowTimer();
    this.cancelViewportTimer();
    this.cancelScrollTimers();
    if (this.rebuildTimer >= 0) {
      clearTimeout(this.rebuildTimer);
      this.rebuildTimer = -1;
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
      this.scrollToCurrent();
    }, LYRIC_RECENTER_DELAY_MS);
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
    if (this.embedded) {
      return Theme.PAGE_PADDING + 8;
    }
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
    const token: number = ++this.favoriteAnimToken;
    this.getUIContext().animateTo({
      duration: FAVORITE_POP_UP_MS,
      curve: Theme.EASE,
      onFinish: () => {
        if (token !== this.favoriteAnimToken) {
          return;
        }
        this.getUIContext().animateTo({
          duration: FAVORITE_POP_DOWN_MS,
          curve: Theme.EASE
        }, () => {
          this.favoriteScale = 1;
        });
      }
    }, () => {
      this.favoriteScale = FAVORITE_POP_SCALE;
    });
  }

  private playLyricsMenuPress(): void {
    const token: number = ++this.lyricsMenuAnimToken;
    this.getUIContext().animateTo({
      duration: LYRICS_MENU_PRESS_MS,
      curve: Theme.EASE,
      onFinish: () => {
        if (token !== this.lyricsMenuAnimToken) {
          return;
        }
        this.getUIContext().animateTo({
          duration: LYRICS_MENU_RETURN_MS,
          curve: Theme.EASE
        }, () => {
          this.lyricsMenuPressScale = 1;
        });
      }
    }, () => {
      this.lyricsMenuPressScale = LYRICS_MENU_PRESS_SCALE;
    });
  }

  private playInfoPress(): void {
    const token: number = ++this.infoAnimToken;
    this.getUIContext().animateTo({
      duration: INFO_PRESS_MS,
      curve: Theme.EASE,
      onFinish: () => {
        if (token !== this.infoAnimToken) {
          return;
        }
        this.getUIContext().animateTo({
          duration: INFO_RETURN_MS,
          curve: Theme.EASE
        }, () => {
          this.infoPressScale = 1;
        });
      }
    }, () => {
      this.infoPressScale = INFO_PRESS_SCALE;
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
    return height < COMPACT_SCREEN_HEIGHT_VP ? LYRIC_FOCUS_LIFT / 2 : LYRIC_FOCUS_LIFT;
  }

  @Monitor('currentLyricIndex')
  onLyricIndexChange(mon?: IMonitor): void {
    if (this.userScrolling) {
      return;
    }
    // 立即跟随：取消启动延迟，避免随后又补一次滚动
    this.cancelInitialScrollTimer();
    this.scrollToCurrent();
  }

  /** 播放/暂停切换时无论是否手动滑过歌词，都立即回到当前高亮行。 */
  @Monitor('vm.isPlaying')
  onPlayStateChange(mon?: IMonitor): void {
    this.userScrolling = false;
    this.cancelFollowTimer();
    this.scrollToCurrent();
  }

  @Monitor('songId')
  onSongChanged(mon?: IMonitor): void {
    this.userScrolling = false;
    this.cancelFollowTimer();
    // 瞬移回顶同样是程序化滚动：不能让它被当成用户滑动而启动 3 秒回中
    this.autoScrolling = true;
    this.armScrollFlagFallback();
    try {
      this.scroller.scrollToIndex(0, false);
    } catch (err) { // silent-ok: 歌词列表尚未重建时忽略
      this.autoScrolling = false;
      this.cancelScrollFallbackTimer();
    }
  }

  /** 歌词行替换/清空（换歌、切换歌词源）后按当前播放位置重新定位。 */
  @Monitor('vm.lyricsLines')
  onLyricsContentChanged(mon?: IMonitor): void {
    this.lyricLines = this.vm.lyricsLines.slice();
    this.cancelScrollTimers();
    this.userScrolling = false;
    this.cancelFollowTimer();
    this.autoScrolling = false;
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
    // 刷新本地镜像；普通回前台内容不变时 ForEach key 不变，不会重建行。
    this.lyricLines = this.vm.lyricsLines.slice();
    this.userScrolling = false;
    this.autoScrolling = false;
    this.cancelFollowTimer();
    this.cancelViewportTimer();
    // 后台期间安排的滚动可能已在不可渲染时失败，这里统一作废后重新居中。
    this.cancelScrollTimers();
    this.updateMetrics();
    this.scheduleRecenter();
  }

  /**
   * 后台期间歌词确实变化：等视图挂载后卸载/重挂歌词 List。
   * 普通回前台与页面切换不触发，因此不会闪烁；重挂间隔很短，只清掉 List/ForEach 缓存的旧行。
   */
  @Monitor('vm.lyricsRebuildSeq')
  onLyricsRebuild(mon?: IMonitor): void {
    this.lyricLines = this.vm.lyricsLines.slice();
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
        this.scheduleRecenter();
      }, LYRIC_REMOUNT_DELAY_MS);
    }, LYRIC_REBUILD_DELAY_MS);
  }

  /** 立即滚动到目标行；换行不改变数据源，可直接滚动，再由字号过渡微调。 */
  private scrollToIndex(index: number): void {
    if (this.disposed || index < 0 || index >= this.lyricLines.length) {
      this.autoScrolling = false;
      return;
    }
    this.autoScrolling = true;
    this.armScrollFlagFallback();
    try {
      this.scroller.scrollToIndex(index, true, ScrollAlign.CENTER, {
        extraOffset: LengthMetrics.vp(this.focusLift() + this.lyricsTopInset() / 2)
      });
    } catch (err) { // silent-ok: 列表尚未绑定或索引越界时忽略，下一行变化会重新滚动
      this.autoScrolling = false;
      this.cancelScrollFallbackTimer();
      return;
    }
  }

  /** 兜底清除程序化滚动标记；正常路径由 onScrollStop 负责清除。 */
  private armScrollFlagFallback(): void {
    this.cancelScrollFallbackTimer();
    this.scrollFallbackTimer = setTimeout(() => {
      this.scrollFallbackTimer = -1;
      if (this.disposed) {
        return;
      }
      this.autoScrolling = false;
    }, LYRIC_SCROLL_FLAG_FALLBACK_MS);
  }

  private cancelScrollTimers(): void {
    this.cancelInitialScrollTimer();
    if (this.lyricsReloadTimer >= 0) {
      clearTimeout(this.lyricsReloadTimer);
      this.lyricsReloadTimer = -1;
    }
    this.cancelScrollFallbackTimer();
  }

  private cancelInitialScrollTimer(): void {
    if (this.initialScrollTimer >= 0) {
      clearTimeout(this.initialScrollTimer);
      this.initialScrollTimer = -1;
    }
  }

  private cancelScrollFallbackTimer(): void {
    if (this.scrollFallbackTimer >= 0) {
      clearTimeout(this.scrollFallbackTimer);
      this.scrollFallbackTimer = -1;
    }
  }

  private scrollToCurrent(): void {
    // 歌词行刚替换：布局仍是旧行，交给 onLyricsContentChanged 的延迟滚动统一处理
    if (this.lyricsReloadTimer >= 0) {
      return;
    }
    const index: number = this.vm.currentLyricIndex;
    if (index < 0 || index >= this.lyricLines.length) {
      return;
    }
    this.scrollToIndex(index);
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
      this.userScrolling = false;
      this.scrollToCurrent();
    }, LYRIC_FOLLOW_RESUME_MS);
  }

  private lineSize(index: number): number {
    if (index === this.currentLyricIndex) {
      return Theme.F_LYRIC_CURRENT;
    }
    return Theme.F_LYRIC;
  }

  private lineColor(index: number): string {
    if (index === this.currentLyricIndex) {
      return Theme.TEXT_1;
    }
    return Theme.TEXT_2;
  }

  private onLineTap(index: number): void {
    const lines: LyricsLine[] = this.lyricLines;
    if (index < 0 || index >= lines.length) {
      return;
    }
    this.userScrolling = false;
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

  build() {
    Stack() {
      // 歌词为空时卸载列表；后台切歌后通过 listVisible 卸载重挂，清掉缓存的旧行。
      if (this.listVisible && this.lyricLines.length > 0) {
        List({ scroller: this.scroller }) {
          ForEach(this.lyricLines, (line: LyricsLine, index: number) => {
            ListItem() {
              Text(line.text)
                .width('100%')
                .fontSize(this.lineSize(index))
                .fontWeight(index === this.currentLyricIndex ? FontWeight.Bold : FontWeight.Regular)
                .fontColor(this.lineColor(index))
                .textAlign(TextAlign.Center)
                .padding({
                  left: this.textSidePadding,
                  right: this.textSidePadding,
                  top: Theme.LYRIC_LINE_GAP,
                  bottom: Theme.LYRIC_LINE_GAP
                })
                // 高亮行字号/颜色短促缓动，避免换行时瞬间跳变
                .animation({ duration: LYRIC_HIGHLIGHT_MS, curve: Theme.EASE })
                .accessibilityRole(AccessibilityRoleType.BUTTON)
                .accessibilityDescription(I18n.t('seek_to_lyric_a11y'))
                .accessibilityLevel('yes')
                .onClick(() => {
                  this.onLineTap(index);
                })
            }
          }, (line: LyricsLine, index: number) =>
            `${this.songId}_${index}_${line.startTime}_${line.text}`)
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
          if (!this.autoScrolling) {
            this.userScrolling = true;
            this.cancelFollowTimer();
          }
        })
        .onScrollStop(() => {
          // 程序化滚动结束：只清标记，绝不能当作手动滑动去启动 3 秒回中
          if (this.autoScrolling) {
            this.autoScrolling = false;
            this.cancelScrollFallbackTimer();
            return;
          }
          // 只有用户确实接管过列表才回中；孤立的程序化 stop 不触发
          if (this.userScrolling) {
            this.startFollowTimer();
          }
        })
        .onTouch((event: TouchEvent) => {
          if (event.type === TouchType.Down) {
            // 用户一旦触摸即接管：即使程序化滚动尚未结束，也立即交还控制权
            this.autoScrolling = false;
            this.cancelScrollFallbackTimer();
            this.userScrolling = true;
            this.cancelFollowTimer();
          } else if ((event.type === TouchType.Up || event.type === TouchType.Cancel) &&
            this.userScrolling) {
            this.startFollowTimer();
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

            Column({ space: LYRIC_TITLE_GAP }) {
              Text(I18n.displaySongTitle(this.vm.currentSong()?.title ?? ''))
                .width('100%')
                .fontSize(Theme.F_SONG)
                .fontWeight(FontWeight.Bold)
                .fontColor(Theme.TEXT_1)
                .textAlign(TextAlign.Start)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.MARQUEE })
                .marqueeOptions({ start: true, fadeout: true })
                .textShadow({ radius: LYRIC_TEXT_SHADOW_RADIUS, color: Theme.TEXT_SHADOW, offsetX: 0, offsetY: 1 })
                .accessibilityDescription(I18n.t('open_song_meta_a11y'))
                .accessibilityRole(AccessibilityRoleType.BUTTON)
                .accessibilityLevel('yes')
                .onClick(() => {
                  this.playInfoPress();
                  this.onOpenSongMeta();
                })
              Text(I18n.displayArtist(this.vm.currentSong()?.artist ?? ''))
                .width('100%')
                .fontSize(Theme.F_SECONDARY)
                .fontColor(Theme.TEXT_2)
                .textAlign(TextAlign.Start)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .textShadow({ radius: LYRIC_TEXT_SHADOW_RADIUS, color: Theme.TEXT_SHADOW, offsetX: 0, offsetY: 1 })
                .accessibilityDescription(I18n.t('open_song_meta_a11y'))
                .accessibilityRole(AccessibilityRoleType.BUTTON)
                .accessibilityLevel('yes')
                .onClick(() => {
                  this.playInfoPress();
                  this.onOpenSongMeta();
                })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            .scale({
              x: this.infoPressScale,
              y: this.infoPressScale,
              centerX: '0%',
              centerY: '50%'
            })

            if (this.songId.length > 0 && !this.vm.isOnlinePlayback()) {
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

      // 普通竖屏的歌词按钮在 Dock 倍速行内，避免被 Dock 的命中测试遮挡。
      if (this.vm.currentSong() !== undefined &&
        (this.wide || this.embedded || this.compactLyrics())) {
        TapButton({
          iconName: 'lyrics',
          hitSize: Theme.HIT_SIZE_LARGE,
          visualSize: LYRIC_MENU_VISUAL,
          bg: Theme.TRANSPARENT,
          iconSize: HEADER_ACTION_ICON_SIZE,
          color: this.lyricsButtonColor(),
          strokeWidth: Theme.ICON_STROKE_THIN,
          accessibilityLabel: I18n.t('lyrics_menu'),
          onTap: () => {
            this.playLyricsMenuPress();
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
