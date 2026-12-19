import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { Icon } from '../common/Icons';
import { CoverArt } from './CoverArt';
import { SelectOverlay } from './SelectOverlay';
import { CloudStateBadge } from './CloudStateBadge';
import { CloudSyncBadgeState } from '../model/CloudSyncBadgeState';
import { collectionSecondaryText } from '../common/MediaText';
import {
  collectionA11yLabel, longPressCustomActions, selectionStateText
} from '../common/MediaA11y';
import { playRevealScale } from '../common/RevealScale';
import {
  CARD_SUBTITLE_GAP, CARD_SUBTITLE_LINE_HEIGHT, CARD_SUBTITLE_ROW_MIN_HEIGHT, CARD_TITLE_GAP
} from '../common/LayoutConstants';
import { DISABLED_ACTION_OPACITY } from '../common/library/LibraryConstants';

const FAVORITE_ICON_SIZE: number = 40;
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
  /** 非空时用图标替代封面，用于连接/文件夹等无封面集合。 */
  @Param iconName: string = '';
  /** 连接中：用 LoadingProgress 替代封面图标。 */
  @Param loading: boolean = false;
  @Param favorite: boolean = false;
  @Param selectable: boolean = false;
  @Param selected: boolean = false;
  /** 禁用态：整体置灰且不响应点击/长按（管理态不可选条目）。 */
  @Param disabled: boolean = false;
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

  @Local private longPressed: boolean = false;
  @Local private heartScale: number = 1;

  private coverRadius(): number {
    return Theme.R_CARD;
  }

  private secondaryText(): string {
    return collectionSecondaryText(this.subtitle, this.countText);
  }

  private accessibilityLabel(): string {
    return collectionA11yLabel(this.title, this.secondaryText(), this.cloudState);
  }

  private stateText(): string {
    if (this.disabled) {
      return I18n.t('disabled_a11y');
    }
    return selectionStateText(this.selectable, this.selected);
  }

  @Builder
  CoverBlock() {
    if (this.loading) {
      Row() {
        LoadingProgress()
          .width(Theme.SPINNER_SIZE_LARGE)
          .height(Theme.SPINNER_SIZE_LARGE)
          .color(Theme.ACCENT)
      }
      .width(this.coverSize)
      .height(this.coverSize)
      .justifyContent(FlexAlign.Center)
      .borderRadius(this.coverRadius())
      .backgroundColor(Theme.WHITE_08)
      .accessibilityLevel('no')
    } else if (this.iconName.length > 0) {
      Row() {
        Icon({
          name: this.iconName,
          iconSize: FAVORITE_ICON_SIZE,
          color: Theme.TEXT_2,
          strokeWidth: Theme.ICON_STROKE_THIN
        })
      }
      .width(this.coverSize)
      .height(this.coverSize)
      .justifyContent(FlexAlign.Center)
      .borderRadius(this.coverRadius())
      .backgroundColor(Theme.WHITE_08)
      .accessibilityLevel('no')
    } else if (this.favorite) {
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
          playRevealScale(this.getUIContext(), (value: number): void => {
            this.heartScale = value;
          });
        }
      })
    } else {
      CoverArt({
        path: this.coverPath,
        dimension: this.coverSize,
        radius: this.coverRadius(),
        version: this.coverVersion,
        revealAnimation: this.revealAnimation,
        deferLoad: true
      })
        .accessibilityLevel('no')
    }
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.TopEnd }) {
        this.CoverBlock()

        if (this.selectable) {
          SelectOverlay({ selected: this.selected })
        }

        CloudStateBadge({
          state: this.cloudState,
          overrideIconName: this.nasDownloading ? 'download' : '',
          overrideAccessibilityText: this.nasDownloading ? I18n.t('nas_downloading') : '',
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
        .margin({ top: CARD_TITLE_GAP })

      Row() {
        Text(this.secondaryText())
          .layoutWeight(1)
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.TEXT_3)
          .lineHeight(CARD_SUBTITLE_LINE_HEIGHT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .constraintSize({ minHeight: CARD_SUBTITLE_ROW_MIN_HEIGHT })
      .alignItems(VerticalAlign.Center)
      .margin({ top: CARD_SUBTITLE_GAP })
    }
    .width(this.coverSize)
    .alignItems(HorizontalAlign.Start)
    .enabled(!this.disabled)
    .opacity(this.disabled ? DISABLED_ACTION_OPACITY : 1)
    .animation({ duration: Theme.D_DISABLED, curve: Theme.EASE })
    .onClick(() => {
      if (this.disabled) {
        this.longPressed = false;
        return;
      }
      if (this.longPressed) {
        this.longPressed = false;
        return;
      }
      this.onTap();
    })
    .gesture(LongPressGesture({ repeat: false, duration: Theme.LONG_PRESS_MS })
      .onAction(() => {
        if (this.disabled) {
          return;
        }
        this.longPressed = true;
        this.onLongPress();
      }))
    .accessibilityText(this.accessibilityLabel())
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityLevel('yes')
    .accessibilityGroup(true)
    .accessibilityStateDescription(this.stateText())
    .accessibilityCustomActions(longPressCustomActions(this.disabled ? '' : this.longPressActionLabel, () => {
      this.onLongPress();
    }))
  }
}
