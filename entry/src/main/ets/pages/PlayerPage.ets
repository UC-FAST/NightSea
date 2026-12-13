import { Theme } from '../common/Theme';
import { Song } from '../model/Song';
import { CoverFrame } from '../model/CoverFrame';
import { Icon } from '../common/Icons';
import { Immersive } from '../common/Immersive';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';
import { COMPACT_HEIGHT_VP, coverDimensionVp } from '../common/DisplaySize';
import { resolveWindowHeightVp, resolveWindowWidthVp } from '../common/WindowMetrics';
import { LAYOUT_EPSILON } from '../common/LayoutConstants';
import { I18n } from '../common/I18n';
import {
  PLAYER_DOCK_EMBEDDED_HEIGHT, playerDockContentReserveVp, playerDockHeightVp
} from '../components/PlayerDock';
import { PageEdgeFade, EDGE_FADE_TOP_BASE } from '../components/PageEdgeFade';


const COVER_LIFT: number = 24;
const FAVORITE_POP_UP_MS: number = 110;
const FAVORITE_POP_DOWN_MS: number = 140;
const FAVORITE_POP_SCALE: number = 1.18;
const INFO_PRESS_MS: number = 90;
const INFO_RETURN_MS: number = 150;
const INFO_PRESS_SCALE: number = 0.94;
/** 外屏/短屏：缩小顶栏占位与信息区，封面按剩余高度收缩。 */
const COMPACT_HEADER_SPACER: number = 24;
const COMPACT_INFO_BLOCK: number = 56;
const COMPACT_COVER_MIN: number = 72;
const COMPACT_COVER_MAX: number = 130;
const COMPACT_INFO_MARGIN_TOP: number = 4;
const COMPACT_TITLE_SIZE: number = 18;
const COMPACT_ARTIST_SIZE: number = 13;
/** 横屏单页分栏时，标题/歌手/间距占用的高度估算。 */
const EMBEDDED_INFO_BLOCK: number = 84;
const MIN_EMBEDDED_COVER: number = 120;
/** 横屏单页分栏时封面的缩小系数。 */
const EMBEDDED_COVER_SCALE: number = 0.85;
const FAVORITE_BUTTON_SIZE: number = 48;
const FAVORITE_BUTTON_GAP: number = 16;
const INFO_MARGIN_TOP_COMPACT: number = 8;
const INFO_MARGIN_TOP_WIDE: number = 16;
const INFO_MARGIN_TOP: number = 24;
const TITLE_ARTIST_GAP: number = 6;
/** 播放页下滑关闭：手势启动距离、松手关闭位移与速度阈值。 */
const SWIPE_DOWN_START_DISTANCE_VP: number = 24;
const SWIPE_DOWN_CLOSE_DISTANCE_VP: number = 64;
const SWIPE_DOWN_CLOSE_VELOCITY_VP_S: number = 1000;


/**
 * 播放页内容。
 * 播放控件由 Index 中的 PlayerDock 固定承载，本页只保留封面、歌曲信息与底部占位。
 */
@ComponentV2
export struct PlayerPage {
  @Require @Param vm: PlayerViewModel;
  @Param safeTop: number = 44;
  @Param wide: boolean = false;
  /** 横屏单页分栏：嵌入左栏，播放控件由父级放在下方。 */
  @Param embedded: boolean = false;
  /** 由 Index 根据歌词页顶部信息计算的统一渐隐高度。 */
  @Param edgeFadeHeight: number = 0;
  /** 外屏/短屏：使用按高度收缩的紧凑播放页。 */
  @Param compactScreen: boolean = false;
  /** 当前窗口宽度（vp）：封面与右侧 Dock 预留按窗口计算。 */
  @Param windowWidthVp: number = 0;
  /** 当前窗口高度（vp）：封面按窗口高度收缩。 */
  @Param windowHeightVp: number = 0;
  /** 根 Stack 在窗口中的原点，用于把播放页封面换算成根层坐标。 */
  @Param rootOriginX: number = 0;
  @Param rootOriginY: number = 0;
  @Event onOpenLyrics: () => void = () => {
  };
  @Event onOpenSongMeta: () => void = () => {
  };
  @Event onCoverFrame: (frame: CoverFrame) => void = () => {
  };
  /** 下滑关闭播放页：由 Index 复用返回手势的收起动画。 */
  @Event onSwipeDown: () => void = () => {
  };

  build() {
    PlayerView({
      vm: this.vm,
      safeTop: this.safeTop,
      wide: this.wide,
      embedded: this.embedded,
      edgeFadeHeight: this.edgeFadeHeight,
      compactScreen: this.compactScreen,
      windowWidthVp: this.windowWidthVp,
      windowHeightVp: this.windowHeightVp,
      rootOriginX: this.rootOriginX,
      rootOriginY: this.rootOriginY,
      onOpenLyrics: this.onOpenLyrics,
      onOpenSongMeta: this.onOpenSongMeta,
      onCoverFrame: this.onCoverFrame
    })
      .gesture(
        PanGesture({ fingers: 1, direction: PanDirection.Down, distance: SWIPE_DOWN_START_DISTANCE_VP })
          .onActionEnd((event: GestureEvent) => {
            if (event.offsetY >= SWIPE_DOWN_CLOSE_DISTANCE_VP ||
              event.velocityY >= SWIPE_DOWN_CLOSE_VELOCITY_VP_S) {
              this.onSwipeDown();
            }
          })
      )
  }
}

/**
 * 播放页内容。
 * 独立成 @Component 并直接 @Param vm，确保 Swiper 内的内容
 * 在 positionMs / currentIndex 等属性变化时能独立刷新（@Builder 会被 Swiper 缓存）。
 */
@ComponentV2
struct PlayerView {
  @Require @Param vm: PlayerViewModel;
  @Param safeTop: number = 44;
  @Param wide: boolean = false;
  /** 横屏单页分栏：嵌入左栏，播放控件由父级放在下方。 */
  @Param embedded: boolean = false;
  /** 由 Index 根据歌词页顶部信息计算的统一渐隐高度。 */
  @Param edgeFadeHeight: number = 0;
  /** 外屏/短屏：使用按高度收缩的紧凑播放页。 */
  @Param compactScreen: boolean = false;
  /** 当前窗口宽度（vp）：封面与右侧 Dock 预留按窗口计算。 */
  @Param windowWidthVp: number = 0;
  /** 当前窗口高度（vp）：封面按窗口高度收缩。 */
  @Param windowHeightVp: number = 0;
  /** 根 Stack 在窗口中的原点，用于把播放页封面换算成根层坐标。 */
  @Param rootOriginX: number = 0;
  @Param rootOriginY: number = 0;
  /** 收藏歌单版本：播放页收藏切换后心形立即重建。 */
  @Event onOpenLyrics: () => void = () => {
  };
  @Event onOpenSongMeta: () => void = () => {
  };
  @Event onCoverFrame: (frame: CoverFrame) => void = () => {
  };
  @Local private contentWidth: number = 0;
  @Local private favoriteScale: number = 1;
  @Local private infoPressScale: number = 1;
  private favoriteAnimToken: number = 0;
  private pageOriginX: number = 0;
  private pageOriginY: number = 0;
  private pageOriginReady: boolean = false;
  private coverGlobalX: number = 0;
  private coverGlobalY: number = 0;
  private coverOriginReady: boolean = false;
  private coverOriginDirty: boolean = false;
  private coverFrameTimer: number = -1;

  aboutToDisappear(): void {
    this.favoriteAnimToken++;
    if (this.coverFrameTimer >= 0) {
      clearTimeout(this.coverFrameTimer);
      this.coverFrameTimer = -1;
    }
  }

  private viewportWidth(): number {
    return resolveWindowWidthVp(this.windowWidthVp, this.getUIContext());
  }

  private viewportHeight(): number {
    return resolveWindowHeightVp(this.windowHeightVp, this.getUIContext());
  }

  /** 页面根节点原点：与封面全局坐标相减，得到与 Swiper 页面偏移无关的封面坐标。 */
  private updatePageOrigin(area: Area): void {
    this.pageOriginX = Number(area.globalPosition.x);
    this.pageOriginY = Number(area.globalPosition.y);
    this.pageOriginReady = true;
    this.scheduleCoverFrame();
  }

  private updateCoverOrigin(area: Area): void {
    this.coverGlobalX = Number(area.globalPosition.x);
    this.coverGlobalY = Number(area.globalPosition.y);
    this.coverOriginReady = true;
    this.coverOriginDirty = true;
    this.scheduleCoverFrame();
  }

  /** 合并同一轮布局里的页面/封面两次 onAreaChange，避免用一旧一新的坐标中间态。 */
  private scheduleCoverFrame(): void {
    if (this.coverFrameTimer >= 0) {
      clearTimeout(this.coverFrameTimer);
    }
    this.coverFrameTimer = setTimeout(() => {
      this.coverFrameTimer = -1;
      // 只有封面自身尺寸/位置变化才需要上报，避免页面原点变化单独触发错误中间态。
      if (!this.coverOriginDirty || !this.pageOriginReady || !this.coverOriginReady) {
        return;
      }
      this.coverOriginDirty = false;
      this.flushCoverFrame();
    }, 0);
  }

  private flushCoverFrame(): void {
    if (!this.pageOriginReady || !this.coverOriginReady) {
      return;
    }
    // 非嵌入播放页的页面根节点在根层原点；嵌入左栏需补回页面根节点相对根层的偏移。
    const pageRootX: number = this.embedded ? this.pageOriginX - this.rootOriginX : 0;
    const pageRootY: number = this.embedded ? this.pageOriginY - this.rootOriginY : 0;
    this.onCoverFrame({
      x: this.coverGlobalX - this.pageOriginX + pageRootX,
      // onAreaChange 不含祖先 translate，补回封面上移量。
      y: this.coverGlobalY - this.pageOriginY + pageRootY - this.coverLift(),
      size: this.coverDimension()
    });
  }

  /** 宽屏时右侧播放控件栏占用的宽度（vp）。 */
  private dockSpace(): number {
    return this.viewportWidth() * Theme.DOCK_WIDTH_RATIO;
  }

  /** 竖屏内容区预留：只预留 DockBody 高度，保持倍速入口加入前的内容位置。 */
  private dockReserveVp(): number {
    return playerDockContentReserveVp(this.viewportHeight(), this.compactOuter());
  }

  /** 与歌词页共用的统一渐隐高度；无共享值时使用顶部基础高度。 */
  private fadeHeight(): number {
    return this.edgeFadeHeight > 0
      ? this.edgeFadeHeight : this.safeTop + EDGE_FADE_TOP_BASE;
  }

  private compact(): boolean {
    return this.wide && this.viewportHeight() < COMPACT_HEIGHT_VP;
  }

  /** 外屏/短屏（窄而矮）：按剩余高度收缩封面与信息区。 */
  private compactOuter(): boolean {
    return this.compactScreen && !this.wide;
  }

  private compactCoverDimension(): number {
    const width: number = this.viewportWidth();
    const height: number = this.viewportHeight();
    const dock: number = playerDockHeightVp(height, true);
    const available: number = height - this.safeTop - COMPACT_HEADER_SPACER - COMPACT_INFO_BLOCK - dock;
    const maxByWidth: number = width - Theme.PAGE_PADDING * 2;
    return Math.max(COMPACT_COVER_MIN,
      Math.min(COMPACT_COVER_MAX, Math.min(available, maxByWidth)));
  }

  /** 封面尺寸：窄屏按窗口宽/高取方形；宽屏按可用高度与栏宽收缩，避免把信息区挤出窗口。 */
  private coverDimension(): number {
    const width: number = this.viewportWidth();
    const height: number = this.viewportHeight();
    if (this.compactOuter()) {
      return this.compactCoverDimension();
    }
    if (!this.wide) {
      return coverDimensionVp(width, height, false);
    }
    if (!this.embedded) {
      return coverDimensionVp(width, height, true);
    }
    // 父级把「封面 + 信息 + 控件」整体垂直居中，上下留白相等；
    // 因此按两侧各预留一个顶栏高度来收缩封面，居中后不会与顶栏重叠。
    const topBar: number = this.safeTop + Theme.TOP_BAR_HEIGHT;
    const available: number = height - topBar * 2 - EMBEDDED_INFO_BLOCK - PLAYER_DOCK_EMBEDDED_HEIGHT;
    const columnWidth: number = this.contentWidth > 0 ? this.contentWidth : width * 0.5;
    const maxByColumn: number = Math.max(MIN_EMBEDDED_COVER, columnWidth - Theme.PAGE_PADDING * 2);
    return Math.max(MIN_EMBEDDED_COVER,
      Math.min(coverDimensionVp(width, height, true) * EMBEDDED_COVER_SCALE, available, maxByColumn));
  }

  /** 窄屏封面整体上移量；宽屏与短屏保持原位。 */
  private coverLift(): number {
    if (this.compactOuter()) {
      return 0;
    }
    return this.wide ? 0 : COVER_LIFT;
  }

  /** 横屏分栏时歌曲信息相对封面左边缘的留白。 */
  private coverInset(): number {
    if (!this.embedded || this.contentWidth <= 0) {
      return 0;
    }
    return Math.max(0, (this.contentWidth - this.coverDimension()) / 2);
  }

  private isFavorite(): boolean {
    const song: Song | undefined = this.vm.currentSong();
    return song !== undefined && this.vm.isFavoriteForUi(song.id);
  }

  private toggleFavorite(): void {
    const song: Song | undefined = this.vm.currentSong();
    if (song === undefined) {
      return;
    }
    this.vm.toggleFavorite(song.id);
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

  private infoDown(): void {
    if (this.vm.isOnlinePlayback()) {
      return;
    }
    this.getUIContext().animateTo({
      duration: INFO_PRESS_MS,
      curve: Theme.EASE
    }, () => {
      this.infoPressScale = INFO_PRESS_SCALE;
    });
  }

  private infoUp(): void {
    if (this.vm.isOnlinePlayback()) {
      return;
    }
    this.getUIContext().animateTo({
      duration: INFO_RETURN_MS,
      curve: Theme.EASE
    }, () => {
      this.infoPressScale = 1;
    });
  }

  @Builder
  CoverAndInfo() {
    Column() {
      Stack() {
        // 封面由 Index 共享封面统一绘制：这里只保留布局尺寸与热区，避免重复解码大图。
        Column()
          .width('100%')
          .height('100%')
      }
      .width(this.coverDimension())
      .height(this.coverDimension())
      // 播放页封面由外层共享封面统一绘制，页内封面只保留布局与点击热区
      .opacity(0)
      .hitTestBehavior(HitTestMode.None)
      .onAreaChange((oldValue: Area, newValue: Area) => {
        this.updateCoverOrigin(newValue);
      })

      Row() {
        Column({ space: TITLE_ARTIST_GAP }) {
          Text(I18n.displaySongTitle(this.vm.currentSong()?.title ?? ''))
            .width('100%')
            .fontSize(this.compactOuter() ? COMPACT_TITLE_SIZE : Theme.F_PLAYER_TITLE)
            .fontWeight(FontWeight.Bold)
            .fontColor(Theme.TEXT_1)
            .textAlign(TextAlign.Start)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.MARQUEE })
            .marqueeOptions({ start: true, fadeout: true })
            .textShadow({ radius: Theme.TEXT_SHADOW_RADIUS, color: Theme.TEXT_SHADOW, offsetX: 0, offsetY: Theme.TEXT_SHADOW_OFFSET_Y })
            .accessibilityDescription(I18n.t('open_song_meta_a11y'))
            .accessibilityRole(AccessibilityRoleType.BUTTON)
            .accessibilityLevel('yes')
            .onClick(() => {
              if (this.vm.isOnlinePlayback()) {
                return;
              }
              this.onOpenSongMeta();
            })

          Text(I18n.displayArtist(this.vm.currentSong()?.artist ?? ''))
            .width('100%')
            .fontSize(this.compactOuter() ? COMPACT_ARTIST_SIZE : Theme.F_PLAYER_ARTIST)
            .fontColor(Theme.TEXT_2)
            .textAlign(TextAlign.Start)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .textShadow({ radius: Theme.TEXT_SHADOW_RADIUS, color: Theme.TEXT_SHADOW, offsetX: 0, offsetY: Theme.TEXT_SHADOW_OFFSET_Y })
            .accessibilityDescription(I18n.t('open_song_meta_a11y'))
            .accessibilityRole(AccessibilityRoleType.BUTTON)
            .accessibilityLevel('yes')
            .onClick(() => {
              if (this.vm.isOnlinePlayback()) {
                return;
              }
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
        .onTouch((event: TouchEvent) => {
          if (event.type === TouchType.Down) {
            this.infoDown();
          } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
            this.infoUp();
          }
        })

        if (!this.vm.isOnlinePlayback()) {
          Button({ type: ButtonType.Normal, stateEffect: false }) {
            Icon({
              name: this.isFavorite() ? 'heart-fill' : 'heart',
            iconSize: this.compactOuter() ? Theme.ACTION_ICON : Theme.ICON_SIZE_DEFAULT,
            color: this.isFavorite() ? Theme.ACCENT : Theme.TEXT_2,
            strokeWidth: 1.8
          })
            .scale({ x: this.favoriteScale, y: this.favoriteScale })
        }
        .width(this.compactOuter() ? Theme.HIT_SIZE : FAVORITE_BUTTON_SIZE)
        .height(this.compactOuter() ? Theme.HIT_SIZE : FAVORITE_BUTTON_SIZE)
        .borderRadius(Theme.R_FULL)
        .systemMaterial(Immersive.control())
        .backgroundColor(Immersive.isAvailable()
          ? Color.Transparent
          : (this.isFavorite() ? Theme.ACCENT_LT_GLOW : Theme.WHITE_05))
        .border({
          width: Immersive.isAvailable() ? 0 : (this.isFavorite() ? Theme.HAIRLINE_WIDTH : 0),
          color: Theme.STROKE_ACCENT
        })
        .margin({ left: FAVORITE_BUTTON_GAP })
        .accessibilityText(this.isFavorite() ? I18n.t('unfavorite_a11y') : I18n.t('favorite'))
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityLevel('yes')
        .onClick(() => {
          this.toggleFavorite();
        })
        }
      }
      .width(this.embedded ? '100%' : this.coverDimension())
      .padding({ left: this.embedded ? this.coverInset() : 0, right: this.embedded ? Theme.PAGE_PADDING : 0 })
      .margin({
        top: this.compactOuter()
          ? COMPACT_INFO_MARGIN_TOP
          : (this.compact() ? INFO_MARGIN_TOP_COMPACT : (this.wide ? INFO_MARGIN_TOP_WIDE : INFO_MARGIN_TOP))
      })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .onAreaChange((oldValue: Area, newValue: Area) => {
      const width: number = Number(newValue.width);
      if (width > 0 && Math.abs(width - this.contentWidth) > LAYOUT_EPSILON) {
        this.contentWidth = width;
      }
    })
    .translate({ y: -this.coverLift() })
  }

  build() {
    if (this.embedded) {
      // 横屏单页分栏：不预留顶栏占位，由父级 Column 把本页与下方的播放控件
      // 作为一组整体垂直居中；渐隐层由 Index 在两者外层统一提供。
      Column() {
        this.CoverAndInfo()
      }
      .width('100%')
      .onAreaChange((oldValue: Area, newValue: Area) => {
        this.updatePageOrigin(newValue);
      })
    } else {
      Stack() {
        PageEdgeFade({
          topHeight: this.fadeHeight(),
          bottomHeight: this.fadeHeight()
        })

        Column() {
          Row().height(this.compactOuter() ? COMPACT_HEADER_SPACER : Theme.TOP_BAR_HEIGHT)

          Column() {
            this.CoverAndInfo()
          }
          .layoutWeight(1)
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .justifyContent(FlexAlign.Center)

          if (!this.wide) {
            Row().height(this.dockReserveVp())
          }
        }
        .width('100%')
        .height('100%')
        .padding({ top: this.safeTop, right: this.wide ? this.dockSpace() : 0 })
      }
      .width('100%')
      .height('100%')
      .onAreaChange((oldValue: Area, newValue: Area) => {
        this.updatePageOrigin(newValue);
      })
    }
  }
}

