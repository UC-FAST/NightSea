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
import { PlaylistSummary } from '../PlaylistSummary';
import { LibraryGridLayout } from '../GridMetrics';

export enum RootRenderStateKind {
  NAS_SEARCH_EMPTY,
  NAS_EMPTY_CONNECTIONS,
  NAS_LIST,
  PLAYLISTS_EMPTY,
  PLAYLISTS_SEARCH_EMPTY,
  PLAYLISTS_LIST,
  SONGS_LIBRARY_EMPTY,
  SONGS_CLOUD_HIDDEN_EMPTY,
  SONGS_FILTERED_EMPTY_SEARCH,
  SONGS_FILTERED_EMPTY_SOURCE,
  SONGS_FILTERED_EMPTY_BLOCKED,
  SONGS_LIST
}

/** 根列表本次渲染的空态分支：由宿主一次计算，避免 build 内重复扫描。 */
export class RootRenderState {
  kind: RootRenderStateKind = RootRenderStateKind.SONGS_LIST;
  sourceFilter: number = SongSourceFilter.ALL;
}

/** 分类根列表所需的派生值与回调；由 Index 实现，避免向组件传几十个参数。 */
export interface LibraryRootViewHost {
  isLibraryEmpty: () => boolean;
  isSearching: () => boolean;
  rootRenderState: (mode: number) => RootRenderState;
  gridLayout: (mode: number) => LibraryGridLayout;
  contentEndOffset: () => number;
  layoutVersion: (mode: number) => number;
  restoreIndex: (mode: number) => number;
  selectedLetter: (mode: number) => string;
  isPlaylistDetail: () => boolean;
  playlistSummary: (playlist: Playlist) => PlaylistSummary;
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
}

@ComponentV2
struct LibraryRootContent {
  @Require @Param vm: PlayerViewModel;
  @Require @Param selection: LibrarySelection;
  @Require @Param host: LibraryRootViewHost;
  @Require @Param state: RootRenderState;
  @Param mode: number = 0;
  @Param songsSource: ArrayDataSource<Song> = new ArrayDataSource<Song>();
  @Param groupSource: ArrayDataSource<SongGroup> = new ArrayDataSource<SongGroup>();
  @Param playlistsSource: ArrayDataSource<Playlist> = new ArrayDataSource<Playlist>();
  /** 已归一化搜索词：传给歌曲列表用于高亮与文件名兜底副标题。 */
  @Param searchQuery: string = '';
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
        searchQuery: this.searchQuery,
        scroller: this.scroller,
        restoreIndex: this.host.restoreIndex(LibraryView.SONGS),
        listRowsLayout: this.listRowsLayout,
        layout: this.host.gridLayout(LibraryView.SONGS),
        contentEndOffset: this.host.contentEndOffset(),
        layoutVersion: this.host.layoutVersion(LibraryView.SONGS),
        layoutSwitching: this.layoutSwitching,
        refreshing: this.refreshing,
        layoutEpoch: this.layoutEpoch,
        selectedLetter: this.host.selectedLetter(LibraryView.SONGS),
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
        layout: this.host.gridLayout(this.mode),
        contentEndOffset: this.host.contentEndOffset(),
        refreshing: this.refreshing,
        layoutEpoch: this.layoutEpoch,
        selectedLetter: this.host.selectedLetter(this.mode),
        languageVersion: this.languageVersion,
        addTileLabel: this.mode === LibraryView.NAS && !this.host.isSearching() &&
          !this.selection.manageMode ? I18n.t('nas_add_connection') : '',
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
      layout: this.host.gridLayout(LibraryView.PLAYLISTS),
      contentEndOffset: this.host.contentEndOffset(),
      refreshing: this.refreshing,
      layoutEpoch: this.layoutEpoch,
      languageVersion: this.languageVersion,
      searching: this.host.isSearching(),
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
      onIndexSelect: (letter: string) => {
        this.host.onIndexSelect(LibraryView.PLAYLISTS, letter);
      },
      onIndexTouch: this.host.onIndexTouch
    })
  }

  build() {
    if (this.state.kind === RootRenderStateKind.NAS_SEARCH_EMPTY) {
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
    } else if (this.state.kind === RootRenderStateKind.NAS_EMPTY_CONNECTIONS) {
      EmptyStateView({
        iconName: 'externaldrive-3',
        title: I18n.t('nas_empty_connections'),
        actionLabel: I18n.t('nas_add_connection'),
        actionIcon: 'plus',
        compact: this.compactScreen,
        onAction: () => {
          this.host.onAddConnection();
        }
      })
    } else if (this.state.kind === RootRenderStateKind.NAS_LIST) {
      this.SongListBody()
    } else if (this.state.kind === RootRenderStateKind.PLAYLISTS_EMPTY) {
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
    } else if (this.state.kind === RootRenderStateKind.PLAYLISTS_SEARCH_EMPTY) {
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
    } else if (this.state.kind === RootRenderStateKind.PLAYLISTS_LIST) {
      this.PlaylistsBody()
    } else if (this.state.kind === RootRenderStateKind.SONGS_LIBRARY_EMPTY) {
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
    } else if (this.state.kind === RootRenderStateKind.SONGS_CLOUD_HIDDEN_EMPTY) {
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
    } else if (this.state.kind === RootRenderStateKind.SONGS_FILTERED_EMPTY_SEARCH) {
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
    } else if (this.state.kind === RootRenderStateKind.SONGS_FILTERED_EMPTY_SOURCE) {
      EmptyStateView({
        iconName: sourceFilterIconName(this.state.sourceFilter),
        title: I18n.t('source_filter_empty'),
        actionLabel: I18n.t('source_show_all'),
        actionIcon: 'refresh',
        compact: true,
        onAction: () => {
          this.host.onShowAllSource();
        }
      })
    } else if (this.state.kind === RootRenderStateKind.SONGS_FILTERED_EMPTY_BLOCKED) {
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
    } else {
      this.SongListBody()
    }
  }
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
  @Param searchQuery: string = '';
  @Param scroller: ListScroller = new ListScroller();
  @Param refreshing: boolean = false;
  @Param listRowsLayout: boolean = true;
  @Param layoutEpoch: number = 0;
  @Param layoutSwitching: boolean = false;
  @Param languageVersion: number = 0;
  @Param compactScreen: boolean = false;

  build() {
    LibraryRootContent({
      vm: this.vm,
      selection: this.selection,
      host: this.host,
      state: this.host.rootRenderState(this.mode),
      mode: this.mode,
      songsSource: this.songsSource,
      groupSource: this.groupSource,
      playlistsSource: this.playlistsSource,
      searchQuery: this.searchQuery,
      scroller: this.scroller,
      refreshing: this.refreshing,
      listRowsLayout: this.listRowsLayout,
      layoutEpoch: this.layoutEpoch,
      layoutSwitching: this.layoutSwitching,
      languageVersion: this.languageVersion,
      compactScreen: this.compactScreen
    })
  }
}
