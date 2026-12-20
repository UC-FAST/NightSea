import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { playModeIcon, playModeKey } from '../model/PlayMode';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';
import { coverSlideState } from '../viewmodel/CoverSlideState';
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
const MODE_POP_UP_MS: number = 110;
const MODE_POP_DOWN_MS: number = 140;
const MODE_POP_SCALE: number = 1.14;
const MODE_POP_TILT: number = 10;
const NAV_PRESS_MS: number = 90;
const NAV_RETURN_MS: number = 150;
const NAV_PRESS_SCALE: number = 0.9;
const NAV_NUDGE_VP: number = 4;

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
  @Local private playScale: number = 1;
  @Local private modeScale: number = 1;
  @Local private modeTilt: number = 0;
  @Local private prevScale: number = 1;
  @Local private prevShift: number = 0;
  @Local private nextScale: number = 1;
  @Local private nextShift: number = 0;
  @Local private queueScale: number = 1;

  private modeDown(): void {
    this.getUIContext().animateTo({
      duration: MODE_POP_UP_MS,
      curve: Theme.EASE
    }, () => {
      this.modeScale = MODE_POP_SCALE;
      this.modeTilt = MODE_POP_TILT;
    });
  }

  private modeUp(): void {
    this.getUIContext().animateTo({
      duration: MODE_POP_DOWN_MS,
      curve: Theme.EASE
    }, () => {
      this.modeScale = 1;
      this.modeTilt = 0;
    });
  }

  private prevDown(): void {
    this.getUIContext().animateTo({
      duration: NAV_PRESS_MS,
      curve: Theme.EASE
    }, () => {
      this.prevScale = NAV_PRESS_SCALE;
      this.prevShift = -NAV_NUDGE_VP;
    });
  }

  private prevUp(): void {
    this.getUIContext().animateTo({
      duration: NAV_RETURN_MS,
      curve: Theme.EASE
    }, () => {
      this.prevScale = 1;
      this.prevShift = 0;
    });
  }

  private nextDown(): void {
    this.getUIContext().animateTo({
      duration: NAV_PRESS_MS,
      curve: Theme.EASE
    }, () => {
      this.nextScale = NAV_PRESS_SCALE;
      this.nextShift = NAV_NUDGE_VP;
    });
  }

  private nextUp(): void {
    this.getUIContext().animateTo({
      duration: NAV_RETURN_MS,
      curve: Theme.EASE
    }, () => {
      this.nextScale = 1;
      this.nextShift = 0;
    });
  }

  private queueDown(): void {
    this.getUIContext().animateTo({
      duration: NAV_PRESS_MS,
      curve: Theme.EASE
    }, () => {
      this.queueScale = NAV_PRESS_SCALE;
    });
  }

  private queueUp(): void {
    this.getUIContext().animateTo({
      duration: NAV_RETURN_MS,
      curve: Theme.EASE
    }, () => {
      this.queueScale = 1;
    });
  }

  private mainDown(): void {
    this.getUIContext().animateTo({
      duration: Theme.D_PRESS,
      curve: Theme.EASE
    }, () => {
      this.playScale = Theme.PRESS_CONTROL;
    });
  }

  private mainUp(): void {
    this.getUIContext().animateTo({
      duration: Theme.D_PRESS,
      curve: Theme.EASE
    }, () => {
      this.playScale = 1;
    });
  }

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
        onPressDown: () => {
          this.modeDown();
        },
        onPressUp: () => {
          this.modeUp();
        },
        onTap: () => {
          this.vm.cyclePlayMode();
        }
      })
        .scale({ x: this.modeScale, y: this.modeScale })
        .rotate({ angle: this.modeTilt })

      TapButton({
        iconName: 'prev',
        hitSize: this.compact ? COMPACT_NAV_HIT_SIZE : NAV_HIT_SIZE,
        bg: Theme.TRANSPARENT,
        iconSize: this.compact ? COMPACT_NAV_ICON_SIZE : NAV_ICON_SIZE,
        color: Theme.TEXT_1,
        accessibilityLabel: I18n.t('previous_track'),
        onPressDown: () => {
          this.prevDown();
        },
        onPressUp: () => {
          this.prevUp();
        },
        onTap: () => {
          coverSlideState.arm(-1);
          this.vm.previousOrRestart();
        }
      })
        .scale({ x: this.prevScale, y: this.prevScale })
        .translate({ x: this.prevShift })

      this.MainButton()

      TapButton({
        iconName: 'next',
        hitSize: this.compact ? COMPACT_NAV_HIT_SIZE : NAV_HIT_SIZE,
        bg: Theme.TRANSPARENT,
        iconSize: this.compact ? COMPACT_NAV_ICON_SIZE : NAV_ICON_SIZE,
        color: Theme.TEXT_1,
        accessibilityLabel: I18n.t('next_track'),
        onPressDown: () => {
          this.nextDown();
        },
        onPressUp: () => {
          this.nextUp();
        },
        onTap: () => {
          coverSlideState.arm(1);
          this.vm.nextTrack();
        }
      })
        .scale({ x: this.nextScale, y: this.nextScale })
        .translate({ x: this.nextShift })

      TapButton({
        iconName: 'play-queue',
        hitSize: this.compact ? COMPACT_MODE_HIT_SIZE : MODE_HIT_SIZE,
        bg: Theme.CONTROL_BG,
        edgeColor: Theme.CONTROL_BORDER,
        iconSize: this.compact ? COMPACT_MODE_ICON_SIZE : MODE_ICON_SIZE,
        color: Theme.TEXT_2,
        accessibilityLabel: I18n.t('play_queue_title'),
        onPressDown: () => {
          this.queueDown();
        },
        onPressUp: () => {
          this.queueUp();
        },
        onTap: () => {
          this.onShowList();
        }
      })
        .scale({ x: this.queueScale, y: this.queueScale })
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
      onPressDown: () => {
        this.mainDown();
      },
      onPressUp: () => {
        this.mainUp();
      },
      onTap: () => {
        this.vm.toggle();
      }
    })
      .scale({ x: this.playScale, y: this.playScale })
  }
}
