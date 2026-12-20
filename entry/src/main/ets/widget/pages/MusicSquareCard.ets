import { UNKNOWN_ARTIST, UNKNOWN_SONG } from '../../common/Constants';
import {
  WIDGET_ACCENT, WIDGET_ACCENT_SOFT, WIDGET_BG_BOTTOM, WIDGET_BG_GRADIENT_ANGLE, WIDGET_BG_TOP,
  WIDGET_CONTROL_BG, WIDGET_COVER_PLACEHOLDER, WIDGET_HEART_IDLE, WIDGET_ICON_COLOR, WIDGET_OVERLAY_BOTTOM,
  WIDGET_OVERLAY_GRADIENT_ANGLE, WIDGET_OVERLAY_MID, WIDGET_OVERLAY_TOP, WIDGET_PLAY_OPTICAL_SHIFT,
  WIDGET_TEXT_PRIMARY, WIDGET_TEXT_TERTIARY
} from '../common/WidgetTheme';

const CARD_PADDING: number = 12;
const CARD_BOTTOM_PADDING: number = 8;
const CARD_COVER_RADIUS: number = 10;
const CARD_HEART_SIZE: number = 15;
const CARD_FAVORITE_SIZE: number = 30;
const CARD_NAV_ICON_SIZE: number = 18;
const CARD_NAV_SIZE: number = 32;
const CARD_NAV_HEIGHT: number = 34;
const CARD_PLAY_ICON_SIZE: number = 16;
const CARD_PLAY_SIZE: number = 34;
const CARD_CONTROLS_BOTTOM_MARGIN: number = 4;
const CARD_OUTER_RADIUS: number = 20;
const CARD_TITLE_SIZE: number = 14;
const CARD_ARTIST_SIZE: number = 11;
const CARD_TITLE_MARGIN_TOP: number = 8;
const CARD_COVER_WIDTH: string = '40%';

@Entry
@ComponentV2
struct MusicSquareCard {
  @Local title: string = '';
  @Local artist: string = '';
  @Local isPlaying: boolean = false;
  @Local isFavorite: boolean = false;
  @Local hasCover: boolean = false;
  @Local hasBackdrop: boolean = false;
  @Local hasSong: boolean = false;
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
          colors: [[WIDGET_OVERLAY_TOP, 0.0], [WIDGET_OVERLAY_MID, 0.55],
            [WIDGET_OVERLAY_BOTTOM, 1.0]]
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

          Blank()

          Stack() {
            SymbolGlyph(this.isFavorite ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))
              .fontSize(`${CARD_HEART_SIZE}vp`)
              .fontColor([this.isFavorite ? WIDGET_ACCENT : WIDGET_HEART_IDLE])
              .width(CARD_HEART_SIZE)
              .height(CARD_HEART_SIZE)
          }
          .width(CARD_FAVORITE_SIZE)
          .height(CARD_FAVORITE_SIZE)
          .borderRadius(CARD_FAVORITE_SIZE / 2)
          .backgroundColor(this.isFavorite ? WIDGET_ACCENT_SOFT : WIDGET_CONTROL_BG)
          .accessibilityText(this.isFavorite
            ? $r('app.string.unfavorite_a11y')
            : $r('app.string.favorite'))
          .onClick(() => {
            this.sendCommand('cardFavorite');
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)

        Column({ space: 3 }) {
          if (this.hasSong && this.title.length > 0 && this.title !== UNKNOWN_SONG) {
            Marquee({ start: true, step: 6, loop: -1, fromStart: true, src: this.title })
              .fontSize(CARD_TITLE_SIZE)
              .fontWeight(FontWeight.Bold)
              .fontColor(WIDGET_TEXT_PRIMARY)
              .width('100%')
          } else {
            Text(this.displayTitle())
              .fontSize(CARD_TITLE_SIZE)
              .fontWeight(FontWeight.Bold)
              .fontColor(WIDGET_TEXT_PRIMARY)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          Text(this.displayArtist())
            .fontSize(CARD_ARTIST_SIZE)
            .fontColor(WIDGET_TEXT_TERTIARY)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .margin({ top: CARD_TITLE_MARGIN_TOP })
        .onClick(() => {
          this.openApp();
        })

        Blank()

        Row() {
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
          .height(CARD_NAV_HEIGHT)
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
          .height(CARD_NAV_HEIGHT)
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
          .height(CARD_NAV_HEIGHT)
          .alignContent(Alignment.Center)
          .accessibilityText($r('app.string.next_track'))
          .onClick(() => {
            this.sendCommand('cardNext');
          })
        }
        .width('100%')
        .justifyContent(FlexAlign.SpaceEvenly)
        .alignItems(VerticalAlign.Center)
        .margin({ bottom: CARD_CONTROLS_BOTTOM_MARGIN })
      }
      .width('100%')
      .height('100%')
      .padding({
        left: CARD_PADDING,
        right: CARD_PADDING,
        top: CARD_PADDING,
        bottom: CARD_BOTTOM_PADDING
      })
    }
    .width('100%')
    .height('100%')
    .borderRadius(CARD_OUTER_RADIUS)
  }
}
