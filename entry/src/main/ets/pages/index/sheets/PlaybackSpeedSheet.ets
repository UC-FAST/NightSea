import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { SheetHeader } from '../../../components/SheetHeader';
import {
  SHEET_CONTENT_BOTTOM_PADDING, SHEET_SIDE_PADDING, SHEET_SORT_TOP_PADDING
} from '../../../common/LayoutConstants';
import {
  DEFAULT_PLAYBACK_SPEED, PLAYBACK_SPEED_MAX, PLAYBACK_SPEED_MIN, PLAYBACK_SPEED_STEP, PLAYBACK_SPEEDS,
  playbackSpeedLabel, snapPlaybackSpeed
} from '../../../model/PlaybackSpeed';

const SPEED_SHEET_EXTRA_BOTTOM_PADDING: number = 24;
const SPEED_SLIDER_TRACK_INSET: number = 9;
const SPEED_LABEL_WIDTH: number = 40;
const SPEED_LABEL_ROW_HEIGHT: number = 14;

/** 倍速面板：0.5x–2.0x 滑块，吸附七个固定档位，下方显示七档刻度，松手/点击后提交。 */
@ComponentV2
export struct PlaybackSpeedSheet {
  @Param currentSpeed: number = DEFAULT_PLAYBACK_SPEED;
  @Event onClose: () => void = () => {
  };
  @Event onSelect: (speed: number) => void = () => {
  };
  @Local private displaySpeed: number = DEFAULT_PLAYBACK_SPEED;
  @Local private sliderWidth: number = 0;

  aboutToAppear(): void {
    this.displaySpeed = snapPlaybackSpeed(this.currentSpeed);
  }

  @Monitor('currentSpeed')
  onCurrentSpeedChanged(mon?: IMonitor): void {
    this.displaySpeed = snapPlaybackSpeed(this.currentSpeed);
  }

  private labelCenterX(index: number): number {
    const trackWidth: number = Math.max(0, this.sliderWidth - SPEED_SLIDER_TRACK_INSET * 2);
    const step: number = PLAYBACK_SPEEDS.length > 1
      ? trackWidth / (PLAYBACK_SPEEDS.length - 1)
      : 0;
    return SPEED_SLIDER_TRACK_INSET + step * index;
  }

  build() {
    Column() {
      SheetHeader({
        title: $r('app.string.playback_speed'),
        onClose: () => {
          this.onClose();
        }
      })

      Column({ space: 10 }) {
        Text(playbackSpeedLabel(this.displaySpeed))
          .fontSize(Theme.F_PAGE_TITLE)
          .fontWeight(FontWeight.Bold)
          .fontColor(Theme.ACCENT)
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
            this.displaySpeed = snapPlaybackSpeed(value);
            if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
              this.onSelect(this.displaySpeed);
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
    .width('100%')
    .padding({
      left: SHEET_SIDE_PADDING,
      right: SHEET_SIDE_PADDING,
      top: SHEET_SORT_TOP_PADDING,
      bottom: SHEET_CONTENT_BOTTOM_PADDING + SPEED_SHEET_EXTRA_BOTTOM_PADDING
    })
  }
}
