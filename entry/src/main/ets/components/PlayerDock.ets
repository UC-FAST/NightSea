import { Theme } from '../common/Theme';
import { resolveWindowHeightVp } from '../common/WindowMetrics';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';
import { PlayControls } from './PlayControls';
import { DockProgress } from './DockProgress';
import { PlaybackSpeedButton } from './PlaybackSpeedButton';

/** 播放页 / 歌词页共用底部控件层的高度，两个页面据此预留空间。 */
export const PLAYER_DOCK_HEIGHT: number = 160;
/** 宽屏/固定布局下控件层相对屏幕底部的抬升量。 */
const PLAYER_DOCK_LIFT: number = 48;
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
  return PLAYER_DOCK_HEIGHT +
    (playerDockBottomGapVp(screenHeightVp) - DOCK_BOTTOM_PADDING);
}

/**
 * 固定在 Swiper 之外的播放控件层。
 * 窄屏贴在底部；宽屏时变成右侧竖栏，播放页/歌词页在右侧留出同样宽度。
 * 横屏单页分栏时以 embedded 紧凑模式嵌入播放页左栏底部。
 */
@ComponentV2
export struct PlayerDock {
  @Require @Param vm: PlayerViewModel;
  /** 宽屏：改为右侧竖栏布局。 */
  @Param wide: boolean = false;
  /** 横屏单页：嵌入播放页左栏底部，去掉浮层抬升。 */
  @Param embedded: boolean = false;
  /** 外屏/短屏：压缩进度与按钮尺寸，避免控件层占满屏幕。 */
  @Param compact: boolean = false;
  /** 当前窗口高度（vp）：Dock 留白按窗口而非整块屏幕计算。 */
  @Param windowHeightVp: number = 0;
  @Event onShowList: () => void = () => {
  };
  @Event onOpenSpeed: () => void = () => {
  };

  private screenHeightVp(): number {
    return resolveWindowHeightVp(this.windowHeightVp, this.getUIContext());
  }

  private bottomGap(): number {
    return playerDockBottomGapVp(this.screenHeightVp());
  }

  private dockHeight(): number {
    return playerDockHeightVp(this.screenHeightVp(), this.compact);
  }

  /** 倍速胶囊在 Dock 底部留白内的垂直位置：优先贴近屏幕底部，同时避开播放控件。 */
  private speedButtonBottom(): number {
    return Math.max(12, (this.bottomGap() - Theme.HIT_SIZE_LARGE) / 2);
  }

  build() {
    if (this.embedded) {
      Column() {
        this.DockBody()
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.End)
      .padding({ top: DOCK_TOP_PADDING, bottom: DOCK_BOTTOM_PADDING })
    } else if (this.wide) {
      Column() {
        this.DockBody()
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .padding({ bottom: PLAYER_DOCK_LIFT })
    } else {
      Stack({ alignContent: Alignment.BottomStart }) {
        Column() {
          this.DockBody()
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.End)
        .padding({
          top: this.compact ? COMPACT_DOCK_TOP_PADDING : DOCK_TOP_PADDING,
          bottom: this.compact ? COMPACT_DOCK_BOTTOM_GAP : this.bottomGap()
        })

        if (!this.compact) {
          PlaybackSpeedButton({
            playbackSpeed: this.vm.playbackSpeed,
            onTap: () => {
              this.onOpenSpeed();
            }
          })
            .margin({
              left: Theme.PAGE_PADDING,
              bottom: this.speedButtonBottom()
            })
        }
      }
      .width('100%')
      .height(this.dockHeight())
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
