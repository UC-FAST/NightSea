import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { Icon } from '../../../common/Icons';
import { Playlist } from '../../../model/Playlist';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { SheetHeader } from '../../../components/SheetHeader';
import {
  SHEET_ACTION_ROW_HEIGHT, SHEET_BOTTOM_PADDING, SHEET_SECTION_GAP, SHEET_SIDE_PADDING, SHEET_TOP_PADDING
} from '../../../common/LayoutConstants';

@Component
export struct PlaylistPickerSheet {
  @ObjectLink vm: PlayerViewModel;
  @Prop selectedCount: number = 0;
  @Prop showBack: boolean = false;
  @Prop languageVersion: number = 0;
  /** 歌单结构/改名版本：云端或本机变化时重建行文本与计数。 */
  @StorageProp('playlistVersion') @Watch('onPlaylistVersionChanged') private playlistVersionMirror: number = 0;
  @State private playlistDataVersion: number = 0;
  onBack: () => void = () => {};
  onClose: () => void = () => {};
  onNewPlaylist: () => void = () => {};
  onPick: (playlistId: string) => void = () => {};

  private onPlaylistVersionChanged(): void {
    this.playlistDataVersion++;
  }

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
            Icon({ name: 'plus', iconSize: 18, color: Theme.ACCENT, strokeWidth: 2 })
            Text($r('app.string.new_playlist'))
              .fontSize(Theme.F_LIST_TITLE)
              .fontColor(Theme.ACCENT)
          }
          .width('100%')
          .height(SHEET_ACTION_ROW_HEIGHT)
          .onClick(() => {
            this.onNewPlaylist();
          })
        }

        ForEach(this.vm.playlists, (playlist: Playlist) => {
          ListItem() {
            Row({ space: 10 }) {
              Icon({ name: 'playlist', iconSize: 18, color: Theme.TEXT_2, strokeWidth: 1.8 })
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
