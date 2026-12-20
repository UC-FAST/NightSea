import { UIContext } from '@kit.ArkUI';
import { Song, SongSortMode, sortModeFromNumber } from '../../model/Song';
import { Playlist } from '../../model/Playlist';
import { I18n } from '../../common/I18n';
import { Theme } from '../../common/Theme';
import { Debouncer } from '../../common/Debouncer';
import { TimerBag } from '../../common/TimerBag';
import { ArrayDataSource } from '../../common/ArrayDataSource';
import { SEARCH_DEBOUNCE_MS, SEARCH_FOCUS_DELAY_MS } from '../../common/SearchTiming';
import { TOAST_SHORT_MS } from '../../common/UiTiming';
import { LibraryView, SheetKind, SongSourceFilter, sourceFilterToastKey } from '../../common/library/LibraryTypes';
import { SOURCE_FILTER_KEY } from '../../common/library/LibraryConstants';
import { orderNasNameResults, orderNasRemoteResults } from '../../common/library/NasNameOrder';
import { LibraryStorageService } from '../../service/LibraryStorageService';
import { PlayerViewModel } from '../../viewmodel/PlayerViewModel';
import { LibraryViewState } from '../../viewmodel/LibraryViewState';
import { SheetSession } from './sheets/SheetSession';
import { nextSourceFilter, normalizeSourceFilter, songMatchesSource } from './LibrarySourceFilter';
import {
  loadDetailSortAscending, loadDetailSortModes, loadGroupSortAscending,
  loadPlaylistSortAscending, loadPlaylistSortMode, saveDetailSort,
  saveGroupSortAscending, savePlaylistSortAscending, savePlaylistSortMode
} from './LibrarySortStorage';
import { isDetailViewIn, isGroupDetailIn, nasSortMode } from './IndexViewQueries';

export interface IndexSearchSortHost {
  getUIContext: () => UIContext;
  toast: (message: string, duration: number) => void;
  syncSources: () => void;
  syncVisibleItemStates: () => void;
  invalidateLists: () => void;
  visiblePlaylists: () => Playlist[];
  isDirectorySong: (song: Song) => boolean;
  requestShowSheet: (kind: SheetKind) => void;
}

/** Index 的搜索、来源筛选与排序（含持久化）。 */
export class IndexSearchSortController {
  private readonly vm: PlayerViewModel;
  private readonly state: LibraryViewState;
  private readonly sheet: SheetSession;
  private readonly playlistsSource: ArrayDataSource<Playlist>;
  private readonly delayedUiTasks: TimerBag;
  private readonly host: IndexSearchSortHost;
  private searchDebouncer: Debouncer = new Debouncer(SEARCH_DEBOUNCE_MS);

  constructor(vm: PlayerViewModel, state: LibraryViewState, sheet: SheetSession,
    playlistsSource: ArrayDataSource<Playlist>, delayedUiTasks: TimerBag, host: IndexSearchSortHost) {
    this.vm = vm;
    this.state = state;
    this.sheet = sheet;
    this.playlistsSource = playlistsSource;
    this.delayedUiTasks = delayedUiTasks;
    this.host = host;
  }

  dispose(): void {
    this.searchDebouncer.cancel();
  }

  /** 启动时恢复来源筛选与各级排序。 */
  loadPersisted(): void {
    this.state.sourceFilter = normalizeSourceFilter(
      LibraryStorageService.getInstance().getNumber(SOURCE_FILTER_KEY, SongSourceFilter.ALL));
    this.state.playlistSortMode = loadPlaylistSortMode(LibraryStorageService.getInstance());
    this.state.playlistSortAscending = loadPlaylistSortAscending(LibraryStorageService.getInstance());
    this.state.groupSortAscending = loadGroupSortAscending(LibraryStorageService.getInstance());
    this.state.detailSortModes = loadDetailSortModes(LibraryStorageService.getInstance());
    this.state.detailSortAscending = loadDetailSortAscending(LibraryStorageService.getInstance());
  }

  persistSourceFilter(): void {
    LibraryStorageService.getInstance().putNumber(SOURCE_FILTER_KEY, this.state.sourceFilter);
  }

  // ---------------- 搜索 ----------------

  isSearching(): boolean {
    return this.state.appliedSearchText.trim().length > 0;
  }

  /** 搜索输入：显示即时更新，全库筛选延迟 150ms 合并。*/
  onSearchInput(value: string): void {
    this.state.searchText = value;
    this.searchDebouncer.schedule(() => {
      if (this.state.appliedSearchText !== this.state.searchText) {
        this.state.appliedSearchText = this.state.searchText;
      }
    });
  }

  /** 清空搜索：输入与已应用文本同时清理，避免残留旧筛选。*/
  clearSearchText(): void {
    this.searchDebouncer.cancel();
    this.state.searchText = '';
    if (this.state.appliedSearchText.length > 0) {
      this.state.appliedSearchText = '';
    }
  }

  toggleSearch(): void {
    if (this.state.showSearchBar) {
      this.closeSearch();
      return;
    }
    this.host.getUIContext().animateTo({ duration: Theme.D_TRANSITION, curve: Theme.EASE }, () => {
      this.state.showSearchBar = true;
    });
    this.delayedUiTasks.schedule(() => {
      if (!this.state.showSearchBar) {
        return;
      }
      try {
        this.host.getUIContext().getFocusController().requestFocus('headerSearchInput');
      } catch (err) { // silent-ok: 搜索框在延迟聚焦前已关闭或页面已切换
      }
    }, SEARCH_FOCUS_DELAY_MS);
  }

  closeSearch(): void {
    this.host.getUIContext().getFocusController().clearFocus();
    this.host.getUIContext().animateTo({ duration: Theme.D_TRANSITION, curve: Theme.EASE }, () => {
      this.state.showSearchBar = false;
    });
    this.clearSearchText();
  }

  // ---------------- 来源筛选 ----------------

  /** 单击来源入口：全部 → 本地 → 云端 → 全部。*/
  cycleSourceFilter(): void {
    const next: number = nextSourceFilter(this.state.sourceFilter);
    this.state.sourceFilter = next;
    this.host.toast(I18n.t(sourceFilterToastKey(next)), TOAST_SHORT_MS);
  }

  private matchesSource(song: Song): boolean {
    return songMatchesSource(song, this.state.sourceFilter);
  }

  applySourceFilter(songs: Song[]): Song[] {
    if (!this.vm.cloudLibraryAvailable) {
      // 云同步关闭/未登录：本地模式，cloudOnly 在列表、详情与计数中统一隐藏。
      return songs.filter((song: Song): boolean => !song.cloudOnly);
    }
    if (this.state.sourceFilter === SongSourceFilter.ALL) {
      return songs;
    }
    return songs.filter((song: Song) => this.matchesSource(song));
  }

  // ---------------- 排序 ----------------

  toggleGroupSort(): void {
    const mode: number = this.state.viewMode;
    const next: boolean[] = this.state.groupSortAscending.slice();
    next[mode] = !next[mode];
    this.state.groupSortAscending = next;
    saveGroupSortAscending(LibraryStorageService.getInstance(), next);
    this.host.syncSources();
    this.host.syncVisibleItemStates();
  }

  rootSortAction(): void {
    if (this.state.viewMode === LibraryView.PLAYLISTS) {
      this.host.requestShowSheet(SheetKind.PLAYLIST_SORT);
      return;
    }
    if (this.state.viewMode === LibraryView.SONGS) {
      this.host.requestShowSheet(SheetKind.SORT);
      return;
    }
    this.toggleGroupSort();
  }

  headerSortIconName(): string {
    return 'sort';
  }

  headerSortAscending(): boolean {
    if (isDetailViewIn(this.state, this.state.viewMode)) {
      return this.sortSheetAscending();
    }
    if (this.state.viewMode === LibraryView.PLAYLISTS) {
      return this.state.playlistSortAscending;
    }
    if (this.state.viewMode === LibraryView.SONGS) {
      return this.vm.sortAscending;
    }
    return this.state.groupSortAscending[this.state.viewMode];
  }

  /** 进入 NAS 页面：详情排序切回远端文件顺序；方向沿用现有状态/首次默认升序。 */
  applyNasEntrySortMode(): void {
    const nextModes: number[] = this.state.detailSortModes.slice();
    const firstEntry: boolean = nextModes[LibraryView.NAS] < 0;
    nextModes[LibraryView.NAS] = SongSortMode.REMOTE_ORDER;
    this.state.detailSortModes = nextModes;
    if (firstEntry) {
      const nextAscending: boolean[] = this.state.detailSortAscending.slice();
      nextAscending[LibraryView.NAS] = true;
      this.state.detailSortAscending = nextAscending;
    }
  }

  /** NAS 名称排序后按方向分组：升序文件夹在前，降序文件在前。pageMode 为渲染该列表的页面分类。 */
  sortSongListForUi(songs: Song[], mode: SongSortMode, ascending: boolean, pageMode: number): Song[] {
    const nasView: boolean = pageMode === LibraryView.NAS;
    if (nasView && mode === SongSortMode.REMOTE_ORDER) {
      return orderNasRemoteResults(songs, ascending);
    }
    const effectiveMode: SongSortMode = nasView ? nasSortMode(mode) : mode;
    const sorted: Song[] = this.vm.sortSongList(songs, effectiveMode, ascending);
    if (!nasView || effectiveMode !== SongSortMode.TITLE) {
      return sorted;
    }
    return orderNasNameResults(sorted, ascending,
      (song: Song): boolean => this.host.isDirectorySong(song));
  }

  /** 排序面板当前生效的方式：二级页优先使用局部排序，未设置时沿用曲库。*/
  sortSheetMode(): number {
    let mode: number = this.vm.sortMode;
    if (isDetailViewIn(this.state, this.state.viewMode)) {
      const local: number = this.state.detailSortModes[this.state.viewMode];
      if (local >= 0) {
        mode = local;
      }
    }
    return this.state.viewMode === LibraryView.NAS
      ? nasSortMode(sortModeFromNumber(mode))
      : mode;
  }

  /** 音轨号只在专辑二级页提供；歌曲/歌手/文件夹/歌单排序面板保持不变。 */
  showTrackNumberSort(): boolean {
    return this.state.viewMode === LibraryView.ALBUMS && isGroupDetailIn(this.state, this.state.viewMode);
  }

  sortSheetAscending(): boolean {
    if (isDetailViewIn(this.state, this.state.viewMode) && this.state.detailSortModes[this.state.viewMode] >= 0) {
      return this.state.detailSortAscending[this.state.viewMode];
    }
    return this.vm.sortAscending;
  }

  /** 排序面板选择：二级页设置局部排序，根列表改曲库排序。 */
  selectSort(mode: SongSortMode, ascending: boolean): void {
    if (isDetailViewIn(this.state, this.state.viewMode)) {
      this.setDetailSort(mode, ascending);
    } else {
      this.vm.sortSongs(mode, ascending);
    }
  }

  /** 二级页设置局部排序：只影响当前目录，不改变曲库顺序。*/
  setDetailSort(mode: SongSortMode, ascending: boolean): void {
    const index: number = this.state.viewMode;
    const nextModes: number[] = this.state.detailSortModes.slice();
    nextModes[index] = mode;
    this.state.detailSortModes = nextModes;
    const nextAscending: boolean[] = this.state.detailSortAscending.slice();
    nextAscending[index] = ascending;
    this.state.detailSortAscending = nextAscending;
    saveDetailSort(LibraryStorageService.getInstance(), index, mode, ascending);
    // 两个数组都更新完再刷新，避免依赖中间状态。
    this.host.syncSources();
    this.host.invalidateLists();
    this.host.syncVisibleItemStates();
  }

  private applyPlaylistSort(mode: number, ascending: boolean): void {
    this.state.playlistSortMode = mode;
    this.state.playlistSortAscending = ascending;
    savePlaylistSortMode(LibraryStorageService.getInstance(), mode);
    savePlaylistSortAscending(LibraryStorageService.getInstance(), ascending);
    this.playlistsSource.setItems(this.host.visiblePlaylists());
    this.host.syncVisibleItemStates();
  }

  togglePlaylistSortDirection(): void {
    this.applyPlaylistSort(this.state.playlistSortMode, !this.state.playlistSortAscending);
  }

  selectPlaylistSort(mode: number, ascending: boolean): void {
    this.applyPlaylistSort(mode, ascending);
    this.sheet.close();
  }

  toggleSortDirection(): void {
    const ascending: boolean = !this.sortSheetAscending();
    if (isDetailViewIn(this.state, this.state.viewMode)) {
      this.setDetailSort(sortModeFromNumber(this.sortSheetMode()), ascending);
      return;
    }
    const mode: SongSortMode = this.state.viewMode === LibraryView.NAS
      ? nasSortMode(this.vm.sortMode)
      : this.vm.sortMode;
    this.vm.sortSongs(mode, ascending);
  }
}
