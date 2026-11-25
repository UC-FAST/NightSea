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

/** 播放控件层进度块：独立 @ObjectLink，避免整个 dock 随进度重建。 */
@Component
export struct DockProgress {
  @ObjectLink vm: PlayerViewModel;
  @State private previewMs: number = -1;
  /** 进度条强调态：按住或拖动时高亮并放大两侧时间文字。 */
  @State private progressActive: boolean = false;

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
  }
}
