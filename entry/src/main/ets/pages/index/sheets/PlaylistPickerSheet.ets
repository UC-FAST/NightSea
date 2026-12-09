import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { Icon } from '../../../common/Icons';
import { Playlist } from '../../../model/Playlist';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { SheetHeader } from '../../../components/SheetHeader';
import {
  SHEET_ACTION_ROW_HEIGHT, SHEET_BOTTOM_PADDING, SHEET_SECTION_GAP, SHEET_SIDE_PADDING, SHEET_TOP_PADDING
} from '../../../common/LayoutConstants';

@ComponentV2
export struct PlaylistPickerSheet {
  @Require @Param vm: PlayerViewModel;
  @Param selectedCount: number = 0;
  @Param showBack: boolean = false;
  @Param languageVersion: number = 0;
  /** 歌单结构/改名版本：云端或本机变化时重建行文本与计数。 */
  @Local private playlistDataVersion: number = 0;
  @Event onBack: () => void = () => {};
  @Event onClose: () => void = () => {};
  @Event onNewPlaylist: () => void = () => {};
  @Event onPick: (playlistId: string) => void = () => {};

  build() {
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

      List({ space: 6 }) {
        ListItem() {
          Row({ space: 10 }) {
            Icon({ name: 'plus', iconSize: Theme.ICON_SIZE_SMALL, color: Theme.ACCENT, strokeWidth: Theme.ICON_STROKE_BOLD })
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
              Icon({
                name: 'playlist',
                iconSize: Theme.ICON_SIZE_SMALL,
                color: Theme.TEXT_2,
                strokeWidth: Theme.ICON_STROKE_DEFAULT
              })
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
      .margin({ top: SHEET_SECTION_GAP })
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .padding({
      left: SHEET_SIDE_PADDING,
      right: SHEET_SIDE_PADDING,
      top: SHEET_TOP_PADDING,
      bottom: SHEET_BOTTOM_PADDING
    })
  }
}
