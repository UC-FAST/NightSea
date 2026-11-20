import { Theme } from '../common/Theme';
import { displayHeightPx } from '../common/DisplaySize';
import { formatDuration } from '../model/Song';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';
import { PlayControls } from './PlayControls';
import { ProgressBar } from './ProgressBar';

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
const DURATION_GAP: number = 2;
/** 时间文字行高恒定：放大字号只向下生长，避免进度条与播放按钮位移。 */
const DURATION_ROW_HEIGHT: number = 18;
/** 强调态时间文字字号与动画时长。 */
const DURATION_FONT_ACTIVE: number = 15;
const DURATION_ANIM_MS: number = 160;
const PLAY_CONTROLS_GAP: number = 10;

/** 竖屏播放控件底部留白：按屏幕高度比例计算。 */
function playerDockBottomGapVp(screenHeightVp: number): number {
  return Math.max(DOCK_BOTTOM_GAP_MIN,
    Math.min(DOCK_BOTTOM_GAP_MAX, screenHeightVp * DOCK_BOTTOM_GAP_RATIO));
}

/** 竖屏播放控件层总高度：保持内容区高度不变，只调整底部留白。 */
export function playerDockHeightVp(screenHeightVp: number): number {
  return PLAYER_DOCK_HEIGHT +
    (playerDockBottomGapVp(screenHeightVp) - DOCK_BOTTOM_PADDING);
}

/**
 * 固定在 Swiper 之外的播放控件层。
 * 窄屏贴在底部；宽屏时变成右侧竖栏，播放页/歌词页在右侧留出同样宽度。
 * 横屏单页分栏时以 embedded 紧凑模式嵌入播放页左栏底部。
 */
@Component
export struct PlayerDock {
  @ObjectLink vm: PlayerViewModel;
  /** 宽屏：改为右侧竖栏布局。 */
  @Prop wide: boolean = false;
  /** 横屏单页：嵌入播放页左栏底部，去掉浮层抬升。 */
  @Prop embedded: boolean = false;
  onShowList: () => void = () => {
  };
  @State private previewMs: number = -1;
  /** 进度条强调态：按住或拖动时高亮并放大两侧时间文字。 */
  @State private progressActive: boolean = false;

  private screenHeightVp(): number {
    return this.getUIContext().px2vp(displayHeightPx());
  }

  private bottomGap(): number {
    return playerDockBottomGapVp(this.screenHeightVp());
  }

  private dockHeight(): number {
    return playerDockHeightVp(this.screenHeightVp());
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
      Column() {
        this.DockBody()
      }
      .width('100%')
      .height(this.dockHeight())
      .justifyContent(FlexAlign.End)
      .padding({ top: DOCK_TOP_PADDING, bottom: this.bottomGap() })
    }
  }

  @Builder
  DockBody() {
    Column() {
      Column() {
        ProgressBar({
          positionMs: this.vm.positionMs,
          durationMs: this.vm.durationMs,
          onSeekStart: () => {
            this.vm.beginSeek();
          },
          onSeek: (timeMs: number) => {
            this.vm.seekTo(timeMs);
            this.previewMs = -1;
          },
          onSeekPreview: (timeMs: number) => {
            this.previewMs = timeMs;
          },
          onActiveChange: (active: boolean) => {
            this.progressActive = active;
          }
        })

        Row() {
          Text(formatDuration(this.previewMs >= 0 ? this.previewMs : this.vm.positionMs))
            .fontSize(this.progressActive ? DURATION_FONT_ACTIVE : Theme.F_AUX)
            .fontColor(this.progressActive ? Theme.TEXT_1 : Theme.TEXT_3)
            .animation({ duration: DURATION_ANIM_MS, curve: Theme.EASE })
          Blank()
          Text(formatDuration(this.vm.durationMs))
            .fontSize(this.progressActive ? DURATION_FONT_ACTIVE : Theme.F_AUX)
            .fontColor(this.progressActive ? Theme.TEXT_1 : Theme.TEXT_3)
            .animation({ duration: DURATION_ANIM_MS, curve: Theme.EASE })
        }
        .width('100%')
        .height(DURATION_ROW_HEIGHT)
        .alignItems(VerticalAlign.Top)
        .margin({ top: DURATION_GAP })
      }
      .width('100%')
      .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })

      PlayControls({
        vm: this.vm,
        onShowList: () => {
          this.onShowList();
        }
      })
        .margin({ top: PLAY_CONTROLS_GAP })
    }
    .width('100%')
  }
}
