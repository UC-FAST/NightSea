import { I18n } from '../common/I18n';
import { Theme } from '../common/Theme';
import { LyricsLine } from '../model/Lyrics';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';

/** 当前行高亮（字号/颜色）过渡时长：短促跟手。 */
const LYRIC_HIGHLIGHT_MS: number = 200;

@ComponentV2
export struct LyricLineView {
  @Require @Param vm: PlayerViewModel;
  @Param line: LyricsLine = new LyricsLine();
  @Param index: number = 0;
  @Param textSidePadding: number = Theme.LYRIC_SIDE_PADDING;
  @Event onTap: (index: number) => void = () => {
  };

  build() {
    Text(this.line.text)
      .width('100%')
      .fontSize(this.vm.currentLyricIndex === this.index ? Theme.F_LYRIC_CURRENT : Theme.F_LYRIC)
      .fontWeight(this.vm.currentLyricIndex === this.index ? FontWeight.Bold : FontWeight.Regular)
      .fontColor(this.vm.currentLyricIndex === this.index ? Theme.TEXT_1 : Theme.TEXT_2)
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
        this.onTap(this.index);
      })
  }
}
