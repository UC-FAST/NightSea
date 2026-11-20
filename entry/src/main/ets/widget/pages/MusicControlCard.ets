import { UNKNOWN_ARTIST, UNKNOWN_SONG } from '../../common/Constants';

const CARD_PLAY_OPTICAL_SHIFT: number = 0.04;
const CARD_PADDING: number = 12;
const CARD_COVER_RADIUS: number = 14;
const CARD_OUTER_RADIUS: number = 22;
const CARD_INFO_GAP: number = 14;
const CARD_TITLE_SIZE: number = 18;
const CARD_ARTIST_SIZE: number = 13;
const CARD_HEART_SIZE: number = 15;
const CARD_FAVORITE_SIZE: number = 30;
const CARD_NAV_ICON_SIZE: number = 20;
const CARD_NAV_SIZE: number = 36;
const CARD_PLAY_ICON_SIZE: number = 18;
const CARD_PLAY_SIZE: number = 40;
const CARD_CONTROL_HEIGHT: number = 44;
const CARD_BG_GRADIENT_ANGLE: number = 160;
const CARD_OVERLAY_GRADIENT_ANGLE: number = 180;
const CARD_ACCENT: string = '#256A3C';
const CARD_ICON_COLOR: string = 'rgba(255,255,255,0.90)';
const CARD_CONTROL_BG: string = 'rgba(0,0,0,0.32)';
const CARD_TEXT_SECONDARY: string = 'rgba(255,255,255,0.68)';

let controlCardStorage: LocalStorage = new LocalStorage();

@Entry(controlCardStorage)
@Component
struct MusicControlCard {
  @LocalStorageProp('title') title: string = '';
  @LocalStorageProp('artist') artist: string = '';
  @LocalStorageProp('isPlaying') isPlaying: boolean = false;
  @LocalStorageProp('isFavorite') isFavorite: boolean = false;
  @LocalStorageProp('hasCover') hasCover: boolean = false;
  @LocalStorageProp('hasBackdrop') hasBackdrop: boolean = false;
  @LocalStorageProp('hasSong') hasSong: boolean = false;
  @LocalStorageProp('coverKey') coverKey: string = '';
  @LocalStorageProp('backdropKey') backdropKey: string = '';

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
            angle: CARD_BG_GRADIENT_ANGLE,
            colors: [['#22324A', 0.0], ['#0B1119', 1.0]]
          })
      }

      Column()
        .width('100%')
        .height('100%')
        .linearGradient({
          angle: CARD_OVERLAY_GRADIENT_ANGLE,
          colors: [['rgba(6,10,16,0.0)', 0.0], ['rgba(6,10,16,0.15)', 0.55],
            ['rgba(6,10,16,0.45)', 1.0]]
        })

      Row() {
        if (this.hasCover) {
          Image('memory://' + this.coverKey)
            .height('100%')
            .aspectRatio(1)
            .borderRadius(CARD_COVER_RADIUS)
            .objectFit(ImageFit.Cover)
            .backgroundColor('#000000')
            .accessibilityText($r('app.string.open_player_a11y'))
            .onClick(() => {
              this.openApp();
            })
        } else {
          Column()
            .height('100%')
            .aspectRatio(1)
            .borderRadius(CARD_COVER_RADIUS)
            .backgroundColor('#000000')
            .accessibilityText($r('app.string.open_player_a11y'))
            .onClick(() => {
              this.openApp();
            })
        }

        Column() {
          Row() {
            Column({ space: 2 }) {
              Text(this.displayTitle())
                .fontSize(CARD_TITLE_SIZE)
                .fontWeight(FontWeight.Bold)
                .fontColor('#FFFFFF')
                .maxLines(3)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(this.displayArtist())
                .fontSize(CARD_ARTIST_SIZE)
                .fontColor(CARD_TEXT_SECONDARY)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            .onClick(() => {
              this.openApp();
            })

            Stack() {
              SymbolGlyph(this.isFavorite ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))
                .fontSize(`${CARD_HEART_SIZE}vp`)
                .fontColor([this.isFavorite ? '#256A3C' : 'rgba(255,255,255,0.60)'])
                .width(CARD_HEART_SIZE)
                .height(CARD_HEART_SIZE)
            }
            .width(CARD_FAVORITE_SIZE)
            .height(CARD_FAVORITE_SIZE)
            .borderRadius(CARD_FAVORITE_SIZE / 2)
            .backgroundColor(this.isFavorite ? 'rgba(37,106,60,0.12)' : CARD_CONTROL_BG)
            .margin({ left: 8 })
            .accessibilityText(this.isFavorite
              ? $r('app.string.unfavorite_a11y')
              : $r('app.string.favorite'))
            .onClick(() => {
              this.sendCommand('cardFavorite');
            })
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)

          Blank()

          Row() {
            Stack() {
              Stack() {
                SymbolGlyph($r('sys.symbol.backward_end_fill'))
                  .fontSize(`${CARD_NAV_ICON_SIZE}vp`)
                  .fontColor([CARD_ICON_COLOR])
                  .width(CARD_NAV_ICON_SIZE)
                  .height(CARD_NAV_ICON_SIZE)
              }
              .width(CARD_NAV_SIZE)
              .height(CARD_NAV_SIZE)
              .borderRadius(CARD_NAV_SIZE / 2)
              .backgroundColor(CARD_CONTROL_BG)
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
                  .translate({ x: this.isPlaying ? 0 : CARD_PLAY_ICON_SIZE * CARD_PLAY_OPTICAL_SHIFT })
              }
              .width(CARD_PLAY_SIZE)
              .height(CARD_PLAY_SIZE)
              .borderRadius(CARD_PLAY_SIZE / 2)
              .backgroundColor(CARD_ACCENT)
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
                  .fontColor([CARD_ICON_COLOR])
                  .width(CARD_NAV_ICON_SIZE)
                  .height(CARD_NAV_ICON_SIZE)
              }
              .width(CARD_NAV_SIZE)
              .height(CARD_NAV_SIZE)
              .borderRadius(CARD_NAV_SIZE / 2)
              .backgroundColor(CARD_CONTROL_BG)
              .alignContent(Alignment.Center)
            }
            .layoutWeight(1)
            .height(CARD_CONTROL_HEIGHT)
            .alignContent(Alignment.Center)
            .accessibilityText($r('app.string.next_track'))
            .onClick(() => {
              this.sendCommand('cardNext');
            })
          }
          .width('100%')
          .height(CARD_CONTROL_HEIGHT)
          .margin({ top: 6 })
          .alignItems(VerticalAlign.Center)
        }
        .layoutWeight(1)
        .height('100%')
        .margin({ left: CARD_INFO_GAP })
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .height('100%')
      .padding(CARD_PADDING)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .borderRadius(CARD_OUTER_RADIUS)
  }
}
