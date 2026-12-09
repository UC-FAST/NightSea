import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { playbackSpeedIconName } from '../common/Icons';
import { DEFAULT_PLAYBACK_SPEED, playbackSpeedLabel } from '../model/PlaybackSpeed';
import { TapButton } from './TapButton';

/**
 * 播放进度条上方左侧的倍速入口：直接使用当前档位对应的系统速度图标。
 * 复用 TapButton 的 36vp 毛玻璃圆底（透明底 + 14vp 背板模糊），与歌词按钮一致；
 * 外层 44vp 热区保持不变。
 */
@ComponentV2
export struct PlaybackSpeedButton {
  @Param playbackSpeed: number = DEFAULT_PLAYBACK_SPEED;
  @Event onTap: () => void = () => {
  };

  private accessibilityLabel(): string {
    return I18n.t('playback_speed_a11y', playbackSpeedLabel(this.playbackSpeed));
  }

  build() {
    TapButton({
      iconName: playbackSpeedIconName(this.playbackSpeed),
      hitSize: Theme.HIT_SIZE_LARGE,
      visualSize: Theme.CONTROL_VISUAL_SIZE,
      bg: Theme.TRANSPARENT,
      iconSize: 24,
      color: Theme.TEXT_1,
        strokeWidth: Theme.ICON_STROKE_THIN,
      accessibilityLabel: this.accessibilityLabel(),
      onTap: () => {
        this.onTap();
      }
    })
  }
}
