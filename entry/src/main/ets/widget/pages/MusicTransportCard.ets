import {
  WIDGET_ACCENT, WIDGET_BG_BOTTOM, WIDGET_BG_GRADIENT_ANGLE, WIDGET_BG_TOP, WIDGET_CONTROL_BG,
  WIDGET_ICON_COLOR, WIDGET_OVERLAY_BOTTOM, WIDGET_OVERLAY_GRADIENT_ANGLE, WIDGET_OVERLAY_MID,
  WIDGET_OVERLAY_TOP, WIDGET_PLAY_OPTICAL_SHIFT
} from '../common/WidgetTheme';

const CARD_PADDING: number = 10;
const CARD_SIDE_PADDING: number = 6;
const CARD_HIT_SIZE: number = 44;
const CARD_OUTER_RADIUS: number = 18;
const CARD_NAV_SIZE: number = 36;
const CARD_NAV_ICON_SIZE: number = 18;
const CARD_PLAY_SIZE: number = 44;
const CARD_PLAY_ICON_SIZE: number = 20;

@Entry
@ComponentV2
struct MusicTransportCard {
  @Local isPlaying: boolean = false;
  @Local hasBackdrop: boolean = false;
  @Local backdropKey: string = '';

  private sendCommand(method: string): void {
    postCardAction(this, {
      action: 'call',
      abilityName: 'EntryAbility',
      params: { 'method': method }
    });
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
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
        .width(CARD_HIT_SIZE)
        .height('100%')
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
        .width(CARD_HIT_SIZE)
        .height('100%')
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
        .width(CARD_HIT_SIZE)
        .height('100%')
        .alignContent(Alignment.Center)
        .accessibilityText($r('app.string.next_track'))
        .onClick(() => {
          this.sendCommand('cardNext');
        })
      }
      .width('100%')
      .height('100%')
      .padding({
        left: CARD_SIDE_PADDING,
        right: CARD_SIDE_PADDING,
        top: CARD_PADDING,
        bottom: CARD_PADDING
      })
      .justifyContent(FlexAlign.SpaceBetween)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .borderRadius(CARD_OUTER_RADIUS)
  }
}
