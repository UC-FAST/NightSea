import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { Icon } from '../common/Icons';
import { CoverArt } from './CoverArt';
import { SelectOverlay } from './SelectOverlay';
import { CloudStateBadge } from './CloudStateBadge';
import { CloudSyncBadgeState } from '../model/CloudSyncBadgeState';

const FAVORITE_ICON_SIZE: number = 40;
const TITLE_GAP: number = 8;
const SUBTITLE_GAP: number = 2;
const CLOUD_BADGE_MARGIN: number = 8;

/**
 * 集合网格卡片：歌单、文件夹、歌手、专辑的封面网格布局。
 * 与歌曲网格共用同一套列宽与圆角语言，所有分类统一圆角矩形封面。
 */
@Component
export struct CollectionCard {
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop countText: string = '';
  @Prop coverPath: string = '';
  @Prop coverVersion: number = 0;
  @Prop coverSize: number = 150;
  @Prop favorite: boolean = false;
  @Prop selectable: boolean = false;
  @Prop selected: boolean = false;
  @Prop cloudState: number = CloudSyncBadgeState.HIDDEN;
  /** 列表批量刷新时关闭封面/收藏心的入场缩放，避免整页脉动。 */
  @Prop revealAnimation: boolean = true;

  onTap: () => void = () => {
  };
  onLongPress: () => void = () => {
  };

  @State private longPressed: boolean = false;
  @State private heartScale: number = 1;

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
    .accessibilityStateDescription(this.selectable
      ? (this.selected ? I18n.t('selected_a11y') : I18n.t('not_selected_a11y'))
      : '')
    .accessibilityCustomActions([
      {
        name: I18n.t('more_actions_a11y'),
        onAction: () => {
          this.onLongPress();
        }
      }
    ])
  }
}
