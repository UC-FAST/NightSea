import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { Icon } from '../common/Icons';
import { CoverArt } from './CoverArt';
import { MediaRow } from './MediaRow';

const ACTION_ICON_SIZE: number = 22;
const COVER_TRAILING_GAP: number = 12;
const SELECT_LEADING_GAP: number = 8;
const MORE_ACTION_GAP: number = 12;
/** 更多按钮右侧内边距：比左侧间距更小，使操作组整体靠右。 */
const MORE_ACTION_RIGHT_INSET: number = 4;
const CLOUD_BADGE_SIZE: number = 18;
const CLOUD_BADGE_ICON_SIZE: number = 11;

@Component
export struct SongRow {
  @Prop title: string = '';
  @Prop artist: string = '';
  @Prop album: string = '';
  @Prop coverPath: string = '';
  @Prop coverVersion: number = 0;
  @Prop isCurrent: boolean = false;
  @Prop selectable: boolean = false;
  @Prop selected: boolean = false;
  @Prop isFavorite: boolean = false;
  @Prop showActions: boolean = false;
  @Prop cloudOnly: boolean = false;
  @Prop @Watch('onDownloadingChanged') downloading: boolean = false;
  @State private downloadRingAngle: number = 0;
  private downloadRingTimer: number = -1;

  onTap: () => void = () => {
  };
  onLongPress: () => void = () => {
  };
  onFavorite: () => void = () => {
  };
  onMore: () => void = () => {
  };

  aboutToAppear(): void {
    this.onDownloadingChanged();
  }

  aboutToDisappear(): void {
    this.stopDownloadRing();
  }

  onDownloadingChanged(): void {
    if (this.downloading) {
      this.startDownloadRing();
    } else {
      this.stopDownloadRing();
    }
  }

  private startDownloadRing(): void {
    if (this.downloadRingTimer !== -1) {
      return;
    }
    this.downloadRingAngle = 0;
    this.downloadRingTimer = setInterval(() => {
      this.downloadRingAngle = (this.downloadRingAngle + 6) % 360;
    }, 16);
  }

  private stopDownloadRing(): void {
    if (this.downloadRingTimer !== -1) {
      clearInterval(this.downloadRingTimer);
      this.downloadRingTimer = -1;
    }
    this.downloadRingAngle = 0;
  }

  private highlightCurrent(): boolean {
    return this.isCurrent && !this.selectable;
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
        version: this.coverVersion
      })
        .hitTestBehavior(HitTestMode.None)
        .accessibilityLevel('no')

      if (this.downloading) {
        Progress({ value: 25, total: 100, type: ProgressType.Ring })
          .width(Theme.ROW_COVER)
          .height(Theme.ROW_COVER)
          .color(Theme.ACCENT)
          .backgroundColor(Theme.TRACK_UNPLAYED)
          .style({ strokeWidth: 2, enableSmoothEffect: true })
          .rotate({ angle: this.downloadRingAngle })
          .hitTestBehavior(HitTestMode.None)
          .accessibilityLevel('no')
      }

      if (this.cloudOnly) {
        Row() {
          Icon({ name: 'cloud', iconSize: CLOUD_BADGE_ICON_SIZE, color: Theme.ON_ACCENT, strokeWidth: 2 })
        }
        .width(CLOUD_BADGE_SIZE)
        .height(CLOUD_BADGE_SIZE)
        .justifyContent(FlexAlign.Center)
        .borderRadius(CLOUD_BADGE_SIZE / 2)
        .backgroundColor(Theme.ACCENT)
        .hitTestBehavior(HitTestMode.None)
        .accessibilityText(I18n.t('cloud_only_a11y'))
      }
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
          .accessibilityText(I18n.t('select_item_a11y', this.title))
          .accessibilityStateDescription(this.selected
            ? I18n.t('selected_a11y')
            : I18n.t('not_selected_a11y'))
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
          strokeWidth: 1.5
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
      .justifyContent(FlexAlign.Center)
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
