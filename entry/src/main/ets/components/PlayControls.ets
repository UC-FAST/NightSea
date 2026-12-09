import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { playModeIcon, playModeKey } from '../model/PlayMode';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';
import { TapButton } from './TapButton';
import { PlayCircle } from './PlayCircle';

// 主播放/热区来自原尺寸 ×1.15 后四舍五入；上一首/下一首图标在此基础上再适度放大。
const MAIN_BUTTON_SIZE: number = 74;   // 64 × 1.15 = 73.6 → 74
const NAV_HIT_SIZE: number = 56;       // 48 × 1.15 = 55.2 → 56
const NAV_ICON_SIZE: number = 28;      // 26 → 28：提升切歌按钮辨识度，仍小于 56vp 热区
const MODE_HIT_SIZE: number = 46;      // 40 × 1.15 = 46
const MODE_ICON_SIZE: number = 20;     // 18 × 1.15 = 20.7 → 20
/** 外屏/短屏紧凑尺寸：仍保持 ≥44vp 的主要点击热区。 */
const COMPACT_MAIN_BUTTON_SIZE: number = 60;
const COMPACT_NAV_HIT_SIZE: number = 48;
const COMPACT_NAV_ICON_SIZE: number = 24; // 22 → 24：与普通模式同步适度放大
const COMPACT_MODE_HIT_SIZE: number = 40;
const COMPACT_MODE_ICON_SIZE: number = 18;

/**
 * 五个控件尺寸层级：主播放 74 > 上一首/下一首 28 图标 > 模式/列表 20 图标，
 * 视觉重量约 1 : 0.38 : 0.27，避免所有按钮一样重。
 * 紧凑模式对应 60 / 24 / 18。
 */
@ComponentV2
export struct PlayControls {
  @Require @Param vm: PlayerViewModel;
  /** 外屏/短屏：缩小按钮尺寸。 */
  @Param compact: boolean = false;
  @Event onShowList: () => void = () => {
  };
  @Local private pressed: boolean = false;

  build() {
    Row() {
      TapButton({
        iconName: playModeIcon(this.vm.playMode),
        hitSize: this.compact ? COMPACT_MODE_HIT_SIZE : MODE_HIT_SIZE,
        bg: Theme.CONTROL_BG,
        edgeColor: Theme.CONTROL_BORDER,
        iconSize: this.compact ? COMPACT_MODE_ICON_SIZE : MODE_ICON_SIZE,
        color: Theme.TEXT_2,
        accessibilityLabel: I18n.t('cycle_play_mode'),
        accessibilityHint: I18n.t('play_mode_state_a11y',
          I18n.t(playModeKey(this.vm.playMode))),
        onTap: () => {
          this.vm.cyclePlayMode();
        }
      })

      TapButton({
        iconName: 'prev',
        hitSize: this.compact ? COMPACT_NAV_HIT_SIZE : NAV_HIT_SIZE,
        bg: Theme.TRANSPARENT,
        iconSize: this.compact ? COMPACT_NAV_ICON_SIZE : NAV_ICON_SIZE,
        color: Theme.TEXT_1,
        accessibilityLabel: I18n.t('previous_track'),
        onTap: () => {
          this.vm.previous();
        }
      })

      this.MainButton()

      TapButton({
        iconName: 'next',
        hitSize: this.compact ? COMPACT_NAV_HIT_SIZE : NAV_HIT_SIZE,
        bg: Theme.TRANSPARENT,
        iconSize: this.compact ? COMPACT_NAV_ICON_SIZE : NAV_ICON_SIZE,
        color: Theme.TEXT_1,
        accessibilityLabel: I18n.t('next_track'),
        onTap: () => {
          this.vm.next();
        }
      })

      TapButton({
        iconName: 'play-queue',
        hitSize: this.compact ? COMPACT_MODE_HIT_SIZE : MODE_HIT_SIZE,
        bg: Theme.CONTROL_BG,
        edgeColor: Theme.CONTROL_BORDER,
        iconSize: this.compact ? COMPACT_MODE_ICON_SIZE : MODE_ICON_SIZE,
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
      diameter: this.compact ? COMPACT_MAIN_BUTTON_SIZE : MAIN_BUTTON_SIZE,
      playing: this.vm.isPlaying,
      onTap: () => {
        this.vm.toggle();
      }
    })
      .scale({ x: this.pressed ? Theme.PRESS_CONTROL : 1, y: this.pressed ? Theme.PRESS_CONTROL : 1 })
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
