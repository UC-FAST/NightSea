import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { playbackSpeedIconName } from '../common/Icons';
import { DEFAULT_PLAYBACK_SPEED, playbackSpeedLabel } from '../model/PlaybackSpeed';
import { TapButton } from './TapButton';

const SPEED_ICON_FADE_IN_MS: number = 160;
const SPEED_ICON_ENTER_OPACITY: number = 0.45;
const SPEED_ICON_ENTER_SCALE: number = 0.86;
const SPEED_PRESS_MS: number = 90;
const SPEED_PRESS_RETURN_MS: number = 150;
const SPEED_PRESS_SCALE: number = 0.9;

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

  @Local private displayedSpeed: number = DEFAULT_PLAYBACK_SPEED;
  @Local private iconOpacity: number = 1;
  @Local private iconScale: number = 1;
  @Local private pressScale: number = 1;
  private pressAnimToken: number = 0;

  aboutToAppear(): void {
    this.displayedSpeed = this.playbackSpeed;
  }

  aboutToDisappear(): void {
    this.pressAnimToken++;
  }

  private playPress(): void {
    const token: number = ++this.pressAnimToken;
    this.getUIContext().animateTo({
      duration: SPEED_PRESS_MS,
      curve: Theme.EASE,
      onFinish: () => {
        if (token !== this.pressAnimToken) {
          return;
        }
        this.getUIContext().animateTo({
          duration: SPEED_PRESS_RETURN_MS,
          curve: Theme.EASE
        }, () => {
          this.pressScale = 1;
        });
      }
    }, () => {
      this.pressScale = SPEED_PRESS_SCALE;
    });
  }

  /** 档位变化：图标立即切换，再从略小略淡的状态淡入复原。 */
  @Monitor('playbackSpeed')
  private onPlaybackSpeedChanged(mon?: IMonitor): void {
    this.displayedSpeed = this.playbackSpeed;
    this.iconOpacity = SPEED_ICON_ENTER_OPACITY;
    this.iconScale = SPEED_ICON_ENTER_SCALE;
    this.getUIContext().animateTo({
      duration: SPEED_ICON_FADE_IN_MS,
      curve: Theme.EASE
    }, () => {
      this.iconOpacity = 1;
      this.iconScale = 1;
    });
  }

  private accessibilityLabel(): string {
    return I18n.t('playback_speed_a11y', playbackSpeedLabel(this.playbackSpeed));
  }

  build() {
    TapButton({
      iconName: playbackSpeedIconName(this.displayedSpeed),
      hitSize: Theme.HIT_SIZE_LARGE,
      visualSize: Theme.CONTROL_VISUAL_SIZE,
      bg: Theme.TRANSPARENT,
      iconSize: 24,
      color: Theme.TEXT_2,
      strokeWidth: Theme.ICON_STROKE_THIN,
      accessibilityLabel: this.accessibilityLabel(),
      onTap: () => {
        this.playPress();
        this.onTap();
      }
    })
      .opacity(this.iconOpacity)
      .scale({ x: this.iconScale * this.pressScale, y: this.iconScale * this.pressScale })
  }
}
