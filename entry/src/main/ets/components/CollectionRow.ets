import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { Icon } from '../common/Icons';
import { CoverArt } from './CoverArt';
import { MediaRow } from './MediaRow';
import { CloudStateBadge } from './CloudStateBadge';
import { CloudSyncBadgeState, cloudSyncBadgeLabelKey } from '../model/CloudSyncBadgeState';

const FAVORITE_ICON_SIZE: number = 22;
const ARROW_ICON_SIZE: number = 16;
const COVER_TRAILING_GAP: number = 12;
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
  @Param favorite: boolean = false;
  @Param selectable: boolean = false;
  @Param selected: boolean = false;
  @Param expanded: boolean = false;
  @Param trailingInset: number = 0;
  @Param cloudState: number = CloudSyncBadgeState.HIDDEN;
  /** 列表批量刷新时关闭封面/收藏心的入场缩放，避免整页脉动。 */
  @Param revealAnimation: boolean = true;
  /** 非空时暴露读屏自定义动作（如进入多选管理）。 */
  @Param longPressActionLabel: string = '';

  @Event onTap: () => void = () => {
  };
  @Event onLongPress: () => void = () => {
  };

  @Local private heartScale: number = 1;

  /** 「我的收藏」是固定心形封面，挂载时与图片封面保持同样的收束动效。 */
  private revealFavorite(): void {
    this.heartScale = Theme.REVEAL_SCALE;
    this.getUIContext().animateTo({ duration: Theme.D_TRANSITION, curve: Theme.EASE }, () => {
      this.heartScale = 1;
    });
  }

  private customActions(): AccessibilityCustomAction[] {
    if (this.longPressActionLabel.length === 0) {
      return [];
    }
    return [{
      name: this.longPressActionLabel,
      onAction: () => {
        this.onLongPress();
      }
    }];
  }

  private accessibilityLabel(): string {
    const parts: string[] = [this.title];
    if (this.subtitle.length > 0) {
      parts.push(this.subtitle);
    }
    if (this.countText.length > 0) {
      parts.push(this.countText);
    }
    const cloudKey: string = cloudSyncBadgeLabelKey(this.cloudState);
    if (cloudKey.length > 0) {
      parts.push(I18n.t(cloudKey));
    }
    return parts.join(I18n.t('clause_separator'));
  }

  @Builder
  Leading() {
    if (this.favorite) {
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
            this.revealFavorite();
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
      .margin({ right: COVER_TRAILING_GAP })
    } else {
      Stack({ alignContent: Alignment.BottomEnd }) {
        CoverArt({
          path: this.coverPath,
          dimension: Theme.ROW_COVER,
          radius: Theme.ROW_COVER / 2,
          version: this.coverVersion,
          revealAnimation: this.revealAnimation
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
      .margin({ right: COVER_TRAILING_GAP })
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
      accessibilityStateText: this.selectable
        ? (this.selected ? I18n.t('selected_a11y') : I18n.t('not_selected_a11y'))
        : '',
      customActions: this.customActions(),
      onTap: () => {
        this.onTap();
      },
      onLongPress: () => {
        this.onLongPress();
      },
      leading: (): void => {
        this.Leading()
      },
      trailing: (): void => {
        this.Trailing()
      }
    })
  }
}
