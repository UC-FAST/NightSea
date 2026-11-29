import {
  WIDGET_ACCENT, WIDGET_BG_BOTTOM, WIDGET_BG_GRADIENT_ANGLE, WIDGET_BG_TOP, WIDGET_CONTROL_BG,
  WIDGET_COVER_PLACEHOLDER, WIDGET_ICON_COLOR, WIDGET_OVERLAY_BOTTOM, WIDGET_OVERLAY_GRADIENT_ANGLE,
  WIDGET_OVERLAY_MID, WIDGET_OVERLAY_TOP, WIDGET_PLAY_OPTICAL_SHIFT
} from '../common/WidgetTheme';

const CARD_PADDING: number = 10;
const CARD_OUTER_RADIUS: number = 18;
const CARD_COVER_SIZE: number = 44;
const CARD_CIRCLE_SIZE: number = 36;
const CARD_PLAY_ICON_SIZE: number = 16;
const CARD_NEXT_ICON_SIZE: number = 18;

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

      Row() {
        if (this.hasCover) {
          Image('memory://' + this.coverKey)
            .width(CARD_COVER_SIZE)
            .height(CARD_COVER_SIZE)
            .borderRadius(CARD_COVER_SIZE / 2)
            .objectFit(ImageFit.Cover)
            .backgroundColor(WIDGET_COVER_PLACEHOLDER)
            .accessibilityText($r('app.string.open_player_a11y'))
            .onClick(() => {
              this.openApp();
            })
        } else {
          Column()
            .width(CARD_COVER_SIZE)
            .height(CARD_COVER_SIZE)
            .borderRadius(CARD_COVER_SIZE / 2)
            .backgroundColor(WIDGET_COVER_PLACEHOLDER)
            .accessibilityText($r('app.string.open_player_a11y'))
            .onClick(() => {
              this.openApp();
            })
        }

        Stack() {
          SymbolGlyph(this.isPlaying ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
            .fontSize(`${CARD_PLAY_ICON_SIZE}vp`)
            .fontColor([Color.White])
            .width(CARD_PLAY_ICON_SIZE)
            .height(CARD_PLAY_ICON_SIZE)
            .translate({ x: this.isPlaying ? 0 : CARD_PLAY_ICON_SIZE * WIDGET_PLAY_OPTICAL_SHIFT })
        }
        .width(CARD_CIRCLE_SIZE)
        .height(CARD_CIRCLE_SIZE)
        .borderRadius(CARD_CIRCLE_SIZE / 2)
        .backgroundColor(WIDGET_ACCENT)
        .accessibilityText(this.isPlaying ? $r('app.string.pause') : $r('app.string.play'))
        .onClick(() => {
          this.sendCommand('cardToggle');
        })

        Stack() {
          SymbolGlyph($r('sys.symbol.forward_end_fill'))
            .fontSize(`${CARD_NEXT_ICON_SIZE}vp`)
            .fontColor([WIDGET_ICON_COLOR])
            .width(CARD_NEXT_ICON_SIZE)
            .height(CARD_NEXT_ICON_SIZE)
        }
        .width(CARD_CIRCLE_SIZE)
        .height(CARD_CIRCLE_SIZE)
        .borderRadius(CARD_CIRCLE_SIZE / 2)
        .backgroundColor(WIDGET_CONTROL_BG)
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
