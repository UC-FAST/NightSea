import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { FAVORITE_PLAYLIST_ID, Playlist } from '../../../model/Playlist';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { ArrayDataSource } from '../../../common/ArrayDataSource';
import { AddPlaylistTile } from '../../../components/library/AddPlaylistTile';
import { CollectionRow } from '../../../components/CollectionRow';
import { CollectionCard } from '../../../components/CollectionCard';
import { LibrarySelection } from '../../../viewmodel/LibrarySelection';
import { NightSeaPlaylistSummary } from '../PlaylistSummaryCache';
import { LibraryRootGrid } from './LibraryRootGrid';
import { SONG_ROW_INDEX_GAP } from '../../../common/library/LibraryConstants';

@ComponentV2
export struct PlaylistsView {
  @Require @Param vm: PlayerViewModel;
  @Require @Param selection: LibrarySelection;
  @Param playlistsSource: ArrayDataSource<Playlist> = new ArrayDataSource<Playlist>();
  @Param pageScroller: ListScroller = new ListScroller();
  @Param restoreIndex: number = 0;
  @Param listRowsLayout: boolean = true;
  @Param topInset: number = 0;
  @Param paddingRight: number = Theme.PAGE_PADDING;
  @Param columnsTemplate: string = '1fr';
  @Param contentEndOffset: number = 0;
  @Param coverSize: number = 160;
  @Param layoutEpoch: number = 0;
  @Param refreshing: boolean = false;
  @Param languageVersion: number = 0;
  @Param searching: boolean = false;
  @Param letters: string[] = [];
  @Param selectedLetter: string = '';
  /** 封面版本：云端/联网封面落盘后驱动歌单卡片封面重建。 */
  @Event getSummary: (playlist: Playlist) => NightSeaPlaylistSummary =
    (playlist: Playlist): NightSeaPlaylistSummary => new NightSeaPlaylistSummary();
  @Event onNewPlaylist: () => void = () => {
  };
  @Event onRefresh: () => void = () => {
  };
  @Event onScrollIndex: (first: number, last: number) => void = () => {
  };
  @Param isPlaylistDetail: boolean = false;
  @Event onOpenPlaylist: (playlistId: string) => void = () => {
  };
  @Event onEnterManage: () => void = () => {
  };
  @Event onFavoritesBlocked: () => void = () => {
  };
  @Event onIndexSelect: (letter: string) => void = () => {
  };
  @Event onIndexTouch: (event: TouchEvent) => void = () => {
  };

  build() {
    LibraryRootGrid({
      vm: this.vm,
      scroller: this.pageScroller,
      contextKey: 'playlists',
      restoreIndex: this.restoreIndex,
      topInset: this.topInset,
      paddingRight: this.paddingRight,
      indexListGap: SONG_ROW_INDEX_GAP,
      columnsTemplate: this.columnsTemplate,
      contentEndOffset: this.contentEndOffset,
      letters: this.letters,
      selectedLetter: this.selectedLetter,
      listRowsLayout: this.listRowsLayout,
      refreshing: this.refreshing,
      showRefreshIndicator: true,
      onRefresh: () => {
        this.onRefresh();
      },
      onScrollIndex: (first: number, last: number) => {
        this.onScrollIndex(first, last);
      },
      onIndexSelect: (letter: string) => {
        this.onIndexSelect(letter);
      },
      onIndexTouch: (event: TouchEvent) => {
        this.onIndexTouch(event);
      }
    }) {
      LazyForEach(this.playlistsSource, (playlist: Playlist) => {
        GridItem() {
          if (this.listRowsLayout) {
            CollectionRow({
              title: I18n.displayPlaylistName(playlist),
              countText: I18n.plural('song_count_short', this.getSummary(playlist).count),
              coverPath: this.getSummary(playlist).cover,
              coverVersion: this.vm.coverVersion,
              favorite: playlist.id === FAVORITE_PLAYLIST_ID,
              selectable: this.selection.manageMode,
              selected: this.selection.isSelected(playlist.id),
              cloudState: this.vm.cloudLibrary.playlistCloudState(playlist, this.vm.cloudBadge),
              revealAnimation: false,
              longPressActionLabel: this.selection.manageMode || this.isPlaylistDetail
                ? '' : I18n.t('manage'),
              trailingInset: Theme.PAGE_PADDING,
              onTap: () => {
                if (this.selection.manageMode) {
                  if (playlist.id === FAVORITE_PLAYLIST_ID) {
                    this.onFavoritesBlocked();
                  } else {
                    this.selection.toggle(playlist.id);
                  }
                } else {
                  this.onOpenPlaylist(playlist.id);
                }
              },
              onLongPress: () => {
                if (this.selection.manageMode || this.isPlaylistDetail) {
                  return;
                }
                this.onEnterManage();
                if (playlist.id !== FAVORITE_PLAYLIST_ID) {
                  this.selection.toggle(playlist.id);
                }
              }
            })
          } else {
            CollectionCard({
              title: I18n.displayPlaylistName(playlist),
              countText: I18n.plural('song_count_short', this.getSummary(playlist).count),
              coverPath: this.getSummary(playlist).cover,
              coverVersion: this.vm.coverVersion,
              coverSize: this.coverSize,
              favorite: playlist.id === FAVORITE_PLAYLIST_ID,
              selectable: this.selection.manageMode,
              selected: this.selection.isSelected(playlist.id),
              cloudState: this.vm.cloudLibrary.playlistCloudState(playlist, this.vm.cloudBadge),
              revealAnimation: false,
              longPressActionLabel: this.selection.manageMode || this.isPlaylistDetail
                ? '' : I18n.t('manage'),
              onTap: () => {
                if (this.selection.manageMode) {
                  if (playlist.id === FAVORITE_PLAYLIST_ID) {
                    this.onFavoritesBlocked();
                  } else {
                    this.selection.toggle(playlist.id);
                  }
                } else {
                  this.onOpenPlaylist(playlist.id);
                }
              },
              onLongPress: () => {
                if (this.selection.manageMode || this.isPlaylistDetail) {
                  return;
                }
                this.onEnterManage();
                if (playlist.id !== FAVORITE_PLAYLIST_ID) {
                  this.selection.toggle(playlist.id);
                }
              }
            })
          }
        }
      }, (playlist: Playlist) =>
        `${playlist.id}-${playlist.name}-${playlist.songIds.length}-${this.languageVersion}-${this.layoutEpoch}`)

      if (!this.selection.manageMode && !this.searching) {
        GridItem() {
          AddPlaylistTile({
            grid: !this.listRowsLayout,
            coverSize: this.coverSize,
            trailingInset: Theme.PAGE_PADDING,
            label: I18n.t('new_playlist'),
            onTap: () => {
              this.onNewPlaylist();
            }
          })
        }
      }
    }
  }
}
