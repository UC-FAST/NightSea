const CARD_PADDING: number = 10;
const CARD_OUTER_RADIUS: number = 18;
const CARD_COVER_SIZE: number = 44;
const CARD_CIRCLE_SIZE: number = 36;
const PAUSE_ICON_SCALE: number = 1.05;
const CARD_NEXT_ICON_SIZE: number = 18;
const CARD_BG_GRADIENT_ANGLE: number = 160;
const CARD_OVERLAY_GRADIENT_ANGLE: number = 180;
const CARD_ICON_COLOR: string = 'rgba(255,255,255,0.90)';
const CARD_CONTROL_BG: string = 'rgba(0,0,0,0.32)';

let compactCardStorage: LocalStorage = new LocalStorage();

@Entry(compactCardStorage)
@Component
struct MusicCompactCard {
  @LocalStorageProp('isPlaying') isPlaying: boolean = false;
  @LocalStorageProp('hasCover') hasCover: boolean = false;
  @LocalStorageProp('hasBackdrop') hasBackdrop: boolean = false;
  @LocalStorageProp('coverKey') coverKey: string = '';
  @LocalStorageProp('backdropKey') backdropKey: string = '';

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

  private playGlyphSize(): number {
    return Math.round(CARD_CIRCLE_SIZE * (this.isPlaying ? PAUSE_ICON_SCALE : 1));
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
            .width(CARD_COVER_SIZE)
            .height(CARD_COVER_SIZE)
            .borderRadius(CARD_COVER_SIZE / 2)
            .objectFit(ImageFit.Cover)
            .backgroundColor('#000000')
            .accessibilityText($r('app.string.open_player_a11y'))
            .onClick(() => {
              this.openApp();
            })
        } else {
          Column()
            .width(CARD_COVER_SIZE)
            .height(CARD_COVER_SIZE)
            .borderRadius(CARD_COVER_SIZE / 2)
            .backgroundColor('#000000')
            .accessibilityText($r('app.string.open_player_a11y'))
            .onClick(() => {
              this.openApp();
            })
        }

        Stack() {
          SymbolGlyph(this.isPlaying ? $r('sys.symbol.pause_round_triangle_fill_1') : $r('sys.symbol.play_round_triangle_fill'))
            .fontSize(`${this.playGlyphSize()}vp`)
            .fontColor(['#256A3C'])
            .width(this.playGlyphSize())
            .height(this.playGlyphSize())
        }
        .width(CARD_CIRCLE_SIZE)
        .height(CARD_CIRCLE_SIZE)
        .accessibilityText(this.isPlaying ? $r('app.string.pause') : $r('app.string.play'))
        .onClick(() => {
          this.sendCommand('cardToggle');
        })

        Stack() {
          SymbolGlyph($r('sys.symbol.forward_end_fill'))
            .fontSize(`${CARD_NEXT_ICON_SIZE}vp`)
            .fontColor([CARD_ICON_COLOR])
            .width(CARD_NEXT_ICON_SIZE)
            .height(CARD_NEXT_ICON_SIZE)
        }
        .width(CARD_CIRCLE_SIZE)
        .height(CARD_CIRCLE_SIZE)
        .borderRadius(CARD_CIRCLE_SIZE / 2)
        .backgroundColor(CARD_CONTROL_BG)
        .accessibilityText($r('app.string.next_track'))
        .onClick(() => {
          this.sendCommand('cardNext');
        })
      }
      .width('100%')
      .height('100%')
      .padding(CARD_PADDING)
      .justifyContent(FlexAlign.SpaceBetween)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .borderRadius(CARD_OUTER_RADIUS)
  }
}
