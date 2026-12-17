import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { Icon } from '../common/Icons';
import { CoverArt } from './CoverArt';
import { MediaRow } from './MediaRow';
import { CloudStateBadge } from './CloudStateBadge';
import { CloudSyncBadgeState } from '../model/CloudSyncBadgeState';
import { collectionSecondaryText } from '../common/MediaText';
import { collectionA11yLabel, longPressCustomActions, selectionStateText } from '../common/MediaA11y';
import { playRevealScale } from '../common/RevealScale';
import { ROW_COVER_TRAILING_GAP } from '../common/LayoutConstants';
import { DISABLED_ACTION_OPACITY } from '../common/library/LibraryConstants';

const FAVORITE_ICON_SIZE: number = 22;
const ARROW_ICON_SIZE: number = 16;
const TRAILING_ACTION_GAP: number = 4;

/**
 * 集合行：专辑、文件夹、歌手、歌单共用。
 * 与歌曲行共用 MediaRow 骨架：48vp 圆形封面、16vp 标题、14vp 副标题、72vp 行高；
 * 右侧显示数量与箭头，管理模式下箭头换成勾选圈。
 */
@ComponentV2
export struct CollectionRow {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param countText: string = '';
  @Param coverPath: string = '';
  @Param coverVersion: number = 0;
  /** 非空时用图标替代封面，用于连接/文件夹等无封面集合。 */
  @Param iconName: string = '';
  /** 连接中：用 LoadingProgress 替代前置图标/封面。 */
  @Param loading: boolean = false;
  @Param favorite: boolean = false;
  @Param selectable: boolean = false;
  @Param selected: boolean = false;
  /** 禁用态：整体置灰且不响应点击/长按（管理态不可选条目）。 */
  @Param disabled: boolean = false;
  @Param expanded: boolean = false;
  @Param trailingInset: number = 0;
  @Param cloudState: number = CloudSyncBadgeState.HIDDEN;
  /** 连接有 NAS 歌曲下载时，用 download 徽标覆盖云同步徽标。 */
  @Param nasDownloading: boolean = false;
  /** 列表批量刷新时关闭封面/收藏心的入场缩放，避免整页脉动。 */
  @Param revealAnimation: boolean = true;
  /** 非空时暴露读屏自定义动作（如进入多选管理）。 */
  @Param longPressActionLabel: string = '';

  @Event onTap: () => void = () => {
  };
  @Event onLongPress: () => void = () => {
  };

  @Local private heartScale: number = 1;

  private accessibilityLabel(): string {
    return collectionA11yLabel(this.title,
      collectionSecondaryText(this.subtitle, this.countText), this.cloudState);
  }

  private stateText(): string {
    if (this.disabled) {
      return I18n.t('disabled_a11y');
    }
    return selectionStateText(this.selectable, this.selected);
  }

  @Builder
  Leading() {
    if (this.loading) {
      Row() {
        LoadingProgress()
          .width(Theme.SPINNER_SIZE_MEDIUM)
          .height(Theme.SPINNER_SIZE_MEDIUM)
          .color(Theme.ACCENT)
      }
      .width(Theme.ROW_COVER)
      .height(Theme.ROW_COVER)
      .justifyContent(FlexAlign.Center)
      .borderRadius(Theme.ROW_COVER / 2)
      .backgroundColor(Theme.WHITE_08)
      .margin({ right: ROW_COVER_TRAILING_GAP })
      .accessibilityLevel('no')
    } else if (this.iconName.length > 0) {
      Stack({ alignContent: Alignment.BottomEnd }) {
        Row() {
          Icon({
            name: this.iconName,
            iconSize: 24,
            color: Theme.TEXT_2,
            strokeWidth: Theme.ICON_STROKE_THIN
          })
        }
        .width(Theme.ROW_COVER)
        .height(Theme.ROW_COVER)
        .justifyContent(FlexAlign.Center)
        .borderRadius(Theme.ROW_COVER / 2)
        .backgroundColor(Theme.WHITE_08)
        .accessibilityLevel('no')

        CloudStateBadge({
          state: this.cloudState,
          overrideIconName: this.nasDownloading ? 'download' : '',
          overrideAccessibilityText: this.nasDownloading ? I18n.t('nas_downloading') : '',
          badgeSize: Theme.BADGE_SIZE_SMALL,
          iconSize: Theme.BADGE_ICON_SMALL,
          left: Theme.ROW_COVER - Theme.BADGE_SIZE_SMALL,
          top: Theme.ROW_COVER - Theme.BADGE_SIZE_SMALL
        })
      }
      .width(Theme.ROW_COVER)
      .height(Theme.ROW_COVER)
      .margin({ right: ROW_COVER_TRAILING_GAP })
    } else if (this.favorite) {
      Stack() {
        Row() {
          Icon({ name: 'heart-fill', iconSize: FAVORITE_ICON_SIZE, color: Theme.ACCENT })
        }
        .width(Theme.ROW_COVER)
        .height(Theme.ROW_COVER)
        .justifyContent(FlexAlign.Center)
        .borderRadius(Theme.ROW_COVER / 2)
        .backgroundColor(Theme.WHITE_08)
        .scale({ x: this.heartScale, y: this.heartScale })
        .accessibilityLevel('no')
        .onAppear(() => {
          if (this.revealAnimation) {
            playRevealScale(this.getUIContext(), (value: number): void => {
              this.heartScale = value;
            });
          }
        })

        CloudStateBadge({
          state: this.cloudState,
          badgeSize: Theme.BADGE_SIZE_SMALL,
          iconSize: Theme.BADGE_ICON_SMALL,
          left: Theme.ROW_COVER - Theme.BADGE_SIZE_SMALL,
          top: Theme.ROW_COVER - Theme.BADGE_SIZE_SMALL
        })
      }
      .width(Theme.ROW_COVER)
      .height(Theme.ROW_COVER)
      .margin({ right: ROW_COVER_TRAILING_GAP })
    } else {
      Stack({ alignContent: Alignment.BottomEnd }) {
        CoverArt({
          path: this.coverPath,
          dimension: Theme.ROW_COVER,
          radius: Theme.ROW_COVER / 2,
          version: this.coverVersion,
          revealAnimation: this.revealAnimation,
          deferLoad: true
        })
          .hitTestBehavior(HitTestMode.None)
          .accessibilityLevel('no')

        CloudStateBadge({
          state: this.cloudState,
          badgeSize: Theme.BADGE_SIZE_SMALL,
          iconSize: Theme.BADGE_ICON_SMALL,
          left: Theme.ROW_COVER - Theme.BADGE_SIZE_SMALL,
          top: Theme.ROW_COVER - Theme.BADGE_SIZE_SMALL
        })
      }
      .width(Theme.ROW_COVER)
      .height(Theme.ROW_COVER)
      .margin({ right: ROW_COVER_TRAILING_GAP })
    }
  }

  @Builder
  Trailing() {
    Row() {
      Text(this.countText)
        .fontSize(Theme.F_AUX)
        .fontColor(Theme.TEXT_3)

      if (this.selectable) {
        Checkbox({ name: 'collection-select' })
          .select(this.selected)
          .selectedColor(Theme.ACCENT)
          .unselectedColor(Theme.TEXT_3)
          .shape(CheckBoxShape.CIRCLE)
          .width(Theme.CHECK_SIZE)
          .height(Theme.CHECK_SIZE)
          .hitTestBehavior(HitTestMode.None)
          // 勾选框只做视觉，选中状态由整行朗读与点击处理。
          .accessibilityLevel('no')
          .margin({ left: TRAILING_ACTION_GAP })
      } else {
        Icon({
          name: this.expanded ? 'chevron-down' : 'chevron-right',
          iconSize: ARROW_ICON_SIZE,
          color: Theme.TEXT_3,
          strokeWidth: 1.8
        })
          .margin({ left: TRAILING_ACTION_GAP })
          .accessibilityLevel('no')
      }
    }
    .padding({ right: this.trailingInset })
  }

  build() {
    MediaRow({
      title: this.title,
      subtitle: this.subtitle,
      maxTitleLines: 1,
      accessibilityLabelOverride: this.accessibilityLabel(),
      accessibilityGroupContent: true,
      accessibilityStateText: this.stateText(),
      customActions: longPressCustomActions(this.disabled ? '' : this.longPressActionLabel, () => {
        this.onLongPress();
      }),
      onTap: () => {
        if (!this.disabled) {
          this.onTap();
        }
      },
      onLongPress: () => {
        if (!this.disabled) {
          this.onLongPress();
        }
      },
      leading: (): void => {
        this.Leading()
      },
      trailing: (): void => {
        this.Trailing()
      }
    })
      .enabled(!this.disabled)
      .opacity(this.disabled ? DISABLED_ACTION_OPACITY : 1)
      .animation({ duration: Theme.D_DISABLED, curve: Theme.EASE })
  }
}
