import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { SheetPadPreset, SheetScaffold } from '../../../components/SheetScaffold';
import { SHEET_CONTENT_BOTTOM_PADDING } from '../../../common/LayoutConstants';
import {
  DEFAULT_PLAYBACK_SPEED, PLAYBACK_SPEED_MAX, PLAYBACK_SPEED_MIN, PLAYBACK_SPEED_STEP, PLAYBACK_SPEEDS,
  playbackSpeedLabel, snapPlaybackSpeed
} from '../../../model/PlaybackSpeed';

const SPEED_SHEET_EXTRA_BOTTOM_PADDING: number = 24;
const SPEED_SLIDER_TRACK_INSET: number = 9;
const SPEED_LABEL_WIDTH: number = 40;
const SPEED_LABEL_ROW_HEIGHT: number = 14;
const SPEED_LABEL_ANIM_MS: number = 140;
const SPEED_LABEL_ENTER_OPACITY: number = 0.35;
const SPEED_LABEL_ENTER_SCALE: number = 0.92;

/** 倍速面板：0.5x–2.0x 滑块，吸附七个固定档位，下方显示七档刻度，松手/点击后提交。 */
@ComponentV2
export struct PlaybackSpeedSheet {
  @Param currentSpeed: number = DEFAULT_PLAYBACK_SPEED;
  @Event onClose: () => void = () => {
  };
  @Event onSelect: (speed: number) => void = () => {
  };
  @Local private displaySpeed: number = DEFAULT_PLAYBACK_SPEED;
  @Local private selectedSpeed: number = DEFAULT_PLAYBACK_SPEED;
  @Local private sliderWidth: number = 0;
  @Local private labelOpacity: number = 1;
  @Local private labelScale: number = 1;

  aboutToAppear(): void {
    this.displaySpeed = snapPlaybackSpeed(this.currentSpeed);
    this.selectedSpeed = this.displaySpeed;
  }

  @Monitor('currentSpeed')
  onCurrentSpeedChanged(mon?: IMonitor): void {
    this.displaySpeed = snapPlaybackSpeed(this.currentSpeed);
    this.selectedSpeed = this.displaySpeed;
  }

  private labelCenterX(index: number): number {
    const trackWidth: number = Math.max(0, this.sliderWidth - SPEED_SLIDER_TRACK_INSET * 2);
    const step: number = PLAYBACK_SPEEDS.length > 1
      ? trackWidth / (PLAYBACK_SPEEDS.length - 1)
      : 0;
    return SPEED_SLIDER_TRACK_INSET + step * index;
  }

  private playSpeedLabelSwitch(): void {
    this.labelOpacity = SPEED_LABEL_ENTER_OPACITY;
    this.labelScale = SPEED_LABEL_ENTER_SCALE;
    this.getUIContext().animateTo({
      duration: SPEED_LABEL_ANIM_MS,
      curve: Theme.EASE
    }, () => {
      this.labelOpacity = 1;
      this.labelScale = 1;
    });
  }

  @Builder
  SpeedContent() {
    Column({ space: 10 }) {
      Text(playbackSpeedLabel(this.displaySpeed))
        .fontSize(Theme.F_PAGE_TITLE)
        .fontWeight(FontWeight.Bold)
        .fontColor(Theme.ACCENT)
        .opacity(this.labelOpacity)
        .scale({ x: this.labelScale, y: this.labelScale })
      Slider({
        value: this.displaySpeed,
        min: PLAYBACK_SPEED_MIN,
        max: PLAYBACK_SPEED_MAX,
        step: PLAYBACK_SPEED_STEP
      })
        .width('100%')
        .selectedColor(Theme.ACCENT)
        .trackColor(Theme.TRACK_UNPLAYED)
        .blockColor(Theme.ACCENT)
        .blockSize({ width: 18, height: 18 })
        .showSteps(true)
        .onAreaChange((oldValue: Area, newValue: Area) => {
          const width: number = Number(newValue.width);
          if (width > 0 && Math.abs(width - this.sliderWidth) > 0.5) {
            this.sliderWidth = width;
          }
        })
        .accessibilityText(I18n.t('playback_speed_slider'))
        .accessibilityDescription(playbackSpeedLabel(this.displaySpeed))
        .onChange((value: number, mode: SliderChangeMode) => {
          const next: number = snapPlaybackSpeed(value);
          const labelChanged: boolean = next !== this.displaySpeed;
          this.displaySpeed = next;
          if (labelChanged) {
            this.playSpeedLabelSwitch();
          }
          if (mode !== SliderChangeMode.Begin && next !== this.selectedSpeed) {
            this.selectedSpeed = next;
            this.onSelect(next);
          }
        })
      if (this.sliderWidth > 0) {
        Stack() {
          ForEach(PLAYBACK_SPEEDS, (speed: number, index: number) => {
            Text(playbackSpeedLabel(speed))
              .width(SPEED_LABEL_WIDTH)
              .fontSize(10)
              .fontWeight(this.displaySpeed === speed ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.displaySpeed === speed ? Theme.ACCENT : Theme.TEXT_3)
              .textAlign(TextAlign.Center)
              .position({ x: this.labelCenterX(index) - SPEED_LABEL_WIDTH / 2, y: 0 })
          }, (speed: number) => `${speed}`)
        }
        .width('100%')
        .height(SPEED_LABEL_ROW_HEIGHT)
        .accessibilityLevel('no')
      } else {
        Row()
          .width('100%')
          .height(SPEED_LABEL_ROW_HEIGHT)
          .accessibilityLevel('no')
      }
    }
    .width('100%')
  }

  build() {
    SheetScaffold({
      headerTitle: $r('app.string.playback_speed'),
      padPreset: SheetPadPreset.TIGHT,
      bottomPadding: SHEET_CONTENT_BOTTOM_PADDING + SPEED_SHEET_EXTRA_BOTTOM_PADDING,
      onClose: () => {
        this.onClose();
      },
      content: (): void => {
        this.SpeedContent()
      }
    })
  }
}
