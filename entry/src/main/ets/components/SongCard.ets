import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { Icon } from '../common/Icons';
import { CoverArt } from './CoverArt';
import { SelectOverlay } from './SelectOverlay';
import { PlayingBadge } from './PlayingBadge';
import { CloudStateBadge } from './CloudStateBadge';
import { DownloadingOverlay } from './DownloadingOverlay';
import { CloudSyncBadgeState } from '../model/CloudSyncBadgeState';
import { songSubtitle, songTextHighlighted, songPlayingBadgeVisible } from '../common/MediaText';
import {
  favoriteActionA11yLabel, longPressCustomActions, selectionStateText, songA11yLabel
} from '../common/MediaA11y';
import { CARD_SUBTITLE_GAP, CARD_TITLE_GAP } from '../common/LayoutConstants';

const ACTION_SIZE: number = 28;
const OVERLAY_MARGIN: number = 8;
const FAVORITE_ACTION_GAP: number = 4;

@ComponentV2
export struct SongCard {
  @Param title: string = '';
  @Param artist: string = '';
  @Param album: string = '';
  @Param coverPath: string = '';
  @Param coverVersion: number = 0;
  @Param coverSize: number = 160;
  @Param isCurrent: boolean = false;
  @Param playing: boolean = false;
  @Param highlighted: boolean = false;
  @Param selectable: boolean = false;
  @Param selected: boolean = false;
  @Param isFavorite: boolean = false;
  @Param showActions: boolean = false;
  @Param cloudState: number = CloudSyncBadgeState.HIDDEN;
  @Param downloading: boolean = false;

  @Event onTap: () => void = () => {
  };
  @Event onLongPress: () => void = () => {
  };
  @Event onFavorite: () => void = () => {
  };
  @Event onMore: () => void = () => {
  };

  @Local private pressed: boolean = false;
  @Local private longPressed: boolean = false;

  private highlightCurrent(): boolean {
    return songPlayingBadgeVisible(this.isCurrent, this.selectable);
  }

  private isTextHighlighted(): boolean {
    return songTextHighlighted(this.isCurrent, this.selectable, this.highlighted);
  }

  private subtitle(): string {
    return songSubtitle(this.artist, this.album);
  }

  private accessibilityLabel(): string {
    return songA11yLabel(this.title, this.subtitle(), this.cloudState);
  }

  @Builder
  MoreButton() {
    Row() {
      Icon({ name: 'more-grid', iconSize: Theme.BADGE_ICON_CARD, color: Theme.TEXT_1, strokeWidth: Theme.ICON_STROKE_THIN })
    }
    .width(Theme.BADGE_SIZE_CARD)
    .height(Theme.BADGE_SIZE_CARD)
    .justifyContent(FlexAlign.Center)
    .borderRadius(Theme.BADGE_SIZE_CARD / 2)
    .backgroundColor(Theme.MASK_52)
    .margin(OVERLAY_MARGIN)
    .accessibilityText(I18n.t('more_actions_a11y'))
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .onClick(() => {
      this.onMore();
    })
  }

  @Builder
  FavoriteButton() {
    Row() {
      Icon({
        name: this.isFavorite ? 'heart-fill' : 'heart',
        iconSize: Theme.ACTION_ICON,
        color: this.isFavorite ? Theme.ACCENT : Theme.TEXT_2,
        strokeWidth: Theme.ICON_STROKE_THIN
      })
    }
    .width(ACTION_SIZE)
    .height(ACTION_SIZE)
    .justifyContent(FlexAlign.Center)
    .margin({ left: FAVORITE_ACTION_GAP })
    .accessibilityText(favoriteActionA11yLabel(this.isFavorite))
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .onClick(() => {
      this.onFavorite();
    })
  }

  private setPressed(pressed: boolean): void {
    this.getUIContext().animateTo({
      duration: Theme.D_PRESS,
      curve: Theme.EASE
    }, () => {
      this.pressed = pressed;
    });
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.TopEnd }) {
        CoverArt({
          path: this.coverPath,
          dimension: this.coverSize,
          radius: Theme.R_CARD,
          version: this.coverVersion,
          revealAnimation: false,
          deferLoad: true
        })
          .hitTestBehavior(HitTestMode.None)
          .accessibilityLevel('no')

        if (this.downloading) {
          DownloadingOverlay({
            coverDimension: this.coverSize,
            coverRadius: Theme.R_CARD,
            spinnerSize: Theme.SPINNER_SIZE_LARGE,
            spinnerColor: Theme.TEXT_1
          })
        }

        if (this.selectable) {
          SelectOverlay({
            selected: this.selected,
            coverSize: this.coverSize,
            overlaySize: Theme.BADGE_SIZE_CARD,
            iconSize: Theme.BADGE_ICON_CARD
          })
        } else if (this.showActions) {
          this.MoreButton()
        }

        PlayingBadge({
          visible: this.highlightCurrent(),
          playing: this.playing,
          badgeSize: Theme.BADGE_SIZE_CARD,
          iconSize: Theme.BADGE_ICON_CARD,
          left: OVERLAY_MARGIN,
          top: this.coverSize - Theme.BADGE_SIZE_CARD - OVERLAY_MARGIN
        })

        CloudStateBadge({
          state: this.cloudState,
          badgeSize: Theme.BADGE_SIZE_CARD,
          iconSize: Theme.BADGE_ICON_CARD,
          left: this.coverSize - Theme.BADGE_SIZE_CARD - OVERLAY_MARGIN,
          top: this.coverSize - Theme.BADGE_SIZE_CARD - OVERLAY_MARGIN
        })
      }
      .width(this.coverSize)
      .height(this.coverSize)

      Row() {
        Text(I18n.displaySongTitle(this.title))
          .layoutWeight(1)
          .fontSize(Theme.F_LIST_TITLE)
          .fontWeight(this.isTextHighlighted() ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.isTextHighlighted() ? Theme.ACCENT : Theme.TEXT_1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .accessibilityLevel('no')
      }
      .width('100%')
      .margin({ top: CARD_TITLE_GAP })

      Row() {
        Text(this.subtitle())
          .layoutWeight(1)
          .fontSize(Theme.F_SECONDARY)
          .fontColor(this.isTextHighlighted() ? Theme.ACCENT : Theme.TEXT_3)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .accessibilityLevel('no')

        if (this.showActions && !this.selectable) {
          this.FavoriteButton()
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .margin({ top: CARD_SUBTITLE_GAP })
    }
    .width(this.coverSize)
    .alignItems(HorizontalAlign.Start)
    .scale({ x: this.pressed ? Theme.PRESS_ROW : 1, y: this.pressed ? Theme.PRESS_ROW : 1 })
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.longPressed = false;
        this.setPressed(true);
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.setPressed(false);
      }
    })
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
        this.setPressed(false);
        this.onLongPress();
      }))
    .accessibilityText(this.accessibilityLabel())
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityLevel('yes')
    .accessibilityStateDescription(selectionStateText(this.selectable, this.selected))
    .accessibilityCustomActions(longPressCustomActions(I18n.t('more_actions_a11y'), () => {
      this.onLongPress();
    }))
  }
}
