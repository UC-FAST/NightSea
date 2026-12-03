import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { Icon, playbackSpeedIconName } from '../common/Icons';
import { DEFAULT_PLAYBACK_SPEED, playbackSpeedLabel } from '../model/PlaybackSpeed';

/**
 * 播放进度条上方左侧的倍速入口：直接使用当前档位对应的系统速度图标，不再使用胶囊。
 * 44vp 热区，图标使用中性色。
 */
@ComponentV2
export struct PlaybackSpeedButton {
  @Param playbackSpeed: number = DEFAULT_PLAYBACK_SPEED;
  @Event onTap: () => void = () => {
  };

  build() {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Icon({
        name: playbackSpeedIconName(this.playbackSpeed),
        iconSize: 24,
        color: Theme.TEXT_1,
        strokeWidth: 1.5
      })
    }
    .width(Theme.HIT_SIZE_LARGE)
    .height(Theme.HIT_SIZE_LARGE)
    .padding(0)
    .borderRadius(Theme.HIT_SIZE_LARGE / 2)
    .backgroundColor(Color.Transparent)
    .accessibilityText(I18n.t('playback_speed_a11y', playbackSpeedLabel(this.playbackSpeed)))
    .onClick(() => {
      this.onTap();
    })
  }
}
