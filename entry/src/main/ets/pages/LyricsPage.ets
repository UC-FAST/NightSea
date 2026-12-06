import { Theme } from '../common/Theme';
import { LyricsLine } from '../model/Lyrics';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';
import { Icon } from '../common/Icons';
import { PageEdgeFade, EDGE_FADE_TOP_BASE, EDGE_FADE_INFO_TAIL } from '../components/PageEdgeFade';
import { playerDockHeightVp } from '../components/PlayerDock';
import { TapButton } from '../components/TapButton';
import { COMPACT_SCREEN_HEIGHT_VP } from '../common/DisplaySize';
import { resolveWindowHeightVp, resolveWindowWidthVp } from '../common/WindowMetrics';
import { LAYOUT_EPSILON } from '../common/LayoutConstants';
import { I18n } from '../common/I18n';
import { LengthMetrics } from '@kit.ArkUI';
import { LYRIC_RECENTER_DELAY_MS } from '../common/Timing';

const LYRIC_FOCUS_LIFT: number = 96;
const LYRIC_FOCUS_LIFT_WIDE: number = 48;
const LYRIC_BLANK_RATIO_WIDE: number = 0.3;
const LYRIC_BLANK_MIN: number = 72;
const LYRIC_BLANK_MAX: number = 240;
const LYRIC_INITIAL_SCROLL_DELAY_MS: number = 60;
const LYRIC_LAYOUT_DELAY_MS: number = 30;
const LYRIC_SCROLL_SETTLE_MS: number = 350;
const LYRIC_FOLLOW_RESUME_MS: number = 3000;
const LYRIC_EMPTY_GAP: number = 14;
const LYRIC_EMPTY_ICON_SIZE: number = 34;
const LYRIC_REFRESH_ICON_SIZE: number = 20;
const LYRIC_REFRESH_TEXT_GAP: number = 6;
const LYRIC_REFRESH_PADDING_X: number = 18;
const LYRIC_REFRESH_PADDING_Y: number = 11;
const LYRIC_GRADIENT_ANGLE: number = 160;

const LYRIC_HEADER_COVER_SIZE: number = 48;
const LYRIC_HEADER_COVER_GAP: number = 12;
const LYRIC_TITLE_GAP: number = 3;
const LYRIC_TEXT_SHADOW_RADIUS: number = 8;
const LYRIC_BOTTOM_PADDING: number = 18;
const LYRIC_MAX_TEXT_WIDTH: number = 620;
/** 外屏短屏：顶栏下缘（Theme.LYRIC_HEADER_SPACE，与 PlayerTopBar 高度同步）到控件层上缘之间全部作为歌词区。 */
const COMPACT_FADE_TAIL: number = 8;
const COMPACT_EMPTY_GAP: number = 10;
const COMPACT_EMPTY_ICON: number = 26;
const COMPACT_REFRESH_PADDING_X: number = 14;
const COMPACT_REFRESH_PADDING_Y: number = 9;
const LYRIC_MENU_VISUAL: number = 36;
const LYRIC_MENU_DOCK_CLEARANCE: number = 2;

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
  @Local private blankHeight: number = 240;
  /** 紧凑模式可视区：顶栏下缘到控件层上缘，供歌词聚焦与空态居中。 */
  @Local private compactBandTop: number = 0;
  @Local private compactBandHeight: number = 0;
  @Local private compactTopBlank: number = 0;
  @Local private compactBottomBlank: number = 0;
  @Local private textSidePadding: number = Theme.LYRIC_SIDE_PADDING;
  @Local private refreshPressed: boolean = false;
  /** 顶部歌曲信息（封面 + 歌名/歌手）的底部，用于延长顶部渐隐。 */
  @Local private headerInfoBottomVp: number = 0;
  private scroller: Scroller = new Scroller();
  private userScrolling: boolean = false;
  private autoScrolling: boolean = false;
  private followTimer: number = -1;
  private viewportTimer: number = -1;
  private initialScrollTimer: number = -1;
  private lyricsReloadTimer: number = -1;
  private scrollFrameTimer: number = -1;
  private scrollSettleTimer: number = -1;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.userScrolling = false;
    this.autoScrolling = false;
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
    this.disposed = true;
    this.userScrolling = false;
    this.autoScrolling = false;
    this.cancelFollowTimer();
    this.cancelViewportTimer();
    this.cancelScrollTimers();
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

  /** 顶部渐隐：紧凑模式只覆盖顶栏；其余优先使用 Index 下发的统一值。 */
  private topFadeHeight(): number {
    if (this.compactLyrics()) {
      return this.safeTop + Theme.LYRIC_HEADER_SPACE + COMPACT_FADE_TAIL;
    }
    if (this.edgeFadeHeight > 0) {
      return this.edgeFadeHeight;
    }
    const base: number = this.safeTop + EDGE_FADE_TOP_BASE;
    const target: number = this.headerInfoBottomVp > 0
      ? this.headerInfoBottomVp + EDGE_FADE_INFO_TAIL
      : base;
    return Math.max(base, target);
  }

  /** 底部渐隐：紧凑模式只覆盖控件层高度，让歌词区不被压暗。 */
  private bottomFadeHeight(): number {
    if (this.compactLyrics()) {
      return playerDockHeightVp(this.viewportHeight(), true);
    }
    return this.topFadeHeight();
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
    this.scroller.scrollToIndex(0, false);
  }

  /** 歌词行替换/清空（换歌、切换歌词源）后按当前播放位置重新定位。 */
  @Monitor('vm.lyricsLines')
  onLyricsContentChanged(mon?: IMonitor): void {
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
    }, LYRIC_LAYOUT_DELAY_MS);
  }

  private scrollToIndex(index: number): void {
    this.autoScrolling = true;
    // 等一帧，确保新歌词已经完成布局再滚动
    this.scrollFrameTimer = setTimeout(() => {
      this.scrollFrameTimer = -1;
      if (this.disposed || index < 0 || index >= this.vm.lyricsLines.length) {
        this.autoScrolling = false;
        return;
      }
      this.scroller.scrollToIndex(index, true, ScrollAlign.CENTER, {
        extraOffset: LengthMetrics.vp(this.focusLift())
      });
      this.scrollSettleTimer = setTimeout(() => {
        this.scrollSettleTimer = -1;
        if (this.disposed) {
          return;
        }
        this.autoScrolling = false;
      }, LYRIC_SCROLL_SETTLE_MS);
    }, LYRIC_LAYOUT_DELAY_MS);
  }

  private cancelScrollTimers(): void {
    if (this.initialScrollTimer >= 0) {
      clearTimeout(this.initialScrollTimer);
      this.initialScrollTimer = -1;
    }
    if (this.lyricsReloadTimer >= 0) {
      clearTimeout(this.lyricsReloadTimer);
      this.lyricsReloadTimer = -1;
    }
    if (this.scrollFrameTimer >= 0) {
      clearTimeout(this.scrollFrameTimer);
      this.scrollFrameTimer = -1;
    }
    if (this.scrollSettleTimer >= 0) {
      clearTimeout(this.scrollSettleTimer);
      this.scrollSettleTimer = -1;
    }
  }

  private scrollToCurrent(): void {
    const index: number = this.vm.currentLyricIndex;
    if (index < 0 || index >= this.vm.lyricsLines.length) {
      return;
    }
    this.scrollToIndex(index);
  }

  private scrollToCurrentAfterReload(): void {
    const count: number = this.vm.lyricsLines.length;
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
    const lines: LyricsLine[] = this.vm.lyricsLines;
    if (index < 0 || index >= lines.length) {
      return;
    }
    this.userScrolling = false;
    this.cancelFollowTimer();
    this.vm.seekToLyricLine(index, lines[index].startTime);
    if (!this.vm.isPlaying) {
      this.vm.resume();
    }
    this.scrollToCurrent();
  }

  build() {
    Stack() {
      // 歌词为空时卸载列表，确保清除歌词后不残留已渲染行。
      if (this.vm.lyricsLines.length > 0) {
        List({ scroller: this.scroller }) {
          ForEach(this.vm.lyricsLines, (line: LyricsLine, index: number) => {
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
        .height('100%')
        .position({ x: 0, y: 0 })
        .contentStartOffset(this.compactLyrics() ? this.compactTopBlank : this.blankHeight)
        .contentEndOffset(this.compactLyrics() ? this.compactBottomBlank : this.blankHeight)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .onScrollStart(() => {
          if (!this.autoScrolling) {
            this.userScrolling = true;
            this.cancelFollowTimer();
          }
        })
        .onScrollStop(() => {
          if (!this.autoScrolling) {
            this.startFollowTimer();
          }
        })
      }

      // 歌词在渐隐下层；顶部信息、加载/空状态在渐隐上层
      PageEdgeFade({
        topHeight: this.topFadeHeight(),
        bottomHeight: this.bottomFadeHeight()
      })

      if (this.vm.lyricsLoading && !this.vm.lyricsCleared && this.vm.lyricsLines.length === 0) {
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

      if ((!this.vm.lyricsLoading || this.vm.lyricsCleared) && this.vm.lyricsLines.length === 0) {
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
          Row() {
            Icon({ name: 'refresh', iconSize: LYRIC_REFRESH_ICON_SIZE, color: Theme.TEXT_1 })
            Text($r('app.string.lyrics_search_retry'))
              .fontSize(Theme.F_SECONDARY)
              .fontColor(Theme.TEXT_1)
              .margin({ left: LYRIC_REFRESH_TEXT_GAP })
          }
          .padding({
            left: this.compactLyrics() ? COMPACT_REFRESH_PADDING_X : LYRIC_REFRESH_PADDING_X,
            right: this.compactLyrics() ? COMPACT_REFRESH_PADDING_X : LYRIC_REFRESH_PADDING_X,
            top: this.compactLyrics() ? COMPACT_REFRESH_PADDING_Y : LYRIC_REFRESH_PADDING_Y,
            bottom: this.compactLyrics() ? COMPACT_REFRESH_PADDING_Y : LYRIC_REFRESH_PADDING_Y
          })
          .borderRadius(Theme.R_FULL)
          .linearGradient({
            angle: LYRIC_GRADIENT_ANGLE,
            colors: [[Theme.GLASS_L2, 0.0], [Theme.GLASS_L1, 1.0]]
          })
          .border({ width: 1, color: Theme.STROKE })
          .accessibilityText(I18n.t('lyrics_search_retry'))
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityLevel('yes')
          .accessibilityGroup(true)
          .scale({ x: this.refreshPressed ? Theme.PRESS_CONTROL : 1, y: this.refreshPressed ? Theme.PRESS_CONTROL : 1 })
          .animation({ duration: Theme.D_PRESS, curve: Theme.EASE })
          .onTouch((event: TouchEvent) => {
            if (event.type === TouchType.Down) {
              this.refreshPressed = true;
            } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
              this.refreshPressed = false;
            }
          })
          .onClick(() => {
            this.vm.lyrics.refreshLyrics();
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
              .width(LYRIC_HEADER_COVER_SIZE)
              .height(LYRIC_HEADER_COVER_SIZE)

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
              Text(I18n.displayArtist(this.vm.currentSong()?.artist ?? ''))
                .width('100%')
                .fontSize(Theme.F_SECONDARY)
                .fontColor(Theme.TEXT_2)
                .textAlign(TextAlign.Start)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .textShadow({ radius: LYRIC_TEXT_SHADOW_RADIUS, color: Theme.TEXT_SHADOW, offsetX: 0, offsetY: 1 })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .onAreaChange((oldArea: Area, newArea: Area) => {
            const bottom: number = Number(newArea.globalPosition.y) + Number(newArea.height);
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
          .width(LYRIC_HEADER_COVER_SIZE)
          .height(LYRIC_HEADER_COVER_SIZE)
          .position({ x: Theme.PAGE_PADDING, y: this.safeTop + Theme.LYRIC_HEADER_SPACE })
      }

      // 普通竖屏的歌词按钮在 Dock 倍速行内，避免被 Dock 的命中测试遮挡。
      if (this.vm.currentSong() !== undefined && (this.wide || this.embedded || this.compactLyrics())) {
        TapButton({
          iconName: 'lyrics',
          hitSize: Theme.HIT_SIZE_LARGE,
          visualSize: LYRIC_MENU_VISUAL,
          bg: Theme.TRANSPARENT,
          iconSize: 22,
          color: Theme.TEXT_1,
          strokeWidth: 1.5,
          accessibilityLabel: I18n.t('lyrics_menu'),
          onTap: () => {
            this.onOpenLyricsMenu();
          }
        })
          .position({ x: '100%', y: '100%' })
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
