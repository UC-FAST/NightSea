import { I18n } from '../../../common/I18n';
import { Theme } from '../../../common/Theme';
import { FAVORITE_PLAYLIST_ID, Playlist } from '../../../model/Playlist';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { ArrayDataSource } from '../../../common/ArrayDataSource';
import { EmptyStateView } from '../../../components/EmptyStateView';
import { GridSurface } from '../../../components/GridSurface';
import { AddPlaylistTile } from '../../../components/library/AddPlaylistTile';
import { AlphabetIndexBar } from '../../../components/library/AlphabetIndexBar';
import { PlaylistRow } from '../../../components/PlaylistRow';
import { CollectionCard } from '../../../components/CollectionCard';
import { LibrarySelection } from '../LibrarySelection';
import { PlaylistPickerController } from '../PlaylistPickerController';
import { NightSeaPlaylistSummary } from '../PlaylistSummaryCache';
import { LibraryView } from '../LibraryTypes';
import { GRID_GAP, GRID_ROW_GAP } from '../LibraryConstants';

@Component
export struct PlaylistsView {
  @ObjectLink vm: PlayerViewModel;
  @ObjectLink selection: LibrarySelection;
  @ObjectLink picker: PlaylistPickerController;
  playlistsSource: ArrayDataSource<Playlist> = new ArrayDataSource<Playlist>();
  pageScroller: ListScroller = new ListScroller();
  restoreIndex: number = 0;
  @Prop hintText: string = '';
  @Prop listRowsLayout: boolean = true;
  @Prop paddingRight: number = Theme.PAGE_PADDING;
  @Prop columnsTemplate: string = '1fr';
  @Prop rowsGap: number = 0;
  @Prop contentEndOffset: number = 0;
  @Prop coverSize: number = 160;
  @Prop layoutEpoch: number = 0;
  @Link refreshing: boolean;
  @Prop compactScreen: boolean = false;
  @Prop playlistsEmpty: boolean = false;
  @Prop visibleEmpty: boolean = false;
  @Prop languageVersion: number = 0;
  @Prop searching: boolean = false;
  @Prop letters: string[] = [];
  @Prop selectedLetter: string = '';
  /** 歌单结构/屏蔽/曲库版本：卡片摘要计数变化时重建行。 */
  @Prop dataVersion: string = '';
  /** 封面版本：云端/联网封面落盘后驱动歌单卡片封面重建。 */
  @StorageProp('coverVersion') private coverVersionMirror: number = 0;
  getSummary: (playlist: Playlist) => NightSeaPlaylistSummary =
    (playlist: Playlist): NightSeaPlaylistSummary => new NightSeaPlaylistSummary();
  onNewPlaylist: () => void = () => {
  };
  onClearSearch: () => void = () => {
  };
  onRefresh: () => void = () => {
  };
  onScrollIndex: (first: number) => void = () => {
  };
  isPlaylistDetail: boolean = false;
  onOpenPlaylist: (playlistId: string) => void = () => {
  };
  onEnterManage: () => void = () => {
  };
  onFavoritesBlocked: () => void = () => {
  };
  onIndexSelect: (letter: string) => void = () => {
  };
  onIndexTouch: (event: TouchEvent) => void = () => {
  };

  build() {
    if (this.playlistsEmpty) {
      EmptyStateView({
        iconName: 'playlist',
        title: I18n.t('no_playlists_title'),
        actionLabel: I18n.t('new_playlist'),
        actionIcon: 'plus',
        compact: this.compactScreen,
        onAction: () => {
          this.onNewPlaylist();
        }
      })
    } else if (this.visibleEmpty) {
      EmptyStateView({
        iconName: 'search',
        title: I18n.t('no_matching_playlists'),
        actionLabel: I18n.t('clear_search'),
        fill: false,
        topPadding: 48,
        compact: true,
        onAction: () => {
          this.onClearSearch();
        }
      })
    } else {
      Stack({ alignContent: Alignment.TopEnd }) {
        GridSurface({
          scroller: this.pageScroller,
          restoreIndex: this.restoreIndex,
          pullToRefresh: true,
          hintText: this.hintText,
          paddingTop: this.listRowsLayout ? 0 : Theme.PAGE_PADDING,
          paddingRight: this.paddingRight,
          columnsTemplate: this.columnsTemplate,
          columnsGap: GRID_GAP,
          rowsGap: this.rowsGap,
          contentEndOffset: this.contentEndOffset,
          refreshing: this.refreshing,
          onRefresh: () => {
            this.onRefresh();
          },
          onScrollStart: () => {
            this.vm.covers.setCoverRestorePaused(true);
          },
          onScrollStop: () => {
            this.vm.covers.setCoverRestorePaused(false);
          },
          onScrollIndex: (first: number, last: number) => {
            this.onScrollIndex(first);
          }
        }) {
          LazyForEach(this.playlistsSource, (playlist: Playlist) => {
            GridItem() {
              if (this.listRowsLayout) {
                PlaylistRow({
                  name: I18n.displayPlaylistName(playlist),
                  songCount: this.getSummary(playlist).count,
                  coverPath: this.getSummary(playlist).cover,
                  coverVersion: this.coverVersionMirror,
                  favorite: playlist.id === FAVORITE_PLAYLIST_ID,
                  selectable: this.selection.manageMode,
                  selected: this.selection.isSelected(playlist.id),
                  cloudState: this.vm.cloudLibrary.playlistCloudState(playlist),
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
                  coverVersion: this.coverVersionMirror,
                  coverSize: this.coverSize,
                  favorite: playlist.id === FAVORITE_PLAYLIST_ID,
                  selectable: this.selection.manageMode,
                  selected: this.selection.isSelected(playlist.id),
                  cloudState: this.vm.cloudLibrary.playlistCloudState(playlist),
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
            `${playlist.id}-${playlist.songIds.length}-${this.languageVersion}-${this.dataVersion}-${this.layoutEpoch}`)

          if (!this.selection.manageMode && !this.searching) {
            GridItem() {
              AddPlaylistTile({
                grid: !this.listRowsLayout,
                coverSize: this.coverSize,
                onTap: () => {
                  this.onNewPlaylist();
                }
              })
            }
          }
        }

        if (!this.selection.manageMode && this.letters.length > 0) {
          AlphabetIndexBar({
            letters: this.letters,
            selectedLetter: this.selectedLetter,
            onSelect: (letter: string) => {
              this.onIndexSelect(letter);
            },
            onIndexTouch: (event: TouchEvent) => {
              this.onIndexTouch(event);
            }
          })
        }
      }
      .layoutWeight(1)
      .width('100%')
    }
  }
}
