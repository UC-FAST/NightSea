import { Theme } from '../../common/Theme';
import { PlayerViewModel } from '../../viewmodel/PlayerViewModel';
import {
  MiniPlayerLyricDisplay, miniPlayerLyricDisplay, shouldShowMiniPlayerLyric
} from '../../common/library/MiniPlayerWideRules';

const TEXT_LINE_GAP: number = 3;
/** 宽屏歌词三行（原文 + 罗马音 + 译文）行高与间距：20+2+14+2+14=52vp，适配 64vp 迷你播放器（上下内边距 5）。 */
const LYRIC_LINE_HEIGHT: number = 20;
const LYRIC_AUX_LINE_HEIGHT: number = 14;
const LYRIC_AUX_GAP: number = 2;

/** 迷你播放器中间文本：宽屏播放中 5 秒后优先显示当前歌词（含开启的罗马音/译文），暂停或滑动切歌途中显示歌名与歌手。 */
@ComponentV2
export struct MiniPlayerNowText {
  @Require @Param vm: PlayerViewModel;
  @Param title: string = '';
  @Param artist: string = '';
  @Param wide: boolean = false;
  @Param marqueeActive: boolean = true;
  @Param swiping: boolean = false;

  private lyricDisplay(): MiniPlayerLyricDisplay {
    return miniPlayerLyricDisplay(this.vm.lyricsLines, this.vm.currentLyricIndex,
      this.vm.lyricsRomajiEnabled, this.vm.lyricsTranslationEnabled);
  }

  private lyricText(): string {
    return this.lyricDisplay().original;
  }

  private showLyric(): boolean {
    return shouldShowMiniPlayerLyric(this.wide, this.vm.isPlaying, this.vm.miniPlayerTrackInfoVisible,
      this.swiping, this.lyricText());
  }

  build() {
    Column() {
      if (this.showLyric()) {
        Column({ space: LYRIC_AUX_GAP }) {
          Text(this.lyricDisplay().original)
            .width('100%')
            .fontSize(Theme.F_LIST_TITLE)
            .fontWeight(FontWeight.Medium)
            .fontColor(Theme.TEXT_1)
            .lineHeight(LYRIC_LINE_HEIGHT)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.MARQUEE })
            .marqueeOptions({
              start: this.marqueeActive,
              fadeout: true
            })
          if (this.lyricDisplay().romaji.length > 0) {
            Text(this.lyricDisplay().romaji)
              .width('100%')
              .fontSize(Theme.F_AUX)
              .fontColor(Theme.TEXT_2)
              .lineHeight(LYRIC_AUX_LINE_HEIGHT)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          if (this.lyricDisplay().translation.length > 0) {
            Text(this.lyricDisplay().translation)
              .width('100%')
              .fontSize(Theme.F_AUX)
              .fontColor(Theme.TEXT_2)
              .lineHeight(LYRIC_AUX_LINE_HEIGHT)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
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
