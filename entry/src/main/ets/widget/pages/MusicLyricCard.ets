import {
  WIDGET_ACCENT, WIDGET_ACCENT_SOFT, WIDGET_BG_BOTTOM, WIDGET_BG_GRADIENT_ANGLE, WIDGET_BG_TOP,
  WIDGET_CONTROL_BG, WIDGET_HEART_IDLE, WIDGET_ICON_COLOR, WIDGET_LYRIC_ACTIVE, WIDGET_OVERLAY_BOTTOM,
  WIDGET_OVERLAY_GRADIENT_ANGLE, WIDGET_OVERLAY_MID, WIDGET_OVERLAY_TOP, WIDGET_PLAY_OPTICAL_SHIFT,
  WIDGET_TEXT_TERTIARY
} from '../common/WidgetTheme';

const CARD_PADDING: number = 18;
const CARD_OUTER_RADIUS: number = 24;
const CARD_LYRIC_SIZE: number = 20;
const CARD_LYRIC_NEXT_SIZE: number = 16;
const CARD_NAV_SIZE: number = 46;
const CARD_NAV_ICON_SIZE: number = 22;
const CARD_PLAY_SIZE: number = 52;
const CARD_PLAY_ICON_SIZE: number = 22;
const CARD_HEART_SIZE: number = 18;
const CARD_CONTROL_HEIGHT: number = 54;
const CARD_CONTROLS_TOP_GAP: number = 16;
const CARD_CONTROLS_BOTTOM_MARGIN: number = 2;

@Entry
@ComponentV2
struct MusicLyricCard {
  @Local lyric: string = '';
  @Local nextLyric: string = '';
  @Local isPlaying: boolean = false;
  @Local isFavorite: boolean = false;
  @Local loopMode: number = 2;
  @Local hasBackdrop: boolean = false;
  @Local backdropKey: string = '';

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
        .margin({ top: CARD_CONTROLS_TOP_GAP, bottom: CARD_CONTROLS_BOTTOM_MARGIN })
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
