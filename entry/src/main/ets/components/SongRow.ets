import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { Icon } from '../common/Icons';
import { CoverArt } from './CoverArt';
import { MediaRow } from './MediaRow';
import { PlayingBadge } from './PlayingBadge';
import { CloudStateBadge } from './CloudStateBadge';
import { CloudSyncBadgeState } from '../model/CloudSyncBadgeState';

const ACTION_ICON_SIZE: number = 22;
const COVER_TRAILING_GAP: number = 12;
const SELECT_LEADING_GAP: number = 8;
const MORE_ACTION_GAP: number = 4;
/** 更多按钮右侧内边距：比左侧间距更小，使操作组整体靠右。 */
const MORE_ACTION_RIGHT_INSET: number = 4;

@ComponentV2
export struct SongRow {
  @Param title: string = '';
  @Param artist: string = '';
  @Param album: string = '';
  @Param coverPath: string = '';
  @Param coverVersion: number = 0;
  @Param isCurrent: boolean = false;
  @Param playing: boolean = false;
  @Param highlighted: boolean = false;
  @Param selectable: boolean = false;
  @Param selected: boolean = false;
  @Param isFavorite: boolean = false;
  @Param showActions: boolean = false;
  @Param moreAlignRight: boolean = false;
  @Param cloudState: number = CloudSyncBadgeState.HIDDEN;
  @Param downloading: boolean = false;
  /** 非空时为整行暴露读屏自定义动作（长按更多操作）。 */
  @Param longPressActionLabel: string = '';

  @Event onTap: () => void = () => {
  };
  @Event onLongPress: () => void = () => {
  };
  @Event onFavorite: () => void = () => {
  };
  @Event onMore: () => void = () => {
  };

  private highlightCurrent(): boolean {
    return (this.isCurrent && !this.selectable) || this.highlighted;
  }

  private subtitle(): string {
    const name: string = I18n.displayArtist(this.artist);
    return this.album.length > 0 ? `${name} - ${I18n.displayAlbum(this.album)}` : name;
  }

  @Builder
  Leading() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      CoverArt({
        path: this.coverPath,
        dimension: Theme.ROW_COVER,
        radius: Theme.ROW_COVER / 2,
        version: this.coverVersion,
        revealAnimation: false,
        deferLoad: true
      })
        .hitTestBehavior(HitTestMode.None)
        .accessibilityLevel('no')

      if (this.downloading) {
        Column()
          .width(Theme.ROW_COVER)
          .height(Theme.ROW_COVER)
          .borderRadius(Theme.ROW_COVER / 2)
          .backgroundColor(Theme.MASK_52)
          .hitTestBehavior(HitTestMode.None)
          .accessibilityLevel('no')

        Stack({ alignContent: Alignment.Center }) {
          LoadingProgress()
            .width(28)
            .height(28)
            .color(Theme.ACCENT)
        }
        .width(Theme.ROW_COVER)
        .height(Theme.ROW_COVER)
        .hitTestBehavior(HitTestMode.None)
        .accessibilityLevel('no')
      }

      PlayingBadge({
        visible: this.isCurrent && !this.selectable,
        playing: this.playing,
        badgeSize: Theme.BADGE_SIZE_SMALL,
        iconSize: Theme.BADGE_ICON_SMALL,
        left: 0,
        top: Theme.ROW_COVER - Theme.BADGE_SIZE_SMALL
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
  }

  @Builder
  Trailing() {
    if (this.selectable) {
      Stack() {
        Checkbox({ name: 'song-select' })
          .select(this.selected)
          .selectedColor(Theme.ACCENT)
          .unselectedColor(Theme.TEXT_3)
          .shape(CheckBoxShape.CIRCLE)
          .width(Theme.CHECK_SIZE)
          .height(Theme.CHECK_SIZE)
          .hitTestBehavior(HitTestMode.None)
          // 勾选框只做视觉，选中状态由整行朗读与点击处理。
          .accessibilityLevel('no')
      }
      .width(Theme.HIT_SIZE_LARGE)
      .height(Theme.HIT_SIZE_LARGE)
      .alignContent(Alignment.Center)
      .margin({ left: SELECT_LEADING_GAP })
    } else if (this.showActions) {
      Row() {
        Icon({
          name: this.isFavorite ? 'heart-fill' : 'heart',
          iconSize: ACTION_ICON_SIZE,
          color: this.isFavorite ? Theme.ACCENT : Theme.TEXT_2,
          strokeWidth: Theme.ICON_STROKE_THIN
        })
      }
      .width(Theme.HIT_SIZE)
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .accessibilityText(this.isFavorite ? I18n.t('unfavorite_a11y') : I18n.t('favorite'))
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .onClick(() => {
        this.onFavorite();
      })

      Row() {
        Icon({ name: 'more', iconSize: ACTION_ICON_SIZE, color: Theme.TEXT_2, strokeWidth: 1.5 })
      }
      .width(Theme.HIT_SIZE)
      .height('100%')
      .justifyContent(this.moreAlignRight ? FlexAlign.End : FlexAlign.Center)
      .margin({ left: MORE_ACTION_GAP, right: MORE_ACTION_RIGHT_INSET })
      .accessibilityText(I18n.t('more_actions_a11y'))
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .onClick(() => {
        this.onMore();
      })
    }
  }

  build() {
    MediaRow({
      title: I18n.displaySongTitle(this.title),
      subtitle: this.subtitle(),
      highlight: this.highlightCurrent(),
      accessibilityStateText: this.selectable
        ? (this.selected ? I18n.t('selected_a11y') : I18n.t('not_selected_a11y'))
        : '',
      customActions: this.longPressActionLabel.length > 0
        ? [{
          name: this.longPressActionLabel,
          onAction: () => {
            this.onLongPress();
          }
        }]
        : [],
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
