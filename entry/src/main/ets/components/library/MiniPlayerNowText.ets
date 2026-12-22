import { Theme } from '../../common/Theme';
import { PlayerViewModel } from '../../viewmodel/PlayerViewModel';
import { miniPlayerLyricLine, shouldShowMiniPlayerLyric } from '../../common/library/MiniPlayerWideRules';

const TEXT_LINE_GAP: number = 3;

/** 迷你播放器中间文本：宽屏播放中 5 秒后优先显示当前歌词，暂停或滑动切歌途中显示歌名与歌手。 */
@ComponentV2
export struct MiniPlayerNowText {
  @Require @Param vm: PlayerViewModel;
  @Param title: string = '';
  @Param artist: string = '';
  @Param wide: boolean = false;
  @Param marqueeActive: boolean = true;
  @Param swiping: boolean = false;

  private lyricText(): string {
    return miniPlayerLyricLine(this.vm.lyricsLines, this.vm.currentLyricIndex);
  }

  private showLyric(): boolean {
    return shouldShowMiniPlayerLyric(this.wide, this.vm.isPlaying, this.vm.miniPlayerTrackInfoVisible,
      this.swiping, this.lyricText());
  }

  build() {
    Column() {
      if (this.showLyric()) {
        Text(this.lyricText())
          .width('100%')
          .fontSize(Theme.F_LIST_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.TEXT_1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.MARQUEE })
          .marqueeOptions({
            start: this.marqueeActive,
            fadeout: true
          })
      } else {
        Column({ space: TEXT_LINE_GAP }) {
          Text(this.title)
            .width('100%')
            .fontSize(Theme.F_LIST_TITLE)
            .fontWeight(FontWeight.Medium)
            .fontColor(Theme.TEXT_1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.MARQUEE })
            .marqueeOptions({
              start: this.marqueeActive,
              fadeout: true
            })
          Text(this.artist)
            .width('100%')
            .fontSize(Theme.F_SECONDARY)
            .fontColor(Theme.TEXT_2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
