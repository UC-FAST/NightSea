import { Theme } from '../common/Theme';
import { formatDuration } from '../model/Song';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';
import { ProgressBar } from './ProgressBar';

/** 时长行基础间距：时间文字行高恒定，放大字号只向下生长。 */
const DURATION_GAP: number = 2;
const DURATION_ROW_HEIGHT: number = 18;
/** 强调态时间文字字号与动画时长。 */
const DURATION_FONT_ACTIVE: number = 15;
const DURATION_ANIM_MS: number = 160;
/** 外屏/短屏：压缩时间行，给封面留出高度。 */
const DURATION_ROW_HEIGHT_COMPACT: number = 14;
const DURATION_FONT_COMPACT: number = 13;

/** 播放控件层进度块：独立 @ObjectLink，避免整个 dock 随进度重建。 */
@ComponentV2
export struct DockProgress {
  @Require @Param vm: PlayerViewModel;
  /** 外屏/短屏：压缩时间行高度与字号。 */
  @Param compact: boolean = false;
  @Local private previewMs: number = -1;
  /** 进度条强调态：按住或拖动时高亮并放大两侧时间文字。 */
  @Local private progressActive: boolean = false;

  private durationFontSize(): number {
    if (!this.progressActive) {
      return Theme.F_AUX;
    }
    return this.compact ? DURATION_FONT_COMPACT : DURATION_FONT_ACTIVE;
  }

  build() {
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
          .fontSize(this.durationFontSize())
          .fontColor(this.progressActive ? Theme.TEXT_1 : Theme.TEXT_3)
          .animation({ duration: DURATION_ANIM_MS, curve: Theme.EASE })
        Blank()
        Text(formatDuration(this.vm.durationMs))
          .fontSize(this.durationFontSize())
          .fontColor(this.progressActive ? Theme.TEXT_1 : Theme.TEXT_3)
          .animation({ duration: DURATION_ANIM_MS, curve: Theme.EASE })
      }
      .width('100%')
      .height(this.compact ? DURATION_ROW_HEIGHT_COMPACT : DURATION_ROW_HEIGHT)
      .alignItems(VerticalAlign.Top)
      .margin({ top: this.compact ? 0 : DURATION_GAP })
      // 进度与总时长已由 ProgressBar 的无障碍描述完整朗读。
      .accessibilityLevel('no-hide-descendants')
    }
    .width('100%')
    .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
  }
}
