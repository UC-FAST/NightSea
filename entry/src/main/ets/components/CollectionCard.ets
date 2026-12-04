import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { Icon } from '../common/Icons';
import { CoverArt } from './CoverArt';
import { SelectOverlay } from './SelectOverlay';
import { CloudStateBadge } from './CloudStateBadge';
import { CloudSyncBadgeState, cloudSyncBadgeLabelKey } from '../model/CloudSyncBadgeState';

const FAVORITE_ICON_SIZE: number = 40;
const TITLE_GAP: number = 8;
const SUBTITLE_GAP: number = 2;
const CLOUD_BADGE_MARGIN: number = 8;

/**
 * 集合网格卡片：歌单、文件夹、歌手、专辑的封面网格布局。
 * 与歌曲网格共用同一套列宽与圆角语言，所有分类统一圆角矩形封面。
 */
@ComponentV2
export struct CollectionCard {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param countText: string = '';
  @Param coverPath: string = '';
  @Param coverVersion: number = 0;
  @Param coverSize: number = 150;
  @Param favorite: boolean = false;
  @Param selectable: boolean = false;
  @Param selected: boolean = false;
  @Param cloudState: number = CloudSyncBadgeState.HIDDEN;
  /** 列表批量刷新时关闭封面/收藏心的入场缩放，避免整页脉动。 */
  @Param revealAnimation: boolean = true;
  /** 非空时暴露读屏自定义动作（如进入多选管理）。 */
  @Param longPressActionLabel: string = '';

  @Event onTap: () => void = () => {
  };
  @Event onLongPress: () => void = () => {
  };

  @Local private longPressed: boolean = false;
  @Local private heartScale: number = 1;

  private coverRadius(): number {
    return Theme.R_CARD;
  }

  /** 「我的收藏」是固定心形封面，挂载时与图片封面保持同样的收束动效。 */
  private revealFavorite(): void {
    this.heartScale = Theme.REVEAL_SCALE;
    this.getUIContext().animateTo({ duration: Theme.D_TRANSITION, curve: Theme.EASE }, () => {
      this.heartScale = 1;
    });
  }

  private secondaryText(): string {
    if (this.subtitle.length > 0 && this.countText.length > 0) {
      return `${this.subtitle} - ${this.countText}`;
    }
    return this.subtitle.length > 0 ? this.subtitle : this.countText;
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
    const secondary: string = this.secondaryText();
    if (secondary.length > 0) {
      parts.push(secondary);
    }
    const cloudKey: string = cloudSyncBadgeLabelKey(this.cloudState);
    if (cloudKey.length > 0) {
      parts.push(I18n.t(cloudKey));
    }
    return parts.join(I18n.t('clause_separator'));
  }

  @Builder
  CoverBlock() {
    if (this.favorite) {
      Row() {
        Icon({ name: 'heart-fill', iconSize: FAVORITE_ICON_SIZE, color: Theme.ACCENT })
      }
      .width(this.coverSize)
      .height(this.coverSize)
      .justifyContent(FlexAlign.Center)
      .borderRadius(this.coverRadius())
      .backgroundColor(Theme.WHITE_08)
      .scale({ x: this.heartScale, y: this.heartScale })
      .accessibilityLevel('no')
      .onAppear(() => {
        if (this.revealAnimation) {
          this.revealFavorite();
        }
      })
    } else {
      CoverArt({
        path: this.coverPath,
        dimension: this.coverSize,
        radius: this.coverRadius(),
        version: this.coverVersion,
        revealAnimation: this.revealAnimation
      })
        .accessibilityLevel('no')
    }
  }

  build() {
    Column() {
      Stack() {
        this.CoverBlock()

        if (this.selectable) {
          SelectOverlay({ selected: this.selected, coverSize: this.coverSize })
        }

        CloudStateBadge({
          state: this.cloudState,
          badgeSize: Theme.BADGE_SIZE_CARD,
          iconSize: Theme.BADGE_ICON_CARD,
          left: this.coverSize - Theme.BADGE_SIZE_CARD - CLOUD_BADGE_MARGIN,
          top: this.coverSize - Theme.BADGE_SIZE_CARD - CLOUD_BADGE_MARGIN
        })
      }
      .width(this.coverSize)
      .height(this.coverSize)

      Text(this.title)
        .width('100%')
        .fontSize(Theme.F_LIST_TITLE)
        .fontWeight(FontWeight.Medium)
        .fontColor(Theme.TEXT_1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ top: TITLE_GAP })

      Text(this.secondaryText())
        .width('100%')
        .fontSize(Theme.F_AUX)
        .fontColor(Theme.TEXT_3)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ top: SUBTITLE_GAP })
    }
    .width(this.coverSize)
    .alignItems(HorizontalAlign.Start)
    .onClick(() => {
      if (this.longPressed) {
        this.longPressed = false;
        return;
      }
      this.onTap();
    })
    .gesture(LongPressGesture({ repeat: false, duration: Theme.LONG_PRESS_MS })
      .onAction(() => {
        this.longPressed = true;
        this.onLongPress();
      }))
    .accessibilityText(this.accessibilityLabel())
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityLevel('yes')
    .accessibilityGroup(true)
    .accessibilityStateDescription(this.selectable
      ? (this.selected ? I18n.t('selected_a11y') : I18n.t('not_selected_a11y'))
      : '')
    .accessibilityCustomActions(this.customActions().length > 0 ? this.customActions() : undefined)
  }
}
