import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { Icon } from '../common/Icons';
import { CoverArt } from './CoverArt';
import { SelectOverlay } from './SelectOverlay';

const OVERLAY_SIZE: number = 32;
const OVERLAY_ICON_SIZE: number = 18;
const ACTION_ICON_SIZE: number = 20;
const ACTION_SIZE: number = 28;
const CURRENT_BADGE_SIZE: number = 24;
const CURRENT_ICON_SIZE: number = 13;
const OVERLAY_MARGIN: number = 8;
const TITLE_GAP: number = 8;
const SUBTITLE_GAP: number = 2;
const FAVORITE_ACTION_GAP: number = 4;

@Component
export struct SongCard {
  @Prop title: string = '';
  @Prop artist: string = '';
  @Prop album: string = '';
  @Prop coverPath: string = '';
  @Prop coverVersion: number = 0;
  @Prop coverSize: number = 160;
  @Prop isCurrent: boolean = false;
  @Prop selectable: boolean = false;
  @Prop selected: boolean = false;
  @Prop isFavorite: boolean = false;
  @Prop showActions: boolean = false;

  onTap: () => void = () => {
  };
  onLongPress: () => void = () => {
  };
  onFavorite: () => void = () => {
  };
  onMore: () => void = () => {
  };

  @State private pressed: boolean = false;
  @State private longPressed: boolean = false;

  private highlightCurrent(): boolean {
    return this.isCurrent && !this.selectable;
  }

  private subtitle(): string {
    const name: string = I18n.displayArtist(this.artist);
    return this.album.length > 0 ? `${name} - ${I18n.displayAlbum(this.album)}` : name;
  }

  @Builder
  MoreButton() {
    Row() {
      Icon({ name: 'more', iconSize: OVERLAY_ICON_SIZE, color: Theme.TEXT_1, strokeWidth: 1.5 })
    }
    .width(OVERLAY_SIZE)
    .height(OVERLAY_SIZE)
    .justifyContent(FlexAlign.Center)
    .borderRadius(OVERLAY_SIZE / 2)
    .backgroundColor(Theme.MASK_52)
    .margin(OVERLAY_MARGIN)
    .accessibilityText(I18n.t('more_actions_a11y'))
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .onClick(() => {
      this.onMore();
    })
  }

  @Builder
  CurrentBadge() {
    Row() {
      Icon({ name: 'play', iconSize: CURRENT_ICON_SIZE, color: Theme.ON_ACCENT, strokeWidth: 2 })
    }
    .width(CURRENT_BADGE_SIZE)
    .height(CURRENT_BADGE_SIZE)
    .justifyContent(FlexAlign.Center)
    .borderRadius(CURRENT_BADGE_SIZE / 2)
    .backgroundColor(Theme.ACCENT)
    .position({ x: OVERLAY_MARGIN, y: this.coverSize - CURRENT_BADGE_SIZE - OVERLAY_MARGIN })
    .hitTestBehavior(HitTestMode.None)
    .accessibilityLevel('no')
  }

  @Builder
  FavoriteButton() {
    Row() {
      Icon({
        name: this.isFavorite ? 'heart-fill' : 'heart',
        iconSize: ACTION_ICON_SIZE,
        color: this.isFavorite ? Theme.ACCENT : Theme.TEXT_2,
        strokeWidth: 1.5
      })
    }
    .width(ACTION_SIZE)
    .height(ACTION_SIZE)
    .justifyContent(FlexAlign.Center)
          .margin({ left: FAVORITE_ACTION_GAP })
    .accessibilityText(this.isFavorite ? I18n.t('unfavorite_a11y') : I18n.t('favorite'))
    .accessibilityRole(AccessibilityRoleType.BUTTON)
    .onClick(() => {
      this.onFavorite();
    })
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.TopEnd }) {
        CoverArt({
          path: this.coverPath,
          dimension: this.coverSize,
          radius: Theme.R_CARD,
          version: this.coverVersion
        })
          .hitTestBehavior(HitTestMode.None)
          .accessibilityLevel('no')

        if (this.selectable) {
          SelectOverlay({ selected: this.selected, coverSize: this.coverSize })
        } else if (this.showActions) {
          this.MoreButton()
        }

        if (this.highlightCurrent()) {
          this.CurrentBadge()
        }
      }
      .width(this.coverSize)
      .height(this.coverSize)

      Row() {
        Text(I18n.displaySongTitle(this.title))
          .layoutWeight(1)
          .fontSize(Theme.F_LIST_TITLE)
          .fontWeight(this.highlightCurrent() ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.highlightCurrent() ? Theme.ACCENT : Theme.TEXT_1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .margin({ top: TITLE_GAP })

      Row() {
        Text(this.subtitle())
          .layoutWeight(1)
          .fontSize(Theme.F_SECONDARY)
          .fontColor(this.highlightCurrent() ? Theme.ACCENT : Theme.TEXT_3)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (this.showActions && !this.selectable) {
          this.FavoriteButton()
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .margin({ top: SUBTITLE_GAP })
    }
    .width(this.coverSize)
    .alignItems(HorizontalAlign.Start)
    .scale({ x: this.pressed ? Theme.PRESS_ROW : 1, y: this.pressed ? Theme.PRESS_ROW : 1 })
    .animation({ duration: Theme.D_PRESS, curve: Theme.EASE })
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.longPressed = false;
        this.pressed = true;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.pressed = false;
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
        this.pressed = false;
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
