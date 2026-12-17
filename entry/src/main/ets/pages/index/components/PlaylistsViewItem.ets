import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { FAVORITE_PLAYLIST_ID, Playlist } from '../../../model/Playlist';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { CollectionRow } from '../../../components/CollectionRow';
import { CollectionCard } from '../../../components/CollectionCard';
import { LibrarySelection } from '../../../viewmodel/LibrarySelection';
import { NightSeaPlaylistSummary } from '../PlaylistSummaryCache';

@ComponentV2
export struct PlaylistsViewItem {
  @Require @Param vm: PlayerViewModel;
  @Require @Param selection: LibrarySelection;
  @Require @Param playlist: Playlist;
  @Require @Param summary: NightSeaPlaylistSummary;
  @Param coverVersion: number = 0;
  @Param listRowsLayout: boolean = true;
  @Param coverSize: number = 160;
  @Param isPlaylistDetail: boolean = false;
  @Event onOpenPlaylist: (playlistId: string) => void = () => {
  };
  @Event onEnterManage: () => void = () => {
  };

  private isFavoriteItem(): boolean {
    return this.playlist.id === FAVORITE_PLAYLIST_ID;
  }

  private isLockedInManage(): boolean {
    return this.selection.manageMode && this.isFavoriteItem();
  }

  private handleTap(): void {
    if (this.isLockedInManage()) {
      return;
    }
    if (this.selection.manageMode) {
      this.selection.toggle(this.playlist.id);
    } else {
      this.onOpenPlaylist(this.playlist.id);
    }
  }

  private handleLongPress(): void {
    if (this.selection.manageMode || this.isPlaylistDetail) {
      return;
    }
    this.onEnterManage();
    if (this.playlist.id !== FAVORITE_PLAYLIST_ID) {
      this.selection.toggle(this.playlist.id);
    }
  }

  build() {
    if (this.listRowsLayout) {
      CollectionRow({
        title: I18n.displayPlaylistName(this.playlist),
        countText: I18n.plural('song_count_short', this.summary.count),
        coverPath: this.summary.cover,
        coverVersion: this.coverVersion,
        favorite: this.isFavoriteItem(),
        selectable: this.selection.manageMode && !this.isFavoriteItem(),
        selected: this.selection.isSelected(this.playlist.id),
        disabled: this.isLockedInManage(),
        cloudState: this.vm.cloudLibrary.playlistCloudState(this.playlist, this.vm.cloudBadge),
        revealAnimation: false,
        longPressActionLabel: this.selection.manageMode || this.isPlaylistDetail
          ? '' : I18n.t('manage'),
        trailingInset: Theme.PAGE_PADDING,
        onTap: () => {
          this.handleTap();
        },
        onLongPress: () => {
          this.handleLongPress();
        }
      })
    } else {
      CollectionCard({
        title: I18n.displayPlaylistName(this.playlist),
        countText: I18n.plural('song_count_short', this.summary.count),
        coverPath: this.summary.cover,
        coverVersion: this.coverVersion,
        coverSize: this.coverSize,
        favorite: this.isFavoriteItem(),
        selectable: this.selection.manageMode && !this.isFavoriteItem(),
        selected: this.selection.isSelected(this.playlist.id),
        disabled: this.isLockedInManage(),
        cloudState: this.vm.cloudLibrary.playlistCloudState(this.playlist, this.vm.cloudBadge),
        revealAnimation: false,
        longPressActionLabel: this.selection.manageMode || this.isPlaylistDetail
          ? '' : I18n.t('manage'),
        onTap: () => {
          this.handleTap();
        },
        onLongPress: () => {
          this.handleLongPress();
        }
      })
    }
  }
}
