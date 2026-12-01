import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { Icon } from '../common/Icons';
import { CoverArt } from './CoverArt';
import { MediaRow } from './MediaRow';
import { CloudStateBadge } from './CloudStateBadge';
import { CloudSyncBadgeState } from '../model/CloudSyncBadgeState';

const FAVORITE_ICON_SIZE: number = 22;
const ARROW_ICON_SIZE: number = 16;
const COVER_TRAILING_GAP: number = 12;
const TRAILING_ACTION_GAP: number = 4;

/**
 * 集合行：专辑、文件夹、歌手、歌单共用。
 * 与歌曲行共用 MediaRow 骨架：48vp 圆形封面、16vp 标题、14vp 副标题、72vp 行高；
 * 右侧显示数量与箭头，管理模式下箭头换成勾选圈。
 */
@Component
export struct CollectionRow {
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop countText: string = '';
  @Prop coverPath: string = '';
  @Prop coverVersion: number = 0;
  @Prop favorite: boolean = false;
  @Prop selectable: boolean = false;
  @Prop selected: boolean = false;
  @Prop expanded: boolean = false;
  @Prop trailingInset: number = 0;
  @Prop cloudState: number = CloudSyncBadgeState.HIDDEN;
  /** 列表批量刷新时关闭封面/收藏心的入场缩放，避免整页脉动。 */
  @Prop revealAnimation: boolean = true;

  onTap: () => void = () => {
  };
  onLongPress: () => void = () => {
  };

  @State private heartScale: number = 1;

  /** 「我的收藏」是固定心形封面，挂载时与图片封面保持同样的收束动效。 */
  private revealFavorite(): void {
    this.heartScale = Theme.REVEAL_SCALE;
    this.getUIContext().animateTo({ duration: Theme.D_TRANSITION, curve: Theme.EASE }, () => {
      this.heartScale = 1;
    });
  }

  @Builder
  Leading() {
    if (this.favorite) {
      Stack() {
        Icon({ name: 'heart-fill', iconSize: FAVORITE_ICON_SIZE, color: Theme.ACCENT })
      }
      .width(Theme.ROW_COVER)
      .height(Theme.ROW_COVER)
      .borderRadius(Theme.ROW_COVER / 2)
      .backgroundColor(Theme.WHITE_08)
      .scale({ x: this.heartScale, y: this.heartScale })
      .margin({ right: COVER_TRAILING_GAP })
      .accessibilityLevel('no')
      .onAppear(() => {
        if (this.revealAnimation) {
          this.revealFavorite();
        }
      })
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
          .accessibilityText(I18n.t('select_item_a11y', this.title))
          .accessibilityStateDescription(this.selected
            ? I18n.t('selected_a11y')
            : I18n.t('not_selected_a11y'))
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
      customActions: [
        {
          name: I18n.t('more_actions_a11y'),
          onAction: () => {
            this.onLongPress();
          }
        }
      ],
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
