import { KeyboardAvoidMode, UIContext } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { showAppToast } from '../../common/Toast';
import { noteFailure } from '../../common/SafeTask';
import { showConfirmDialog } from '../../common/Dialog';
import { I18n } from '../../common/I18n';
import { Theme } from '../../common/Theme';
import { TimerBag } from '../../common/TimerBag';
import { ArrayDataSource } from '../../common/ArrayDataSource';
import { TOAST_NORMAL_MS, TOAST_SHORT_MS } from '../../common/Timing';
import { isLocalOnlyUploadable } from '../../common/CloudUploadEligibility';
import { LibraryView, SheetKind, SongGroup, SongSourceFilter } from '../../common/library/LibraryTypes';
import {
  GRID_ROW_GAP, HEADER_CONTROL_SIZE, INDEX_BAR_RESERVED_WIDTH, SONG_ROW_INDEX_GAP, TAB_BAR_TOP_MARGIN
} from '../../common/library/LibraryConstants';
import { hasCloudOnlySongs } from '../../common/library/LibraryData';
import { Song, SongSortMode } from '../../model/Song';
import { WebDavConnection } from '../../model/WebDavConnection';
import { FAVORITE_PLAYLIST_ID, Playlist } from '../../model/Playlist';
import { CloudAudioActionResult } from '../../model/CloudAudioActionResult';
import { CloudBadgeUiState } from '../../model/CloudBadgeUiState';
import { cloudSyncBadgeHasCloudData } from '../../model/CloudSyncBadgeState';
import { cloudSyncService } from '../../service/CloudSyncService';
import { WebDavImportPhase } from '../../service/webdav/WebDavImportController';
import {
  WebDavUploadController,
  WebDavUploadHost,
  WebDavUploadView
} from '../../service/webdav/WebDavUploadController';
import {
  canNasUploadBackToTargets,
  filterNasUploadableIdsByLookup,
  filterWebDavUploadConnections,
  isNasUploadableSong
} from '../../service/webdav/WebDavUploadRules';
import { AppUiState } from '../../viewmodel/AppUiState';
import { PlayerViewModel } from '../../viewmodel/PlayerViewModel';
import { LibrarySelection } from '../../viewmodel/LibrarySelection';
import { LibraryViewState } from '../../viewmodel/LibraryViewState';
import { nasUploadProgressState } from '../../viewmodel/NasUploadProgressState';
import { PlaylistPickerController, PlaylistPickerHost } from '../../viewmodel/controllers/PlaylistPickerController';
import { SettingsPageController, SettingsPanel } from '../settings/SettingsPageController';
import { SheetSession } from './sheets/SheetSession';
import { LibraryFloatingHeaderHost } from './components/LibraryFloatingHeaderView';
import { LibraryActionRowHost, LibraryPageViewHost } from './components/LibraryPageView';
import {
  LibraryRootViewHost, RootRenderState, RootRenderStateKind
} from './components/LibraryRootView';
import { IndexListHost, IndexListPresenter } from './IndexListPresenter';
import { IndexDetailHost, IndexDetailPresenter } from './IndexDetailPresenter';
import { DetailViewData } from './DetailViewData';
import { IndexDataSourceSync, IndexDataSourceSyncHost } from './IndexDataSourceSync';
import { IndexSheetPresenter, IndexSheetPresenterHost } from './IndexSheetPresenter';
import { GridMetrics, LibraryGridLayout } from './GridMetrics';
import { IndexTouchController } from './IndexTouchController';
import { SongActionController } from './SongActionController';
import { UploadActionController, UploadActionHost } from './UploadActionController';
import { SelectionActionController, SelectionActionHost } from './SelectionActionController';
import { NightSeaPlaylistSummary } from './PlaylistSummaryCache';
import { NasLibraryAdapter } from './NasLibraryAdapter';
import { IndexSearchSortController, IndexSearchSortHost } from './IndexSearchSortController';
import { IndexScrollController, IndexScrollHost, IndexScrollTargets } from './IndexScrollController';
import { IndexBrowseController, IndexBrowseHost } from './IndexBrowseController';
import { IndexTabsController, IndexTabsHost, IndexTabsTargets } from './IndexTabsController';
import { IndexManageController, IndexManageHost } from './IndexManageController';
import { IndexSheetRouter, IndexSheetRouterHost } from './IndexSheetRouter';
import {
  isDetailViewIn, isGroupDetailIn, isGroupListMode, isPlaylistDetailIn, libraryOverlayOpenIn,
  managesConnections, managesPlaylists
} from './IndexViewQueries';

/**
 * Index 自身仍持有的能力：UIContext、窗口/安全区 @Local 读数，以及只能由组件写入的 @Local。
 * 这是装配层访问页面组件的唯一入口。
 */
export interface IndexPageOps {
  getUIContext: () => UIContext;
  isWide: () => boolean;
  isLandscape: () => boolean;
  isCompactScreen: () => boolean;
  isCompactWide: () => boolean;
  getSafeTop: () => number;
  getSafeBottom: () => number;
  layoutWidthVp: () => number;
  layoutHeightVp: () => number;
  /** 键盘高度归零并恢复 OFFSET 避让。 */
  resetKeyboard: () => void;
  setInitialTabsIndex: (index: number) => void;
  setTabAnimationDuration: (duration: number) => void;
  bumpLocateFailure: () => void;
  toggleListLayout: () => void;
  exitApplication: () => void;
}

/** Index 依赖的状态对象：均为页面生命周期内不重新赋值的 @ObservedV2 实例。 */
export class IndexStateRefs {
  vm: PlayerViewModel;
  appState: AppUiState;
  state: LibraryViewState;
  selection: LibrarySelection;
  sheet: SheetSession;
  settingsController: SettingsPageController;

  constructor(vm: PlayerViewModel, appState: AppUiState, state: LibraryViewState, selection: LibrarySelection,
    sheet: SheetSession, settingsController: SettingsPageController) {
    this.vm = vm;
    this.appState = appState;
    this.state = state;
    this.selection = selection;
    this.sheet = sheet;
    this.settingsController = settingsController;
  }
}

/**
 * Index 的装配层：持有 LazyForEach 数据源、滚动器、presenter 与各流程控制器，
 * 并构建子组件所需的 Host。跨控制器回调均为惰性闭包，调用时才解析目标实例；
 * 构造期间禁止在 host 工厂内主动调用尚未赋值的控制器方法。
 */
export class IndexAssembly {
  /** 页面级延迟 UI 任务：aboutToDisappear 统一取消。 */
  readonly delayedUiTasks: TimerBag = new TimerBag();
  readonly songsSource: ArrayDataSource<Song> = new ArrayDataSource<Song>();
  /** 歌手/专辑/文件夹根列表数据源：按需构建，避免一次性渲染全部分组。*/
  readonly groupSources: ArrayDataSource<SongGroup>[] = [
    new ArrayDataSource<SongGroup>(), new ArrayDataSource<SongGroup>(), new ArrayDataSource<SongGroup>(),
    new ArrayDataSource<SongGroup>(), new ArrayDataSource<SongGroup>(), new ArrayDataSource<SongGroup>()
  ];
  readonly playlistsSource: ArrayDataSource<Playlist> = new ArrayDataSource<Playlist>();
  readonly detailSources: ArrayDataSource<Song>[] = [
    new ArrayDataSource<Song>(), new ArrayDataSource<Song>(), new ArrayDataSource<Song>(),
    new ArrayDataSource<Song>(), new ArrayDataSource<Song>(), new ArrayDataSource<Song>()
  ];
  /** 六个分类页各自持有独立滚动器，Tabs 跟手滑动时各页滚动位置互不影响。*/
  readonly pageScrollers: ListScroller[] = [
    new ListScroller(), new ListScroller(), new ListScroller(), new ListScroller(), new ListScroller(),
    new ListScroller()
  ];
  /** 二级页独立滚动器：避免打开详情时覆盖根列表的滚动位置。*/
  readonly detailScrollers: ListScroller[] = [
    new ListScroller(), new ListScroller(), new ListScroller(), new ListScroller(), new ListScroller(),
    new ListScroller()
  ];
  readonly libraryTabsController: TabsController = new TabsController();
  /** 顶部分类标签的横向滚动器：切换标签时自动把高亮标签完整滚入可视区。*/
  readonly viewTabsScroller: ListScroller = new ListScroller();
  readonly nasAdapter: NasLibraryAdapter = new NasLibraryAdapter();
  readonly gridMetrics: GridMetrics = new GridMetrics();
  readonly indexTouch: IndexTouchController = new IndexTouchController();
  readonly songActions: SongActionController = new SongActionController();
  readonly listPresenter: IndexListPresenter;
  readonly detailPresenter: IndexDetailPresenter;
  /** LazyForEach 数据源同步：setItems / notifyRange 的唯一入口。 */
  readonly dataSourceSync: IndexDataSourceSync;
  readonly picker: PlaylistPickerController;
  /** 底部弹层尺寸/关闭/返回手势策略。 */
  readonly sheetPresenter: IndexSheetPresenter;
  readonly search: IndexSearchSortController;
  readonly scroll: IndexScrollController;
  readonly browse: IndexBrowseController;
  readonly tabs: IndexTabsController;
  readonly manage: IndexManageController;
  readonly router: IndexSheetRouter;
  readonly selectionActions: SelectionActionController;
  readonly uploadActions: UploadActionController;
  /** 上传到 NAS 面板状态机：连接/目录浏览、进度与取消。 */
  readonly nasUpload: WebDavUploadController;
  readonly rootHost: LibraryRootViewHost;
  readonly headerHost: LibraryFloatingHeaderHost;
  readonly actionRowHost: LibraryActionRowHost;
  readonly pageHost: LibraryPageViewHost;
  private readonly vm: PlayerViewModel;
  private readonly appState: AppUiState;
  private readonly state: LibraryViewState;
  private readonly selection: LibrarySelection;
  private readonly sheet: SheetSession;
  private readonly settingsController: SettingsPageController;
  private readonly ops: IndexPageOps;
  private nasUploadOpenSeq: number = 0;
  private pendingNasUploadParent: SheetKind = SheetKind.NONE;
  private pendingUploadMenuSongId: string = '';
  private pendingUploadMenuCloudEnabled: boolean = false;
  private pendingUploadMenuNasEnabled: boolean = false;

  constructor(refs: IndexStateRefs, ops: IndexPageOps) {
    this.vm = refs.vm;
    this.appState = refs.appState;
    this.state = refs.state;
    this.selection = refs.selection;
    this.sheet = refs.sheet;
    this.settingsController = refs.settingsController;
    this.ops = ops;
    this.uploadActions = new UploadActionController(this.buildUploadActionHost());
    this.nasUpload = new WebDavUploadController(this.buildNasUploadHost());
    this.listPresenter = new IndexListPresenter(this.buildListHost());
    this.detailPresenter = new IndexDetailPresenter(this.buildDetailHost());
    this.dataSourceSync = new IndexDataSourceSync(this.buildDataSourceSyncHost());
    this.picker = new PlaylistPickerController(this.buildPickerHost(), this.vm.playlistManager, this.selection);
    this.sheetPresenter = new IndexSheetPresenter(this.buildSheetPresenterHost());
    this.search = new IndexSearchSortController(this.vm, this.state, this.sheet, this.playlistsSource,
      this.delayedUiTasks, this.buildSearchHost());
    this.scroll = new IndexScrollController(this.vm, this.state, this.selection, this.listPresenter,
      this.detailPresenter, this.indexTouch,
      new IndexScrollTargets(this.songsSource, this.detailSources, this.pageScrollers, this.detailScrollers,
        this.groupSources, this.playlistsSource),
      this.delayedUiTasks, this.buildScrollHost());
    this.browse = new IndexBrowseController(this.vm, this.state, this.selection, this.picker, this.nasAdapter,
      this.listPresenter, this.detailPresenter, this.detailSources, this.search, this.scroll,
      this.buildBrowseHost());
    this.tabs = new IndexTabsController(this.vm, this.state, this.selection, this.sheet, this.nasAdapter,
      this.detailPresenter, this.dataSourceSync, this.search, this.scroll,
      new IndexTabsTargets(this.libraryTabsController, this.viewTabsScroller, this.playlistsSource),
      this.delayedUiTasks, this.buildTabsHost());
    this.manage = new IndexManageController(this.vm, this.state, this.selection, this.nasAdapter, this.scroll,
      this.tabs, this.delayedUiTasks, this.buildManageHost());
    this.router = new IndexSheetRouter(this.vm, this.sheet, this.selection, this.picker, this.settingsController,
      this.songActions, this.sheetPresenter, this.delayedUiTasks, this.buildRouterHost());
    this.selectionActions = new SelectionActionController(this.buildSelectionActionHost());
    this.rootHost = this.buildRootHost();
    this.headerHost = this.buildHeaderHost();
    this.actionRowHost = this.buildActionRowHost();
    this.pageHost = this.buildPageHost();
  }

  // ---------------- 共享入口 ----------------

  toast(message: string, duration: number): void {
    showAppToast(this.ops.getUIContext(), message, duration);
  }

  /** 把 @Trace 数据的即时派生结果同步进 LazyForEach 数据源；内容未变化时跳过。 */
  syncSources(): void {
    this.dataSourceSync.syncSources();
    if (this.state.viewMode === LibraryView.NAS) {
      this.browse.rebuildNasDetailIndex();
    }
  }

  syncVisibleItemStates(): void {
    this.dataSourceSync.syncVisibleItemStates();
  }

  /** 列表输入变化：派生即时重算，只需让可见项重新取状态。*/
  invalidateBlockedListCaches(): void {
    this.dataSourceSync.invalidate();
  }

  refreshBlockedSources(): void {
    this.invalidateBlockedListCaches();
    this.syncSources();
    this.syncVisibleItemStates();
  }

  /** aboutToAppear 时绑定歌曲操作、字母索引与网格尺寸的 Host。 */
  bindHosts(): void {
    this.bindSongActions();
    this.indexTouch.bind({
      getActiveLetter: (mode: number): string => this.state.pageActiveLetters[mode],
      setActiveLetter: (mode: number, letter: string): void => {
        this.scroll.setActiveLetter(mode, letter);
      },
      applyJump: (mode: number, letter: string, detail: boolean): void => {
        this.scroll.applyIndexJump(mode, letter, detail);
      }
    });
  }

  bindGridMetrics(): void {
    this.gridMetrics.bind({
      contentWidthVp: (): number => this.ops.layoutWidthVp(),
      isWide: (): boolean => this.ops.isWide()
    });
  }

  // ---------------- 当前歌曲（build 内读取即建立依赖） ----------------

  hasCurrent(): boolean {
    return this.vm.currentSong() !== undefined;
  }

  currentSongId(): string {
    const song: Song | undefined = this.vm.currentSong();
    return song !== undefined ? song.id : '';
  }

  private isCurrentSong(song: Song): boolean {
    const current: Song | undefined = this.vm.currentSong();
    return current !== undefined && current.id === song.id;
  }

  /** 无真实当前歌曲时，默认展示当前排序下的第一首可见歌曲。*/
  private defaultDisplaySong(): Song | undefined {
    const current: Song | undefined = this.vm.currentSong();
    if (current !== undefined) {
      return current;
    }
    const visible: Song[] = this.vm.visibleSongs();
    return visible.length > 0 ? visible[0] : undefined;
  }

  backgroundSongId(): string {
    const song: Song | undefined = this.defaultDisplaySong();
    return song !== undefined ? song.id : '';
  }

  private isDefaultHighlightSong(song: Song): boolean {
    if (this.hasCurrent()) {
      return false;
    }
    const display: Song | undefined = this.defaultDisplaySong();
    return display !== undefined && display.id === song.id;
  }

  /** 上传云端入口仅在已登录且云同步开关开启时可用。 */
  cloudUploadAvailable(): boolean {
    return this.vm.cloudSourceFilterAvailable && this.appState.cloudSyncEnabled;
  }

  /** 上传到 NAS 入口在存在可写 NAS（WebDAV）连接时可用；DLNA 只读。 */
  nasUploadAvailable(): boolean {
    return filterWebDavUploadConnections(this.vm.nasImporter.connections).length > 0;
  }

  /** 点击处于 NAS 上传中的歌曲时弹出取消确认；返回 true 表示已消费本次点击。 */
  private confirmCancelNasUpload(song: Song): boolean {
    if (!nasUploadProgressState.isSongUploadActive(song.id)) {
      return false;
    }
    showConfirmDialog(this.ops.getUIContext(), {
      title: I18n.t('nas_upload_cancel'),
      message: I18n.t('nas_upload_cancel_message'),
      confirmLabel: I18n.t('nas_upload_cancel'),
      cancelLabel: I18n.t('nas_upload_continue'),
      onConfirm: () => {
        this.nasUpload.cancelUpload();
      }
    });
    return true;
  }

  nasConnectionCount(): number {
    return this.vm.nasImporter.connections.length;
  }

  private showNasUploadSheet(songIds: string[], connectionId: string,
    parentOverride: SheetKind = SheetKind.NONE): void {
    if (this.nasUpload.isUploading()) {
      this.toast(I18n.t('nas_upload_busy'), TOAST_SHORT_MS);
      return;
    }
    const parent: SheetKind = parentOverride !== SheetKind.NONE ? parentOverride
      : (this.sheet.active === SheetKind.UPLOAD_OPTIONS &&
        this.sheet.uploadMenuSongId.length > 0 ? SheetKind.UPLOAD_OPTIONS : SheetKind.NONE);
    if (parent === SheetKind.UPLOAD_OPTIONS) {
      this.sheet.uploadMenuSongId = this.pendingUploadMenuSongId;
      this.sheet.uploadMenuCloudEnabled = this.pendingUploadMenuCloudEnabled;
      this.sheet.uploadMenuNasEnabled = this.pendingUploadMenuNasEnabled;
    }
    this.sheet.uploadSongIds = songIds;
    this.sheet.uploadTargetConnectionId = connectionId;
    this.router.requestShowSheet(SheetKind.NAS_UPLOAD, parent);
  }

  private openNasUpload(songIds: string[], connectionId: string = ''): void {
    if (this.nasUpload.isUploading()) {
      this.toast(I18n.t('nas_upload_busy'), TOAST_SHORT_MS);
      return;
    }
    const valid: string[] = filterNasUploadableIdsByLookup(songIds,
      (id: string): Song | undefined => this.vm.songById(id));
    if (valid.length === 0) {
      this.toast(I18n.t('nas_upload_no_local'), TOAST_SHORT_MS);
      return;
    }
    const parent: SheetKind = this.sheet.active === SheetKind.UPLOAD_OPTIONS &&
      this.sheet.uploadMenuSongId.length > 0 ? SheetKind.UPLOAD_OPTIONS : SheetKind.NONE;
    this.pendingNasUploadParent = parent;
    if (parent === SheetKind.UPLOAD_OPTIONS) {
      this.pendingUploadMenuSongId = this.sheet.uploadMenuSongId;
      this.pendingUploadMenuCloudEnabled = this.sheet.uploadMenuCloudEnabled;
      this.pendingUploadMenuNasEnabled = this.sheet.uploadMenuNasEnabled;
    }
    const seq: number = ++this.nasUploadOpenSeq;
    if (connectionId.length === 0) {
      this.showNasUploadSheet(valid, connectionId, parent);
      return;
    }
    const songs: Song[] = [];
    for (let i = 0; i < valid.length; i++) {
      const song: Song | undefined = this.vm.songById(valid[i]);
      if (song !== undefined) {
        songs.push(song);
      }
    }
    if (songs.length === 0) {
      this.toast(I18n.t('nas_upload_no_local'), TOAST_SHORT_MS);
      return;
    }
    this.nasUpload.preflightTarget(songs, connectionId).then((ready: boolean): void => {
      if (seq !== this.nasUploadOpenSeq || this.nasUpload.isUploading()) {
        return;
      }
      if (ready) {
        this.showNasUploadSheet(valid, connectionId, parent);
      }
    }).catch((err: BusinessError) => {
      noteFailure('IndexAssembly', 'preflightNasUpload', err);
    });
  }

  private buildUploadActionHost(): UploadActionHost {
    return {
      getSong: (id: string): Song | undefined => this.vm.songById(id),
      getCloudBadge: (): CloudBadgeUiState => this.vm.cloudBadge,
      getSelectedIds: (): string[] => this.selection.selectedIds,
      exitSelection: (): void => {
        this.selection.exit();
      },
      closeActionSheet: (): void => {
        if (this.sheet.active === SheetKind.SONG_ACTIONS) {
          this.sheet.close();
        }
      },
      uploadSongsToCloud: (ids: string[]): Promise<CloudAudioActionResult> =>
        this.vm.cloudAudio.uploadSongsToCloud(ids),
      openNasUpload: (ids: string[], connectionId: string): void => {
        this.openNasUpload(ids, connectionId);
      },
      toast: (message: string, duration: number): void => {
        this.toast(message, duration);
      }
    };
  }

  private hostContext(): common.UIAbilityContext | undefined {
    return this.ops.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
  }

  private buildNasUploadHost(): WebDavUploadHost {
    const host: WebDavUploadHost = {
      getContext: (): common.UIAbilityContext | undefined => this.hostContext(),
      showToast: (message: string, durationMs?: number): void => {
        this.toast(message, durationMs !== undefined ? durationMs : TOAST_NORMAL_MS);
      },
      getSongs: (): Song[] => this.vm.songs,
      onUploadFinished: (connectionId: string, remotePath: string, succeeded: number,
        failed: number, cancelled: boolean): void => {
        if (cancelled) {
          this.toast(succeeded > 0
            ? I18n.t('nas_upload_cancelled_partial', succeeded)
            : I18n.t('nas_upload_cancelled'), TOAST_NORMAL_MS);
        } else if (failed > 0 && succeeded > 0) {
          this.toast(I18n.t('nas_upload_partial', succeeded, failed), TOAST_NORMAL_MS);
        } else if (failed > 0) {
          this.toast(I18n.t('nas_upload_failed'), TOAST_NORMAL_MS);
        } else if (succeeded > 0) {
          this.toast(I18n.t('nas_upload_done', succeeded), TOAST_NORMAL_MS);
        }
        if (this.sheet.active === SheetKind.NAS_UPLOAD) {
          this.sheet.close();
        }
        if (succeeded > 0) {
          this.browse.onNasUploadFinished(connectionId, remotePath);
        }
      },
      dismissUploadPanel: (): void => {
        if (this.sheet.active === SheetKind.NAS_UPLOAD ||
          this.sheet.active === SheetKind.UPLOAD_OPTIONS) {
          this.sheet.close();
        }
      },
      showUploadPanel: (songIds: Song[], connectionId: string): void => {
        const ids: string[] = [];
        for (let i = 0; i < songIds.length; i++) {
          ids.push(songIds[i].id);
        }
        this.showNasUploadSheet(ids, connectionId, this.pendingNasUploadParent);
      }
    };
    return host;
  }

  currentSongUploadable(): boolean {
    return this.cloudUploadAvailable() &&
      isLocalOnlyUploadable(this.vm.currentSong(), this.vm.cloudBadge);
  }

  /** 播放页/歌词页更多菜单：当前歌曲可上传到 NAS。 */
  currentSongNasUploadable(): boolean {
    const song: Song | undefined = this.vm.currentSong();
    return song !== undefined && isNasUploadableSong(song) && this.nasUploadAvailable();
  }

  // ---------------- 视图派生 ----------------

  private isDetailView(mode: number = this.state.viewMode): boolean {
    return isDetailViewIn(this.state, mode);
  }

  private isGroupDetail(mode: number = this.state.viewMode): boolean {
    return isGroupDetailIn(this.state, mode);
  }

  private isPlaylistDetail(mode: number = this.state.viewMode): boolean {
    return isPlaylistDetailIn(this.state, mode);
  }

  private currentUiKey(): string {
    const favorite: Playlist | undefined = this.vm.playlistManager.getPlaylist(FAVORITE_PLAYLIST_ID);
    const favoriteCount: number = favorite !== undefined ? favorite.songIds.length : 0;
    return `${this.state.viewMode}|${this.vm.currentIndex}|${this.currentSongId()}|${this.backgroundSongId()}|` +
      `${favoriteCount}|${this.vm.coverVersion}|${this.selection.manageMode}|` +
      `${this.selection.selectionRevision}`;
  }

  /** 是否存在因云同步关闭而被隐藏的 cloudOnly 歌曲。 */
  private hasHiddenCloudSongs(): boolean {
    return !this.vm.cloudSourceFilterAvailable && hasCloudOnlySongs(this.vm.songs);
  }

  /** 是否存在本地歌曲（与 cloudOnly 是否隐藏无关）。 */
  private hasLocalSongs(): boolean {
    const songs: Song[] = this.vm.songs;
    for (let i = 0; i < songs.length; i++) {
      if (!songs[i].cloudOnly) {
        return true;
      }
    }
    return false;
  }

  private actionRowPlayAllCount(): number {
    if (this.state.viewMode === LibraryView.NAS) {
      return this.isDetailView() ? this.browse.nasPlayableSongs().length : 0;
    }
    return this.isDetailView()
      ? this.detailPresenter.detailSongCountForUi(this.state.viewMode)
      : this.listPresenter.playAllCountForView();
  }

  /** 云同步不可用时，当前歌单是否含被隐藏的 cloudOnly 歌曲。 */
  private detailHasHiddenCloudSongs(mode: number): boolean {
    if (this.vm.cloudSourceFilterAvailable || !this.isPlaylistDetail(mode)) {
      return false;
    }
    // 建立 V2 依赖：歌单成员/曲库/选中歌单变化后空态即时重算。
    this.vm.playlistVersion;
    const playlist: Playlist | undefined = this.browse.currentPlaylist();
    if (playlist === undefined || playlist.songIds.length === 0) {
      return false;
    }
    const memberSet: Set<string> = new Set<string>(playlist.songIds);
    const songs: Song[] = this.vm.songs;
    for (let i = 0; i < songs.length; i++) {
      if (songs[i].cloudOnly && memberSet.has(songs[i].id)) {
        return true;
      }
    }
    return false;
  }

  /** 根列表一次判定空态/列表分支，避免 build 内多次扫描歌曲与歌单。 */
  rootRenderState(mode: number): RootRenderState {
    const renderState: RootRenderState = new RootRenderState();
    if (mode === LibraryView.NAS) {
      const groupsEmpty: boolean = this.nasAdapter.connectionGroups(
        this.vm.nasImporter.connections, this.state.appliedSearchText,
        this.state.groupSortAscending[LibraryView.NAS]).length === 0;
      if (groupsEmpty) {
        renderState.kind = this.search.isSearching()
          ? RootRenderStateKind.NAS_SEARCH_EMPTY : RootRenderStateKind.NAS_EMPTY_CONNECTIONS;
      } else {
        renderState.kind = RootRenderStateKind.NAS_LIST;
      }
      return renderState;
    }
    if (mode === LibraryView.PLAYLISTS) {
      if (this.vm.playlists.length === 0) {
        renderState.kind = RootRenderStateKind.PLAYLISTS_EMPTY;
      } else if (this.detailPresenter.visiblePlaylistsEmptyForUi()) {
        renderState.kind = RootRenderStateKind.PLAYLISTS_SEARCH_EMPTY;
      } else {
        renderState.kind = RootRenderStateKind.PLAYLISTS_LIST;
      }
      return renderState;
    }
    if (this.vm.songs.length === 0) {
      renderState.kind = RootRenderStateKind.SONGS_LIBRARY_EMPTY;
      return renderState;
    }
    if (!this.vm.cloudSourceFilterAvailable && this.hasHiddenCloudSongs() && !this.hasLocalSongs() &&
      !this.search.isSearching()) {
      renderState.kind = RootRenderStateKind.SONGS_CLOUD_HIDDEN_EMPTY;
      return renderState;
    }
    renderState.sourceFilter = this.state.sourceFilter;
    if (this.listPresenter.filteredSongs(mode).length === 0) {
      if (this.search.isSearching()) {
        renderState.kind = RootRenderStateKind.SONGS_FILTERED_EMPTY_SEARCH;
      } else if (this.vm.cloudSourceFilterAvailable && this.state.sourceFilter !== SongSourceFilter.ALL &&
        this.vm.visibleSongs().length > 0) {
        renderState.kind = RootRenderStateKind.SONGS_FILTERED_EMPTY_SOURCE;
      } else {
        renderState.kind = RootRenderStateKind.SONGS_FILTERED_EMPTY_BLOCKED;
      }
    } else {
      renderState.kind = RootRenderStateKind.SONGS_LIST;
    }
    return renderState;
  }

  private playlistSummary(playlist: Playlist): NightSeaPlaylistSummary {
    return this.detailPresenter.playlistSummary(playlist);
  }

  /** 二级页一次渲染的派生快照：计数/来源/隐藏云歌/字母/布局一次算齐。 */
  detailViewData(mode: number): DetailViewData {
    const data: DetailViewData = new DetailViewData();
    const snapshot = this.detailPresenter.detailSnapshot(mode);
    data.songCount = snapshot.songCount;
    data.hasSongsNoSource = snapshot.hasSongsNoSource;
    data.hasHiddenCloudSongs = this.detailHasHiddenCloudSongs(mode);
    data.letters = snapshot.letters;
    const hasIndex: boolean = data.letters.length > 0;
    data.paddingRight = hasIndex ? INDEX_BAR_RESERVED_WIDTH : Theme.PAGE_PADDING;
    const columns: number = this.state.listRowsLayout
      ? this.gridMetrics.collectionColumns(hasIndex) : this.gridMetrics.detailColumns(hasIndex);
    data.columnsTemplate = this.gridMetrics.templateFor(columns);
    data.coverSize = this.gridMetrics.detailCardWidth(hasIndex);
    data.rowsGap = this.state.listRowsLayout ? 0 : GRID_ROW_GAP;
    data.contentEndOffset = this.libraryListEndOffset();
    return data;
  }

  private pageTitle(): string {
    if (this.selection.manageMode) {
      return I18n.t('selected_items', this.selection.selectedIds.length);
    }
    if (this.tabs.isSoleNasConnectionRoot()) {
      return I18n.t('tab_nas');
    }
    if (this.isPlaylistDetail()) {
      const playlist: Playlist | undefined = this.browse.currentPlaylist();
      return playlist !== undefined ? I18n.displayPlaylistName(playlist) : I18n.t('playlist');
    }
    if (this.isGroupDetail()) {
      const group: SongGroup | undefined = this.browse.currentGroup();
      return group !== undefined ? group.title : I18n.t('home_title');
    }
    return I18n.t('home_title');
  }

  private groupKeyOf(group: SongGroup, mode: number = this.state.viewMode): string {
    const first: string = group.songs.length > 0 ? group.songs[0].id : '';
    const last: string = group.songs.length > 0 ? group.songs[group.songs.length - 1].id : '';
    return `${mode}-${group.key}-${group.songs.length}-${first}-${last}-${group.title}-${group.subtitle}-` +
      `${group.showCount}-${group.countText}-${group.iconName}-${this.state.groupSortAscending[mode]}-` +
      `${this.vm.sortMode}-${this.vm.sortAscending}-${this.appState.languageVersion}`;
  }

  private hideCompactLibraryHeader(): boolean {
    return this.appState.foldableDevice && !this.appState.foldExpanded && this.ops.isCompactScreen() &&
      !this.isDetailView() && !this.state.showSearchBar;
  }

  private floatingHeaderHeight(): number {
    const titleHeight: number = this.hideCompactLibraryHeader() ? 0 : HEADER_CONTROL_SIZE;
    const tabsHeight: number = TAB_BAR_TOP_MARGIN + HEADER_CONTROL_SIZE;
    return this.ops.getSafeTop() + titleHeight + tabsHeight;
  }

  /** 根列表一次派生：字母、按索引显隐计算的索引侧留白、列模板与卡片尺寸都在此次调用中算出。 */
  rootGridLayout(mode: number): LibraryGridLayout {
    const layout: LibraryGridLayout = new LibraryGridLayout();
    layout.letters = this.scroll.indexLetters(mode);
    const hasIndex: boolean = layout.letters.length > 0;
    layout.paddingRight = hasIndex ? INDEX_BAR_RESERVED_WIDTH : Theme.PAGE_PADDING;
    layout.indexListGap = SONG_ROW_INDEX_GAP;
    if (mode === LibraryView.SONGS) {
      const columns: number = this.state.listRowsLayout
        ? this.gridMetrics.collectionColumns(hasIndex) : this.gridMetrics.gridColumns(hasIndex);
      layout.columnsTemplate = this.gridMetrics.templateFor(columns);
      layout.coverSize = this.gridMetrics.gridCardWidth(hasIndex);
    } else {
      const columns: number = this.state.listRowsLayout
        ? this.gridMetrics.collectionColumns(hasIndex) : this.gridMetrics.collectionColumnsCount(hasIndex);
      layout.columnsTemplate = this.gridMetrics.templateFor(columns);
      layout.coverSize = this.gridMetrics.collectionCardWidth(hasIndex);
    }
    return layout;
  }

  /** 曲库列表末尾留白：至少让出底部安全区，有迷你播放器/管理栏时沿用 104vp。 */
  private libraryListEndOffset(): number {
    const safeClearance: number = this.ops.getSafeBottom() + Theme.LIST_END_SAFE_GAP;
    if (this.selection.manageMode) {
      return Math.max(Theme.LIST_END_MANAGE, safeClearance);
    }
    return Math.max(this.hasCurrent() ? Theme.LIST_END_MINI : 0, safeClearance);
  }

  // ---------------- 控制器 Host ----------------

  private buildSearchHost(): IndexSearchSortHost {
    const host: IndexSearchSortHost = {
      getUIContext: (): UIContext => this.ops.getUIContext(),
      toast: (message: string, duration: number): void => {
        this.toast(message, duration);
      },
      syncSources: (): void => {
        this.syncSources();
      },
      syncVisibleItemStates: (): void => {
        this.syncVisibleItemStates();
      },
      invalidateLists: (): void => {
        this.dataSourceSync.invalidate();
      },
      visiblePlaylists: (): Playlist[] => this.detailPresenter.visiblePlaylists(),
      isDirectorySong: (song: Song): boolean => this.nasAdapter.isDirectorySong(song),
      requestShowSheet: (kind: SheetKind): void => {
        this.router.requestShowSheet(kind);
      }
    };
    return host;
  }

  private buildScrollHost(): IndexScrollHost {
    const host: IndexScrollHost = {
      toast: (message: string, duration: number): void => {
        this.toast(message, duration);
      },
      bumpLocateFailure: (): void => {
        this.ops.bumpLocateFailure();
      },
      isCompactScreen: (): boolean => this.ops.isCompactScreen(),
      openGroup: (group: SongGroup): void => {
        this.browse.openGroup(group);
      },
      openPlaylist: (playlistId: string): void => {
        this.browse.openPlaylist(playlistId);
      }
    };
    return host;
  }

  private buildBrowseHost(): IndexBrowseHost {
    const host: IndexBrowseHost = {
      getUIContext: (): UIContext => this.ops.getUIContext(),
      toast: (message: string, duration: number): void => {
        this.toast(message, duration);
      },
      syncSources: (): void => {
        this.syncSources();
      },
      syncVisibleItemStates: (): void => {
        this.syncVisibleItemStates();
      },
      isSoleNasConnectionRoot: (): boolean => this.tabs.isSoleNasConnectionRoot(),
      refreshNasTabsAfterConnectionsChanged: (): void => {
        this.tabs.refreshNasTabsAfterConnectionsChanged();
      },
      exitApplication: (): void => {
        this.ops.exitApplication();
      }
    };
    return host;
  }

  private buildTabsHost(): IndexTabsHost {
    const host: IndexTabsHost = {
      setInitialTabsIndex: (index: number): void => {
        this.ops.setInitialTabsIndex(index);
      },
      setTabAnimationDuration: (duration: number): void => {
        this.ops.setTabAnimationDuration(duration);
      },
      syncSources: (): void => {
        this.syncSources();
      },
      syncVisibleItemStates: (): void => {
        this.syncVisibleItemStates();
      },
      ensureGroupDetailValid: (): void => {
        this.browse.ensureGroupDetailValid();
      },
      clearNasDetailKey: (): void => {
        this.browse.clearNasDetailKey();
      },
      openNasConnection: (group: SongGroup): void => {
        this.browse.openNasConnection(group);
      },
      resetNasMetadata: (): void => {
        this.browse.resetNasMetadata();
      },
      ensureNasMetadataForRange: (first: number, last: number): void => {
        this.browse.ensureNasMetadataForRange(first, last);
      }
    };
    return host;
  }

  private buildManageHost(): IndexManageHost {
    const host: IndexManageHost = {
      getUIContext: (): UIContext => this.ops.getUIContext(),
      toast: (message: string, duration: number): void => {
        this.toast(message, duration);
      },
      syncSources: (): void => {
        this.syncSources();
      },
      syncVisibleItemStates: (): void => {
        this.syncVisibleItemStates();
      },
      ensureGroupDetailValid: (): void => {
        this.browse.ensureGroupDetailValid();
      },
      refreshBlockedSources: (): void => {
        this.refreshBlockedSources();
      }
    };
    return host;
  }

  private buildRouterHost(): IndexSheetRouterHost {
    const host: IndexSheetRouterHost = {
      syncSources: (): void => {
        this.syncSources();
      },
      syncVisibleItemStates: (): void => {
        this.syncVisibleItemStates();
      },
      ensureGroupDetailValid: (): void => {
        this.browse.ensureGroupDetailValid();
      },
      refreshBlockedSources: (): void => {
        this.refreshBlockedSources();
      },
      refreshNasTabsAfterConnectionsChanged: (): void => {
        this.tabs.refreshNasTabsAfterConnectionsChanged();
      },
      downloadNasSong: (song: Song): void => {
        this.manage.downloadNasSong(song);
      }
    };
    return host;
  }

  // ---------------- Presenter Host ----------------

  private buildDataSourceSyncHost(): IndexDataSourceSyncHost {
    const host: IndexDataSourceSyncHost = {
      getSongsSource: (): ArrayDataSource<Song> => this.songsSource,
      getGroupSources: (): ArrayDataSource<SongGroup>[] => this.groupSources,
      getPlaylistsSource: (): ArrayDataSource<Playlist> => this.playlistsSource,
      getDetailSources: (): ArrayDataSource<Song>[] => this.detailSources,
      getListPresenter: (): IndexListPresenter => this.listPresenter,
      getDetailPresenter: (): IndexDetailPresenter => this.detailPresenter,
      getState: (): LibraryViewState => this.state,
      isGroupListMode: (mode: number): boolean => isGroupListMode(mode),
      isGroupDetail: (mode: number): boolean => this.isGroupDetail(mode),
      isPlaylistDetail: (): boolean => this.isPlaylistDetail(),
      getUiKey: (): string => this.currentUiKey(),
      getSongsVisibleFirst: (): number => this.scroll.songsVisibleFirst,
      getSongsVisibleLast: (): number => this.scroll.songsVisibleLast,
      getRootVisibleFirst: (mode: number): number => this.scroll.rootVisibleFirst[mode],
      getRootVisibleLast: (mode: number): number => this.scroll.rootVisibleLast[mode],
      getDetailVisibleFirst: (mode: number): number => this.scroll.detailVisibleFirst[mode],
      getDetailVisibleLast: (mode: number): number => this.scroll.detailVisibleLast[mode]
    };
    return host;
  }

  private buildSheetPresenterHost(): IndexSheetPresenterHost {
    const host: IndexSheetPresenterHost = {
      getSheet: (): SheetSession => this.sheet,
      getPickerRenamingId: (): string => this.picker.renamingPlaylistId,
      setPickerRenamingId: (id: string): void => {
        this.picker.renamingPlaylistId = id;
      },
      getPickerCreateParent: (): SheetKind => this.picker.createParent,
      setPickerCreateParent: (kind: SheetKind): void => {
        this.picker.createParent = kind;
      },
      getPickerPendingAddSongs: (): boolean => this.picker.pendingAddSongs,
      setPickerPendingAddSongs: (value: boolean): void => {
        this.picker.pendingAddSongs = value;
      },
      getPickerCreateName: (): string => this.picker.createName,
      setPickerCreateName: (name: string): void => {
        this.picker.createName = name;
      },
      cancelCreateSheet: (): void => {
        this.picker.cancelCreateSheet();
      },
      isLandscape: (): boolean => this.ops.isLandscape(),
      isCompactScreen: (): boolean => this.ops.isCompactScreen(),
      isCompactWide: (): boolean => this.ops.isCompactWide(),
      getLayoutWidthVp: (): number => this.ops.layoutWidthVp(),
      getLayoutHeightVp: (): number => this.ops.layoutHeightVp(),
      getSafeTop: (): number => this.ops.getSafeTop(),
      resetKeyboard: (): void => {
        this.ops.resetKeyboard();
      },
      isSettingsPanelOpen: (): boolean => this.settingsController.isSubpanelOpen(),
      handleSettingsPanelBack: (): boolean => {
        if (this.settingsController.panel !== SettingsPanel.NAS) {
          return false;
        }
        return this.vm.webdavImporter.handleBack();
      },
      closeSettingsPanel: (): void => {
        this.settingsController.back();
      },
      resetSettingsPanel: (): void => {
        this.settingsController.reset();
      },
      handleWebDavImportBack: (): boolean => this.vm.webdavImporter.handleBack(),
      handleNasUploadBack: (): boolean => {
        if (this.sheet.parent === SheetKind.UPLOAD_OPTIONS &&
          canNasUploadBackToTargets(true, this.nasUpload.isUploading(),
            this.nasUpload.view === WebDavUploadView.BROWSE, this.nasUpload.currentPath)) {
          this.sheet.backToUploadTargets();
          return true;
        }
        return this.nasUpload.handleBack();
      }
    };
    return host;
  }

  private buildListHost(): IndexListHost {
    const host: IndexListHost = {
      getSongs: (): Song[] => this.vm.songs,
      getBlockedIds: (): string[] => this.vm.blockedIds,
      getVisiblePlaylists: (): Playlist[] => this.detailPresenter.visiblePlaylists(),
      getPlaylistSongs: (playlistId: string): Song[] => this.vm.playlistSongs(playlistId),
      getAppliedSearchText: (): string => this.state.appliedSearchText,
      getViewMode: (): number => this.state.viewMode,
      getSourceFilter: (): number => this.state.sourceFilter,
      isCloudSourceFilterAvailable: (): boolean => this.vm.cloudSourceFilterAvailable,
      getSortMode: (): SongSortMode => this.vm.sortMode,
      getSortAscending: (): boolean => this.vm.sortAscending,
      getGroupSortAscending: (mode: number): boolean => this.state.groupSortAscending[mode],
      getCoverVersion: (): number => this.vm.coverVersion,
      getNasGroups: (): SongGroup[] => this.nasAdapter.connectionGroups(
        this.vm.nasImporter.connections, this.state.appliedSearchText,
        this.state.groupSortAscending[LibraryView.NAS]),
      isDetailView: (mode: number): boolean => this.isDetailView(mode),
      isGroupDetail: (mode: number): boolean => this.isGroupDetail(mode)
    };
    return host;
  }

  private buildDetailHost(): IndexDetailHost {
    const host: IndexDetailHost = {
      getSelectedPlaylistId: (): string => this.state.selectedPlaylistId,
      getSelectedGroupKey: (mode: number): string => this.state.selectedGroupKeys[mode],
      getDetailSortMode: (mode: number): number => this.state.detailSortModes[mode],
      getDetailSortAscending: (mode: number): boolean => this.state.detailSortAscending[mode],
      getLibrarySortMode: (): SongSortMode => this.vm.sortMode,
      getLibrarySortAscending: (): boolean => this.vm.sortAscending,
      getAppliedSearchText: (): string => this.state.appliedSearchText,
      getPlaylists: (): Playlist[] => this.vm.playlists,
      getPlaylistSongs: (playlistId: string): Song[] => this.vm.playlistSongs(playlistId),
      getCurrentGroup: (mode: number): SongGroup | undefined => this.browse.currentGroup(mode),
      isPlaylistDetail: (mode: number): boolean => this.isPlaylistDetail(mode),
      getPlaylistSortMode: (): number => this.state.playlistSortMode,
      getPlaylistSortAscending: (): boolean => this.state.playlistSortAscending,
      getPlaylistVersion: (): number => this.vm.playlistVersion,
      getLibraryVersion: (): number => this.vm.libraryVersion,
      getBlockedIds: (): string[] => this.vm.blockedIds,
      getCoverVersion: (): number => this.vm.coverVersion,
      getLanguageVersion: (): number => this.appState.languageVersion,
      applySourceFilter: (songs: Song[]): Song[] => this.search.applySourceFilter(songs),
      sortSongList: (songs: Song[], mode: SongSortMode, ascending: boolean): Song[] =>
        this.search.sortSongListForUi(songs, mode, ascending)
    };
    return host;
  }

  private buildPickerHost(): PlaylistPickerHost {
    const host: PlaylistPickerHost = {
      getUIContext: (): UIContext => this.ops.getUIContext(),
      getActiveSheet: (): SheetKind => this.sheet.active,
      setActiveSheet: (kind: SheetKind): void => {
        if (kind === SheetKind.NONE) {
          this.sheet.close();
          return;
        }
        this.sheet.show(kind, this.sheet.parent);
      },
      requestSheetAction: (action: () => void): void => {
        this.sheet.requestOpen(action);
      },
      getSheetParent: (): SheetKind => this.sheet.parent,
      setSheetParent: (kind: SheetKind): void => {
        this.sheet.parent = kind;
      },
      getSelectedPlaylistId: (): string => this.state.selectedPlaylistId,
      currentPlaylist: (): Playlist | undefined => this.browse.currentPlaylist(),
      getCurrentQueueSongs: (): Song[] => this.vm.currentQueueSongs(),
      toast: (message: string, durationMs: number = TOAST_NORMAL_MS): void => {
        this.toast(message, durationMs);
      },
      clearSearch: (): void => {
        this.search.clearSearchText();
      },
      setShowSearchBar: (value: boolean): void => {
        this.state.showSearchBar = value;
      },
      exitManage: (): void => {
        this.manage.exitManage();
      },
      setKeyboardAvoidMode: (mode: KeyboardAvoidMode): void => {
        this.ops.getUIContext().setKeyboardAvoidMode(mode);
      },
      getLanguageVersion: (): number => this.appState.languageVersion,
      getLibraryVersion: (): number => this.vm.libraryVersion,
      getSortMode: (): number => this.vm.sortMode,
      getSortAscending: (): boolean => this.vm.sortAscending
    };
    return host;
  }

  private buildSelectionActionHost(): SelectionActionHost {
    const host: SelectionActionHost = {
      getSelectedIds: (): string[] => this.selection.selectedIds,
      containsAll: (ids: string[]): boolean => this.selection.containsAll(ids),
      replaceSelection: (ids: string[]): void => {
        this.selection.replace(ids);
      },
      exitSelection: (): void => {
        this.selection.exit();
      },
      likeSongs: (ids: string[]): number => this.vm.likeSongs(ids),
      isDetailView: (): boolean => this.isDetailView(),
      detailSongs: (): Song[] => this.detailPresenter.detailSongs(this.state.viewMode, true),
      filteredSongs: (): Song[] => this.listPresenter.filteredSongs(this.state.viewMode),
      isSelectableSong: (song: Song): boolean => this.state.viewMode !== LibraryView.NAS ||
        !this.nasAdapter.isDirectorySong(song),
      managePlaylists: (): boolean => managesPlaylists(this.state),
      manageConnections: (): boolean => managesConnections(this.state),
      nasConnectionIds: (): string[] => this.manage.nasConnectionIds(),
      visiblePlaylists: (): Playlist[] => this.detailPresenter.visiblePlaylists(),
      blockSongs: (ids: string[]): number => this.vm.blocklist.blockSongs(ids),
      refreshBlockedSources: (): void => {
        this.refreshBlockedSources();
      },
      ensureGroupDetailValid: (): void => {
        this.browse.ensureGroupDetailValid();
      },
      removeSongs: (ids: string[]): Promise<void> => this.vm.libraryOps.removeSongs(ids),
      canDeleteCloudRecords: (): boolean => cloudSyncService.isEnabled(),
      cloudSyncedSongCount: (ids: string[]): number => {
        let count: number = 0;
        for (let i = 0; i < ids.length; i++) {
          const song: Song | undefined = this.vm.songById(ids[i]);
          if (song !== undefined && cloudSyncBadgeHasCloudData(
            this.vm.cloudLibrary.cloudSyncBadgeState(song, this.vm.cloudBadge))) {
            count++;
          }
        }
        return count;
      },
      deleteConnections: (ids: string[]): Promise<void> => this.manage.deleteNasConnections(ids),
      deletePlaylist: (playlistId: string): void => {
        this.vm.playlistManager.deletePlaylist(playlistId);
      },
      getSelectedPlaylistId: (): string => this.state.selectedPlaylistId,
      setSelectedPlaylistId: (playlistId: string): void => {
        this.state.selectedPlaylistId = playlistId;
      },
      toast: (message: string, duration: number): void => {
        this.toast(message, duration);
      },
      getUIContext: (): UIContext => this.ops.getUIContext()
    };
    return host;
  }

  private bindSongActions(): void {
    this.songActions.bind({
      getSong: (): Song | undefined => this.sheet.actionSong,
      setSong: (song: Song): void => {
        this.sheet.actionSong = song;
      },
      requestSheetAction: (action: () => void): void => {
        this.sheet.requestOpen(action);
      },
      setActiveSheet: (sheet: SheetKind): void => {
        if (sheet === SheetKind.NONE) {
          this.sheet.close();
          return;
        }
        this.sheet.show(sheet, this.sheet.parent);
      },
      setSheetParent: (sheet: SheetKind): void => {
        this.sheet.parent = sheet;
      },
      setLyricsMenu: (open: boolean): void => {
        this.sheet.lyricsMenu = open;
      },
      getLyricsSourceLoading: (): string => this.sheet.lyricsSourceLoading,
      setLyricsSourceLoading: (source: string): void => {
        this.sheet.lyricsSourceLoading = source;
      },
      openPlaylistPicker: (song: Song): void => {
        this.picker.pickerSongIds = [song.id];
      },
      getSelectedPlaylistId: (): string => this.state.selectedPlaylistId,
      isPlaylistDetail: (): boolean => this.isPlaylistDetail(),
      getActionPlaylistId: (): string => this.sheet.actionPlaylistId,
      setActionPlaylistId: (playlistId: string): void => {
        this.sheet.actionPlaylistId = playlistId;
      },
      removeSongsFromPlaylist: (playlistId: string, songIds: string[]): number =>
        this.vm.playlistManager.removeSongsFromPlaylist(playlistId, songIds),
      setInfoSong: (song: Song): void => {
        this.sheet.infoSong = song;
      },
      downloadSong: (songId: string): Promise<boolean> =>
        this.vm.cloudAudio.ensureCloudSongDownloaded(songId),
      downloadOnlineSong: (song: Song): void => {
        this.manage.downloadNasSong(song);
      },
      playNext: (songId: string): void => {
        this.vm.playNextInQueue(songId);
      },
      isInQueue: (songId: string): boolean => this.vm.isInPlayQueue(songId),
      addToQueueEnd: (songId: string): boolean => this.vm.addToQueueEnd(songId),
      shareSong: (song: Song): void => {
        this.vm.shareSong(song);
      },
      saveSongAs: (song: Song): void => {
        this.vm.saveSongAs(song);
      },
      uploadSongCloud: (songId: string): Promise<void> =>
        this.uploadActions.uploadCloudForSong(songId),
      uploadSongNas: (songId: string, connectionId: string): void => {
        this.uploadActions.uploadNasForSong(songId, connectionId);
      },
      pickLocalLyrics: (songId: string): void => {
        this.vm.lyrics.pickLocalLyrics(songId);
      },
      searchLyricsFromSource: (songId: string, source: string): Promise<boolean> =>
        this.vm.lyrics.searchLyricsFromSource(songId, source),
      setLyricsOffset: (songId: string, offsetMs: number): boolean =>
        this.vm.lyrics.setLyricsOffset(songId, offsetMs),
      clearLyrics: (songId: string): void => {
        this.vm.lyrics.clearLyricsForSong(songId);
      },
      deleteSong: (songId: string): void => {
        this.selectionActions.confirmDelete([songId]);
      },
      toast: (message: string, duration: number): void => {
        this.toast(message, duration);
      },
      showBlockDialog: (song: Song): void => {
        this.manage.confirmBlockSong(song);
      }
    });
  }

  // ---------------- 子组件 Host ----------------

  private buildRootHost(): LibraryRootViewHost {
    const host: LibraryRootViewHost = {
      isLibraryEmpty: (): boolean => this.vm.songs.length === 0,
      isSearching: (): boolean => this.search.isSearching(),
      rootRenderState: (mode: number): RootRenderState => this.rootRenderState(mode),
      isPlaylistDetail: (): boolean => this.isPlaylistDetail(),
      gridLayout: (mode: number): LibraryGridLayout => this.rootGridLayout(mode),
      contentEndOffset: (): number => this.libraryListEndOffset(),
      layoutVersion: (mode: number): number => mode === LibraryView.SONGS && this.state.listRowsLayout ? 1 : 0,
      restoreIndex: (mode: number): number => mode === LibraryView.SONGS
        ? this.scroll.songsVisibleFirst : this.scroll.rootVisibleFirst[mode],
      selectedLetter: (mode: number): string => this.state.pageActiveLetters[mode],
      playlistSummary: (playlist: Playlist): NightSeaPlaylistSummary => this.playlistSummary(playlist),
      isCurrentSong: (song: Song): boolean => this.isCurrentSong(song),
      isHighlightedSong: (song: Song): boolean => this.isDefaultHighlightSong(song),
      groupKey: (group: SongGroup, mode: number): string => this.groupKeyOf(group, mode),
      onImport: (): void => {
        this.router.requestShowSheet(SheetKind.IMPORT);
      },
      onClearSearch: (): void => {
        this.search.clearSearchText();
      },
      onShowAllSource: (): void => {
        this.state.sourceFilter = SongSourceFilter.ALL;
      },
      onUnblockAll: (): void => {
        this.manage.confirmUnblockAll();
      },
      onNewPlaylist: (): void => {
        this.picker.openCreateSheet(false);
      },
      onAddConnection: (): void => {
        this.vm.webdavImporter.requestAddFormOnOpen();
        this.router.requestShowSheet(SheetKind.WEBDAV_IMPORT);
      },
      onPullRefresh: (): void => {
        this.browse.onPullRefresh();
      },
      onVisibleRange: (mode: number, first: number, last: number): void => {
        this.scroll.onRootVisibleRange(mode, first, last);
      },
      onPlaylistScrollIndex: (first: number, last: number): void => {
        this.scroll.onPlaylistScrollIndex(first, last);
      },
      onTapSong: (song: Song): void => {
        if (this.selection.manageMode) {
          this.selection.toggle(song.id);
          return;
        }
        if (this.confirmCancelNasUpload(song)) {
          return;
        }
        this.browse.playFromList(song);
      },
      onLongPressSong: (song: Song): void => {
        this.manage.enterManageFromSong(song);
      },
      onFavoriteSong: (song: Song): void => {
        this.vm.toggleFavorite(song.id);
      },
      onMoreSong: (song: Song): void => {
        this.songActions.open(song);
      },
      onTapGroup: (group: SongGroup): void => {
        this.browse.openGroup(group);
      },
      onLongPressGroup: (group: SongGroup): void => {
        this.manage.enterManageFromGroup(group);
      },
      onToggleGroup: (group: SongGroup): void => {
        if (managesConnections(this.state)) {
          this.selection.toggle(group.key);
        }
      },
      onIndexSelect: (mode: number, letter: string): void => {
        this.indexTouch.onSelect(mode, letter, false);
      },
      onIndexTouch: (event: TouchEvent): void => {
        this.indexTouch.onTouch(event);
      },
      onOpenPlaylist: (playlistId: string): void => {
        this.browse.openPlaylist(playlistId);
      },
      onEnterManage: (): void => {
        this.manage.enterManage();
      }
    };
    return host;
  }

  private buildHeaderHost(): LibraryFloatingHeaderHost {
    const host: LibraryFloatingHeaderHost = {
      pageTitle: (): string => this.pageTitle(),
      hideHeader: (): boolean => this.hideCompactLibraryHeader(),
      detailView: (): boolean => this.isDetailView(),
      showDetailBack: (): boolean => !this.tabs.isSoleNasConnectionRoot(),
      showSettingsInDetail: (): boolean => this.tabs.isSoleNasDetail(),
      playlistDetail: (): boolean => this.isPlaylistDetail(),
      groupDetail: (): boolean => this.isGroupDetail(),
      canRenamePlaylist: (): boolean => this.picker.canRenamePlaylist(),
      headerHeight: (): number => this.floatingHeaderHeight(),
      onToggleSearch: (): void => {
        this.search.toggleSearch();
      },
      onCloseSearch: (): void => {
        this.search.closeSearch();
      },
      onOpenImport: (): void => {
        this.router.requestShowSheet(SheetKind.IMPORT);
      },
      onToggleListLayout: (): void => {
        this.ops.toggleListLayout();
      },
      onOpenSettings: (): void => {
        this.router.openSettings();
      },
      onCloseDetailView: (): void => {
        this.browse.closeDetailView();
      },
      onExitManage: (): void => {
        this.manage.exitManage();
      },
      onSearchChange: (value: string): void => {
        this.search.onSearchInput(value);
      },
      onSelectTab: (mode: number): void => {
        this.tabs.switchLibraryTab(mode);
      },
      onReorderTabs: (order: number[]): void => {
        this.tabs.reorderLibraryTabs(order);
      },
      onToggleSelectAll: (): void => {
        this.selectionActions.toggleSelectAll();
      }
    };
    return host;
  }

  /** 一级/二级顶部操作行共用同一套数据；detail 状态在调用时读取，避免缓存过期。 */
  private buildActionRowHost(): LibraryActionRowHost {
    const host: LibraryActionRowHost = {
      playAllCount: (): number => this.actionRowPlayAllCount(),
      playAllTitleOnly: (): boolean => this.state.viewMode === LibraryView.NAS && !this.isDetailView(),
      showPlayAll: (): boolean => true,
      showSource: (): boolean => this.state.viewMode === LibraryView.NAS
        ? false
        : (this.isDetailView()
          ? this.vm.cloudSourceFilterAvailable
          : (this.state.viewMode === LibraryView.SONGS && this.vm.cloudSourceFilterAvailable)),
      showManage: (): boolean => this.isDetailView()
        ? true
        : (this.state.viewMode === LibraryView.SONGS || this.state.viewMode === LibraryView.PLAYLISTS ||
          (managesConnections(this.state) && this.vm.nasImporter.connections.length > 0)),
      sortIconName: (): string => this.isDetailView() ? 'sort' : this.search.headerSortIconName(),
      sortAscending: (): boolean => this.search.headerSortAscending(),
      sourceFilter: (): number => this.state.sourceFilter,
      allSelected: (): boolean => this.selectionActions.allSelected(),
      onToggleSelectAll: (): void => {
        this.selectionActions.toggleSelectAll();
      },
      onSource: (): void => {
        this.search.cycleSourceFilter();
      },
      onPlayAll: (): void => {
        if (this.state.viewMode === LibraryView.NAS && !this.isDetailView()) {
          return;
        }
        if (this.isDetailView()) {
          this.browse.playDetailAll();
        } else {
          this.browse.playAllFromCurrentDisplay();
        }
      },
      onSort: (): void => {
        if (this.selection.manageMode) {
          // 排序会改变列表顺序，退出管理时不再恢复进入前的旧滚动位置。
          this.manage.forgetManageScroll();
        }
        if (this.isDetailView()) {
          this.router.requestShowSheet(SheetKind.SORT);
        } else {
          this.search.rootSortAction();
        }
      },
      onManage: (): void => {
        if (this.selection.manageMode) {
          this.manage.exitManage();
        } else {
          this.manage.enterManage();
        }
      }
    };
    return host;
  }

  private buildPageHost(): LibraryPageViewHost {
    const host: LibraryPageViewHost = {
      isSearching: (): boolean => this.search.isSearching(),
      isPlaylistDetail: (): boolean => this.isPlaylistDetail(),
      managePlaylists: (): boolean => managesPlaylists(this.state),
      manageConnections: (): boolean => managesConnections(this.state),
      libraryOverlayOpen: (mode: number): boolean => libraryOverlayOpenIn(this.state, mode),
      detailRestoreIndex: (mode: number): number => this.scroll.detailVisibleFirst[mode],
      detailViewData: (mode: number): DetailViewData => this.detailViewData(mode),
      detailCloudSourceAvailable: (mode: number): boolean => this.state.viewMode === LibraryView.NAS
        ? true : this.vm.cloudSourceFilterAvailable,
      detailSourceFilter: (mode: number): number => this.state.viewMode === LibraryView.NAS
        ? 0 : this.state.sourceFilter,
      detailLoading: (mode: number): boolean => this.state.viewMode === LibraryView.NAS &&
        !this.state.listRefreshing &&
        (this.vm.nasImporter.phase === WebDavImportPhase.CONNECTING ||
          this.vm.nasImporter.phase === WebDavImportPhase.LISTING),
      detailEmptyTitle: (mode: number): string => this.state.viewMode === LibraryView.NAS
        ? I18n.t('webdav_empty_folder') : '',
      detailRowActions: (mode: number): boolean => true,
      detailLeadingIcon: (song: Song): string => this.state.viewMode === LibraryView.NAS
        ? this.nasAdapter.iconForSong(song) : '',
      detailSongSelectable: (song: Song): boolean => this.state.viewMode !== LibraryView.NAS ||
        !this.nasAdapter.isDirectorySong(song),
      onDownloadSelected: (): void => {
        this.manage.downloadSelectedNasEntries();
      },
      canDownloadSelected: (): boolean => this.state.viewMode === LibraryView.NAS &&
        this.vm.nasImporter.phase === WebDavImportPhase.IDLE &&
        this.selection.selectedIds.length > 0,
      onTabChange: (index: number): void => {
        this.tabs.onLibraryTabChange(index);
      },
      onAnimationStart: (index: number, targetIndex: number): void => {
        this.tabs.onLibraryTabChange(targetIndex);
      },
      onTabAnimationEnd: (index: number): void => {
        this.ops.setInitialTabsIndex(index);
      },
      onAddSelectedToPlaylist: (): void => {
        this.router.openAddSelectedToPlaylist();
      },
      onRemoveSelectedFromPlaylist: (): void => {
        this.manage.removeSelectedFromPlaylist();
      },
      onOpenUploadMenu: (cloudEnabled: boolean, nasEnabled: boolean): void => {
        this.router.openUploadTargets(cloudEnabled, nasEnabled);
      },
      onUploadCloudSelected: (): void => {
        this.uploadActions.uploadCloudForSelection();
      },
      onUploadNasSelected: (): void => {
        const uploadConnections: WebDavConnection[] =
          filterWebDavUploadConnections(this.vm.nasImporter.connections);
        const connectionId: string = uploadConnections.length === 1
          ? uploadConnections[0].id : '';
        this.uploadActions.uploadNasForSelection(connectionId);
      },
      onLike: (): void => {
        this.selectionActions.like();
      },
      onBlockSelected: (): void => {
        this.selectionActions.confirmBlock();
      },
      onDeleteSelected: (): void => {
        if (managesPlaylists(this.state)) {
          this.selectionActions.confirmDeletePlaylists(this.selection.selectedIds);
        } else if (managesConnections(this.state)) {
          this.selectionActions.confirmDeleteConnections(this.selection.selectedIds);
        } else {
          this.selectionActions.confirmDelete(this.selection.selectedIds);
        }
      },
      onClearSearch: (): void => {
        this.search.clearSearchText();
      },
      onShowAllSource: (): void => {
        this.state.sourceFilter = SongSourceFilter.ALL;
      },
      onAddSongs: (): void => {
        this.picker.openSongPicker();
      },
      onRefresh: (): void => {
        this.browse.onPullRefresh();
      },
      onDetailVisibleRange: (mode: number, first: number, last: number): void => {
        this.browse.onDetailVisibleRange(mode, first, last);
      },
      onPlayDetailSong: (song: Song): void => {
        if (this.confirmCancelNasUpload(song)) {
          return;
        }
        this.browse.playDetailSongOrOpenFolder(song);
      }
    };
    return host;
  }
}
