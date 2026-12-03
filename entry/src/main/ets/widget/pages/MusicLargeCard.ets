import { UNKNOWN_ARTIST, UNKNOWN_SONG } from '../../common/Constants';
import {
  WIDGET_ACCENT, WIDGET_ACCENT_SOFT, WIDGET_BG_BOTTOM, WIDGET_BG_GRADIENT_ANGLE, WIDGET_BG_TOP,
  WIDGET_CONTROL_BG, WIDGET_COVER_PLACEHOLDER, WIDGET_HEART_IDLE, WIDGET_ICON_COLOR, WIDGET_OVERLAY_BOTTOM,
  WIDGET_LYRIC_ACTIVE, WIDGET_OVERLAY_GRADIENT_ANGLE, WIDGET_OVERLAY_MID, WIDGET_OVERLAY_TOP,
  WIDGET_PLAY_OPTICAL_SHIFT, WIDGET_TEXT_PRIMARY, WIDGET_TEXT_TERTIARY
} from '../common/WidgetTheme';

const CARD_PADDING: number = 18;
const CARD_OUTER_RADIUS: number = 24;
const CARD_COVER_RADIUS: number = 20;
const CARD_COVER_WIDTH: string = '50%';
const CARD_TOP_ROW_ASPECT_RATIO: number = 2;
const CARD_INFO_GAP: number = 16;
const CARD_TOP_BUTTON: number = 38;
const CARD_TOP_ICON: number = 17;
const CARD_HEART_SIZE: number = 18;
const CARD_TITLE_SIZE: number = 20;
const CARD_TITLE_LINE_HEIGHT: number = 26;
const CARD_ARTIST_SIZE: number = 13;
const CARD_NAV_SIZE: number = 46;
const CARD_NAV_ICON_SIZE: number = 22;
const CARD_PLAY_SIZE: number = 52;
const CARD_PLAY_ICON_SIZE: number = 22;
const CARD_CONTROL_HEIGHT: number = 54;
const CARD_CONTROLS_BOTTOM_MARGIN: number = 14;
const CARD_LYRIC_SIZE: number = 20;
const CARD_LYRIC_NEXT_SIZE: number = 16;

@Entry
@ComponentV2
struct MusicLargeCard {
  @Local title: string = '';
  @Local artist: string = '';
  @Local isPlaying: boolean = false;
  @Local isFavorite: boolean = false;
  @Local hasCover: boolean = false;
  @Local hasBackdrop: boolean = false;
  @Local hasSong: boolean = false;
  @Local desktopLyricEnabled: boolean = false;
  /** PlayModeType：0 顺序、1 单曲、2 列表、3 随机。 */
  @Local loopMode: number = 2;
  @Local lyric: string = '';
  @Local nextLyric: string = '';
  @Local coverKey: string = '';
  @Local backdropKey: string = '';

  private displayTitle(): ResourceStr {
    if (!this.hasSong) {
      return $r('app.string.widget_no_playing');
    }
    return this.title.length > 0 && this.title !== UNKNOWN_SONG
      ? this.title : $r('app.string.unknown_song');
  }

  private displayArtist(): ResourceStr {
    if (!this.hasSong) {
      return $r('app.string.widget_no_song');
    }
    return this.artist.length > 0 && this.artist !== UNKNOWN_ARTIST
      ? this.artist : $r('app.string.unknown_artist');
  }

  private loopIcon(): Resource {
    if (this.loopMode === 3) {
      return $r('sys.symbol.shuffle');
    }
    if (this.loopMode === 1) {
      return $r('sys.symbol.repeat_1');
    }
    if (this.loopMode === 0) {
      return $r('sys.symbol.order_play');
    }
    return $r('sys.symbol.repeat');
  }

  private loopLabel(): Resource {
    if (this.loopMode === 3) {
      return $r('app.string.mode_shuffle');
    }
    if (this.loopMode === 1) {
      return $r('app.string.mode_single');
    }
    if (this.loopMode === 0) {
      return $r('app.string.mode_sequence');
    }
    return $r('app.string.mode_list');
  }

  private openApp(): void {
    postCardAction(this, {
      action: 'router',
      abilityName: 'EntryAbility',
      params: { 'from': 'card' }
    });
  }

  private sendCommand(method: string): void {
    postCardAction(this, {
      action: 'call',
      abilityName: 'EntryAbility',
      params: { 'method': method }
    });
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.hasBackdrop) {
        Image('memory://' + this.backdropKey)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
      } else {
        Column()
          .width('100%')
          .height('100%')
          .linearGradient({
            angle: WIDGET_BG_GRADIENT_ANGLE,
            colors: [[WIDGET_BG_TOP, 0.0], [WIDGET_BG_BOTTOM, 1.0]]
          })
      }

      Column()
        .width('100%')
        .height('100%')
        .linearGradient({
          angle: WIDGET_OVERLAY_GRADIENT_ANGLE,
          colors: [[WIDGET_OVERLAY_TOP, 0.0], [WIDGET_OVERLAY_MID, 0.35],
            [WIDGET_OVERLAY_BOTTOM, 0.55]]
        })

      Column() {
        Row() {
          if (this.hasCover) {
            Image('memory://' + this.coverKey)
              .width(CARD_COVER_WIDTH)
              .aspectRatio(1)
              .borderRadius(CARD_COVER_RADIUS)
              .objectFit(ImageFit.Cover)
              .backgroundColor(WIDGET_COVER_PLACEHOLDER)
              .accessibilityText($r('app.string.open_player_a11y'))
              .onClick(() => {
                this.openApp();
              })
          } else {
            Column()
              .width(CARD_COVER_WIDTH)
              .aspectRatio(1)
              .borderRadius(CARD_COVER_RADIUS)
              .backgroundColor(WIDGET_COVER_PLACEHOLDER)
              .accessibilityText($r('app.string.open_player_a11y'))
              .onClick(() => {
                this.openApp();
              })
          }

          Column() {
            Column() {
              Text(this.displayTitle())
                .fontSize(CARD_TITLE_SIZE)
                .fontWeight(FontWeight.Bold)
                .fontColor(WIDGET_TEXT_PRIMARY)
                .lineHeight(CARD_TITLE_LINE_HEIGHT)
                .maxLines(4)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
                .onClick(() => {
                  this.openApp();
                })
            }
            .layoutWeight(1)
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Start)

            Row({ space: 10 }) {
              Text(this.displayArtist())
                .fontSize(CARD_ARTIST_SIZE)
                .fontColor(WIDGET_TEXT_TERTIARY)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
                .onClick(() => {
                  this.openApp();
                })

              Stack() {
                SymbolGlyph($r('sys.symbol.lyrics_square'))
                  .fontSize(`${CARD_TOP_ICON}vp`)
                  .fontColor([this.desktopLyricEnabled ? WIDGET_ACCENT : WIDGET_ICON_COLOR])
                  .width(CARD_TOP_ICON)
                  .height(CARD_TOP_ICON)
              }
              .width(CARD_TOP_BUTTON)
              .height(CARD_TOP_BUTTON)
              .borderRadius(CARD_TOP_BUTTON / 2)
              .backgroundColor(WIDGET_CONTROL_BG)
              .alignContent(Alignment.Center)
              .accessibilityText($r('app.string.desktop_lyrics'))
              .onClick(() => {
                this.sendCommand('cardToggleDesktopLyric');
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Bottom)
          }
          .layoutWeight(1)
          .height('100%')
          .alignItems(HorizontalAlign.Start)
          .margin({ left: CARD_INFO_GAP })
        }
        .width('100%')
        .aspectRatio(CARD_TOP_ROW_ASPECT_RATIO)
        .alignItems(VerticalAlign.Top)

        Column({ space: 6 }) {
          if (this.lyric.length > 0) {
            Marquee({ start: true, step: 4, loop: -1, fromStart: true, src: this.lyric })
              .fontSize(CARD_LYRIC_SIZE)
              .fontWeight(FontWeight.Bold)
              .fontColor(WIDGET_LYRIC_ACTIVE)
              .width('100%')
              .padding({ left: 8, right: 8 })
          }
          if (this.nextLyric.length > 0) {
            Text(this.nextLyric)
              .fontSize(CARD_LYRIC_NEXT_SIZE)
              .fontColor(WIDGET_TEXT_TERTIARY)
              .textAlign(TextAlign.Start)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
              .padding({ left: 8, right: 8 })
          }
          if (this.lyric.length === 0 && this.nextLyric.length === 0) {
            Text($r('app.string.widget_no_lyrics'))
              .fontSize(CARD_LYRIC_SIZE)
              .fontColor(WIDGET_TEXT_TERTIARY)
              .textAlign(TextAlign.Start)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
              .padding({ left: 8, right: 8 })
          }
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Start)

        Row() {
          Stack() {
            Stack() {
              SymbolGlyph(this.loopIcon())
                .fontSize(`${CARD_NAV_ICON_SIZE}vp`)
                .fontColor([WIDGET_ICON_COLOR])
                .width(CARD_NAV_ICON_SIZE)
                .height(CARD_NAV_ICON_SIZE)
            }
            .width(CARD_NAV_SIZE)
            .height(CARD_NAV_SIZE)
            .borderRadius(CARD_NAV_SIZE / 2)
            .backgroundColor(WIDGET_CONTROL_BG)
            .alignContent(Alignment.Center)
          }
          .layoutWeight(1)
          .height(CARD_CONTROL_HEIGHT)
          .alignContent(Alignment.Center)
          .accessibilityText(this.loopLabel())
          .onClick(() => {
            this.sendCommand('cardCycleLoop');
          })

          Stack() {
            Stack() {
              SymbolGlyph($r('sys.symbol.backward_end_fill'))
                .fontSize(`${CARD_NAV_ICON_SIZE}vp`)
                .fontColor([WIDGET_ICON_COLOR])
                .width(CARD_NAV_ICON_SIZE)
                .height(CARD_NAV_ICON_SIZE)
            }
            .width(CARD_NAV_SIZE)
            .height(CARD_NAV_SIZE)
            .borderRadius(CARD_NAV_SIZE / 2)
            .backgroundColor(WIDGET_CONTROL_BG)
            .alignContent(Alignment.Center)
          }
          .layoutWeight(1)
          .height(CARD_CONTROL_HEIGHT)
          .alignContent(Alignment.Center)
          .accessibilityText($r('app.string.previous_track'))
          .onClick(() => {
            this.sendCommand('cardPrevious');
          })

          Stack() {
            Stack() {
              SymbolGlyph(this.isPlaying ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
                .fontSize(`${CARD_PLAY_ICON_SIZE}vp`)
                .fontColor([Color.White])
                .width(CARD_PLAY_ICON_SIZE)
                .height(CARD_PLAY_ICON_SIZE)
                .translate({ x: this.isPlaying ? 0 : CARD_PLAY_ICON_SIZE * WIDGET_PLAY_OPTICAL_SHIFT })
            }
            .width(CARD_PLAY_SIZE)
            .height(CARD_PLAY_SIZE)
            .borderRadius(CARD_PLAY_SIZE / 2)
            .backgroundColor(WIDGET_ACCENT)
            .alignContent(Alignment.Center)
          }
          .layoutWeight(1)
          .height(CARD_CONTROL_HEIGHT)
          .alignContent(Alignment.Center)
          .accessibilityText(this.isPlaying ? $r('app.string.pause') : $r('app.string.play'))
          .onClick(() => {
            this.sendCommand('cardToggle');
          })

          Stack() {
            Stack() {
              SymbolGlyph($r('sys.symbol.forward_end_fill'))
                .fontSize(`${CARD_NAV_ICON_SIZE}vp`)
                .fontColor([WIDGET_ICON_COLOR])
                .width(CARD_NAV_ICON_SIZE)
                .height(CARD_NAV_ICON_SIZE)
            }
            .width(CARD_NAV_SIZE)
            .height(CARD_NAV_SIZE)
            .borderRadius(CARD_NAV_SIZE / 2)
            .backgroundColor(WIDGET_CONTROL_BG)
            .alignContent(Alignment.Center)
          }
          .layoutWeight(1)
          .height(CARD_CONTROL_HEIGHT)
          .alignContent(Alignment.Center)
          .accessibilityText($r('app.string.next_track'))
          .onClick(() => {
            this.sendCommand('cardNext');
          })

          Stack() {
            Stack() {
              SymbolGlyph(this.isFavorite ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))
                .fontSize(`${CARD_HEART_SIZE}vp`)
                .fontColor([this.isFavorite ? WIDGET_ACCENT : WIDGET_HEART_IDLE])
                .width(CARD_HEART_SIZE)
                .height(CARD_HEART_SIZE)
            }
            .width(CARD_NAV_SIZE)
            .height(CARD_NAV_SIZE)
            .borderRadius(CARD_NAV_SIZE / 2)
            .backgroundColor(this.isFavorite ? WIDGET_ACCENT_SOFT : WIDGET_CONTROL_BG)
            .alignContent(Alignment.Center)
          }
          .layoutWeight(1)
          .height(CARD_CONTROL_HEIGHT)
          .alignContent(Alignment.Center)
          .accessibilityText(this.isFavorite
            ? $r('app.string.unfavorite_a11y')
            : $r('app.string.favorite'))
          .onClick(() => {
            this.sendCommand('cardFavorite');
          })
        }
        .width('100%')
        .justifyContent(FlexAlign.SpaceEvenly)
        .alignItems(VerticalAlign.Center)
        .margin({ bottom: CARD_CONTROLS_BOTTOM_MARGIN })
      }
      .width('100%')
      .height('100%')
      .padding(CARD_PADDING)
    }
    .width('100%')
    .height('100%')
    .borderRadius(CARD_OUTER_RADIUS)
  }
}
