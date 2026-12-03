import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { Icon, playbackSpeedIconName } from '../../../common/Icons';
import { SheetHeader } from '../../../components/SheetHeader';
import {
  SHEET_CONTENT_BOTTOM_PADDING, SHEET_SIDE_PADDING, SHEET_SORT_TOP_PADDING
} from '../../../common/LayoutConstants';
import { DEFAULT_PLAYBACK_SPEED, PLAYBACK_SPEEDS, playbackSpeedLabel } from '../../../model/PlaybackSpeed';

const SPEED_OPTION_HEIGHT: number = 44;
const SPEED_OPTION_GAP: number = 4;

/** 倍速面板：七档固定倍速单行排列，当前档高亮。 */
@ComponentV2
export struct PlaybackSpeedSheet {
  @Param currentSpeed: number = DEFAULT_PLAYBACK_SPEED;
  @Event onClose: () => void = () => {
  };
  @Event onSelect: (speed: number) => void = () => {
  };

  private isSelected(speed: number): boolean {
    return speed === this.currentSpeed;
  }

  build() {
    Column() {
      SheetHeader({
        title: $r('app.string.playback_speed'),
        onClose: () => {
          this.onClose();
        }
      })

      Row({ space: SPEED_OPTION_GAP }) {
        ForEach(PLAYBACK_SPEEDS, (speed: number) => {
          Button({ type: ButtonType.Normal, stateEffect: true }) {
            Icon({
              name: playbackSpeedIconName(speed),
              iconSize: 24,
              color: this.isSelected(speed) ? Theme.ACCENT : Theme.TEXT_2,
              strokeWidth: 1.5
            })
          }
          .layoutWeight(1)
          .height(SPEED_OPTION_HEIGHT)
          .padding(0)
          .borderRadius(Theme.R_THUMB)
          .backgroundColor(this.isSelected(speed) ? Theme.ACCENT_LT_GLOW : Theme.WHITE_05)
          .border({
            width: 1,
            color: this.isSelected(speed) ? Theme.STROKE_ACCENT : Theme.CONTROL_BORDER,
            radius: Theme.R_THUMB
          })
          .accessibilityText(I18n.t('playback_speed_option_a11y', playbackSpeedLabel(speed)))
          .onClick(() => {
            this.onSelect(speed);
          })
        }, (speed: number): string => speed.toString())
      }
      .width('100%')
      .height(SPEED_OPTION_HEIGHT)
    }
    .width('100%')
    .padding({
      left: SHEET_SIDE_PADDING,
      right: SHEET_SIDE_PADDING,
      top: SHEET_SORT_TOP_PADDING,
      bottom: SHEET_CONTENT_BOTTOM_PADDING
    })
  }
}
