import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { resolveWindowHeightVp, resolveWindowWidthVp } from '../common/WindowMetrics';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';
import { PlayControls } from './PlayControls';
import { DockProgress } from './DockProgress';
import { PlaybackSpeedDial } from './PlaybackSpeedDial';
import { TapButton } from './TapButton';
import { HEADER_ACTION_ICON_SIZE } from '../common/LayoutConstants';
import { MorphState } from '../pages/index/MorphState';

/** 播放页 / 歌词页共用底部控件层的高度，两个页面据此预留空间。 */
const PLAYER_DOCK_HEIGHT: number = 160;
/** 宽屏/固定布局下控件层相对屏幕底部的抬升量。 */
/** 底部 padding 的基准偏移；实际竖屏留白由 playerDockBottomGapVp 计算。 */
const DOCK_BOTTOM_PADDING: number = 22;
/** 竖屏底部留白占屏幕高度的比例，并限制上下限。 */
const DOCK_BOTTOM_GAP_RATIO: number = 0.08;
const DOCK_BOTTOM_GAP_MIN: number = 56;
const DOCK_BOTTOM_GAP_MAX: number = 96;
const DOCK_TOP_PADDING: number = 8;
const PLAY_CONTROLS_GAP: number = 10;
/** 外屏/短屏紧凑控件层：压缩进度与按钮高度，避免占满整个屏幕。 */
const COMPACT_DOCK_HEIGHT: number = 112;
const COMPACT_DOCK_BOTTOM_GAP: number = 8;
const COMPACT_DOCK_TOP_PADDING: number = 2;
/** 普通竖屏进度条上方的倍速入口行高。 */
const SPEED_ENTRY_HEIGHT: number = Theme.HIT_SIZE_LARGE;
/** 平板/展开态嵌入播放控件层高度：基础控件 + 倍速入口行。 */
export const PLAYER_DOCK_EMBEDDED_HEIGHT: number =
  PLAYER_DOCK_HEIGHT + SPEED_ENTRY_HEIGHT;
/** 歌词菜单按钮的视觉直径；44vp 热区由 TapButton 保证。 */
const LYRICS_MENU_VISUAL: number = 36;
/** 视觉圆与 44vp 热区之间的内缩，用于让视觉右边缘对齐 PAGE_PADDING。 */
const LYRICS_MENU_VISUAL_INSET: number = (Theme.HIT_SIZE_LARGE - LYRICS_MENU_VISUAL) / 2;
/** 倍速按钮圆底与热区之间的内缩，用于让圆底左边缘对齐 PAGE_PADDING。 */
const SPEED_ENTRY_VISUAL_INSET: number = (Theme.HIT_SIZE_LARGE - Theme.CONTROL_VISUAL_SIZE) / 2;
const LYRICS_MENU_PRESS_MS: number = 90;
const LYRICS_MENU_RETURN_MS: number = 150;
const LYRICS_MENU_PRESS_SCALE: number = 0.9;

/** 竖屏播放控件底部留白：按屏幕高度比例计算。 */
function playerDockBottomGapVp(screenHeightVp: number): number {
  return Math.max(DOCK_BOTTOM_GAP_MIN,
    Math.min(DOCK_BOTTOM_GAP_MAX, screenHeightVp * DOCK_BOTTOM_GAP_RATIO));
}

/** 竖屏播放控件层总高度：保持内容区高度不变，只调整底部留白。 */
export function playerDockHeightVp(screenHeightVp: number, compact: boolean = false): number {
  if (compact) {
    return COMPACT_DOCK_HEIGHT + COMPACT_DOCK_BOTTOM_GAP;
  }
  return PLAYER_DOCK_HEIGHT + SPEED_ENTRY_HEIGHT +
    (playerDockBottomGapVp(screenHeightVp) - DOCK_BOTTOM_PADDING);
}

/** 播放页内容区预留高度：不含倍速入口行，避免倍速入口把封面与歌曲信息整体推高。 */
export function playerDockContentReserveVp(screenHeightVp: number, compact: boolean = false): number {
  if (compact) {
    return playerDockHeightVp(screenHeightVp, true);
  }
  return playerDockHeightVp(screenHeightVp, false) - SPEED_ENTRY_HEIGHT;
}

/**
 * 固定在 Swiper 之外的播放控件层。
 * 窄屏贴在底部；宽屏时变成右侧竖栏，播放页/歌词页在右侧留出同样宽度。
 * 横屏单页分栏时以 embedded 紧凑模式嵌入播放页左栏底部。
 */
@ComponentV2
export struct PlayerDock {
  @Require @Param vm: PlayerViewModel;
  /** 横屏单页：嵌入播放页左栏底部，去掉浮层抬升。 */
  @Param embedded: boolean = false;
  /** 外屏/短屏：压缩进度与按钮尺寸，避免控件层占满屏幕。 */
  @Param compact: boolean = false;
  /** 当前窗口高度（vp）：Dock 留白按窗口而非整块屏幕计算。 */
  @Param windowHeightVp: number = 0;
  /** 当前窗口宽度（vp）：歌词按钮随 Swiper 页横向滑入。 */
  @Param windowWidthVp: number = 0;
  /**
   * 歌词页滑入进度：0 = 播放页（按钮在屏幕右侧外），1 = 歌词页。
   * 直接读取共享 morph 状态；点击切页与手势滑动时都与页面位移同步。
   */
  @Param morph: MorphState = new MorphState();
  /** 非 embedded 场景下由宿主控制倍速滑动条是否允许展开（如 Dock 隐藏/收起时传 false）。 */
  @Param active: boolean = true;
  @Event onShowList: () => void = () => {
  };
  @Event onOpenLyricsMenu: () => void = () => {
  };

  @Local private lyricsMenuScale: number = 1;

  private lyricsMenuDown(): void {
    this.getUIContext().animateTo({
      duration: LYRICS_MENU_PRESS_MS,
      curve: Theme.EASE
    }, () => {
      this.lyricsMenuScale = LYRICS_MENU_PRESS_SCALE;
    });
  }

  private lyricsMenuUp(): void {
    this.getUIContext().animateTo({
      duration: LYRICS_MENU_RETURN_MS,
      curve: Theme.EASE
    }, () => {
      this.lyricsMenuScale = 1;
    });
  }

  private screenHeightVp(): number {
    return resolveWindowHeightVp(this.windowHeightVp, this.getUIContext());
  }

  private viewportWidth(): number {
    return resolveWindowWidthVp(this.windowWidthVp, this.getUIContext());
  }

  /** 普通竖屏歌词按钮的水平位移：与 Swiper 页面滑入距离一致。 */
  private lyricsSlideOffset(): number {
    const reveal: number = Math.min(1, Math.max(0, this.morph.coverMorph));
    return (1 - reveal) * this.viewportWidth();
  }

  private bottomGap(): number {
    return playerDockBottomGapVp(this.screenHeightVp());
  }

  private dockHeight(): number {
    return playerDockHeightVp(this.screenHeightVp(), this.compact);
  }

  private lyricsButtonColor(): string {
    const noLyrics: boolean =
      (!this.vm.lyricsLoading || this.vm.lyricsCleared) && this.vm.lyricsLines.length === 0;
    return noLyrics ? Theme.TEXT_1 : Theme.TEXT_2;
  }

  build() {
    if (this.embedded) {
      Column() {
        Row() {
          PlaybackSpeedDial({
            playbackSpeed: this.vm.playbackSpeed,
            active: true,
            onSpeedChange: (speed: number): void => {
              this.vm.setPlaybackSpeed(speed);
            }
          })
          Blank()
        }
        .width('100%')
        .height(SPEED_ENTRY_HEIGHT)
        .padding({
          left: Theme.PAGE_PADDING - SPEED_ENTRY_VISUAL_INSET,
          right: Theme.PAGE_PADDING
        })
        .alignItems(VerticalAlign.Center)

        this.DockBody()
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.End)
      .padding({ top: DOCK_TOP_PADDING, bottom: DOCK_BOTTOM_PADDING })
    } else {
      Column() {
        if (!this.compact) {
          Row() {
            PlaybackSpeedDial({
              playbackSpeed: this.vm.playbackSpeed,
              active: this.active,
              onSpeedChange: (speed: number): void => {
                this.vm.setPlaybackSpeed(speed);
              }
            })
            Blank()
            if (this.vm.currentSong() !== undefined) {
              TapButton({
                iconName: 'lyrics',
                hitSize: Theme.HIT_SIZE_LARGE,
                visualSize: LYRICS_MENU_VISUAL,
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
                .scale({ x: this.lyricsMenuScale, y: this.lyricsMenuScale })
                .translate({ x: this.lyricsSlideOffset() })
            }
          }
          .width('100%')
          .height(SPEED_ENTRY_HEIGHT)
          .padding({
            left: Theme.PAGE_PADDING - SPEED_ENTRY_VISUAL_INSET,
            right: Theme.PAGE_PADDING - LYRICS_MENU_VISUAL_INSET
          })
          .alignItems(VerticalAlign.Center)
        }

        this.DockBody()
      }
      .width('100%')
      .height(this.dockHeight())
      .justifyContent(FlexAlign.End)
      .padding({
        top: this.compact ? COMPACT_DOCK_TOP_PADDING : DOCK_TOP_PADDING,
        bottom: this.compact ? COMPACT_DOCK_BOTTOM_GAP : this.bottomGap()
      })
    }
  }

  @Builder
  DockBody() {
    Column() {
      DockProgress({ vm: this.vm, compact: this.compact })

      PlayControls({
        vm: this.vm,
        compact: this.compact,
        onShowList: () => {
          this.onShowList();
        }
      })
        .margin({ top: this.compact ? 0 : PLAY_CONTROLS_GAP })
    }
    .width('100%')
  }
}
