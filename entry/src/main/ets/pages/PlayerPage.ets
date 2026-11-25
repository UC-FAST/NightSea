import { mediaquery } from '@kit.ArkUI';
import { Theme } from '../common/Theme';
import { Song } from '../model/Song';
import { CoverFrame } from '../model/CoverFrame';
import { Icon } from '../common/Icons';
import { Immersive } from '../common/Immersive';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';
import { CoverArt } from '../components/CoverArt';
import { COMPACT_HEIGHT_VP, coverDimensionVp, displayWidthPx, displayHeightPx } from '../common/DisplaySize';
import { LAYOUT_EPSILON } from '../common/LayoutConstants';
import { I18n } from '../common/I18n';
import { PLAYER_DOCK_HEIGHT, playerDockHeightVp } from '../components/PlayerDock';
import { PageEdgeFade, EDGE_FADE_TOP_BASE } from '../components/PageEdgeFade';

const HEADER_SPACER_HEIGHT: number = 48;
const COVER_LIFT: number = 24;
/** 外屏/短屏：缩小顶栏占位与信息区，封面按剩余高度收缩。 */
const COMPACT_HEADER_SPACER: number = 24;
const COMPACT_INFO_BLOCK: number = 56;
const COMPACT_COVER_MIN: number = 72;
const COMPACT_COVER_MAX: number = 130;
const COMPACT_INFO_MARGIN_TOP: number = 4;
const COMPACT_TITLE_SIZE: number = 18;
const COMPACT_ARTIST_SIZE: number = 13;
const COMPACT_FAVORITE_BUTTON: number = 40;
const COMPACT_FAVORITE_ICON: number = 20;
/** 横屏单页分栏时，标题/歌手/间距占用的高度估算。 */
const EMBEDDED_INFO_BLOCK: number = 84;
const MIN_EMBEDDED_COVER: number = 120;
/** 横屏单页分栏时封面的缩小系数。 */
const EMBEDDED_COVER_SCALE: number = 0.85;
const FAVORITE_BUTTON_SIZE: number = 48;
const FAVORITE_ICON_SIZE: number = 24;
const FAVORITE_BUTTON_GAP: number = 16;
const INFO_MARGIN_TOP_COMPACT: number = 8;
const INFO_MARGIN_TOP_WIDE: number = 16;
const INFO_MARGIN_TOP: number = 24;
const TITLE_ARTIST_GAP: number = 6;
const TEXT_SHADOW_RADIUS: number = 6;

/**
 * 播放页内容。
 * 播放控件由 Index 中的 PlayerDock 固定承载，本页只保留封面、歌曲信息与底部占位。
 */
@Component
export struct PlayerPage {
  @ObjectLink vm: PlayerViewModel;
  @Prop safeTop: number = 44;
  @Prop wide: boolean = false;
  /** 横屏单页分栏：嵌入左栏，播放控件由父级放在下方。 */
  @Prop embedded: boolean = false;
  /** 由 Index 根据歌词页顶部信息计算的统一渐隐高度。 */
  @Prop edgeFadeHeight: number = 0;
  /** 外屏/短屏：使用按高度收缩的紧凑播放页。 */
  @Prop compactScreen: boolean = false;
  onOpenLyrics: () => void = () => {
  };
  onCoverFrame: (frame: CoverFrame) => void = () => {
  };

  build() {
    PlayerView({
      vm: this.vm,
      safeTop: this.safeTop,
      wide: this.wide,
      embedded: this.embedded,
      edgeFadeHeight: this.edgeFadeHeight,
      compactScreen: this.compactScreen,
      onOpenLyrics: this.onOpenLyrics,
      onCoverFrame: this.onCoverFrame
    })
  }
}

/**
 * 播放页内容。
 * 独立成 @Component 并直接 @ObjectLink vm，确保 Swiper 内的内容
 * 在 positionMs / currentIndex 等属性变化时能独立刷新（@Builder 会被 Swiper 缓存）。
 */
@Component
struct PlayerView {
  @ObjectLink vm: PlayerViewModel;
  @Prop safeTop: number = 44;
  @Prop wide: boolean = false;
  /** 横屏单页分栏：嵌入左栏，播放控件由父级放在下方。 */
  @Prop embedded: boolean = false;
  /** 由 Index 根据歌词页顶部信息计算的统一渐隐高度。 */
  @Prop edgeFadeHeight: number = 0;
  /** 外屏/短屏：使用按高度收缩的紧凑播放页。 */
  @Prop compactScreen: boolean = false;
  @StorageProp('languageVersion') private languageVersion: number = 0;
  onOpenLyrics: () => void = () => {
  };
  onCoverFrame: (frame: CoverFrame) => void = () => {
  };
  @State private coverSize: number = 260;
  @State private wideCoverSize: number = 320;
  @State private contentWidth: number = 0;
  private sizeListener: mediaquery.MediaQueryListener | undefined = undefined;

  aboutToAppear(): void {
    this.updateCoverSizes();
    try {
      const listener: mediaquery.MediaQueryListener =
        this.getUIContext().getMediaQuery().matchMediaSync('(orientation: portrait)');
      this.sizeListener = listener;
      listener.on('change', () => {
        this.updateCoverSizes();
      });
    } catch (err) {
    }
  }

  aboutToDisappear(): void {
    if (this.sizeListener !== undefined) {
      try {
        this.sizeListener.off('change');
      } catch (err) {
      }
      this.sizeListener = undefined;
    }
  }

  private updateCoverSizes(): void {
    const width: number = this.getUIContext().px2vp(displayWidthPx());
    const height: number = this.getUIContext().px2vp(displayHeightPx());
    this.coverSize = coverDimensionVp(width, height, false);
    this.wideCoverSize = coverDimensionVp(width, height, true);
  }

  /** 宽屏时右侧播放控件栏占用的宽度（vp）。 */
  private dockSpace(): number {
    return this.getUIContext().px2vp(displayWidthPx()) * Theme.DOCK_WIDTH_RATIO;
  }

  /** 竖屏播放控件层高度：底部留白按屏幕高度比例计算。 */
  private dockHeightVp(): number {
    return playerDockHeightVp(this.getUIContext().px2vp(displayHeightPx()), this.compactOuter());
  }

  /** 与歌词页共用的统一渐隐高度；无共享值时使用顶部基础高度。 */
  private fadeHeight(): number {
    return this.edgeFadeHeight > 0
      ? this.edgeFadeHeight : this.safeTop + EDGE_FADE_TOP_BASE;
  }

  private compact(): boolean {
    return this.wide && this.getUIContext().px2vp(displayHeightPx()) < COMPACT_HEIGHT_VP;
  }

  /** 外屏/短屏（窄而矮）：按剩余高度收缩封面与信息区。 */
  private compactOuter(): boolean {
    return this.compactScreen && !this.wide;
  }

  private compactCoverDimension(): number {
    const width: number = this.getUIContext().px2vp(displayWidthPx());
    const height: number = this.getUIContext().px2vp(displayHeightPx());
    const dock: number = playerDockHeightVp(height, true);
    const available: number = height - this.safeTop - COMPACT_HEADER_SPACER - COMPACT_INFO_BLOCK - dock;
    const maxByWidth: number = width - Theme.PAGE_PADDING * 2;
    return Math.max(COMPACT_COVER_MIN,
      Math.min(COMPACT_COVER_MAX, Math.min(available, maxByWidth)));
  }

  /** 封面尺寸：窄屏按屏宽/屏高取方形；宽屏按可用高度收缩，避免把信息区挤出屏幕。 */
  private coverDimension(): number {
    if (this.compactOuter()) {
      return this.compactCoverDimension();
    }
    if (!this.wide) {
      return this.coverSize;
    }
    if (!this.embedded) {
      return this.wideCoverSize;
    }
    const height: number = this.getUIContext().px2vp(displayHeightPx());
    // 父级把「封面 + 信息 + 控件」整体垂直居中，上下留白相等；
    // 因此按两侧各预留一个顶栏高度来收缩封面，居中后不会与顶栏重叠。
    const topBar: number = this.safeTop + HEADER_SPACER_HEIGHT;
    const available: number = height - topBar * 2 - EMBEDDED_INFO_BLOCK - PLAYER_DOCK_HEIGHT;
    return Math.max(MIN_EMBEDDED_COVER,
      Math.min(this.wideCoverSize * EMBEDDED_COVER_SCALE, available));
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
    return song !== undefined && this.vm.isFavorite(song.id);
  }

  private toggleFavorite(): void {
    const song: Song | undefined = this.vm.currentSong();
    if (song === undefined) {
      return;
    }
    this.vm.toggleFavorite(song.id);
  }

  @Builder
  CoverAndInfo() {
    Column() {
      Stack() {
        CoverArt({
          path: this.vm.currentSong()?.coverPath ?? '',
          dimension: this.coverDimension(),
          radius: Theme.R_COVER,
          version: this.vm.coverVersion
        })
          .onClick(() => {
            this.onOpenLyrics();
          })
      }
      .width(this.coverDimension())
      .height(this.coverDimension())
      // 播放页封面由外层共享封面统一绘制，页内封面只保留布局与点击热区
      .opacity(0)
      .hitTestBehavior(HitTestMode.None)
      .onAreaChange((oldValue: Area, newValue: Area) => {
        // onAreaChange 不含祖先 translate，补回封面上移量，保证共享封面动画终点与视觉位置一致
        this.onCoverFrame({
          x: Number(newValue.globalPosition.x),
          y: Number(newValue.globalPosition.y) - this.coverLift(),
          size: this.coverDimension()
        });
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
            .textShadow({ radius: TEXT_SHADOW_RADIUS, color: Theme.TEXT_SHADOW, offsetX: 0, offsetY: 1 })
            .onClick(() => {
              this.onOpenLyrics();
            })

          Text(I18n.displayArtist(this.vm.currentSong()?.artist ?? ''))
            .width('100%')
            .fontSize(this.compactOuter() ? COMPACT_ARTIST_SIZE : Theme.F_PLAYER_ARTIST)
            .fontColor(Theme.TEXT_2)
            .textAlign(TextAlign.Start)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .textShadow({ radius: TEXT_SHADOW_RADIUS, color: Theme.TEXT_SHADOW, offsetX: 0, offsetY: 1 })
            .onClick(() => {
              this.onOpenLyrics();
            })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Button({ type: ButtonType.Normal, stateEffect: false }) {
          Icon({
            name: this.isFavorite() ? 'heart-fill' : 'heart',
            iconSize: this.compactOuter() ? COMPACT_FAVORITE_ICON : FAVORITE_ICON_SIZE,
            color: this.isFavorite() ? Theme.ACCENT : Theme.TEXT_2,
            strokeWidth: 1.8
          })
        }
        .width(this.compactOuter() ? COMPACT_FAVORITE_BUTTON : FAVORITE_BUTTON_SIZE)
        .height(this.compactOuter() ? COMPACT_FAVORITE_BUTTON : FAVORITE_BUTTON_SIZE)
        .borderRadius(Theme.R_FULL)
        .systemMaterial(Immersive.control())
        .backgroundColor(Immersive.isAvailable()
          ? Color.Transparent
          : (this.isFavorite() ? Theme.ACCENT_LT_GLOW : Theme.WHITE_05))
        .border({
          width: Immersive.isAvailable() ? 0 : (this.isFavorite() ? 1 : 0),
          color: Theme.STROKE_ACCENT
        })
        .margin({ left: FAVORITE_BUTTON_GAP })
        .scale({ x: this.isFavorite() ? 1 : 0.96, y: this.isFavorite() ? 1 : 0.96 })
        .animation({ duration: Theme.D_HEART, curve: Theme.EASE })
        .onClick(() => {
          this.toggleFavorite();
        })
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
    } else {
      Stack() {
        PageEdgeFade({
          topHeight: this.fadeHeight(),
          bottomHeight: this.fadeHeight()
        })

        Column() {
          Row().height(this.compactOuter() ? COMPACT_HEADER_SPACER : HEADER_SPACER_HEIGHT)

          Column() {
            this.CoverAndInfo()
          }
          .layoutWeight(1)
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .justifyContent(FlexAlign.Center)

          if (!this.wide) {
            Row().height(this.dockHeightVp())
          }
        }
        .width('100%')
        .height('100%')
        .padding({ top: this.safeTop, right: this.wide ? this.dockSpace() : 0 })
      }
      .width('100%')
      .height('100%')
    }
  }
}

