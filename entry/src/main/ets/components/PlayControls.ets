import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { playModeIcon } from '../model/PlayMode';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';
import { TapButton } from './TapButton';
import { PlayCircle } from './PlayCircle';

// 原尺寸 ×1.15 后四舍五入到最近的偶数。
const MAIN_BUTTON_SIZE: number = 74;   // 64 × 1.15 = 73.6 → 74
const NAV_HIT_SIZE: number = 56;       // 48 × 1.15 = 55.2 → 56
const NAV_ICON_SIZE: number = 26;      // 22 × 1.15 = 25.3 → 26
const MODE_HIT_SIZE: number = 46;      // 40 × 1.15 = 46
const MODE_ICON_SIZE: number = 20;     // 18 × 1.15 = 20.7 → 20

/**
 * 五个控件尺寸层级：主播放 74 > 上一首/下一首 26 图标 > 模式/列表 20 图标，
 * 视觉重量约 1 : 0.35 : 0.27，避免所有按钮一样重。
 */
@Component
export struct PlayControls {
  @ObjectLink vm: PlayerViewModel;
  onShowList: () => void = () => {
  };
  @State private pressed: boolean = false;

  build() {
    Row() {
      TapButton({
        iconName: playModeIcon(this.vm.playMode),
        hitSize: MODE_HIT_SIZE,
        bg: Theme.WHITE_05,
        iconSize: MODE_ICON_SIZE,
        color: Theme.TEXT_2,
        accessibilityLabel: I18n.t('cycle_play_mode'),
        onTap: () => {
          this.vm.cyclePlayMode();
        }
      })

      TapButton({
        iconName: 'prev',
        hitSize: NAV_HIT_SIZE,
        bg: Theme.TRANSPARENT,
        iconSize: NAV_ICON_SIZE,
        color: Theme.TEXT_1,
        accessibilityLabel: I18n.t('previous_track'),
        onTap: () => {
          this.vm.previous();
        }
      })

      this.MainButton()

      TapButton({
        iconName: 'next',
        hitSize: NAV_HIT_SIZE,
        bg: Theme.TRANSPARENT,
        iconSize: NAV_ICON_SIZE,
        color: Theme.TEXT_1,
        accessibilityLabel: I18n.t('next_track'),
        onTap: () => {
          this.vm.next();
        }
      })

      TapButton({
        iconName: 'play-queue',
        hitSize: MODE_HIT_SIZE,
        bg: Theme.WHITE_05,
        iconSize: MODE_ICON_SIZE,
        color: Theme.TEXT_2,
        accessibilityLabel: I18n.t('play_queue_title'),
        onTap: () => {
          this.onShowList();
        }
      })
    }
    .width('100%')
    .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
    .justifyContent(FlexAlign.SpaceBetween)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  MainButton() {
    PlayCircle({
      diameter: MAIN_BUTTON_SIZE,
      playing: this.vm.isPlaying,
      onTap: () => {
        this.vm.toggle();
      }
    })
      .scale({ x: this.pressed ? 0.96 : 1, y: this.pressed ? 0.96 : 1 })
      .animation({ duration: Theme.D_PRESS, curve: Theme.EASE })
      .onTouch((event: TouchEvent) => {
        if (event.type === TouchType.Down) {
          this.pressed = true;
        } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
          this.pressed = false;
        }
      })
  }
}
