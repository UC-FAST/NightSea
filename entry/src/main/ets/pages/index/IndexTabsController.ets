import { BusinessError } from '@kit.BasicServicesKit';
import { noteFailure } from '../../common/SafeTask';
import { TimerBag } from '../../common/TimerBag';
import { ArrayDataSource } from '../../common/ArrayDataSource';
import { TAB_ANIMATION_DURATION_MS, TAB_REORDER_GUARD_MS, TAB_RESTORE_DELAY_MS } from '../../common/Timing';
import { DEFAULT_TAB_ORDER, LibraryView, SongGroup } from '../../common/library/LibraryTypes';
import { Playlist } from '../../model/Playlist';
import { CacheService } from '../../service/CacheService';
import { PlayerViewModel } from '../../viewmodel/PlayerViewModel';
import { LibrarySelection } from '../../viewmodel/LibrarySelection';
import { LibraryViewState } from '../../viewmodel/LibraryViewState';
import { SheetSession } from './sheets/SheetSession';
import { IndexDetailPresenter } from './IndexDetailPresenter';
import { IndexDataSourceSync } from './IndexDataSourceSync';
import { NasLibraryAdapter } from './NasLibraryAdapter';
import { IndexSearchSortController } from './IndexSearchSortController';
import { IndexScrollController } from './IndexScrollController';
import {
  mergeHiddenTabOrder, modeAtTabIndex, normalizeVisibleTabOrder, tabIndexForMode, visibleTabOrder
} from './LibraryTabs';
import { loadTabOrder, saveTabOrder } from './LibraryTabStorage';
import { firstNonNasMode, isGroupDetailIn, isPlaylistDetailIn, sameTabOrder } from './IndexViewQueries';

/** 切换分类标签时暂停后台封面恢复的时长，避开标签跟手动画。*/
const TAB_SWITCH_COVER_PAUSE_MS: number = 350;

export interface IndexTabsHost {
  /** Index 的 @Local initialTabsIndex。 */
  setInitialTabsIndex: (index: number) => void;
  /** Index 的 @Local tabAnimationDuration。 */
  setTabAnimationDuration: (duration: number) => void;
  syncSources: () => void;
  syncVisibleItemStates: () => void;
  ensureGroupDetailValid: () => void;
  clearNasDetailKey: () => void;
  openNasConnection: (group: SongGroup) => void;
  resetNasMetadata: () => void;
  ensureNasMetadataForRange: (first: number, last: number) => void;
}

/** 分类 Tabs 依赖的不变实例：Tabs 控制器、标签栏滚动器与歌单根列表数据源。 */
export class IndexTabsTargets {
  tabsController: TabsController;
  viewTabsScroller: ListScroller;
  playlistsSource: ArrayDataSource<Playlist>;

  constructor(tabsController: TabsController, viewTabsScroller: ListScroller,
    playlistsSource: ArrayDataSource<Playlist>) {
    this.tabsController = tabsController;
    this.viewTabsScroller = viewTabsScroller;
    this.playlistsSource = playlistsSource;
  }
}

/** Index 的分类标签：顺序持久化/拖动重排、NAS 标签显隐与自动进入、标签切换。 */
export class IndexTabsController {
  /** 标签拖动重排后短暂忽略 Tabs 位置事件，避免 ForEach 重排的过渡位置改写 viewMode。*/
  private tabReorderGuard: boolean = false;
  /** 切标签期间暂停后台封面恢复的定时器；重复切换需重置，销毁时清理并恢复。 */
  private coverPauseTimer: number = -1;
  /** 完整标签顺序：NAS 隐藏时仍保留其原位置。 */
  private fullTabOrder: number[] = DEFAULT_TAB_ORDER.slice();
  /** 进入 NAS 前所在的非 NAS 标签，连接归零时返回。 */
  private lastNonNasMode: number = LibraryView.SONGS;
  /** 批量删除连接期间抑制中间连接数触发的自动进入。 */
  private nasConnectionsChanging: boolean = false;
  private readonly vm: PlayerViewModel;
  private readonly state: LibraryViewState;
  private readonly selection: LibrarySelection;
  private readonly sheet: SheetSession;
  private readonly nasAdapter: NasLibraryAdapter;
  private readonly detailPresenter: IndexDetailPresenter;
  private readonly dataSourceSync: IndexDataSourceSync;
  private readonly search: IndexSearchSortController;
  private readonly scroll: IndexScrollController;
  private readonly targets: IndexTabsTargets;
  private readonly delayedUiTasks: TimerBag;
  private readonly host: IndexTabsHost;

  constructor(vm: PlayerViewModel, state: LibraryViewState, selection: LibrarySelection, sheet: SheetSession,
    nasAdapter: NasLibraryAdapter, detailPresenter: IndexDetailPresenter, dataSourceSync: IndexDataSourceSync,
    search: IndexSearchSortController, scroll: IndexScrollController, targets: IndexTabsTargets,
    delayedUiTasks: TimerBag, host: IndexTabsHost) {
    this.vm = vm;
    this.state = state;
    this.selection = selection;
    this.sheet = sheet;
    this.nasAdapter = nasAdapter;
    this.detailPresenter = detailPresenter;
    this.dataSourceSync = dataSourceSync;
    this.search = search;
    this.scroll = scroll;
    this.targets = targets;
    this.delayedUiTasks = delayedUiTasks;
    this.host = host;
  }

  /** 启动时恢复标签顺序并定位到第一个可见标签。 */
  restore(): void {
    this.fullTabOrder = loadTabOrder(CacheService.getInstance());
    this.applyNasTabVisibility();
    this.state.viewMode = this.state.tabOrder.length > 0 ? this.state.tabOrder[0] : LibraryView.SONGS;
    this.host.setInitialTabsIndex(0);
    this.lastNonNasMode = firstNonNasMode(this.state.tabOrder);
  }

  dispose(): void {
    this.tabReorderGuard = false;
    if (this.coverPauseTimer >= 0) {
      clearTimeout(this.coverPauseTimer);
      this.coverPauseTimer = -1;
      this.vm.covers.setCoverRestorePaused(false);
    }
    this.host.setTabAnimationDuration(TAB_ANIMATION_DURATION_MS);
  }

  private pauseCoverRestoreBriefly(): void {
    this.vm.covers.setCoverRestorePaused(true);
    if (this.coverPauseTimer >= 0) {
      clearTimeout(this.coverPauseTimer);
    }
    this.coverPauseTimer = setTimeout(() => {
      this.coverPauseTimer = -1;
      this.vm.covers.setCoverRestorePaused(false);
    }, TAB_SWITCH_COVER_PAUSE_MS);
  }

  setNasConnectionsChanging(changing: boolean): void {
    this.nasConnectionsChanging = changing;
  }

  hasNasConnections(): boolean {
    return this.vm.nasImporter.connections.length > 0;
  }

  private hasSoleNasConnection(): boolean {
    return this.vm.nasImporter.connections.length === 1;
  }

  private applyNasTabVisibility(): void {
    const next: number[] = visibleTabOrder(this.fullTabOrder, this.hasNasConnections());
    if (!sameTabOrder(next, this.state.tabOrder)) {
      this.state.tabOrder = next;
    }
  }

  refreshNasTabsAfterConnectionsChanged(): void {
    if (this.nasConnectionsChanging) {
      return;
    }
    this.applyNasTabVisibility();
    this.handleNasTabsVisibilityChanged();
  }

  private syncTabsIndexForCurrentMode(): void {
    const position: number = this.state.tabOrder.indexOf(this.state.viewMode);
    if (position < 0) {
      return;
    }
    this.host.setInitialTabsIndex(position);
    this.delayedUiTasks.schedule(() => {
      try {
        this.targets.tabsController.changeIndex(position);
        if (!this.selection.manageMode) {
          this.targets.viewTabsScroller.scrollToIndex(position, true, ScrollAlign.AUTO);
        }
      } catch (err) { // silent-ok: 标签顺序变化时控制器可能尚未完成重排
      }
    }, 0);
  }

  private leaveNasForHiddenTabs(): void {
    this.selection.exit();
    this.vm.nasImporter.closeBrowse();
    this.host.clearNasDetailKey();
    this.search.clearSearchText();
    this.state.showSearchBar = false;
    this.host.resetNasMetadata();
    this.host.syncSources();
    this.host.syncVisibleItemStates();
    let target: number = this.lastNonNasMode;
    if (this.state.tabOrder.indexOf(target) < 0) {
      target = this.state.tabOrder.length > 0 ? this.state.tabOrder[0] : LibraryView.SONGS;
    }
    if (target !== this.state.viewMode) {
      this.switchLibraryTab(target);
    }
  }

  private handleNasTabsVisibilityChanged(): void {
    const nasVisible: boolean = this.state.tabOrder.indexOf(LibraryView.NAS) >= 0;
    if (!nasVisible && this.state.viewMode === LibraryView.NAS) {
      this.leaveNasForHiddenTabs();
      // leaveNasForHiddenTabs 只切换 viewMode；同步 Tabs 的 index，避免标签数量减少后
      // Tabs 按旧下标越界回落到第一个标签。
      this.syncTabsIndexForCurrentMode();
      return;
    }
    this.syncTabsIndexForCurrentMode();
    if (nasVisible && this.state.viewMode === LibraryView.NAS) {
      this.delayedUiTasks.schedule(() => {
        this.maybeEnterSoleNasConnection();
      }, 0);
    }
  }

  maybeEnterSoleNasConnection(): void {
    if (this.state.viewMode !== LibraryView.NAS || !this.hasSoleNasConnection() ||
      this.selection.manageMode || isGroupDetailIn(this.state, LibraryView.NAS)) {
      return;
    }
    const groups: SongGroup[] = this.nasAdapter.connectionGroups(
      this.vm.nasImporter.connections, '', this.state.groupSortAscending[LibraryView.NAS]);
    if (groups.length === 1) {
      this.host.openNasConnection(groups[0]);
    }
  }

  isSoleNasDetail(): boolean {
    return this.state.viewMode === LibraryView.NAS && this.hasSoleNasConnection() &&
      isGroupDetailIn(this.state, LibraryView.NAS);
  }

  isSoleNasConnectionRoot(): boolean {
    return this.isSoleNasDetail() && this.vm.nasImporter.currentPath === '/';
  }

  /** 标签拖动结束后提交顺序，并保持当前分类页不变。*/
  reorderLibraryTabs(order: number[]): void {
    const currentVisible: number[] = this.state.tabOrder;
    const nextVisible: number[] = normalizeVisibleTabOrder(order, currentVisible);
    const nextFull: number[] = this.hasNasConnections()
      ? nextVisible.slice()
      : mergeHiddenTabOrder(this.fullTabOrder, nextVisible, LibraryView.NAS);
    if (sameTabOrder(nextFull, this.fullTabOrder)) {
      return;
    }
    const oldPosition: number = this.state.tabOrder.indexOf(this.state.viewMode);
    const nextStateOrder: number[] = visibleTabOrder(nextFull, this.hasNasConnections());
    const position: number = nextStateOrder.indexOf(this.state.viewMode);
    const selectedMoved: boolean = oldPosition !== position;
    if (selectedMoved) {
      this.host.setTabAnimationDuration(0);
    }
    this.tabReorderGuard = true;
    this.fullTabOrder = nextFull;
    this.state.tabOrder = nextStateOrder;
    this.host.setInitialTabsIndex(position >= 0 ? position : 0);
    saveTabOrder(CacheService.getInstance(), this.fullTabOrder);
    // ForEach 重排时 Tabs 可能短暂按旧位置渲染，下一帧把当前分类页拉回正确位置。
    this.delayedUiTasks.schedule(() => {
      try {
        this.targets.tabsController.changeIndex(position);
        if (!this.selection.manageMode) {
          this.targets.viewTabsScroller.scrollToIndex(position, true, ScrollAlign.AUTO);
        }
        if (selectedMoved) {
          this.delayedUiTasks.schedule(() => {
            this.host.setTabAnimationDuration(TAB_ANIMATION_DURATION_MS);
          }, TAB_RESTORE_DELAY_MS);
        }
      } catch (err) {
        if (selectedMoved) {
          this.host.setTabAnimationDuration(TAB_ANIMATION_DURATION_MS);
        }
      }
    }, 0);
    this.delayedUiTasks.schedule(() => {
      this.tabReorderGuard = false;
    }, TAB_REORDER_GUARD_MS);
  }

  /** 点击顶部分类标签：先同步高亮，再驱动 Tabs 切换。*/
  switchLibraryTab(mode: number): void {
    if (this.tabReorderGuard || this.state.tabOrder.indexOf(mode) < 0) {
      return;
    }
    const position: number = tabIndexForMode(this.state.tabOrder, mode);
    if (position < 0 || position >= this.state.tabOrder.length) {
      return;
    }
    this.onLibraryTabChange(position);
    this.targets.tabsController.changeIndex(position);
  }

  /** Tabs 开始切换（含跟手滑动结束）时同步顶栏高亮与页面状态。*/
  onLibraryTabChange(index: number): void {
    this.dataSourceSync.cancelCoverRefresh();
    if (this.tabReorderGuard) {
      return;
    }
    if (index < 0 || index >= this.state.tabOrder.length) {
      return;
    }
    const mode: number = modeAtTabIndex(this.state.tabOrder, index);
    if (this.state.viewMode === mode) {
      return;
    }
    if (this.state.viewMode !== LibraryView.NAS) {
      this.lastNonNasMode = this.state.viewMode;
    }
    if (this.state.viewMode === LibraryView.NAS) {
      this.host.resetNasMetadata();
    }
    this.state.viewMode = mode;
    this.search.clearSearchText();
    if (mode === LibraryView.NAS) {
      this.search.applyNasEntrySortMode();
      this.vm.nasImporter.ensureOpen();
      this.host.ensureGroupDetailValid();
      this.host.syncSources();
      this.host.syncVisibleItemStates();
      this.host.ensureNasMetadataForRange(this.scroll.detailVisibleFirst[LibraryView.NAS],
        this.scroll.detailVisibleLast[LibraryView.NAS]);
      this.delayedUiTasks.schedule(() => {
        this.maybeEnterSoleNasConnection();
      }, 0);
    }
    this.sheet.close();
    if (mode === LibraryView.PLAYLISTS && !isPlaylistDetailIn(this.state, this.state.viewMode)) {
      // 离开歌单页期间可能有封面补齐：回到歌单根列表时刷新卡片摘要与可见项。
      this.targets.playlistsSource.setItemsIfChanged(this.detailPresenter.visiblePlaylists());
      this.targets.playlistsSource.notifyRange(this.scroll.rootVisibleFirst[LibraryView.PLAYLISTS],
        this.scroll.rootVisibleLast[LibraryView.PLAYLISTS]);
      this.vm.cloudLibrary.refreshPlaylistsNow().catch((err: BusinessError) => {
        noteFailure('Index', 'refreshPlaylistsNow', err);
      });
    }
    // 切标签期间暂停后台封面恢复，避免与列表重建封面解码抢主线程。
    this.pauseCoverRestoreBriefly();
    if (!this.selection.manageMode) {
      try {
        // AUTO：标签已完整可见时不滚动，被屏幕边缘裁切时只移动到刚好完整显示。
        this.targets.viewTabsScroller.scrollToIndex(index, true, ScrollAlign.AUTO);
      } catch (err) { // silent-ok: 标签已可见时无需滚动，失败可忽略
      }
    }
  }
}
