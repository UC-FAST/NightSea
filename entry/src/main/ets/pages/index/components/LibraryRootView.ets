import { I18n } from '../../../common/I18n';
import { Song } from '../../../model/Song';
import { Playlist } from '../../../model/Playlist';
import { LibraryView, SongGroup, SongSourceFilter, sourceFilterIconName } from '../../../common/library/LibraryTypes';
import { EMPTY_STATE_TOP_PADDING } from '../../../common/LayoutConstants';
import { ArrayDataSource } from '../../../common/ArrayDataSource';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { LibrarySelection } from '../../../viewmodel/LibrarySelection';
import { EmptyStateView } from '../../../components/EmptyStateView';
import { SongListView } from './SongListView';
import { PlaylistsView } from './PlaylistsView';
import { NightSeaPlaylistSummary } from '../PlaylistSummaryCache';

/** 分类根列表所需的派生值与回调；由 Index 实现，避免向组件传几十个参数。 */
export interface LibraryRootViewHost {
  isLibraryEmpty: () => boolean;
  isSearching: () => boolean;
  nasGroupsEmpty: () => boolean;
  cloudSourceFilterAvailable: () => boolean;
  hasHiddenCloudSongs: () => boolean;
  hasLocalSongs: () => boolean;
  filteredSongsEmpty: (mode: number) => boolean;
  visibleSongsCount: () => number;
  sourceFilter: () => number;
  playlistsEmpty: () => boolean;
  visiblePlaylistsEmpty: () => boolean;
  isPlaylistDetail: () => boolean;
  paddingRight: (mode: number) => number;
  columnsTemplate: (mode: number) => string;
  contentEndOffset: () => number;
  layoutVersion: (mode: number) => number;
  restoreIndex: (mode: number) => number;
  letters: (mode: number) => string[];
  selectedLetter: (mode: number) => string;
  coverSize: (mode: number) => number;
  playlistSummary: (playlist: Playlist) => NightSeaPlaylistSummary;
  isCurrentSong: (song: Song) => boolean;
  isHighlightedSong: (song: Song) => boolean;
  groupKey: (group: SongGroup, mode: number) => string;
  onImport: () => void;
  onClearSearch: () => void;
  onShowAllSource: () => void;
  onUnblockAll: () => void;
  onNewPlaylist: () => void;
  onAddConnection: () => void;
  onPullRefresh: () => void;
  onVisibleRange: (mode: number, first: number, last: number) => void;
  onPlaylistScrollIndex: (first: number, last: number) => void;
  onTapSong: (song: Song) => void;
  onLongPressSong: (song: Song) => void;
  onFavoriteSong: (song: Song) => void;
  onMoreSong: (song: Song) => void;
  onTapGroup: (group: SongGroup) => void;
  onLongPressGroup: (group: SongGroup) => void;
  onToggleGroup: (group: SongGroup) => void;
  onIndexSelect: (mode: number, letter: string) => void;
  onIndexTouch: (event: TouchEvent) => void;
  onOpenPlaylist: (playlistId: string) => void;
  onEnterManage: () => void;
  onFavoritesBlocked: () => void;
}

/** 分类根层：歌曲/分组/歌单列表与空态；二级页打开时仍由父层保持挂载。 */
@ComponentV2
export struct LibraryRootView {
  @Require @Param vm: PlayerViewModel;
  @Require @Param selection: LibrarySelection;
  @Require @Param host: LibraryRootViewHost;
  @Param mode: number = 0;
  @Param songsSource: ArrayDataSource<Song> = new ArrayDataSource<Song>();
  @Param groupSource: ArrayDataSource<SongGroup> = new ArrayDataSource<SongGroup>();
  @Param playlistsSource: ArrayDataSource<Playlist> = new ArrayDataSource<Playlist>();
  @Param scroller: ListScroller = new ListScroller();
  @Param refreshing: boolean = false;
  @Param listRowsLayout: boolean = true;
  @Param layoutEpoch: number = 0;
  @Param layoutSwitching: boolean = false;
  @Param languageVersion: number = 0;
  @Param compactScreen: boolean = false;

  @Builder
  SongListBody() {
    if (this.mode === LibraryView.SONGS) {
      SongListView({
        vm: this.vm,
        selection: this.selection,
        mode: LibraryView.SONGS,
        songsSource: this.songsSource,
        scroller: this.scroller,
        restoreIndex: this.host.restoreIndex(LibraryView.SONGS),
        listRowsLayout: this.listRowsLayout,
        paddingRight: this.host.paddingRight(LibraryView.SONGS),
        columnsTemplate: this.host.columnsTemplate(LibraryView.SONGS),
        contentEndOffset: this.host.contentEndOffset(),
        layoutVersion: this.host.layoutVersion(LibraryView.SONGS),
        layoutSwitching: this.layoutSwitching,
        refreshing: this.refreshing,
        layoutEpoch: this.layoutEpoch,
        letters: this.host.letters(LibraryView.SONGS),
        selectedLetter: this.host.selectedLetter(LibraryView.SONGS),
        coverSize: this.host.coverSize(LibraryView.SONGS),
        languageVersion: this.languageVersion,
        isCurrentSong: this.host.isCurrentSong,
        isHighlightedSong: this.host.isHighlightedSong,
        onPullRefresh: () => {
          this.host.onPullRefresh();
        },
        onVisibleRange: (first: number, last: number) => {
          this.host.onVisibleRange(LibraryView.SONGS, first, last);
        },
        onTapSong: this.host.onTapSong,
        onLongPressSong: this.host.onLongPressSong,
        onFavoriteSong: this.host.onFavoriteSong,
        onMoreSong: this.host.onMoreSong,
        onIndexSelect: (letter: string) => {
          this.host.onIndexSelect(LibraryView.SONGS, letter);
        },
        onIndexTouch: this.host.onIndexTouch
      })
    } else {
      SongListView({
        vm: this.vm,
        selection: this.selection,
        mode: this.mode,
        groupSource: this.groupSource,
        scroller: this.scroller,
        restoreIndex: this.host.restoreIndex(this.mode),
        listRowsLayout: this.listRowsLayout,
        paddingRight: this.host.paddingRight(this.mode),
        columnsTemplate: this.host.columnsTemplate(this.mode),
        contentEndOffset: this.host.contentEndOffset(),
        refreshing: this.refreshing,
        layoutEpoch: this.layoutEpoch,
        letters: this.host.letters(this.mode),
        selectedLetter: this.host.selectedLetter(this.mode),
        coverSize: this.host.coverSize(this.mode),
        languageVersion: this.languageVersion,
        addTileLabel: this.mode === LibraryView.NAS && !this.host.isSearching() &&
          !this.selection.manageMode ? I18n.t('webdav_add_connection') : '',
        onAddTile: (): void => {
          this.host.onAddConnection();
        },
        getGroupKey: (group: SongGroup): string => this.host.groupKey(group, this.mode),
        onPullRefresh: () => {
          this.host.onPullRefresh();
        },
        onVisibleRange: (first: number, last: number) => {
          this.host.onVisibleRange(this.mode, first, last);
        },
        onTapGroup: this.host.onTapGroup,
        onLongPressGroup: this.host.onLongPressGroup,
        onToggleGroup: this.host.onToggleGroup,
        onIndexSelect: (letter: string) => {
          this.host.onIndexSelect(this.mode, letter);
        },
        onIndexTouch: this.host.onIndexTouch
      })
    }
  }

  @Builder
  PlaylistsBody() {
    PlaylistsView({
      vm: this.vm,
      selection: this.selection,
      playlistsSource: this.playlistsSource,
      pageScroller: this.scroller,
      restoreIndex: this.host.restoreIndex(LibraryView.PLAYLISTS),
      listRowsLayout: this.listRowsLayout,
      paddingRight: this.host.paddingRight(LibraryView.PLAYLISTS),
      columnsTemplate: this.host.columnsTemplate(LibraryView.PLAYLISTS),
      contentEndOffset: this.host.contentEndOffset(),
      coverSize: this.host.coverSize(LibraryView.PLAYLISTS),
      refreshing: this.refreshing,
      layoutEpoch: this.layoutEpoch,
      languageVersion: this.languageVersion,
      searching: this.host.isSearching(),
      letters: this.host.letters(LibraryView.PLAYLISTS),
      selectedLetter: this.host.selectedLetter(LibraryView.PLAYLISTS),
      getSummary: this.host.playlistSummary,
      onNewPlaylist: () => {
        this.host.onNewPlaylist();
      },
      onRefresh: () => {
        this.host.onPullRefresh();
      },
      onScrollIndex: this.host.onPlaylistScrollIndex,
      isPlaylistDetail: this.host.isPlaylistDetail(),
      onOpenPlaylist: this.host.onOpenPlaylist,
      onEnterManage: () => {
        this.host.onEnterManage();
      },
      onFavoritesBlocked: () => {
        this.host.onFavoritesBlocked();
      },
      onIndexSelect: (letter: string) => {
        this.host.onIndexSelect(LibraryView.PLAYLISTS, letter);
      },
      onIndexTouch: this.host.onIndexTouch
    })
  }

  @Builder
  NasBody() {
    if (this.host.nasGroupsEmpty()) {
      if (this.host.isSearching()) {
        EmptyStateView({
          iconName: 'search',
          title: I18n.t('no_matching_songs'),
          actionLabel: I18n.t('clear_search'),
          fill: false,
          topPadding: EMPTY_STATE_TOP_PADDING,
          compact: true,
          onAction: () => {
            this.host.onClearSearch();
          }
        })
      } else {
          EmptyStateView({
            iconName: 'externaldrive-3',
            title: I18n.t('webdav_empty_connections'),
            actionLabel: I18n.t('webdav_add_connection'),
            actionIcon: 'plus',
            compact: this.compactScreen,
            onAction: () => {
              this.host.onAddConnection();
            }
          })
      }
    } else {
      this.SongListBody()
    }
  }

  build() {
    if (this.mode === LibraryView.NAS) {
      this.NasBody()
    } else if (this.mode === LibraryView.PLAYLISTS) {
      if (this.host.playlistsEmpty()) {
        EmptyStateView({
          iconName: 'playlist',
          title: I18n.t('no_playlists_title'),
          actionLabel: I18n.t('new_playlist'),
          actionIcon: 'plus',
          compact: this.compactScreen,
          onAction: () => {
            this.host.onNewPlaylist();
          }
        })
      } else if (this.host.visiblePlaylistsEmpty()) {
            EmptyStateView({
              iconName: 'search',
              title: I18n.t('no_matching_connections'),
              actionLabel: I18n.t('clear_search'),
          fill: false,
          topPadding: EMPTY_STATE_TOP_PADDING,
          compact: true,
          onAction: () => {
            this.host.onClearSearch();
          }
        })
      } else {
        this.PlaylistsBody()
      }
    } else if (this.host.isLibraryEmpty()) {
      EmptyStateView({
        iconName: 'music',
        title: I18n.t('no_songs_title'),
        actionLabel: I18n.t('import_music'),
        actionIcon: 'plus',
        compact: this.compactScreen,
        onAction: () => {
          this.host.onImport();
        }
      })
    } else if (!this.host.cloudSourceFilterAvailable() && this.host.hasHiddenCloudSongs() &&
      !this.host.hasLocalSongs() && !this.host.isSearching()) {
      EmptyStateView({
        iconName: 'cloud-off',
        title: I18n.t('cloud_sync_turned_off'),
        actionLabel: I18n.t('import_music'),
        actionIcon: 'plus',
        compact: this.compactScreen,
        onAction: () => {
          this.host.onImport();
        }
      })
    } else if (this.host.filteredSongsEmpty(this.mode)) {
      if (this.host.isSearching()) {
        EmptyStateView({
          iconName: 'search',
          title: I18n.t('no_matching_songs'),
          actionLabel: I18n.t('clear_search'),
          fill: false,
          topPadding: EMPTY_STATE_TOP_PADDING,
          compact: true,
          onAction: () => {
            this.host.onClearSearch();
          }
        })
      } else if (this.host.cloudSourceFilterAvailable() &&
        this.host.sourceFilter() !== SongSourceFilter.ALL && this.host.visibleSongsCount() > 0) {
        EmptyStateView({
          iconName: sourceFilterIconName(this.host.sourceFilter()),
          title: I18n.t('source_filter_empty'),
          actionLabel: I18n.t('source_show_all'),
          actionIcon: 'refresh',
          compact: true,
          onAction: () => {
            this.host.onShowAllSource();
          }
        })
      } else {
        EmptyStateView({
          iconName: 'block',
          title: I18n.t('all_songs_blocked'),
          actionLabel: I18n.t('restore_all'),
          actionIcon: 'refresh',
          compact: true,
          onAction: () => {
            this.host.onUnblockAll();
          }
        })
      }
    } else {
      this.SongListBody()
    }
  }
}
