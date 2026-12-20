import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { Icon } from '../../../common/Icons';
import { VisualLevel } from '../../../common/VisualLevel';
import { firstAvailableCoverPath } from '../../../common/CoverSelection';
import { FAVORITE_PLAYLIST_ID, Playlist } from '../../../model/Playlist';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { SheetHeader } from '../../../components/SheetHeader';
import { CoverArt } from '../../../components/CoverArt';
import {
  SHEET_ACTION_ROW_HEIGHT, SHEET_SECTION_GAP, SHEET_SIDE_PADDING, SHEET_TOP_PADDING
} from '../../../common/LayoutConstants';

/** 悬浮半透明页头模糊参数，与设置主页/NAS/播放列表一致。 */
const PICKER_HEADER_BLUR_FALLBACK_FRACTION: number = 0.12;
const PICKER_HEADER_BLUR_MIN_FRACTION: number = 0.02;
const PICKER_HEADER_BLUR_MAX_FRACTION: number = 0.9;
const PICKER_HEADER_BLUR_MID_RATIO: number = 0.55;
const PICKER_HEADER_BLUR_MID_DEGREE: number = 0.55;
/** 歌单封面与收藏心形尺寸。 */
const PLAYLIST_COVER_SIZE: number = 40;
const FAVORITE_HEART_SIZE: number = 22;

@ComponentV2
export struct PlaylistPickerSheet {
  @Require @Param vm: PlayerViewModel;
  @Param selectedCount: number = 0;
  @Param showBack: boolean = false;
  @Param languageVersion: number = 0;
  /** 歌单结构/改名版本：云端或本机变化时重建行文本与计数。 */
  @Local private playlistDataVersion: number = 0;
  @Local private headerHeightVp: number = 0;
  @Local private viewportHeightVp: number = 0;
  @Event onBack: () => void = () => {};
  @Event onClose: () => void = () => {};
  @Event onNewPlaylist: () => void = () => {};
  @Event onPick: (playlistId: string) => void = () => {};

  private headerOverlayHeight(): number {
    if (this.headerHeightVp > 0) {
      return this.headerHeightVp;
    }
    return SHEET_TOP_PADDING + Theme.HIT_SIZE;
  }

  private headerBlurFraction(): number {
    const viewport: number = this.viewportHeightVp;
    if (viewport <= 0) {
      return PICKER_HEADER_BLUR_FALLBACK_FRACTION;
    }
    const raw: number = this.headerOverlayHeight() / viewport;
    return Math.min(PICKER_HEADER_BLUR_MAX_FRACTION, Math.max(PICKER_HEADER_BLUR_MIN_FRACTION, raw));
  }

  private headerBlurOptions(): LinearGradientBlurOptions {
    const end: number = this.headerBlurFraction();
    const top: FractionStop = [1, 0];
    const mid: FractionStop = [PICKER_HEADER_BLUR_MID_DEGREE, end * PICKER_HEADER_BLUR_MID_RATIO];
    const stop: FractionStop = [0, end];
    const tail: FractionStop = [0, 1];
    return {
      fractionStops: [top, mid, stop, tail],
      direction: GradientDirection.Bottom
    };
  }

  private isFavoritePlaylist(playlist: Playlist): boolean {
    return playlist.id === FAVORITE_PLAYLIST_ID;
  }

  private playlistCover(playlist: Playlist): string {
    if (this.isFavoritePlaylist(playlist)) {
      return '';
    }
    return firstAvailableCoverPath(this.vm.playlistSongs(playlist.id));
  }

  @Builder
  PlaylistLeading(playlist: Playlist) {
    if (this.isFavoritePlaylist(playlist)) {
      Row() {
        Icon({ name: 'heart-fill', iconSize: FAVORITE_HEART_SIZE, color: Theme.ACCENT })
      }
      .width(PLAYLIST_COVER_SIZE)
      .height(PLAYLIST_COVER_SIZE)
      .justifyContent(FlexAlign.Center)
      .borderRadius(PLAYLIST_COVER_SIZE / 2)
      .backgroundColor(Theme.WHITE_08)
      .accessibilityLevel('no')
    } else {
      CoverArt({
        path: this.playlistCover(playlist),
        dimension: PLAYLIST_COVER_SIZE,
        radius: PLAYLIST_COVER_SIZE / 2,
        version: this.vm.coverVersion,
        revealAnimation: false,
        deferLoad: true
      })
        .hitTestBehavior(HitTestMode.None)
        .accessibilityLevel('no')
    }
  }

  @Builder
  PickerContent() {
    List({ space: 6 }) {
      ListItem() {
        Row({ space: 10 }) {
          Icon({
            name: 'plus',
            iconSize: Theme.ICON_SIZE_SMALL,
            color: Theme.ACCENT,
            strokeWidth: Theme.ICON_STROKE_BOLD
          })
          Text($r('app.string.new_playlist'))
            .fontSize(Theme.F_LIST_TITLE)
            .fontColor(Theme.ACCENT)
        }
        .width('100%')
        .height(SHEET_ACTION_ROW_HEIGHT)
        .accessibilityText(I18n.t('new_playlist'))
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityLevel('yes')
        .accessibilityGroup(true)
        .onClick(() => {
          this.onNewPlaylist();
        })
      }

      ForEach(this.vm.playlists, (playlist: Playlist) => {
        ListItem() {
          Row({ space: 10 }) {
            this.PlaylistLeading(playlist)
            Text(I18n.displayPlaylistName(playlist))
              .fontSize(Theme.F_LIST_TITLE)
              .fontColor(Theme.TEXT_1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            Text(I18n.plural('song_count_short', playlist.songIds.length))
              .fontSize(Theme.F_AUX)
              .fontColor(Theme.TEXT_3)
          }
          .width('100%')
          .height(SHEET_ACTION_ROW_HEIGHT)
          .accessibilityText(`${I18n.displayPlaylistName(playlist)}` +
            `${I18n.t('clause_separator')}` +
            `${I18n.plural('song_count_short', playlist.songIds.length)}`)
          .accessibilityDescription(I18n.t('add_to_playlist'))
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityLevel('yes')
          .accessibilityGroup(true)
          .onClick(() => {
            this.onPick(playlist.id);
          })
        }
      }, (playlist: Playlist) =>
        `${playlist.id}-${playlist.name}-${playlist.songIds.length}-` +
          `${this.languageVersion}-${this.playlistDataVersion}`)
    }
    .width('100%')
    .layoutWeight(1)
    .contentStartOffset(this.headerOverlayHeight() + SHEET_SECTION_GAP)
    .scrollBar(BarState.Off)
  }

  @Builder
  ContentLayer() {
    Column() {
      this.PickerContent()
    }
    .width('100%')
    .height('100%')
    .padding({ left: SHEET_SIDE_PADDING, right: SHEET_SIDE_PADDING })
    .linearGradientBlur(VisualLevel.glassBlur(), this.headerBlurOptions())
    .onAreaChange((oldValue: Area, newValue: Area) => {
      const measured: number = Number(newValue.height);
      if (measured > 0 && Math.abs(measured - this.viewportHeightVp) > 0.5) {
        this.viewportHeightVp = measured;
      }
    })
    .zIndex(0)
  }

  @Builder
  OverlayHeader() {
    Column() {
      SheetHeader({
        title: $r('app.string.add_to_playlist'),
        subtitle: I18n.plural('selected_song_count', this.selectedCount),
        showBack: this.showBack,
        bottomGap: 0,
        onBack: () => {
          this.onBack();
        },
        onClose: () => {
          this.onClose();
        }
      })
    }
    .width('100%')
    .padding({
      left: SHEET_SIDE_PADDING,
      right: SHEET_SIDE_PADDING,
      top: SHEET_TOP_PADDING
    })
    .onAreaChange((oldValue: Area, newValue: Area) => {
      const measured: number = Number(newValue.height);
      if (measured > 0 && Math.abs(measured - this.headerHeightVp) > 0.5) {
        this.headerHeightVp = measured;
      }
    })
    .zIndex(2)
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      this.ContentLayer()
      this.OverlayHeader()
    }
    .width('100%')
    .height('100%')
  }
}
