import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { PlayCircle } from './PlayCircle';
import { TapButton } from './TapButton';
import { sourceFilterIconName } from '../common/library/LibraryTypes';
import { DISABLED_ACTION_OPACITY } from '../common/library/LibraryConstants';
import {
  HEADER_ACTION_GAP, HEADER_ACTION_ICON_SIZE, HEADER_VERTICAL_MARGIN, PLAY_ALL_TITLE_SIZE
} from '../common/LayoutConstants';

const SOURCE_ICON_OUT_MS: number = 80;
const SOURCE_ICON_IN_MS: number = 150;
const SORT_FLIP_ANIM_MS: number = 180;
const MANAGE_SWITCH_ANIM_MS: number = 180;
const ACTION_ICON_DIM_OPACITY: number = 0.35;
const ACTION_ICON_DIM_SCALE: number = 0.82;
const PLAY_ALL_PRESS_MS: number = 90;
const PLAY_ALL_RETURN_MS: number = 150;
const PLAY_ALL_PRESS_SCALE: number = 0.9;
const ACTION_PRESS_MS: number = 90;
const ACTION_RETURN_MS: number = 150;
const ACTION_PRESS_SCALE: number = 0.9;
/** TEXT_1 0.9 × 0.44 ≈ 原 TEXT_3 0.4，保持禁用标题观感。 */
const PLAY_ALL_TITLE_DIM_OPACITY: number = 0.44;

/** 歌曲列表和歌单详情共用的「播放全部 + 多选」标题栏。 */
@ComponentV2
export struct LibraryActionRow {
  /** 可播放歌曲数量：文案与禁用态都由它与 playAllTitleOnly 派生。 */
  @Param playAllCount: number = 0;
  /** 仅显示「播放全部」无计数（NAS 根页）。 */
  @Param playAllTitleOnly: boolean = false;
  /** 来源筛选是否适用于当前页面；不可用时按钮保留在原位并置灰禁用。 */
  @Param showSource: boolean = true;
  /** 云同步关闭或未登录时整体隐藏来源按钮（不占位）。 */
  @Param hideSource: boolean = false;
  /** 多选（管理）是否可用；不可用时按钮保留在原位并置灰禁用。 */
  @Param showManage: boolean = true;
  /** 空库根页：禁用排序与进入管理。 */
  @Param rootActionsDisabled: boolean = false;
  @Param manageMode: boolean = false;
  @Param allSelected: boolean = false;
  @Param sortIconName: string = 'sort';
  @Param sortAscending: boolean = false;
  @Param sourceFilter: number = 0;
  @Event onPlayAll: () => void = () => {
  };
  @Event onSource: () => void = () => {
  };
  @Event onSort: () => void = () => {
  };
  @Event onManage: () => void = () => {
  };
  @Event onToggleSelectAll: () => void = () => {
  };
  @Local private sourceIconOpacity: number = 1;
  @Local private sourceIconScale: number = 1;
  @Local private sourcePressScale: number = 1;
  @Local private sortPressScale: number = 1;
  @Local private manageButtonOpacity: number = 1;
  @Local private manageButtonScale: number = 1;
  @Local private managePressScale: number = 1;
  @Local private selectAllButtonOpacity: number = 0;
  @Local private selectAllButtonScale: number = ACTION_ICON_DIM_SCALE;
  @Local private selectAllPressScale: number = 1;
  @Local private playAllScale: number = 1;
  @Local private titleDim: number = 1;
  private sourceAnimToken: number = 0;


  aboutToAppear(): void {
    this.titleDim = this.playAllCount <= 0 ? PLAY_ALL_TITLE_DIM_OPACITY : 1;
    this.manageButtonOpacity = this.manageMode ? 0 : 1;
    this.manageButtonScale = this.manageMode ? ACTION_ICON_DIM_SCALE : 1;
    this.selectAllButtonOpacity = this.manageMode ? 1 : 0;
    this.selectAllButtonScale = this.manageMode ? 1 : ACTION_ICON_DIM_SCALE;
  }

  aboutToDisappear(): void {
    this.sourceAnimToken++;
  }

  private isPlayAllInactive(): boolean {
    return this.manageMode || this.playAllCount <= 0;
  }

  private sourceDisabled(): boolean {
    return !this.showSource || this.manageMode;
  }

  private manageDisabled(): boolean {
    return !this.showManage || this.rootActionsDisabled || this.manageMode;
  }

  private playAllText(): string {
    return this.playAllTitleOnly ? I18n.t('play_all') : I18n.t('play_all_count', this.playAllCount);
  }

  private playAllDown(): void {
    this.getUIContext().animateTo({
      duration: PLAY_ALL_PRESS_MS,
      curve: Theme.EASE
    }, () => {
      this.playAllScale = PLAY_ALL_PRESS_SCALE;
    });
  }

  private playAllUp(): void {
    this.getUIContext().animateTo({
      duration: PLAY_ALL_RETURN_MS,
      curve: Theme.EASE
    }, () => {
      this.playAllScale = 1;
    });
  }

  private sourceDown(): void {
    this.getUIContext().animateTo({
      duration: ACTION_PRESS_MS,
      curve: Theme.EASE
    }, () => {
      this.sourcePressScale = ACTION_PRESS_SCALE;
    });
  }

  private sourceUp(): void {
    this.getUIContext().animateTo({
      duration: ACTION_RETURN_MS,
      curve: Theme.EASE
    }, () => {
      this.sourcePressScale = 1;
    });
  }

  private manageDown(): void {
    this.getUIContext().animateTo({
      duration: ACTION_PRESS_MS,
      curve: Theme.EASE
    }, () => {
      this.managePressScale = ACTION_PRESS_SCALE;
    });
  }

  private manageUp(): void {
    this.getUIContext().animateTo({
      duration: ACTION_RETURN_MS,
      curve: Theme.EASE
    }, () => {
      this.managePressScale = 1;
    });
  }

  // 按下即缩小，松手才回到原尺寸；点击只负责业务动作，不再叠加一次缩放。
  private sortDown(): void {
    this.getUIContext().animateTo({
      duration: ACTION_PRESS_MS,
      curve: Theme.EASE
    }, () => {
      this.sortPressScale = ACTION_PRESS_SCALE;
    });
  }

  private sortUp(): void {
    this.getUIContext().animateTo({
      duration: ACTION_RETURN_MS,
      curve: Theme.EASE
    }, () => {
      this.sortPressScale = 1;
    });
  }

  private selectAllDown(): void {
    this.getUIContext().animateTo({
      duration: ACTION_PRESS_MS,
      curve: Theme.EASE
    }, () => {
      this.selectAllPressScale = ACTION_PRESS_SCALE;
    });
  }

  private selectAllUp(): void {
    this.getUIContext().animateTo({
      duration: ACTION_RETURN_MS,
      curve: Theme.EASE
    }, () => {
      this.selectAllPressScale = 1;
    });
  }

  @Monitor('sourceFilter')
  onSourceFilterChanged(): void {
    const token: number = ++this.sourceAnimToken;
    this.sourcePressScale = 1;
    this.getUIContext().animateTo({
      duration: SOURCE_ICON_OUT_MS,
      curve: Theme.EASE,
      onFinish: () => {
        if (token !== this.sourceAnimToken) {
          return;
        }
        this.getUIContext().animateTo({
          duration: SOURCE_ICON_IN_MS,
          curve: Theme.EASE
        }, () => {
          this.sourceIconOpacity = 1;
          this.sourceIconScale = 1;
        });
      }
    }, () => {
      this.sourceIconOpacity = ACTION_ICON_DIM_OPACITY;
      this.sourceIconScale = ACTION_ICON_DIM_SCALE;
    });
  }

  @Monitor('manageMode')
  onManageModeChanged(): void {
    this.managePressScale = 1;
    this.selectAllPressScale = 1;
    this.getUIContext().animateTo({
      duration: MANAGE_SWITCH_ANIM_MS,
      curve: Theme.EASE
    }, () => {
      this.manageButtonOpacity = this.manageMode ? 0 : 1;
      this.manageButtonScale = this.manageMode ? ACTION_ICON_DIM_SCALE : 1;
      this.selectAllButtonOpacity = this.manageMode ? 1 : 0;
      this.selectAllButtonScale = this.manageMode ? 1 : ACTION_ICON_DIM_SCALE;
    });
  }

  @Monitor('playAllCount')
  onPlayAllCountChanged(): void {
    this.getUIContext().animateTo({
      duration: Theme.D_DISABLED,
      curve: Theme.EASE
    }, () => {
      this.titleDim = this.playAllCount <= 0 ? PLAY_ALL_TITLE_DIM_OPACITY : 1;
    });
  }

  build() {
    Row({ space: HEADER_ACTION_GAP }) {
      Row({ space: HEADER_ACTION_GAP }) {
        PlayCircle({
          diameter: Theme.HIT_SIZE_LARGE,
          dimmed: this.playAllCount <= 0,
          accessibilityLabel: this.playAllText(),
          onTap: () => {
            if (!this.isPlayAllInactive()) {
              this.onPlayAll();
            }
          }
        })
          .opacity(this.manageMode ? DISABLED_ACTION_OPACITY : 1)
          .animation({ duration: Theme.D_DISABLED, curve: Theme.EASE })
          .enabled(!this.isPlayAllInactive())

        Row() {
          // 不能用带格式参数的 $r：Text 复用同一资源 id 时不会按新参数重解析，导入后数字会停留在旧值。
          Text(this.playAllText())
            .fontSize(PLAY_ALL_TITLE_SIZE)
            .fontWeight(FontWeight.Bold)
            .fontColor(Theme.TEXT_1)
            .opacity(this.titleDim)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .height(Theme.HIT_SIZE_LARGE)
        .layoutWeight(1)
        .alignItems(VerticalAlign.Center)
        .opacity(this.manageMode ? DISABLED_ACTION_OPACITY : 1)
        .animation({ duration: Theme.D_DISABLED, curve: Theme.EASE })
        // 播放动作已由左侧 PlayCircle 暴露，标题行及其文本不再单独获得焦点。
        .accessibilityLevel('no-hide-descendants')
        .onClick(() => {
          if (!this.isPlayAllInactive()) {
            this.onPlayAll();
          }
        })
      }
      .height(Theme.HIT_SIZE_LARGE)
      .layoutWeight(1)
      .alignItems(VerticalAlign.Center)
      .scale({
        x: this.playAllScale,
        y: this.playAllScale,
        centerX: '0%',
        centerY: '50%'
      })
      .onTouch((event: TouchEvent) => {
        if (this.isPlayAllInactive()) {
          return;
        }
        if (event.type === TouchType.Down) {
          this.playAllDown();
        } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
          this.playAllUp();
        }
      })

      if (!this.hideSource) {
        TapButton({
          iconName: sourceFilterIconName(this.sourceFilter),
          hitSize: Theme.HIT_SIZE,
          visualSize: Theme.CONTROL_VISUAL_SIZE,
          bg: Theme.TRANSPARENT,
          blurBackdrop: false,
          useSystemPressEffect: false,
          iconSize: HEADER_ACTION_ICON_SIZE,
          color: Theme.TEXT_1,
          dimColor: Theme.TEXT_3,
          disabled: this.sourceDisabled(),
          accessibilityLabel: I18n.t('source_filter'),
          onPressDown: () => {
            this.sourceDown();
          },
          onPressUp: () => {
            this.sourceUp();
          },
          onTap: () => {
            this.onSource();
          }
        })
          .opacity(this.sourceIconOpacity)
          .scale({
            x: this.sourceIconScale * this.sourcePressScale,
            y: this.sourceIconScale * this.sourcePressScale
          })
      }

      // 翻转由父层 Row 的隐式动画承担，按下缩放仍由 TapButton 独立控制；
      // 一级/二级切换导致 sortAscending 变化时同样会平滑翻转。
      Row() {
        TapButton({
          iconName: this.sortIconName,
          hitSize: Theme.HIT_SIZE,
          visualSize: Theme.CONTROL_VISUAL_SIZE,
          bg: Theme.TRANSPARENT,
          blurBackdrop: false,
          useSystemPressEffect: false,
          iconSize: HEADER_ACTION_ICON_SIZE,
          color: Theme.TEXT_1,
          dimColor: Theme.TEXT_3,
          disabled: this.rootActionsDisabled,
          accessibilityLabel: I18n.t('sort'),
          onPressDown: () => {
            this.sortDown();
          },
          onPressUp: () => {
            this.sortUp();
          },
          onTap: () => {
            this.onSort();
          }
        })
          .scale({ x: this.sortPressScale, y: this.sortPressScale })
      }
      .scale({ x: 1, y: this.sortAscending ? -1 : 1 })
      .animation({ duration: SORT_FLIP_ANIM_MS, curve: Theme.EASE })

      // 两个按钮常驻同一命中区，用透明度与缩放交叉过渡，切换时不推动其他按钮。
      Stack({ alignContent: Alignment.Center }) {
        TapButton({
          iconName: 'checklist',
          hitSize: Theme.HIT_SIZE,
          visualSize: Theme.CONTROL_VISUAL_SIZE,
          bg: Theme.TRANSPARENT,
          blurBackdrop: false,
          useSystemPressEffect: false,
          iconSize: HEADER_ACTION_ICON_SIZE,
          color: Theme.TEXT_1,
          dimColor: Theme.TEXT_3,
          disabled: this.manageDisabled(),
          accessibilityLabel: I18n.t('manage'),
          onPressDown: () => {
            this.manageDown();
          },
          onPressUp: () => {
            this.manageUp();
          },
          onTap: () => {
            this.onManage();
          }
        })
          .opacity(this.manageButtonOpacity)
          .scale({
            x: this.manageButtonScale * this.managePressScale,
            y: this.manageButtonScale * this.managePressScale
          })
          .hitTestBehavior(this.manageMode ? HitTestMode.None : HitTestMode.Default)
          .accessibilityLevel(this.manageMode ? 'no' : 'auto')

        TapButton({
          iconName: 'select-all',
          hitSize: Theme.HIT_SIZE,
          visualSize: Theme.CONTROL_VISUAL_SIZE,
          bg: Theme.TRANSPARENT,
          blurBackdrop: false,
          useSystemPressEffect: false,
          iconSize: HEADER_ACTION_ICON_SIZE,
          color: Theme.TEXT_1,
          disabled: !this.manageMode,
          accessibilityLabel: this.allSelected ? I18n.t('deselect_all') : I18n.t('select_all'),
          onPressDown: () => {
            this.selectAllDown();
          },
          onPressUp: () => {
            this.selectAllUp();
          },
          onTap: () => {
            this.onToggleSelectAll();
          }
        })
          .opacity(this.selectAllButtonOpacity)
          .scale({
            x: this.selectAllButtonScale * this.selectAllPressScale,
            y: this.selectAllButtonScale * this.selectAllPressScale
          })
          .hitTestBehavior(this.manageMode ? HitTestMode.Default : HitTestMode.None)
          .accessibilityLevel(this.manageMode ? 'auto' : 'no')
      }
      .width(Theme.HIT_SIZE)
      .height(Theme.HIT_SIZE)
    }
    .width('100%')
    .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
    .margin({ top: HEADER_VERTICAL_MARGIN, bottom: HEADER_VERTICAL_MARGIN })
  }
}
