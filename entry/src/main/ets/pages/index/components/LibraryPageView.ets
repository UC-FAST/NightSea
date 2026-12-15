import { Song } from '../../../model/Song';
import { Playlist } from '../../../model/Playlist';
import { I18n } from '../../../common/I18n';
import { filterLocalOnlyUploadable } from '../../../common/CloudUploadEligibility';
import { isNasUploadableSong } from '../../../service/webdav/WebDavUploadRules';
import { LibraryView, SongGroup, songRootActionsDisabled } from '../../../common/library/LibraryTypes';
import { ArrayDataSource } from '../../../common/ArrayDataSource';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { LibrarySelection } from '../../../viewmodel/LibrarySelection';
import { PlaylistPickerController } from '../../../viewmodel/controllers/PlaylistPickerController';
import { LibraryViewState } from '../../../viewmodel/LibraryViewState';
import { ManageBar } from '../../../components/library/ManageBar';
import { PlayAllHeader } from '../../../components/PlayAllHeader';
import { LibraryRootView, LibraryRootViewHost } from './LibraryRootView';
import { LibraryFloatingHeaderView, LibraryFloatingHeaderHost } from './LibraryFloatingHeaderView';
import { CategoryDetailView } from './CategoryDetailView';
import { SongActionController } from '../SongActionController';
import { IndexTouchController } from '../IndexTouchController';

/** 一级根页与二级详情页共用的顶部操作行数据源；由 Index 统一解析。 */
export interface LibraryActionRowHost {
  playAllText: () => string;
  showPlayAll: () => boolean;
  playAllDisabled: () => boolean;
  showSource: () => boolean;
  showManage: () => boolean;
  sortIconName: () => string;
  sortAscending: () => boolean;
  sourceFilter: () => number;
  allSelected: () => boolean;
  onToggleSelectAll: () => void;
  onSource: () => void;
  onPlayAll: () => void;
  onSort: () => void;
  onManage: () => void;
}

/** Tabs 切换与动画回调。 */
export interface LibraryTabHost {
  onTabChange: (index: number) => void;
  onAnimationStart: (index: number, targetIndex: number) => void;
  onTabAnimationEnd: (index: number) => void;
}

/** 二级详情页的派生值与回调。 */
export interface LibraryDetailHost {
  detailRestoreIndex: (mode: number) => number;
  detailPaddingRight: (mode: number) => number;
  detailColumnsTemplate: () => string;
  detailRowsGap: () => number;
  detailContentEndOffset: () => number;
  detailSongCount: (mode: number) => number;
  detailHasSongsNoSource: (mode: number) => boolean;
  detailHasHiddenCloudSongs: (mode: number) => boolean;
  detailLetters: (mode: number) => string[];
  detailCardSize: () => number;
  detailCloudSourceAvailable: (mode: number) => boolean;
  detailSourceFilter: (mode: number) => number;
  detailLoading: (mode: number) => boolean;
  detailEmptyTitle: (mode: number) => string;
  detailRowActions: (mode: number) => boolean;
  detailLeadingIcon: (song: Song) => string;
  detailSongSelectable: (song: Song) => boolean;
  onDetailVisibleRange: (mode: number, first: number, last: number) => void;
  onPlayDetailSong: (song: Song) => void;
}

/** 多选管理栏动作。 */
export interface LibrarySelectionHost {
  onDownloadSelected: () => void;
  canDownloadSelected: () => boolean;
  onAddSelectedToPlaylist: () => void;
  onRemoveSelectedFromPlaylist: () => void;
  onUploadCloudSelected: () => void;
  onUploadNasSelected: () => void;
  onLike: () => void;
  onBlockSelected: () => void;
  onDeleteSelected: () => void;
}

/** 页面级搜索/管理/刷新状态与动作。 */
export interface LibraryActionHost {
  isSearching: () => boolean;
  isPlaylistDetail: () => boolean;
  managePlaylists: () => boolean;
  manageConnections: () => boolean;
  libraryOverlayOpen: (mode: number) => boolean;
  onClearSearch: () => void;
  onShowAllSource: () => void;
  onAddSongs: () => void;
  onRefresh: () => void;
}

/** 列表主页面（Tabs + 悬浮页头 + 管理栏 + 二级页）的派生值与回调；按职责拆成子接口便于收窄依赖。 */
export interface LibraryPageViewHost extends LibraryTabHost, LibraryDetailHost,
  LibrarySelectionHost, LibraryActionHost {
}

/** 曲库主页面：负责 Tabs、悬浮页头、管理栏与二级页覆盖层。 */
@ComponentV2
export struct LibraryPageView {
  @Require @Param vm: PlayerViewModel;
  @Require @Param selection: LibrarySelection;
  @Require @Param picker: PlaylistPickerController;
  @Require @Param state: LibraryViewState;
  @Require @Param rootHost: LibraryRootViewHost;
  @Require @Param headerHost: LibraryFloatingHeaderHost;
  @Require @Param actionRowHost: LibraryActionRowHost;
  @Require @Param host: LibraryPageViewHost;
  @Param songActions: SongActionController = new SongActionController();
  @Param indexTouch: IndexTouchController = new IndexTouchController();
  @Param songsSource: ArrayDataSource<Song> = new ArrayDataSource<Song>();
  @Param groupSources: ArrayDataSource<SongGroup>[] = [];
  @Param playlistsSource: ArrayDataSource<Playlist> = new ArrayDataSource<Playlist>();
  @Param detailSources: ArrayDataSource<Song>[] = [];
  @Param pageScrollers: ListScroller[] = [];
  @Param detailScrollers: ListScroller[] = [];
  @Param tabsController: TabsController = new TabsController();
  @Param viewTabsScroller: ListScroller = new ListScroller();
  @Param pageIndex: number = 0;
  @Param sheetOpen: boolean = false;
  @Param initialTabsIndex: number = 0;
  @Param tabAnimationDuration: number = 0;
  @Param refreshing: boolean = false;
  @Param layoutSwitching: boolean = false;
  @Param compactScreen: boolean = false;
  @Param safeTop: number = 44;
  @Param languageVersion: number = 0;
  @Param cloudUploadAvailable: boolean = false;
  @Param nasUploadAvailable: boolean = false;

  private cloudUploadableSelectedCount(): number {
    return filterLocalOnlyUploadable(
      this.selection.selectedIds,
      (id: string): Song | undefined => this.vm.songById(id),
      this.vm.cloudBadge).length;
  }

  private nasUploadableSelectedCount(): number {
    let count: number = 0;
    for (let i = 0; i < this.selection.selectedIds.length; i++) {
      const song: Song | undefined = this.vm.songById(this.selection.selectedIds[i]);
      if (song !== undefined && isNasUploadableSong(song)) {
        count++;
      }
    }
    return count;
  }

  /** 空库时禁用依赖歌曲根页的搜索/布局/排序/管理。 */
  private rootActionsDisabled(): boolean {
    return songRootActionsDisabled(this.state.viewMode, this.headerHost.detailView(),
      this.rootHost.isLibraryEmpty());
  }

  @Builder
  ActionRow() {
    PlayAllHeader({
      playAllText: this.actionRowHost.playAllText().length > 0
        ? this.actionRowHost.playAllText() : I18n.t('play_all_count', 0),
      showPlayAll: this.actionRowHost.showPlayAll(),
      playAllDisabled: this.actionRowHost.playAllDisabled(),
      manageMode: this.selection.manageMode,
      allSelected: this.actionRowHost.allSelected(),
      showSource: this.actionRowHost.showSource(),
      showSort: true,
      showManage: this.actionRowHost.showManage(),
      rootActionsDisabled: this.rootActionsDisabled(),
      sortIconName: this.actionRowHost.sortIconName(),
      sortAscending: this.actionRowHost.sortAscending(),
      sourceFilter: this.actionRowHost.sourceFilter(),
      onToggleSelectAll: () => {
        this.actionRowHost.onToggleSelectAll();
      },
      onSource: () => {
        this.actionRowHost.onSource();
      },
      onPlayAll: () => {
        this.actionRowHost.onPlayAll();
      },
      onSort: () => {
        this.actionRowHost.onSort();
      },
      onManage: () => {
        this.actionRowHost.onManage();
      }
    })
  }

  @Builder
  LibraryBody() {
    Tabs({
      barPosition: BarPosition.Start,
      controller: this.tabsController,
      index: this.initialTabsIndex
    }) {
      ForEach(this.state.tabOrder, (mode: number) => {
        TabContent() {
          this.LibraryPage(mode)
        }
      }, (mode: number) => `${mode}-${this.state.listRowsLayout ? 1 : 0}`)
    }
    .barHeight(0)
    .barMode(BarMode.Fixed)
    .animationDuration(this.tabAnimationDuration)
    // 管理、搜索和面板打开时禁止跟手切换，避免误触丢状态。
    .scrollable(!this.selection.manageMode && !this.host.isSearching() && !this.sheetOpen)
    .onChange((index: number) => {
      this.host.onTabChange(index);
    })
    .onAnimationStart((index: number, targetIndex: number) => {
      this.host.onAnimationStart(index, targetIndex);
    })
    .onAnimationEnd((index: number) => {
      this.host.onTabAnimationEnd(index);
    })
    .width('100%')
    .height('100%')
  }

  @Builder
  LibraryPage(mode: number) {
    Column() {
      Stack() {
        // 根列表层：二级页打开时只隐藏不销毁，返回时滚动位置由列表自身保留。
        Column() {
          LibraryRootView({
            vm: this.vm,
            selection: this.selection,
            host: this.rootHost,
            mode: mode,
            songsSource: this.songsSource,
            groupSource: this.groupSources[mode],
            playlistsSource: this.playlistsSource,
            scroller: this.pageScrollers[mode],
            refreshing: this.refreshing,
            listRowsLayout: this.state.listRowsLayout,
            layoutEpoch: this.state.layoutEpoch,
            layoutSwitching: this.layoutSwitching,
            languageVersion: this.languageVersion,
            compactScreen: this.compactScreen
          })
        }
        .width('100%')
        .height('100%')
        .visibility(this.host.libraryOverlayOpen(mode) ? Visibility.Hidden : Visibility.Visible)

        if (this.host.libraryOverlayOpen(mode)) {
          Column() {
            CategoryDetailView({
              vm: this.vm,
              selection: this.selection,
              songActions: this.songActions,
              indexTouch: this.indexTouch,
              mode: mode,
              detailSource: this.detailSources[mode],
              detailScroller: this.detailScrollers[mode],
              restoreIndex: this.host.detailRestoreIndex(mode),
              listRowsLayout: this.state.listRowsLayout,
              paddingRight: this.host.detailPaddingRight(mode),
              columnsTemplate: this.host.detailColumnsTemplate(),
              rowsGap: this.host.detailRowsGap(),
              contentEndOffset: this.host.detailContentEndOffset(),
              refreshing: this.refreshing,
              layoutEpoch: this.state.layoutEpoch,
              loading: this.host.detailLoading(mode),
              songCount: this.host.detailSongCount(mode),
              hasSongsNoSource: this.host.detailHasSongsNoSource(mode),
              sourceFilter: this.host.detailSourceFilter(mode),
              cloudSourceFilterAvailable: this.host.detailCloudSourceAvailable(mode),
              emptyTitle: this.host.detailEmptyTitle(mode),
              showRowActions: this.host.detailRowActions(mode),
              showFavoriteActions: mode !== LibraryView.NAS,
              searching: this.host.isSearching(),
              playlistDetail: this.host.isPlaylistDetail(),
              hasHiddenCloudSongs: this.host.detailHasHiddenCloudSongs(mode),
              letters: this.host.detailLetters(mode),
              selectedLetter: this.state.pageActiveLetters[mode],
              coverSize: this.host.detailCardSize(),
              contentRevision: mode === LibraryView.NAS ? this.state.nasMetadataRevision : 0,
              languageVersion: this.languageVersion,
              isCurrentSong: this.rootHost.isCurrentSong,
              isHighlightedSong: this.rootHost.isHighlightedSong,
              leadingIconForSong: this.host.detailLeadingIcon,
              isSongSelectable: this.host.detailSongSelectable,
              onClearSearch: () => {
                this.host.onClearSearch();
              },
              onShowAllSource: () => {
                this.host.onShowAllSource();
              },
              onAddSongs: () => {
                this.host.onAddSongs();
              },
              onRefresh: () => {
                this.host.onRefresh();
              },
              onVisibleRange: (first: number, last: number) => {
                this.host.onDetailVisibleRange(mode, first, last);
              },
              onPlaySong: (song: Song) => {
                this.host.onPlayDetailSong(song);
              },
              onLongPressSong: this.rootHost.onLongPressSong
            })
          }
          .width('100%')
          .height('100%')
        }
      }
      .width('100%')
      .height('100%')
    }
    .layoutWeight(1)
    .width('100%')
  }

  build() {
    Stack() {
      Column() {
        Column()
          .width('100%')
          .height(this.headerHost.headerHeight())
        this.ActionRow()
        Column() {
          this.LibraryBody()
        }
        .width('100%')
        .layoutWeight(1)
      }
      .width('100%')
      .height('100%')

      LibraryFloatingHeaderView({
        vm: this.vm,
        selection: this.selection,
        picker: this.picker,
        state: this.state,
        host: this.headerHost,
        safeTop: this.safeTop,
        compactScreen: this.compactScreen,
        languageVersion: this.languageVersion,
        rootActionsDisabled: this.rootActionsDisabled(),
        tabScroller: this.viewTabsScroller
      })

      if (this.selection.manageMode && this.pageIndex === 0) {
        ManageBar({
          selectedCount: this.selection.selectedIds.length,
          managePlaylists: this.host.managePlaylists(),
          removeFromPlaylist: this.host.isPlaylistDetail(),
          cloudUploadAvailable: this.cloudUploadAvailable,
          cloudUploadableCount: this.cloudUploadableSelectedCount(),
          nasUploadAvailable: this.nasUploadAvailable,
          nasUploadableCount: this.nasUploadableSelectedCount(),
          connectionMode: this.host.manageConnections(),
          downloadMode: this.state.viewMode === LibraryView.NAS && !this.host.manageConnections(),
          downloadEnabled: this.host.canDownloadSelected(),
          onDownload: () => {
            this.host.onDownloadSelected();
          },
          onFavorite: () => {
            this.host.onLike();
          },
          onUploadCloud: () => {
            this.host.onUploadCloudSelected();
          },
          onUploadNas: () => {
            this.host.onUploadNasSelected();
          },
          onAddToPlaylist: () => {
            this.host.onAddSelectedToPlaylist();
          },
          onRemoveFromPlaylist: () => {
            this.host.onRemoveSelectedFromPlaylist();
          },
          onBlock: () => {
            this.host.onBlockSelected();
          },
          onDelete: () => {
            this.host.onDeleteSelected();
          }
        })
      }
    }
    .width('100%')
    .height('100%')
    // 进入播放页时保留列表自身状态（含滚动位置），仅隐藏不销毁。
    .visibility(this.pageIndex > 0 ? Visibility.Hidden : Visibility.Visible)
    .hitTestBehavior(this.pageIndex === 0 ? HitTestMode.Default : HitTestMode.None)
    .transition(TransitionEffect.IDENTITY)
  }
}
