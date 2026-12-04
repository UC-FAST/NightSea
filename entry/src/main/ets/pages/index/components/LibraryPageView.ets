import { Song } from '../../../model/Song';
import { Playlist } from '../../../model/Playlist';
import { filterLocalOnlyUploadable } from '../../../common/CloudUploadEligibility';
import { LibraryView, SongGroup } from '../../../common/library/LibraryTypes';
import { ArrayDataSource } from '../../../common/ArrayDataSource';
import { PlayerViewModel } from '../../../viewmodel/PlayerViewModel';
import { LibrarySelection } from '../../../viewmodel/LibrarySelection';
import { PlaylistPickerController } from '../../../viewmodel/controllers/PlaylistPickerController';
import { LibraryViewState } from '../../../viewmodel/LibraryViewState';
import { ManageBar } from '../../../components/library/ManageBar';
import { PlaylistSongEditor } from '../../../components/library/PlaylistSongEditor';
import { LibraryRootView, LibraryRootViewHost } from './LibraryRootView';
import { LibraryFloatingHeaderView, LibraryFloatingHeaderHost } from './LibraryFloatingHeaderView';
import { CategoryDetailView } from './CategoryDetailView';
import { SongActionController } from '../SongActionController';
import { IndexTouchController } from '../IndexTouchController';

/** 列表主页面（Tabs + 悬浮页头 + 管理栏 + 二级页）的派生值与回调。 */
export interface LibraryPageViewHost {
  isSearching: () => boolean;
  isPlaylistDetail: () => boolean;
  isGroupDetail: (mode: number) => boolean;
  managePlaylists: () => boolean;
  libraryOverlayOpen: (mode: number) => boolean;
  pageTopPadding: (mode: number) => number;
  floatingHeaderBlur: () => number;
  pageHeaderFraction: (mode: number) => number;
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
  onTabChange: (index: number) => void;
  onAnimationStart: (index: number, targetIndex: number) => void;
  onTabAnimationEnd: (index: number) => void;
  onEnterManage: () => void;
  onAddSelectedToPlaylist: () => void;
  onRemoveSelectedFromPlaylist: () => void;
  onUploadCloudSelected: () => void;
  onLike: () => void;
  onBlockSelected: () => void;
  onDeleteSelected: () => void;
  onSortDetail: () => void;
  onManageDetail: () => void;
  onCycleSource: () => void;
  onPlayAllDetail: () => void;
  onClearSearch: () => void;
  onShowAllSource: () => void;
  onAddSongs: () => void;
  onRefresh: () => void;
  onDetailVisibleRange: (mode: number, first: number, last: number) => void;
  onPlayDetailSong: (song: Song) => void;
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

  private cloudUploadableSelectedCount(): number {
    return filterLocalOnlyUploadable(
      this.selection.selectedIds,
      (id: string): Song | undefined => this.vm.songById(id),
      this.vm.cloudBadge).length;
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
    .scrollable(!this.selection.manageMode && !this.picker.showSongPicker &&
      !this.host.isSearching() && !this.sheetOpen)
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
              if (mode === LibraryView.PLAYLISTS && this.picker.showSongPicker) {
                PlaylistSongEditor({
                  vm: this.vm,
                  picker: this.picker,
                  refreshing: this.refreshing,
                  languageVersion: this.languageVersion,
                  onToggleSong: (songId: string) => {
                    this.picker.togglePickerSong(songId);
                  },
                  onIndexTouch: (event: TouchEvent) => {
                    this.picker.onPickerIndexTouch(event);
                  }
                })
              } else {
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
                  songCount: this.host.detailSongCount(mode),
                  hasSongsNoSource: this.host.detailHasSongsNoSource(mode),
                  sourceFilter: this.state.sourceFilter,
                  cloudSourceFilterAvailable: this.vm.cloudSourceFilterAvailable,
                  searching: this.host.isSearching(),
                  playlistDetail: this.host.isPlaylistDetail(),
                  hasHiddenCloudSongs: this.host.detailHasHiddenCloudSongs(mode),
                  letters: this.host.detailLetters(mode),
                  selectedLetter: this.state.pageActiveLetters[mode],
                  coverSize: this.host.detailCardSize(),
                  languageVersion: this.languageVersion,
                  isCurrentSong: this.rootHost.isCurrentSong,
                  isHighlightedSong: this.rootHost.isHighlightedSong,
                  onCycleSource: () => {
                    this.host.onCycleSource();
                  },
                  onPlayAll: () => {
                    this.host.onPlayAllDetail();
                  },
                  onSort: () => {
                    this.host.onSortDetail();
                  },
                  onManage: () => {
                    this.host.onManageDetail();
                  },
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
            }
            .width('100%')
            .height('100%')
            .padding({ top: this.host.pageTopPadding(mode) })
          }
        }
        .width('100%')
        .height('100%')
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    // 列表内容在页头下方做渐变模糊：屏幕顶端最重，到页头下缘降为 0，避免硬分界。
    .linearGradientBlur(this.host.floatingHeaderBlur(), {
      fractionStops: [
        [1, 0],
        [0.75, this.host.pageHeaderFraction(mode) * 0.7],
        [0, this.host.pageHeaderFraction(mode)],
        [0, 1]
      ],
      direction: GradientDirection.Bottom
    })
  }

  build() {
    Stack() {
      this.LibraryBody()
      LibraryFloatingHeaderView({
        vm: this.vm,
        selection: this.selection,
        picker: this.picker,
        state: this.state,
        host: this.headerHost,
        safeTop: this.safeTop,
        compactScreen: this.compactScreen,
        languageVersion: this.languageVersion,
        tabScroller: this.viewTabsScroller
      })

      if (this.selection.manageMode && this.pageIndex === 0) {
        ManageBar({
          selectedCount: this.selection.selectedIds.length,
          managePlaylists: this.host.managePlaylists(),
          removeFromPlaylist: this.host.isPlaylistDetail(),
          cloudUploadAvailable: this.cloudUploadAvailable,
          cloudUploadableCount: this.cloudUploadableSelectedCount(),
          onFavorite: () => {
            this.host.onLike();
          },
          onUploadCloud: () => {
            this.host.onUploadCloudSelected();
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
