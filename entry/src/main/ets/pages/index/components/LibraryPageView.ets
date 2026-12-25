import { Song } from '../../../model/Song';
import { Playlist } from '../../../model/Playlist';
import { filterLocalOnlyUploadable } from '../../../common/CloudUploadEligibility';
import { filterNasUploadableIdsByLookup } from '../../../service/nas/NasUploadRules';
import { LibraryView, SongGroup, songRootActionsDisabled } from '../../../common/library/LibraryTypes';
import { ArrayDataSource } from '../../../common/ArrayDataSource';
import { Theme } from '../../../common/Theme';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { LibrarySelection } from '../../../viewmodel/LibrarySelection';
import { PlaylistPickerController } from '../../../viewmodel/controllers/PlaylistPickerController';
import { LibraryViewState } from '../../../viewmodel/LibraryViewState';
import { ManageBar } from '../../../components/library/ManageBar';
import { LibraryActionRow } from '../../../components/LibraryActionRow';
import { LibraryRootView, LibraryRootViewHost } from './LibraryRootView';
import { LibraryHeaderHost, LibraryHeaderView } from './LibraryHeaderView';
import { CategoryDetailView } from './CategoryDetailView';
import { SongActionController } from '../SongActionController';
import { IndexTouchController } from '../IndexTouchController';
import { DetailViewData } from '../DetailViewData';
import { PinyinHelper } from '../../../common/PinyinHelper';

/** 一级根页与二级详情页共用的顶部操作行数据源；由 Index 统一解析。 */
export interface LibraryActionRowHost {
  playAllCount: () => number;
  playAllTitleOnly: () => boolean;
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
  onTabsAppear: () => void;
  onTabGestureSwipe: (index: number, currentOffset: number) => void;
  onTabChange: (index: number) => void;
  onAnimationStart: (index: number, targetIndex: number) => void;
  onTabAnimationEnd: (index: number) => void;
}

/** 二级详情页的派生值与回调。 */
export interface LibraryDetailHost {
  isPlaylistDetail: (mode: number) => boolean;
  detailRestoreIndex: (mode: number) => number;
  detailViewData: (mode: number) => DetailViewData;
  detailCloudLibraryAvailable: (mode: number) => boolean;
  detailSourceFilter: (mode: number) => number;
  detailLoading: (mode: number) => boolean;
  detailEmptyTitle: (mode: number) => string;
  detailLeadingIcon: (mode: number, song: Song) => string;
  detailSongSelectable: (mode: number, song: Song) => boolean;
  onDetailVisibleRange: (mode: number, first: number, last: number) => void;
  onPlayDetailSong: (song: Song) => void;
}

/** 多选管理栏动作。 */
export interface LibrarySelectionHost {
  onDownloadSelected: () => void;
  canDownloadSelected: () => boolean;
  onAddSelectedToPlaylist: () => void;
  onRemoveSelectedFromPlaylist: () => void;
  onOpenUploadTargets: (cloudEnabled: boolean, nasEnabled: boolean) => void;
  onUploadCloudSelected: () => void;
  onUploadNasSelected: () => void;
  onLike: () => void;
  onBlockSelected: () => void;
  onDeleteSelected: () => void;
}

/** 页面级搜索/管理/刷新状态与动作。 */
export interface LibraryActionHost {
  isSearching: () => boolean;
  managePlaylists: () => boolean;
  manageConnections: () => boolean;
  libraryOverlayOpen: (mode: number) => boolean;
  onClearSearch: () => void;
  onShowAllSource: () => void;
  onAddSongs: () => void;
  onRefresh: () => void;
}

/** 列表主页面（Tabs + 页头 + 管理栏 + 二级页）的派生值与回调；按职责拆成子接口便于收窄依赖。 */
export interface LibraryPageViewHost extends LibraryTabHost, LibraryDetailHost,
  LibrarySelectionHost, LibraryActionHost {
}

/** 曲库主页面：负责 Tabs、页头、管理栏与二级页覆盖层。 */
@ComponentV2
export struct LibraryPageView {
  @Require @Param vm: PlayerViewModel;
  @Require @Param selection: LibrarySelection;
  @Require @Param picker: PlaylistPickerController;
  @Require @Param state: LibraryViewState;
  @Require @Param rootHost: LibraryRootViewHost;
  @Require @Param headerHost: LibraryHeaderHost;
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
  @Param fontScaleVersion: number = 0;
  @Param cloudUploadAvailable: boolean = false;
  @Param nasConnectionCount: number = 0;

  private cloudUploadableSelectedCount(): number {
    return filterLocalOnlyUploadable(
      this.selection.selectedIds,
      (id: string): Song | undefined => this.vm.songById(id),
      this.vm.cloudBadge).length;
  }

  private nasUploadableSelectedCount(): number {
    return filterNasUploadableIdsByLookup(this.selection.selectedIds,
      (id: string): Song | undefined => this.vm.songById(id)).length;
  }

  /** 空库时禁用依赖歌曲根页的搜索/布局/排序/管理。 */
  private rootActionsDisabled(): boolean {
    return songRootActionsDisabled(this.state.viewMode, this.headerHost.detailView(),
      this.rootHost.isLibraryEmpty());
  }

  /** 当前已应用的归一化搜索词：用于命中高亮与文件名兜底副标题。 */
  private normalizedSearchQuery(): string {
    return PinyinHelper.normalizeQuery(this.state.appliedSearchText);
  }

  @Builder
  ActionRow() {
    LibraryActionRow({
      playAllCount: this.actionRowHost.playAllCount(),
      playAllTitleOnly: this.actionRowHost.playAllTitleOnly(),
      manageMode: this.selection.manageMode,
      allSelected: this.actionRowHost.allSelected(),
      showSource: this.actionRowHost.showSource(),
      hideSource: !this.vm.cloudLibraryAvailable,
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
    // 管理、搜索框打开（含空输入）、搜索生效和面板打开时禁止跟手切换，避免误触丢状态。
    .scrollable(!this.selection.manageMode && !this.state.showSearchBar &&
      !this.host.isSearching() && !this.sheetOpen)
    .onAppear(() => {
      this.host.onTabsAppear();
    })
    .onGestureSwipe((index: number, extraInfo: TabsAnimationEvent) => {
      this.host.onTabGestureSwipe(index, extraInfo.currentOffset);
    })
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
            searchQuery: this.normalizedSearchQuery(),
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
              viewData: this.host.detailViewData(mode),
              refreshing: this.refreshing,
              layoutEpoch: this.state.layoutEpoch,
              loading: this.host.detailLoading(mode),
              sourceFilter: this.host.detailSourceFilter(mode),
              cloudLibraryAvailable: this.host.detailCloudLibraryAvailable(mode),
              emptyTitle: this.host.detailEmptyTitle(mode),
              showFavoriteActions: mode !== LibraryView.NAS,
              searching: this.host.isSearching(),
              searchQuery: this.normalizedSearchQuery(),
              playlistDetail: this.host.isPlaylistDetail(mode),
              selectedLetter: this.state.pageActiveLetters[mode],
              contentRevision: mode === LibraryView.NAS ? this.state.nasMetadataRevision : 0,
              languageVersion: this.languageVersion,
              isCurrentSong: this.rootHost.isCurrentSong,
              isHighlightedSong: this.rootHost.isHighlightedSong,
              leadingIconForSong: (song: Song): string => this.host.detailLeadingIcon(mode, song),
              isSongSelectable: (song: Song): boolean => this.host.detailSongSelectable(mode, song),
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

  @Builder
  TopHeader() {
    Stack({ alignContent: Alignment.Top }) {
      Column() {
        LibraryHeaderView({
          vm: this.vm,
          selection: this.selection,
          picker: this.picker,
          searchText: this.state.searchText,
          languageVersion: this.languageVersion,
          fontScaleVersion: this.fontScaleVersion,
          title: this.headerHost.pageTitle(),
          compact: this.compactScreen,
          hideHeader: this.headerHost.hideHeader(),
          showSearchBar: this.state.showSearchBar,
          viewMode: this.state.viewMode,
          detailView: this.headerHost.detailView(),
          showDetailBack: this.headerHost.showDetailBack(),
          showSettingsInDetail: this.headerHost.showSettingsInDetail(),
          playlistDetail: this.headerHost.playlistDetail(),
          groupDetail: this.headerHost.groupDetail(),
          canRenamePlaylist: this.headerHost.canRenamePlaylist(),
          rootActionsDisabled: this.rootActionsDisabled(),
          tabOrder: this.state.tabOrder,
          tabScroller: this.viewTabsScroller,
          onToggleSearch: () => {
            this.headerHost.onToggleSearch();
          },
          onCloseSearch: () => {
            this.headerHost.onCloseSearch();
          },
          onOpenImport: () => {
            this.headerHost.onOpenImport();
          },
          onOpenSettings: () => {
            this.headerHost.onOpenSettings();
          },
          onCloseDetailView: () => {
            this.headerHost.onCloseDetailView();
          },
          onExitManage: () => {
            this.headerHost.onExitManage();
          },
          onSearchChange: (value: string) => {
            this.headerHost.onSearchChange(value);
          },
          onSelectTab: (mode: number) => {
            this.headerHost.onSelectTab(mode);
          },
          onReorderTabs: (order: number[]) => {
            this.headerHost.onReorderTabs(order);
          }
        })
      }
      .width('100%')
      .padding({ top: this.safeTop })
    }
    .width('100%')
    .linearGradient({
      angle: 180,
      colors: [
        [Theme.BG_TOP_STRONG, 0.0],
        [Theme.BG_TOP_SOFT, 0.55],
        [Theme.TRANSPARENT, 1.0]
      ]
    })
  }

  build() {
    Stack() {
      Column() {
        this.TopHeader()
        this.ActionRow()
        Column() {
          this.LibraryBody()
        }
        .width('100%')
        .layoutWeight(1)
      }
      .width('100%')
      .height('100%')

      if (this.selection.manageMode && this.pageIndex === 0) {
        ManageBar({
          selectedCount: this.selection.selectedIds.length,
          managePlaylists: this.host.managePlaylists(),
          removeFromPlaylist: this.host.isPlaylistDetail(this.state.viewMode),
          cloudUploadAvailable: this.cloudUploadAvailable,
          cloudUploadableCount: this.cloudUploadableSelectedCount(),
          nasConnectionCount: this.nasConnectionCount,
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
          onOpenUploadTargets: (cloudEnabled: boolean, nasEnabled: boolean) => {
            this.host.onOpenUploadTargets(cloudEnabled, nasEnabled);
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
