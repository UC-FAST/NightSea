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
const ACTION_ICON_DIM_OPACITY: number = 0.35;
const ACTION_ICON_DIM_SCALE: number = 0.82;
const PLAY_ALL_PRESS_MS: number = 90;
const PLAY_ALL_RETURN_MS: number = 150;
const PLAY_ALL_PRESS_SCALE: number = 0.9;
/** TEXT_1 0.9 × 0.44 ≈ 原 TEXT_3 0.4，保持禁用标题观感。 */
const PLAY_ALL_TITLE_DIM_OPACITY: number = 0.44;

/** 歌曲列表和歌单详情共用的「播放全部 + 多选」标题栏。 */
@ComponentV2
export struct PlayAllHeader {
  /** 已本地化的「播放全部 N」文案：由调用方用 I18n.t 解析，Text 才能随计数变化刷新。 */
  @Param playAllText: string = '';
  /** 是否显示播放全部区域；不再用于隐藏 NAS 根页。 */
  @Param showPlayAll: boolean = true;
  /** 无可播放内容：保留区域但置灰并禁止点击。 */
  @Param playAllDisabled: boolean = false;
  @Param showSort: boolean = false;
  @Param showSource: boolean = true;
  @Param showManage: boolean = true;
  /** 空库根页：禁用排序与进入管理。 */
  @Param rootActionsDisabled: boolean = false;
  @Param manageMode: boolean = false;
  @Param allSelected: boolean = false;
  @Param title: string = '';
  @Param sortIconName: string = 'sort';
  @Param sortAscending: boolean = false;
  @Param sourceFilter: number = 0;
  @Param textShadow: boolean = false;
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
  @Local private sortScaleY: number = 1;
  @Local private sortIconOpacity: number = 1;
  @Local private sortIconScale: number = 1;
  @Local private manageActionOpacity: number = 1;
  @Local private manageActionScale: number = 1;
  @Local private selectAllOpacity: number = 1;
  @Local private selectAllScale: number = 1;
  @Local private playAllScale: number = 1;
  @Local private titleDim: number = 1;
  private sourceAnimToken: number = 0;
  private sortAnimToken: number = 0;
  private selectAllAnimToken: number = 0;


  aboutToAppear(): void {
    this.sortScaleY = this.sortAscending ? -1 : 1;
    this.titleDim = this.playAllDisabled ? PLAY_ALL_TITLE_DIM_OPACITY : 1;
  }

  aboutToDisappear(): void {
    this.sourceAnimToken++;
    this.sortAnimToken++;
    this.selectAllAnimToken++;
  }

  private isPlayAllInactive(): boolean {
    return this.manageMode || this.playAllDisabled;
  }

  private playSelectAllTap(): void {
    const token: number = ++this.selectAllAnimToken;
    this.getUIContext().animateTo({
      duration: SOURCE_ICON_OUT_MS,
      curve: Theme.EASE,
      onFinish: () => {
        if (token !== this.selectAllAnimToken) {
          return;
        }
        this.getUIContext().animateTo({
          duration: SOURCE_ICON_IN_MS,
          curve: Theme.EASE
        }, () => {
          this.selectAllOpacity = 1;
          this.selectAllScale = 1;
        });
      }
    }, () => {
      this.selectAllOpacity = ACTION_ICON_DIM_OPACITY;
      this.selectAllScale = ACTION_ICON_DIM_SCALE;
    });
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

  @Monitor('sourceFilter')
  onSourceFilterChanged(): void {
    const token: number = ++this.sourceAnimToken;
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

  private playSortTap(): void {
    const token: number = ++this.sortAnimToken;
    this.getUIContext().animateTo({
      duration: SOURCE_ICON_OUT_MS,
      curve: Theme.EASE,
      onFinish: () => {
        if (token !== this.sortAnimToken) {
          return;
        }
        this.getUIContext().animateTo({
          duration: SOURCE_ICON_IN_MS,
          curve: Theme.EASE
        }, () => {
          this.sortIconOpacity = 1;
          this.sortIconScale = 1;
        });
      }
    }, () => {
      this.sortIconOpacity = ACTION_ICON_DIM_OPACITY;
      this.sortIconScale = ACTION_ICON_DIM_SCALE;
    });
  }

  @Monitor('sortAscending')
  onSortAscendingChanged(): void {
    this.getUIContext().animateTo({
      duration: SORT_FLIP_ANIM_MS,
      curve: Theme.EASE
    }, () => {
      this.sortScaleY = this.sortAscending ? -1 : 1;
    });
  }

  @Monitor('manageMode')
  onManageModeChanged(): void {
    this.manageActionOpacity = ACTION_ICON_DIM_OPACITY;
    this.manageActionScale = ACTION_ICON_DIM_SCALE;
    this.getUIContext().animateTo({
      duration: SOURCE_ICON_IN_MS,
      curve: Theme.EASE
    }, () => {
      this.manageActionOpacity = 1;
      this.manageActionScale = 1;
    });
  }

  @Monitor('playAllDisabled')
  onPlayAllDisabledChanged(): void {
    this.getUIContext().animateTo({
      duration: Theme.D_DISABLED,
      curve: Theme.EASE
    }, () => {
      this.titleDim = this.playAllDisabled ? PLAY_ALL_TITLE_DIM_OPACITY : 1;
    });
  }

  build() {
    Row({ space: HEADER_ACTION_GAP }) {
      if (this.showPlayAll) {
        Row({ space: HEADER_ACTION_GAP }) {
          PlayCircle({
          diameter: Theme.HIT_SIZE_LARGE,
          dimmed: this.playAllDisabled,
          accessibilityLabel: this.playAllText.length > 0 ? this.playAllText : I18n.t('play_all'),
          onTap: () => {
            if (!this.isPlayAllInactive()) {
              this.onPlayAll();
            }
          }
        })
          .opacity(this.manageMode ? DISABLED_ACTION_OPACITY : 1)
          .enabled(!this.isPlayAllInactive())

        Row() {
          // 不能用带格式参数的 $r：Text 复用同一资源 id 时不会按新参数重解析，导入后数字会停留在旧值。
          Text(this.title.length > 0 ? this.title : this.playAllText)
            .fontSize(PLAY_ALL_TITLE_SIZE)
            .fontWeight(FontWeight.Bold)
            .fontColor(Theme.TEXT_1)
            .opacity(this.titleDim)
            .textShadow({
              radius: this.textShadow ? Theme.TEXT_SHADOW_RADIUS : 0,
              color: this.textShadow ? Theme.TEXT_SHADOW : Theme.TRANSPARENT,
              offsetX: 0,
              offsetY: this.textShadow ? Theme.TEXT_SHADOW_OFFSET_Y : 0
            })
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .height(Theme.HIT_SIZE_LARGE)
        .layoutWeight(1)
        .alignItems(VerticalAlign.Center)
        .opacity(this.manageMode ? DISABLED_ACTION_OPACITY : 1)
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
      } else {
        Blank().layoutWeight(1)
      }

      if (this.showSource && !this.manageMode) {
        TapButton({
          iconName: sourceFilterIconName(this.sourceFilter),
          hitSize: Theme.HIT_SIZE,
          visualSize: Theme.CONTROL_VISUAL_SIZE,
          bg: Theme.TRANSPARENT,
          blurBackdrop: false,
          iconSize: HEADER_ACTION_ICON_SIZE,
          color: Theme.TEXT_1,
          accessibilityLabel: I18n.t('source_filter'),
          onTap: () => {
            this.onSource();
          }
        })
          .opacity(this.sourceIconOpacity)
          .scale({ x: this.sourceIconScale, y: this.sourceIconScale })
      }

      if (this.showSort) {
        TapButton({
          iconName: this.sortIconName,
          hitSize: Theme.HIT_SIZE,
          visualSize: Theme.CONTROL_VISUAL_SIZE,
          bg: Theme.TRANSPARENT,
          blurBackdrop: false,
          iconSize: HEADER_ACTION_ICON_SIZE,
          color: Theme.TEXT_1,
          dimColor: Theme.TEXT_3,
          disabled: this.rootActionsDisabled,
          accessibilityLabel: I18n.t('sort'),
          onTap: () => {
            this.playSortTap();
            this.onSort();
          }
        })
          .opacity(this.sortIconOpacity)
          .scale({ x: this.sortIconScale, y: this.sortIconScale * this.sortScaleY })
      }

      if (this.manageMode) {
        TapButton({
          iconName: 'select-all',
          hitSize: Theme.HIT_SIZE,
          visualSize: Theme.CONTROL_VISUAL_SIZE,
          bg: Theme.TRANSPARENT,
          blurBackdrop: false,
          iconSize: HEADER_ACTION_ICON_SIZE,
          color: Theme.TEXT_1,
          accessibilityLabel: this.allSelected ? I18n.t('deselect_all') : I18n.t('select_all'),
          onTap: () => {
            this.playSelectAllTap();
            this.onToggleSelectAll();
          }
        })
          .opacity(this.manageActionOpacity * this.selectAllOpacity)
          .scale({
            x: this.manageActionScale * this.selectAllScale,
            y: this.manageActionScale * this.selectAllScale
          })
      } else if (this.showManage) {
        TapButton({
          iconName: 'checklist',
          hitSize: Theme.HIT_SIZE,
          visualSize: Theme.CONTROL_VISUAL_SIZE,
          bg: Theme.TRANSPARENT,
          blurBackdrop: false,
          iconSize: HEADER_ACTION_ICON_SIZE,
          color: Theme.TEXT_1,
          dimColor: Theme.TEXT_3,
          disabled: this.rootActionsDisabled,
          accessibilityLabel: I18n.t('manage'),
          onTap: () => {
            this.onManage();
          }
        })
          .opacity(this.manageActionOpacity)
          .scale({ x: this.manageActionScale, y: this.manageActionScale })
      }
    }
    .width('100%')
    .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING })
    .margin({ top: HEADER_VERTICAL_MARGIN, bottom: HEADER_VERTICAL_MARGIN })
  }
}
