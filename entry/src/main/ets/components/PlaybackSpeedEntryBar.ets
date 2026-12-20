import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { resolveWindowWidthVp } from '../common/WindowMetrics';
import { HEADER_ACTION_ICON_SIZE } from '../common/LayoutConstants';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';
import { MorphState } from '../pages/index/MorphState';
import { PlaybackSpeedDial } from './PlaybackSpeedDial';
import { TapButton } from './TapButton';
import { PLAYER_SPEED_ENTRY_HEIGHT } from './PlayerDock';

/** 歌词菜单按钮的视觉直径；44vp 热区由 TapButton 保证。 */
const LYRICS_MENU_VISUAL: number = 36;
/** 视觉圆与 44vp 热区之间的内缩，用于让视觉右边缘对齐 PAGE_PADDING。 */
const LYRICS_MENU_VISUAL_INSET: number = (Theme.HIT_SIZE_LARGE - LYRICS_MENU_VISUAL) / 2;
/** 倍速按钮圆底与热区之间的内缩，用于让圆底左边缘对齐 PAGE_PADDING。 */
const SPEED_ENTRY_VISUAL_INSET: number = (Theme.HIT_SIZE_LARGE - Theme.CONTROL_VISUAL_SIZE) / 2;
const LYRICS_MENU_PRESS_MS: number = 90;
const LYRICS_MENU_RETURN_MS: number = 150;
const LYRICS_MENU_PRESS_SCALE: number = 0.9;

/**
 * 播放页/歌词页底部的倍速入口行。
 * 根节点命中透明且不绑定任何页面滑动/下滑手势：空白区域的触摸直接透传给底层 Swiper、
 * PlayerPage 与 LyricsPage 列表，由它们统一处理跟手切页、下滑关闭与歌词滚动。
 */
@ComponentV2
export struct PlaybackSpeedEntryBar {
  @Require @Param vm: PlayerViewModel;
  /** 当前窗口宽度（vp）：歌词按钮随 Swiper 页横向滑入。 */
  @Param windowWidthVp: number = 0;
  /**
   * 歌词页滑入进度：0 = 播放页（按钮在屏幕右侧外），1 = 歌词页。
   * 直接读取共享 morph 状态；点击切页与手势滑动时都与页面位移同步。
   */
  @Param morph: MorphState = new MorphState();
  /** 宿主控制倍速滑动条是否允许展开（如 Dock 隐藏/收起时传 false）。 */
  @Param active: boolean = true;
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

  private viewportWidth(): number {
    return resolveWindowWidthVp(this.windowWidthVp, this.getUIContext());
  }

  /** 普通竖屏歌词按钮的水平位移：与 Swiper 页面滑入距离一致。 */
  private lyricsSlideOffset(): number {
    const reveal: number = Math.min(1, Math.max(0, this.morph.coverMorph));
    return (1 - reveal) * this.viewportWidth();
  }

  private lyricsButtonColor(): string {
    const noLyrics: boolean =
      (!this.vm.lyricsLoading || this.vm.lyricsCleared) && this.vm.lyricsLines.length === 0;
    return noLyrics ? Theme.TEXT_1 : Theme.TEXT_2;
  }

  build() {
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
    .height(PLAYER_SPEED_ENTRY_HEIGHT)
    .padding({
      left: Theme.PAGE_PADDING - SPEED_ENTRY_VISUAL_INSET,
      right: Theme.PAGE_PADDING - LYRICS_MENU_VISUAL_INSET
    })
    .alignItems(VerticalAlign.Center)
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
