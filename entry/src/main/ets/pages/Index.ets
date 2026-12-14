import { AppUiState, appUiState } from '../viewmodel/AppUiState';
import { common } from '@kit.AbilityKit';
import { KeyboardAvoidMode, UIContext } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { image } from '@kit.ImageKit';
import { showAppToast } from '../common/Toast';
import { noteFailure } from '../common/SafeTask';
import {
  DETAIL_SCROLL_DELAY_MS,
  LIST_LAYOUT_SETTLE_MS,
  LOCATE_FAIL_FEEDBACK_MS,
  LOCATE_SMOOTH_AFTER_JUMP_MS,
  REFRESH_INDICATOR_MIN_MS,
  SEARCH_DEBOUNCE_MS,
  SEARCH_FOCUS_DELAY_MS,
  TAB_ANIMATION_DURATION_MS,
  TAB_REORDER_GUARD_MS,
  TAB_RESTORE_DELAY_MS,
  TOAST_DEFAULT_MS,
  TOAST_NORMAL_MS,
  TOAST_SHORT_MS
} from '../common/Timing';
import { Theme } from '../common/Theme';
import { Immersive } from '../common/Immersive';
import { Song, SongSortMode, sortModeFromNumber } from '../model/Song';
import { CloudAudioActionResult } from '../model/CloudAudioActionResult';
import { cloudSyncBadgeHasCloudData } from '../model/CloudSyncBadgeState';
import { CoverFrame } from '../model/CoverFrame';
import { FAVORITE_PLAYLIST_ID, Playlist } from '../model/Playlist';
import { PinyinHelper } from '../common/PinyinHelper';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';
import { gripState } from '../viewmodel/GripState';
import { CacheService } from '../service/CacheService';
import { cloudSyncService } from '../service/CloudSyncService';
import { COMPACT_HEIGHT_VP, coverDimensionVp } from '../common/DisplaySize';
import { LAYOUT_EPSILON } from '../common/LayoutConstants';
import { TimerBag } from '../common/TimerBag';
import { Background } from '../components/Background';
import { PlayerDock, playerDockHeightVp } from '../components/PlayerDock';
import { PlayerTopBar } from '../components/PlayerTopBar';
import { EDGE_FADE_TOP_BASE, EDGE_FADE_INFO_TAIL } from '../components/PageEdgeFade';
import { I18n } from '../common/I18n';
import { filterLocalOnlyUploadable, isLocalOnlyUploadable } from '../common/CloudUploadEligibility';
import { ArrayDataSource } from '../common/ArrayDataSource';
import { Debouncer } from '../common/Debouncer';
import { DebugBadge } from '../components/DebugBadge';
import {
  DEFAULT_TAB_ORDER, LibraryView, LyricsSubmenu, SheetKind, SongGroup, SongSourceFilter,
  sourceFilterToastKey
} from '../common/library/LibraryTypes';
import {
  mergeHiddenTabOrder, modeAtTabIndex, normalizeVisibleTabOrder, tabIndexForMode, visibleTabOrder
} from './index/LibraryTabs';
import { IndexListPresenter, IndexListHost } from './index/IndexListPresenter';
import { IndexDetailPresenter, IndexDetailHost } from './index/IndexDetailPresenter';
import { IndexDataSourceSync, IndexDataSourceSyncHost } from './index/IndexDataSourceSync';
import { IndexSheetPresenter, IndexSheetPresenterHost } from './index/IndexSheetPresenter';
import { GridMetrics } from './index/GridMetrics';
import { PageTransitionController } from './index/PageTransitionController';
import { IndexWindowController, IndexWindowHost } from './index/IndexWindowController';
import { IndexTouchController } from './index/IndexTouchController';
import { SongActionController } from './index/SongActionController';
import { SelectionActionController, SelectionActionHost } from './index/SelectionActionController';
import { EMPTY_PLAYLIST_SUMMARY, NightSeaPlaylistSummary } from './index/PlaylistSummaryCache';
import { nextSourceFilter, normalizeSourceFilter, songMatchesSource } from './index/LibrarySourceFilter';
import { loadTabOrder, saveTabOrder } from './index/LibraryTabStorage';
import {
  loadDetailSortAscending, loadDetailSortModes, loadGroupSortAscending,
  loadPlaylistSortAscending, loadPlaylistSortMode, saveDetailSort,
  saveGroupSortAscending, savePlaylistSortAscending, savePlaylistSortMode
} from './index/LibrarySortStorage';
import { LibraryLocateButton } from '../components/library/LibraryLocateButton';
import { MiniPlayer } from '../components/library/MiniPlayer';
import { PlayerStageView } from './index/components/PlayerStageView';
import { RootOverlayView } from './index/components/RootOverlayView';
import { LibraryFloatingHeaderHost } from './index/components/LibraryFloatingHeaderView';
import { LibraryActionRowHost, LibraryPageView, LibraryPageViewHost } from './index/components/LibraryPageView';
import { LibraryRootViewHost } from './index/components/LibraryRootView';
import { SettingsPage } from './SettingsPage';
import { SettingsPageController, SettingsPanel } from './settings/SettingsPageController';
import { WebDavImportPhase, WebDavImportView } from '../service/webdav/WebDavImportController';
import { WebDavConnection, WebDavEntry } from '../model/WebDavConnection';
import {
  WebDavOnlineMetadataController, WebDavOnlineMetadataHost, WebDavOnlineMetadataResult,
  WebDavOnlineMetadataTarget
} from '../service/webdav/WebDavOnlineMetadataController';
import { WebDavLoginPrompt } from './index/sheets/webdav/WebDavLoginPrompt';
import { NasLibraryAdapter } from './index/NasLibraryAdapter';
import { LibrarySelection } from '../viewmodel/LibrarySelection';
import { PlaylistPickerController, PlaylistPickerHost } from '../viewmodel/controllers/PlaylistPickerController';
import { SheetHostView } from './index/sheets/SheetHostView';
import { SheetDismissResult, SheetSession } from './index/sheets/SheetSession';
import { LibraryViewState } from '../viewmodel/LibraryViewState';
import {
  DOCK_REVEAL_LIFT, GRID_ROW_GAP,
  HEADER_CONTROL_SIZE,
  INDEX_BAR_RESERVED_WIDTH,
  LIST_BOTTOM_PADDING, LIST_ROWS_LAYOUT_KEY,
  MINI_PLAYER_LIFT, MINI_PLAYER_MAX_WIDTH, SOURCE_FILTER_KEY, TAB_BAR_TOP_MARGIN
} from '../common/library/LibraryConstants';
import { filterSongs, groupKeyOfSong, hasCloudOnlySongs, isInitialGroupedMode } from '../common/library/LibraryData';
import { LocateScrollPlan, planLocateScroll } from '../common/library/LocateScrollPlan';
import { sameStringArray } from '../common/library/LibraryIndexLetters';
import {
  orderNasNameResults,
  orderNasRemoteResults
} from '../common/library/NasNameOrder';

/** 切换分类标签时暂停后台封面恢复的时长，避开标签跟手动画。*/
const TAB_SWITCH_COVER_PAUSE_MS: number = 350;
/** NAS 元数据刷新与目录重建交错时，延迟统一校正，避免每条结果整表派生。 */
const NAS_DETAIL_RECONCILE_MS: number = 300;
/** NAS 登录框遮罩与卡片淡入淡出时长。 */
const NAS_LOGIN_FADE_MS: number = 220;
/** 快速滑动时首字母高亮的最小刷新间隔，避免每帧替换 @Local 数组。*/

/** 搜索输入防抖：连续输入只在停顿后重算筛选与分组。*/


@Entry
@ComponentV2
struct Index {
  @Local private vm: PlayerViewModel = PlayerViewModel.getInstance();
  @Local private appState: AppUiState = appUiState;
  @Local private pageIndex: number = 0;
  /** 播放页/歌词页滑动进度：0 = 播放页，1 = 歌词页。*/
  @Local private coverMorph: number = 0;
  /** 滑动过程中由根层共享封面接管，避免两页各画一份。*/
  @Local private morphActive: boolean = false;
  /** 播放页封面：根层坐标（PlayerView 已按页面/Swiper/嵌入偏移换算）。*/
  @Local private playerCoverFrame: CoverFrame = { x: 0, y: 0, size: 0 };
  /** 从列表进入播放页时共享封面从迷你播放器展开的进度；-1 表示未进行。*/
  @Local private openProgress: number = -1;
  /** 返回上一级时共享封面从当前页飞回迷你播放器的进度：-1 表示未进行。*/
  @Local private returnProgress: number = -1;
  /** 迷你播放器封面：窗口坐标，使用前需减 rootOrigin。*/
  @Local private miniCoverFrame: CoverFrame = { x: 0, y: 0, size: 0 };
  @Local private miniCoverHidden: boolean = false;
  /** 返回动画的起点页：true 表示从歌词页返回。*/
  @Local private returnFromLyrics: boolean = false;
  /** 根 Stack 在窗口中的原点，用于把 onAreaChange 的窗口坐标换算成根层坐标。*/
  @Local private rootOriginX: number = 0;
  @Local private rootOriginY: number = 0;
  /** 根 Stack 布局宽度（vp），用于把迷你播放器外壳限制在实际胶囊范围内。*/
  @Local private rootWidth: number = 0;
  private swiperController: SwiperController = new SwiperController();
  /** 播放页/歌词页外部导航点控制器，与顶部栏 IndicatorComponent 共享同一实例。*/
  private pageDotsController: IndicatorComponentController = new IndicatorComponentController();
  /** 点击封面触发的翻页目标页：-1 表示当前没有点击触发的封面动画。*/
  private clickMorphTarget: number = -1;
  private readonly listHost: IndexListHost = this.buildListHost();
  private readonly listPresenter: IndexListPresenter = new IndexListPresenter(this.listHost);
  private readonly detailHost: IndexDetailHost = this.buildDetailHost();
  private readonly detailPresenter: IndexDetailPresenter = new IndexDetailPresenter(this.detailHost);
  private readonly nasAdapter: NasLibraryAdapter = new NasLibraryAdapter();
  private nasMetadata: WebDavOnlineMetadataController | undefined = undefined;
  /** 当前 NAS 打开请求令牌：切换连接时旧请求完成结果丢弃。 */
  private nasOpenToken: number = 0;
  /** 已进入二级页的连接：登录重试与打开流程都会触发入场，只执行一次。 */
  private nasBrowseEntryHandledId: string = '';
  private readonly rootHost: LibraryRootViewHost = this.buildRootHost();
  private readonly headerHost: LibraryFloatingHeaderHost = this.buildHeaderHost();
  private readonly actionRowHost: LibraryActionRowHost = this.buildActionRowHost();
  private readonly pageHost: LibraryPageViewHost = this.buildPageHost();
  private gridMetrics: GridMetrics = new GridMetrics();
  private pageNav: PageTransitionController = new PageTransitionController();
  private indexTouch: IndexTouchController = new IndexTouchController();
  private songActions: SongActionController = new SongActionController();
  private selectionActions: SelectionActionController = this.buildSelectionActionHost();
  /** 右侧字母索引缓存：一次 build 内多处读取时不再重复计算。*/
  private songsSource: ArrayDataSource<Song> = new ArrayDataSource<Song>();
  /** 歌手/专辑/文件夹根列表数据源：按需构建，避免一次性渲染全部分组。*/
  private groupSources: ArrayDataSource<SongGroup>[] = [
    new ArrayDataSource<SongGroup>(), new ArrayDataSource<SongGroup>(), new ArrayDataSource<SongGroup>(),
    new ArrayDataSource<SongGroup>(), new ArrayDataSource<SongGroup>(), new ArrayDataSource<SongGroup>()
  ];
  private playlistsSource: ArrayDataSource<Playlist> = new ArrayDataSource<Playlist>();
  private detailSources: ArrayDataSource<Song>[] = [
    new ArrayDataSource<Song>(), new ArrayDataSource<Song>(), new ArrayDataSource<Song>(),
    new ArrayDataSource<Song>(), new ArrayDataSource<Song>(), new ArrayDataSource<Song>()
  ];
  private songsVisibleFirst: number = 0;
  /** 各标签最近一次的索引字母，内容不变时保持数组引用稳定。*/
  private indexLettersCache: string[][] = [[], [], [], [], [], []];
  private songsVisibleLast: number = 24;
  /** 布局切换过程中忽略重排产生的临时索引，保留切换前的顶部位置。*/
  @Local private layoutSwitching: boolean = false;
  private layoutSwitchTimer: number = -1;
  private delayedUiTasks: TimerBag = new TimerBag();
  /** 歌单/文件夹/歌手/专辑根列表各自的首个可见项。*/
  private rootVisibleFirst: number[] = [0, 0, 0, 0, 0, 0];
  private rootVisibleLast: number[] = [24, 24, 24, 24, 24, 24];
  private detailVisibleFirst: number[] = [0, 0, 0, 0, 0, 0];
  /** NAS 详情当前显示顺序的 songId -> index；元数据结果只刷新目标行。 */
  private nasDetailIndexById: Map<string, number> = new Map<string, number>();
  private nasDetailDirty: boolean = false;
  private nasDetailReconcileTimer: number = -1;
  private manageSavedScroller: Scroller | null = null;
  private manageSavedFirst: number = 0;
  private manageSavedOffsetY: number = 0;
  private manageSavedAtTop: boolean = true;
  private manageSavedSearchText: string = '';
  private detailVisibleLast: number[] = [24, 24, 24, 24, 24, 24];
  /** LazyForEach 数据源同步：setItems / notifyRange 的唯一入口。 */
  private readonly dataSourceSync: IndexDataSourceSync =
    new IndexDataSourceSync(this.buildDataSourceSyncHost());
  /** 六个分类页各自持有独立滚动器，Tabs 跟手滑动时各页滚动位置互不影响。*/
  private pageScrollers: ListScroller[] = [
    new ListScroller(), new ListScroller(), new ListScroller(), new ListScroller(), new ListScroller(),
    new ListScroller()
  ];
  /** 二级页独立滚动器：避免打开详情时覆盖根列表的滚动位置。*/
  private detailScrollers: ListScroller[] = [
    new ListScroller(), new ListScroller(), new ListScroller(), new ListScroller(), new ListScroller(),
    new ListScroller()
  ];
  private libraryTabsController: TabsController = new TabsController();
  /** 顶部分类标签的横向滚动器：切换标签时自动把高亮标签完整滚入可视区。*/
  private viewTabsScroller: ListScroller = new ListScroller();
  @Local private selection: LibrarySelection =
    new LibrarySelection(() => this.syncVisibleItemStates());
  /** 底部弹层统一会话：active / parent / 操作歌曲 / 歌曲信息。 */
  @Local private sheet: SheetSession = new SheetSession();

  /** 曲库浏览器视图状态：搜索/排序/Tab/详情选择统一收敛。 */
  @Local private state: LibraryViewState = new LibraryViewState();
  /** 接续成功后请求打开播放页：已处理的序号，用于去重多次接续请求。*/
  private handledPlayerOpenSeq: number = 0;
  /** 外部打开的 .lrc：已处理序号，避免冷启动与前后台重复弹层。 */
  private handledExternalLyricsSeq: number = 0;
  private searchDebouncer: Debouncer = new Debouncer(SEARCH_DEBOUNCE_MS);
  /** 当前 Tabs 位置：作为 index 参数传给 Tabs，切换标签后保持当前分类。*/
  @Local private initialTabsIndex: number = 0;
  /** 标签重排导致当前页位置变化时临时关闭翻页动画。*/
  @Local private tabAnimationDuration: number = TAB_ANIMATION_DURATION_MS;
  /** 标签拖动重排后短暂忽略 Tabs 位置事件，避免 ForEach 重排的过渡位置改写 viewMode。*/
  private tabReorderGuard: boolean = false;
  /** 完整标签顺序：NAS 隐藏时仍保留其原位置。 */
  private fullTabOrder: number[] = DEFAULT_TAB_ORDER.slice();
  /** 进入 NAS 前所在的非 NAS 标签，连接归零时返回。 */
  private lastNonNasMode: number = LibraryView.SONGS;
  /** 批量删除连接期间抑制中间连接数触发的自动进入。 */
  private nasConnectionsChanging: boolean = false;
  @Local private keyboardHeight: number = 0;
  private readonly windowHost: IndexWindowHost = this.buildWindowHost();
  private readonly windowController: IndexWindowController = new IndexWindowController(this.windowHost);
  private pickerHost: PlaylistPickerHost = this.buildPickerHost();
  @Local private picker: PlaylistPickerController =
    new PlaylistPickerController(this.pickerHost, this.vm.playlistManager, this.selection);
  /** 设置半模态内部二级面板状态。 */
  private settingsController: SettingsPageController = new SettingsPageController();
  /** 底部弹层尺寸/关闭/返回手势策略。 */
  private readonly sheetPresenter: IndexSheetPresenter =
    new IndexSheetPresenter(this.buildSheetPresenterHost());
  @Local private safeTop: number = 44;
  /** 底部系统手势/导航条高度，供底部面板抬高按钮避免贴边。*/
  @Local private safeBottom: number = 0;
  /** 播放控件层不透明度：0=列表页隐藏，1=播放页/歌词页显示，滑动过程中跟随手指插值。*/
  @Local private dockReveal: number = 0;
  /** 定位失败信号版本：递增后驱动悬浮定位按钮短暂显示失败图标。 */
  @Local private locateFailureVersion: number = 0;
  /** 定位滚动令牌：新的定位请求使尚未执行的平滑居中失效。 */
  private locateScrollToken: number = 0;
  /** 宽屏（平板/横屏）：列表页左右分栏，播放页/歌词页让出右侧播放控件区。*/
  @Local private isWide: boolean = false;
  /** 当前是否为横屏；横屏宽屏时播放页改为单页左右分栏。*/
  @Local private isLandscape: boolean = false;
  /** 外屏/小窗口短屏（窗口高度 < 520vp）：播放页、弹窗与空态使用紧凑布局。*/
  @Local private isCompactScreen: boolean = false;
  /** 当前窗口高度（vp），供短屏弹窗高度计算。*/
  @Local private windowHeightVp: number = 0;

  private buildWindowHost(): IndexWindowHost {
    const host: IndexWindowHost = {
      getUIContext: (): UIContext => this.getUIContext(),
      getRootWidth: (): number => this.rootWidth,
      setRootWidth: (width: number): void => {
        this.rootWidth = width;
      },
      getWindowHeightVp: (): number => this.windowHeightVp,
      setWindowHeightVp: (height: number): void => {
        this.windowHeightVp = height;
      },
      getIsWide: (): boolean => this.isWide,
      setIsWide: (wide: boolean): void => {
        this.isWide = wide;
      },
      getIsLandscape: (): boolean => this.isLandscape,
      setIsLandscape: (landscape: boolean): void => {
        this.isLandscape = landscape;
      },
      getIsCompactScreen: (): boolean => this.isCompactScreen,
      setIsCompactScreen: (compact: boolean): void => {
        this.isCompactScreen = compact;
      },
      bumpLayoutEpoch: (): void => {
        this.state.layoutEpoch++;
      },
      getFoldExpanded: (): boolean => this.appState.foldExpanded,
      getSafeTop: (): number => this.safeTop,
      setSafeTop: (top: number): void => {
        this.safeTop = top;
      },
      getSafeBottom: (): number => this.safeBottom,
      setSafeBottom: (bottom: number): void => {
        this.safeBottom = bottom;
      },
      setKeyboardHeight: (height: number): void => {
        this.keyboardHeight = height;
      },
      onSideBySideChanged: (): void => {
        this.normalizeSideBySidePage();
      }
    };
    return host;
  }

  private buildDataSourceSyncHost(): IndexDataSourceSyncHost {
    const host: IndexDataSourceSyncHost = {
      getSongsSource: (): ArrayDataSource<Song> => this.songsSource,
      getGroupSources: (): ArrayDataSource<SongGroup>[] => this.groupSources,
      getPlaylistsSource: (): ArrayDataSource<Playlist> => this.playlistsSource,
      getDetailSources: (): ArrayDataSource<Song>[] => this.detailSources,
      getListPresenter: (): IndexListPresenter => this.listPresenter,
      getDetailPresenter: (): IndexDetailPresenter => this.detailPresenter,
      getState: (): LibraryViewState => this.state,
      isGroupListMode: (mode: number): boolean => this.isGroupListMode(mode),
      isGroupDetail: (mode: number): boolean => this.isGroupDetail(mode),
      isPlaylistDetail: (): boolean => this.isPlaylistDetail(),
      getUiKey: (): string => this.currentUiKey(),
      getSongsVisibleFirst: (): number => this.songsVisibleFirst,
      getSongsVisibleLast: (): number => this.songsVisibleLast,
      getRootVisibleFirst: (mode: number): number => this.rootVisibleFirst[mode],
      getRootVisibleLast: (mode: number): number => this.rootVisibleLast[mode],
      getDetailVisibleFirst: (mode: number): number => this.detailVisibleFirst[mode],
      getDetailVisibleLast: (mode: number): number => this.detailVisibleLast[mode]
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
      isLandscape: (): boolean => this.isLandscape,
      isCompactScreen: (): boolean => this.isCompactScreen,
      isCompactWide: (): boolean => this.compactWide(),
      getLayoutWidthVp: (): number => this.layoutWidthVp(),
      getLayoutHeightVp: (): number => this.layoutHeightVp(),
      getSafeTop: (): number => this.safeTop,
      resetKeyboard: (): void => {
        this.keyboardHeight = 0;
        this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.OFFSET);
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
      handleWebDavImportBack: (): boolean => this.vm.webdavImporter.handleBack()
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
      getCurrentGroup: (mode: number): SongGroup | undefined => this.currentGroup(mode),
      isPlaylistDetail: (mode: number): boolean => this.isPlaylistDetail(mode),
      getPlaylistSortMode: (): number => this.state.playlistSortMode,
      getPlaylistSortAscending: (): boolean => this.state.playlistSortAscending,
      getPlaylistVersion: (): number => this.vm.playlistVersion,
      getLibraryVersion: (): number => this.vm.libraryVersion,
      getBlockedIds: (): string[] => this.vm.blockedIds,
      getCoverVersion: (): number => this.vm.coverVersion,
      getLanguageVersion: (): number => this.appState.languageVersion,
      applySourceFilter: (songs: Song[]): Song[] => this.applySourceFilter(songs),
      sortSongList: (songs: Song[], mode: SongSortMode, ascending: boolean): Song[] =>
        this.sortSongListForUi(songs, mode, ascending)
    };
    return host;
  }

  private buildRootHost(): LibraryRootViewHost {
    const host: LibraryRootViewHost = {
      isLibraryEmpty: (): boolean => this.isLibraryEmpty(),
      isSearching: (): boolean => this.isSearching(),
      nasGroupsEmpty: (): boolean => this.nasAdapter.connectionGroups(
        this.vm.nasImporter.connections, this.state.appliedSearchText,
        this.state.groupSortAscending[LibraryView.NAS]).length === 0,
      cloudSourceFilterAvailable: (): boolean => this.vm.cloudSourceFilterAvailable,
      hasHiddenCloudSongs: (): boolean => this.hasHiddenCloudSongs(),
      hasLocalSongs: (): boolean => this.hasLocalSongs(),
      filteredSongsEmpty: (mode: number): boolean => this.filteredSongs(mode).length === 0,
      visibleSongsCount: (): number => this.vm.visibleSongs().length,
      sourceFilter: (): number => this.state.sourceFilter,
      playlistsEmpty: (): boolean => this.playlistsEmptyForUi(),
      visiblePlaylistsEmpty: (): boolean => this.visiblePlaylistsEmptyForUi(),
      isPlaylistDetail: (): boolean => this.isPlaylistDetail(),
      paddingRight: (mode: number): number => this.rootGridPaddingRight(mode),
      columnsTemplate: (mode: number): string => this.rootGridColumnsTemplate(mode),
      contentEndOffset: (): number => this.rootGridContentEndOffset(),
      layoutVersion: (mode: number): number => this.rootGridLayoutVersion(mode),
      restoreIndex: (mode: number): number => mode === LibraryView.SONGS
        ? this.songsVisibleFirst : this.rootVisibleFirst[mode],
      letters: (mode: number): string[] => this.indexLetters(mode),
      selectedLetter: (mode: number): string => this.state.pageActiveLetters[mode],
      coverSize: (mode: number): number => mode === LibraryView.SONGS
        ? this.gridMetrics.gridCardWidth() : this.gridMetrics.collectionCardWidth(mode),
      playlistSummary: (playlist: Playlist): NightSeaPlaylistSummary => this.playlistSummary(playlist),
      isCurrentSong: (song: Song): boolean => this.isCurrentSong(song),
      isHighlightedSong: (song: Song): boolean => this.isDefaultHighlightSong(song),
      groupKey: (group: SongGroup, mode: number): string => this.groupKeyOf(group, mode),
      onImport: (): void => {
        this.requestShowSheet(SheetKind.IMPORT);
      },
      onClearSearch: (): void => {
        this.clearSearchText();
      },
      onShowAllSource: (): void => {
        this.state.sourceFilter = SongSourceFilter.ALL;
      },
      onUnblockAll: (): void => {
        this.confirmUnblockAll();
      },
      onNewPlaylist: (): void => {
        this.picker.openCreateSheet(false);
      },
      onAddConnection: (): void => {
        this.vm.webdavImporter.requestAddFormOnOpen();
        this.requestShowSheet(SheetKind.WEBDAV_IMPORT);
      },
      onPullRefresh: (): void => {
        this.onPullRefresh();
      },
      onVisibleRange: (mode: number, first: number, last: number): void => {
        this.onRootVisibleRange(mode, first, last);
      },
      onPlaylistScrollIndex: (first: number, last: number): void => {
        this.onPlaylistScrollIndex(first, last);
      },
      onTapSong: (song: Song): void => {
        if (this.selection.manageMode) {
          this.selection.toggle(song.id);
        } else {
          this.playFromList(song);
        }
      },
      onLongPressSong: (song: Song): void => {
        this.enterManageFromSong(song);
      },
      onFavoriteSong: (song: Song): void => {
        this.vm.toggleFavorite(song.id);
      },
      onMoreSong: (song: Song): void => {
        this.songActions.open(song);
      },
      onTapGroup: (group: SongGroup): void => {
        this.openGroup(group);
      },
      onLongPressGroup: (group: SongGroup): void => {
        this.enterManageFromGroup(group);
      },
      onToggleGroup: (group: SongGroup): void => {
        if (this.manageConnections()) {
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
        this.openPlaylist(playlistId);
      },
      onEnterManage: (): void => {
        this.enterManage();
      },
      onFavoritesBlocked: (): void => {
        this.toast(I18n.t('favorites_cannot_delete'), TOAST_SHORT_MS);
      }
    };
    return host;
  }

  private buildHeaderHost(): LibraryFloatingHeaderHost {
    const host: LibraryFloatingHeaderHost = {
      pageTitle: (): string => this.pageTitle(),
      hideHeader: (): boolean => this.hideCompactLibraryHeader(),
      detailView: (): boolean => this.isDetailView(),
      showDetailBack: (): boolean => !this.isSoleNasConnectionRoot(),
      showSettingsInDetail: (): boolean => this.isSoleNasDetail(),
      playlistDetail: (): boolean => this.isPlaylistDetail(),
      groupDetail: (): boolean => this.isGroupDetail(),
      canRenamePlaylist: (): boolean => this.picker.canRenamePlaylist(),
      headerHeight: (): number => this.floatingHeaderHeight(),
      onToggleSearch: (): void => {
        this.toggleSearch();
      },
      onCloseSearch: (): void => {
        this.closeSearch();
      },
      onOpenImport: (): void => {
        this.requestShowSheet(SheetKind.IMPORT);
      },
      onToggleListLayout: (): void => {
        this.toggleListLayout();
      },
      onOpenSettings: (): void => {
        this.openSettings();
      },
      onCloseDetailView: (): void => {
        this.closeDetailView();
      },
      onExitManage: (): void => {
        this.exitManage();
      },
      onSearchChange: (value: string): void => {
        this.onSearchInput(value);
      },
      onSelectTab: (mode: number): void => {
        this.switchLibraryTab(mode);
      },
      onReorderTabs: (order: number[]): void => {
        this.reorderLibraryTabs(order);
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
      playAllText: (): string => this.state.viewMode === LibraryView.NAS && !this.isDetailView()
        ? I18n.t('play_all')
        : I18n.t('play_all_count', this.actionRowPlayAllCount()),
      showPlayAll: (): boolean => true,
      playAllDisabled: (): boolean => this.actionRowPlayAllCount() === 0,
      showSource: (): boolean => this.state.viewMode === LibraryView.NAS
        ? false
        : (this.isDetailView()
          ? this.vm.cloudSourceFilterAvailable
          : (this.state.viewMode === LibraryView.SONGS && this.vm.cloudSourceFilterAvailable)),
      showManage: (): boolean => this.isDetailView()
        ? true
        : (this.state.viewMode === LibraryView.SONGS || this.state.viewMode === LibraryView.PLAYLISTS ||
          (this.manageConnections() && this.vm.nasImporter.connections.length > 0)),
      sortIconName: (): string => this.isDetailView() ? 'sort' : this.headerSortIconName(),
      sortAscending: (): boolean => this.headerSortAscending(),
      sourceFilter: (): number => this.state.sourceFilter,
      allSelected: (): boolean => this.selectionActions.allSelected(),
      onToggleSelectAll: (): void => {
        this.selectionActions.toggleSelectAll();
      },
      onSource: (): void => {
        this.cycleSourceFilter();
      },
      onPlayAll: (): void => {
        if (this.state.viewMode === LibraryView.NAS && !this.isDetailView()) {
          return;
        }
        if (this.isDetailView()) {
          this.playDetailAll();
        } else {
          this.playAllFromCurrentDisplay();
        }
      },
      onSort: (): void => {
        if (this.selection.manageMode) {
          // 排序会改变列表顺序，退出管理时不再恢复进入前的旧滚动位置。
          this.manageSavedScroller = null;
        }
        if (this.isDetailView()) {
          this.requestShowSheet(SheetKind.SORT);
        } else {
          this.rootSortAction();
        }
      },
      onManage: (): void => {
        if (this.selection.manageMode) {
          this.exitManage();
        } else {
          this.enterManage();
        }
      }
    };
    return host;
  }

  private rootSortAction(): void {
    if (this.state.viewMode === LibraryView.PLAYLISTS) {
      this.requestShowSheet(SheetKind.PLAYLIST_SORT);
      return;
    }
    if (this.state.viewMode === LibraryView.SONGS) {
      this.requestShowSheet(SheetKind.SORT);
      return;
    }
    this.toggleGroupSort();
  }

  private headerSortIconName(): string {
    return 'sort';
  }

  private headerSortAscending(): boolean {
    if (this.isDetailView()) {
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

  private buildPageHost(): LibraryPageViewHost {
    const host: LibraryPageViewHost = {
      isSearching: (): boolean => this.isSearching(),
      isPlaylistDetail: (): boolean => this.isPlaylistDetail(),
      managePlaylists: (): boolean => this.managePlaylists(),
      manageConnections: (): boolean => this.manageConnections(),
      libraryOverlayOpen: (mode: number): boolean => this.libraryOverlayOpen(mode),
      detailRestoreIndex: (mode: number): number => this.detailVisibleFirst[mode],
      detailPaddingRight: (mode: number): number =>
        this.detailIndexLetters(mode).length > 0
          ? INDEX_BAR_RESERVED_WIDTH : Theme.PAGE_PADDING,
      detailColumnsTemplate: (): string => this.gridMetrics.templateFor(this.state.listRowsLayout
        ? this.gridMetrics.collectionColumns() : this.gridMetrics.detailColumns()),
      detailRowsGap: (): number => this.state.listRowsLayout ? 0 : GRID_ROW_GAP,
      detailContentEndOffset: (): number => this.libraryListEndOffset(),
      detailSongCount: (mode: number): number => this.detailSongCountForUi(mode),
      detailHasSongsNoSource: (mode: number): boolean => this.detailHasSongsNoSourceForUi(mode),
      detailHasHiddenCloudSongs: (mode: number): boolean => this.detailHasHiddenCloudSongs(mode),
      detailLetters: (mode: number): string[] => this.detailIndexLetters(mode),
      detailCardSize: (): number => this.gridMetrics.detailCardWidth(),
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
        this.downloadSelectedNasEntries();
      },
      canDownloadSelected: (): boolean => this.state.viewMode === LibraryView.NAS &&
        this.vm.nasImporter.phase === WebDavImportPhase.IDLE &&
        this.selection.selectedIds.length > 0,
      onTabChange: (index: number): void => {
        this.onLibraryTabChange(index);
      },
      onAnimationStart: (index: number, targetIndex: number): void => {
        this.onLibraryTabChange(targetIndex);
      },
      onTabAnimationEnd: (index: number): void => {
        this.initialTabsIndex = index;
      },
      onAddSelectedToPlaylist: (): void => {
        this.sheet.requestOpen(() => {
          this.picker.pickerSongIds = this.selection.selectedIds.slice();
          this.sheet.show(SheetKind.PLAYLIST_PICKER, SheetKind.NONE);
        });
      },
      onRemoveSelectedFromPlaylist: (): void => {
        this.removeSelectedFromPlaylist();
      },
      onUploadCloudSelected: (): void => {
        this.selectionActions.uploadCloud();
      },
      onLike: (): void => {
        this.selectionActions.like();
      },
      onBlockSelected: (): void => {
        this.selectionActions.confirmBlock();
      },
      onDeleteSelected: (): void => {
        if (this.managePlaylists()) {
          this.selectionActions.confirmDeletePlaylists(this.selection.selectedIds);
        } else if (this.manageConnections()) {
          this.selectionActions.confirmDeleteConnections(this.selection.selectedIds);
        } else {
          this.selectionActions.confirmDelete(this.selection.selectedIds);
        }
      },
      onClearSearch: (): void => {
        this.clearSearchText();
      },
      onShowAllSource: (): void => {
        this.state.sourceFilter = SongSourceFilter.ALL;
      },
      onAddSongs: (): void => {
        this.picker.openSongPicker();
      },
      onRefresh: (): void => {
        this.onPullRefresh();
      },
      onDetailVisibleRange: (mode: number, first: number, last: number): void => {
        this.detailVisibleFirst[mode] = first;
        this.detailVisibleLast[mode] = last;
        if (mode === LibraryView.NAS) {
          this.ensureNasMetadataForRange(first, last);
        }
      },
      onPlayDetailSong: (song: Song): void => {
        this.playDetailSongOrOpenFolder(song);
      }
    };
    return host;
  }

  private buildPickerHost(): PlaylistPickerHost {
    const host: PlaylistPickerHost = {
      getUIContext: (): UIContext => this.getUIContext(),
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
      currentPlaylist: (): Playlist | undefined => this.currentPlaylist(),
      getCurrentQueueSongs: (): Song[] => this.vm.currentQueueSongs(),
      toast: (message: string, durationMs: number = TOAST_NORMAL_MS): void => {
        this.toast(message, durationMs);
      },
      clearSearch: (): void => {
        this.clearSearchText();
      },
      setShowSearchBar: (value: boolean): void => {
        this.state.showSearchBar = value;
      },
      exitManage: (): void => {
        this.exitManage();
      },
      setKeyboardAvoidMode: (mode: KeyboardAvoidMode): void => {
        this.getUIContext().setKeyboardAvoidMode(mode);
      },
      getLanguageVersion: (): number => this.appState.languageVersion,
      getLibraryVersion: (): number => this.vm.libraryVersion,
      getSortMode: (): number => this.vm.sortMode,
      getSortAscending: (): boolean => this.vm.sortAscending
    };
    return host;
  }

  private buildSelectionActionHost(): SelectionActionController {
    const host: SelectionActionHost = {
      getSelectedIds: (): string[] => this.selection.selectedIds,
      containsAll: (ids: string[]): boolean => this.selection.containsAll(ids),
      replaceSelection: (ids: string[]): void => {
        this.selection.replace(ids);
      },
      exitSelection: (): void => {
        this.selection.exit();
      },
      isFavorite: (songId: string): boolean => this.vm.isFavorite(songId),
      toggleFavorite: (songId: string): void => {
        this.vm.toggleFavorite(songId);
      },
      isDetailView: (): boolean => this.isDetailView(),
      detailSongs: (): Song[] => this.detailSongs(),
      filteredSongs: (): Song[] => this.filteredSongs(),
      isSelectableSong: (song: Song): boolean => this.state.viewMode !== LibraryView.NAS ||
        !this.nasAdapter.isDirectorySong(song),
      managePlaylists: (): boolean => this.managePlaylists(),
      manageConnections: (): boolean => this.manageConnections(),
      nasConnectionIds: (): string[] => this.nasConnectionIds(),
      visiblePlaylists: (): Playlist[] => this.visiblePlaylists(),
      blockSong: (songId: string): boolean => this.vm.blocklist.blockSong(songId),
      refreshBlockedSources: (): void => {
        this.refreshBlockedSources();
      },
      ensureGroupDetailValid: (): void => {
        this.ensureGroupDetailValid();
      },
      uploadSongsToCloud: (ids: string[]): Promise<CloudAudioActionResult> =>
        this.vm.cloudAudio.uploadSongsToCloud(ids),
      uploadableSongIds: (ids: string[]): string[] =>
        filterLocalOnlyUploadable(ids,
          (id: string): Song | undefined => this.vm.songById(id),
          this.vm.cloudBadge),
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
      deleteConnections: (ids: string[]): Promise<void> => this.deleteNasConnections(ids),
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
      getUIContext: (): UIContext => this.getUIContext()
    };
    return new SelectionActionController(host);
  }

  /** NAS 在线元数据队列：只在可见范围触发，结果只回写内存中的 Song。 */
  private ensureNasMetadataController(): void {
    if (this.nasMetadata !== undefined) {
      return;
    }
    const host: WebDavOnlineMetadataHost = {
      resolveSource: (connectionId: string, remotePath: string) =>
        this.vm.nasImporter.resolveStreamSource(connectionId, remotePath),
      saveCover: (songId: string, pixelMap: image.PixelMap): Promise<string> =>
        this.vm.saveOnlineCover(songId, pixelMap),
      onMetadata: (target: WebDavOnlineMetadataTarget,
        result: WebDavOnlineMetadataResult): void => {
        if (!this.nasAdapter.applyMetadata(target, result)) {
          return;
        }
        const current: Song | undefined = this.vm.currentSong();
        const isCurrent: boolean = current !== undefined && current.id === target.songId;
        if (result.coverPath.length > 0 && isCurrent) {
          this.vm.notifyOnlineCoverChanged();
        }
        if (this.vm.isOnlinePlayback() && isCurrent && current !== undefined &&
          this.vm.lyricsLines.length === 0 && !this.vm.lyricsLoading) {
          this.vm.lyrics.clearOnlineLyricsMiss(target.songId);
          this.vm.lyrics.ensureLyricsForCurrent();
        }
        if (this.state.viewMode === LibraryView.NAS && this.isDetailView()) {
          // 元数据只更新行内容，保持当前显示顺序；仅手动排序/刷新/搜索变化才重排。
          this.notifyNasMetadataRow(target.songId);
        }
      },
      onFailed: (target: WebDavOnlineMetadataTarget): void => {
        this.nasAdapter.markMetadataAttempted(target.songId);
      }
    };
    this.nasMetadata = new WebDavOnlineMetadataController(host);
  }

  private ensureNasMetadataForRange(first: number, last: number): void {
    if (this.nasMetadata === undefined || first < 0) {
      return;
    }
    const songs: Song[] = this.detailSources[LibraryView.NAS].toArray();
    if (songs.length === 0) {
      return;
    }
    const start: number = Math.max(0, first);
    const end: number = Math.min(songs.length - 1, last + 4);
    const targets: WebDavOnlineMetadataTarget[] = [];
    for (let i = start; i <= end; i++) {
      const target: WebDavOnlineMetadataTarget | undefined = this.nasAdapter.metadataTarget(songs[i]);
      if (target !== undefined) {
        targets.push(target);
      }
    }
    if (targets.length > 0) {
      this.nasMetadata.ensure(targets);
    }
  }

  aboutToAppear(): void {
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
        this.downloadNasSong(song);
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
      uploadSongsToCloud: (songIds: string[]): Promise<CloudAudioActionResult> =>
        this.vm.cloudAudio.uploadSongsToCloud(songIds),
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
        this.confirmBlockSong(song);
      }
    });
    this.indexTouch.bind({
      getActiveLetter: (mode: number): string => this.state.pageActiveLetters[mode],
      setActiveLetter: (mode: number, letter: string): void => {
        this.setActiveLetter(mode, letter);
      },
      applyJump: (mode: number, letter: string, detail: boolean): void => {
        this.applyIndexJump(mode, letter, detail);
      }
    });
    this.pageNav.bind({
      getPageIndex: (): number => this.pageIndex,
      setPageIndex: (value: number): void => {
        this.pageIndex = value;
      },
      setClickMorphTarget: (value: number): void => {
        this.clickMorphTarget = value;
      },
      setDockReveal: (value: number): void => {
        this.dockReveal = value;
      },
      setReturnFromLyrics: (value: boolean): void => {
        this.returnFromLyrics = value;
      },
      setReturnProgress: (value: number): void => {
        this.returnProgress = value;
      },
      setMorphActive: (value: boolean): void => {
        this.morphActive = value;
      },
      setMiniCoverHidden: (value: boolean): void => {
        this.miniCoverHidden = value;
      },
      setCoverMorph: (value: number): void => {
        this.coverMorph = value;
      },
      setOpenProgress: (value: number): void => {
        this.openProgress = value;
      },
      playerCoverSize: (): number => this.playerCoverFrame.size,
      miniCoverSize: (): number => this.miniCoverFrame.size,
      isSideBySide: (): boolean => this.sideBySide(),
      isCoverTransitionActive: (): boolean => this.openProgress >= 0 || this.returnProgress >= 0 ||
        this.morphActive || this.clickMorphTarget >= 0,
      startOpenHero: (): void => {
        this.startOpenHero();
      },
      changeSwiperIndex: (index: number, animated: boolean): void => {
        this.swiperController.changeIndex(index, animated);
      },
      getUIContext: (): UIContext => this.getUIContext()
    });
    this.gridMetrics.bind({
      contentWidthVp: (): number => this.layoutWidthVp(),
      isWide: (): boolean => this.isWide,
      hasIndexLetters: (mode: number): boolean => this.indexLetters(mode).length > 0,
      detailPaddingRight: (): number => this.detailPaddingRight(this.state.viewMode)
    });
    this.applyThemeMode();
    this.vm.setUIContext(this.getUIContext());
    const host: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.vm.init(host);
    this.ensureNasMetadataController();
    CacheService.getInstance().loadDefaultArtwork().catch((err: BusinessError) => {
      noteFailure('Index', 'loadDefaultArtwork', err);
    });
    // 卡片冷启动可能在无 UI 时先完成 init，这里把音频回调重新绑定到 @Local 代理。
    this.vm.attachUI(this.getUIContext());
    this.state.sourceFilter = this.normalizeSourceFilter(
      CacheService.getInstance().getNumber(SOURCE_FILTER_KEY, SongSourceFilter.ALL));
    this.state.playlistSortMode = loadPlaylistSortMode(CacheService.getInstance());
    this.state.playlistSortAscending = loadPlaylistSortAscending(CacheService.getInstance());
    this.state.groupSortAscending = loadGroupSortAscending(CacheService.getInstance());
    this.state.detailSortModes = loadDetailSortModes(CacheService.getInstance());
    this.state.detailSortAscending = loadDetailSortAscending(CacheService.getInstance());
    this.onListInputChanged();
    this.state.listRowsLayout = CacheService.getInstance().getBoolean(LIST_ROWS_LAYOUT_KEY, true);
    this.fullTabOrder = this.loadTabOrder();
    this.applyNasTabVisibility();
    this.state.viewMode = this.state.tabOrder.length > 0 ? this.state.tabOrder[0] : LibraryView.SONGS;
    this.initialTabsIndex = 0;
    this.lastNonNasMode = this.firstNonNasMode();
    this.initSafeTop();
    this.initKeyboardWatcher();
    this.dockReveal = this.dockTarget(this.pageIndex);
    this.vm.setLibraryListVisible(this.pageIndex === 0 && this.sheet.active !== SheetKind.SETTINGS);
    this.onPlayerOpenRequest();
    this.openExternalLyricsPicker();
    this.delayedUiTasks.schedule(() => {
      this.maybeEnterSoleNasConnection();
    }, 0);
  }

  onPageShow(): void {
    // 从系统选择器/设置页返回时修复可能卡住的导入状态，并继续处理分享队列。
    this.vm.cloudLibrary.refreshSourceFilterAvailable();
    this.onListInputChanged();
    this.vm.importer.recoverStaleImportState();
    this.vm.importer.drainExternalImports();
    this.openExternalLyricsPicker();
    this.vm.onPageShown();
    if (this.sideBySide() ? this.pageIndex > 0 : this.pageIndex === 2) {
      this.vm.lyrics.ensureLyricsForCurrent();
    }
  }

  /** 目标设备接续后自动进入播放页；冷启动时值先于组件创建写入，@Monitor 不会触发，这里补一次。*/
  @Monitor('vm.playerOpenSeq')
  onPlayerOpenRequest(mon?: IMonitor): void {
    const seq: number = this.vm.playerOpenSeq;
    if (seq <= 0 || seq === this.handledPlayerOpenSeq) {
      return;
    }
    this.handledPlayerOpenSeq = seq;
    // 接续可从后台触发：设置页/底部面板可能仍处于打开状态，先收起再进播放页。
    // 否则播放页与播控会被覆盖层挡住。
    this.dismissOverlaysForPlayerOpen();
    this.delayedUiTasks.schedule(() => {
      this.pageNav.toPage(1);
    }, 0);
  }

  /** 接续打开播放页前收起覆盖层：设置页关闭时与返回键路径一致地刷新屏蔽名单缓存，根层底部面板一并关闭。*/
  private dismissOverlaysForPlayerOpen(): void {
    if (this.sheet.active !== SheetKind.NONE) {
      this.sheet.close();
    }
  }

  @Monitor('vm.externalLyricsSeq')
  onExternalLyricsRequest(): void {
    this.openExternalLyricsPicker();
  }

  /** 外部 .lrc：收起旧弹层并打开歌曲选择面板；冷启动由 aboutToAppear/onPageShow 主动补一次。 */
  private openExternalLyricsPicker(): void {
    const seq: number = this.vm.externalLyricsSeq;
    if (seq <= 0 || seq === this.handledExternalLyricsSeq) {
      return;
    }
    this.handledExternalLyricsSeq = seq;
    const uri: string = this.vm.externalLyricsUri;
    const fileName: string = this.vm.externalLyricsFileName;
    if (uri.length === 0) {
      return;
    }
    this.vm.clearExternalLyrics();
    const open = (): void => {
      this.sheet.lyricsApplyUri = uri;
      this.sheet.lyricsApplyFileName = fileName;
      this.sheet.show(SheetKind.LYRICS_APPLY, SheetKind.NONE);
    };
    if (this.sheet.active === SheetKind.LYRICS_APPLY) {
      open();
      return;
    }
    if (this.sheet.active !== SheetKind.NONE) {
      this.sheet.close();
    }
    this.sheet.requestOpen(open);
  }

  private toast(message: string, duration: number = TOAST_DEFAULT_MS): void {
    showAppToast(this.getUIContext(), message, duration);
  }

  /** 切换全局列表布局并持久化；歌曲页、二级页与分类根列表共用同一状态。*/
  private toggleListLayout(): void {
    // 切换期间保留 songsVisibleFirst，GridSurface 会按它恢复顶部位置。
    this.layoutSwitching = true;
    this.state.listRowsLayout = !this.state.listRowsLayout;
    CacheService.getInstance().putBoolean(LIST_ROWS_LAYOUT_KEY, this.state.listRowsLayout);
    if (this.layoutSwitchTimer >= 0) {
      clearTimeout(this.layoutSwitchTimer);
    }
    this.layoutSwitchTimer = setTimeout(() => {
      this.layoutSwitchTimer = -1;
      this.getUIContext().animateTo({ duration: Theme.D_PRESS, curve: Theme.EASE }, () => {
        this.layoutSwitching = false;
      });
    }, LIST_LAYOUT_SETTLE_MS);
  }

  aboutToDisappear(): void {
    this.searchDebouncer.cancel();
    this.indexTouch.dispose();
    this.pageNav.dispose();
    this.delayedUiTasks.dispose();
    this.tabReorderGuard = false;
    this.tabAnimationDuration = TAB_ANIMATION_DURATION_MS;
    if (this.layoutSwitchTimer >= 0) {
      clearTimeout(this.layoutSwitchTimer);
      this.layoutSwitchTimer = -1;
    }
    if (this.nasDetailReconcileTimer >= 0) {
      clearTimeout(this.nasDetailReconcileTimer);
      this.nasDetailReconcileTimer = -1;
    }
    this.nasDetailDirty = false;
    this.layoutSwitching = false;
    this.dataSourceSync.dispose();
    this.windowController.dispose();
    if (this.nasMetadata !== undefined) {
      this.nasMetadata.dispose();
      this.nasMetadata = undefined;
    }
  }

  /** 根布局尺寸变化：窗口内容区是列表、播放页与弹窗的唯一尺寸来源。 */
  private applyWindowSize(widthVp: number, heightVp: number): void {
    this.windowController.applyWindowSize(widthVp, heightVp);
  }

  private layoutWidthVp(): number {
    return this.windowController.layoutWidthVp();
  }

  private layoutHeightVp(): number {
    return this.windowController.layoutHeightVp();
  }

  /** 折叠展开时自动切换为双列：若正停在歌词页（第 2 页），归一化到播放页。*/
  @Monitor('appState.foldExpanded')
  onFoldExpandedChanged(mon?: IMonitor): void {
    this.normalizeSideBySidePage();
  }

  /** 双列：平板横屏，或大折叠展开（宽度需达到 isWide）。*/
  private sideBySide(): boolean {
    return this.windowController.sideBySide();
  }

  /** 旋转进入横屏分栏时，歌词页索引归一为播放页，避免停留在第 2 页状态。*/
  private normalizeSideBySidePage(): void {
    if (!this.sideBySide() || this.pageIndex !== 2) {
      return;
    }
    this.pageIndex = 1;
    this.coverMorph = 0;
    this.morphActive = false;
    this.clickMorphTarget = -1;
    this.returnFromLyrics = false;
  }

  private applyThemeMode(): void {
    this.windowController.applyThemeMode();
  }

  @Monitor('appState.appColorMode')
  onColorModeChange(mon?: IMonitor): void {
    this.applyThemeMode();
  }

  /** 返回手势：优先关闭覆盖层，其次退出播放页并保留底层二级页/搜索状态；设置页返回到音乐列表，避免直接退出应用。*/
  onBackPress(): boolean {
    if (this.vm.nasImporter.authPromptVisible) {
      // 键盘弹起时第一次返回只收键盘，保留登录框；再次返回才关闭。
      if (this.vm.nasImporter.authPromptEditing || this.keyboardHeight > 0) {
        this.getUIContext().getFocusController().clearFocus();
        return true;
      }
      this.vm.nasImporter.cancelAuthPrompt();
      return true;
    }
    if (this.sheet.active === SheetKind.SETTINGS) {
      if (this.settingsController.back()) {
        return true;
      }
      this.closeSettings();
      return true;
    }
    if (this.sheet.active === SheetKind.CREATE) {
      this.picker.cancelCreateSheet();
      return true;
    }
    if (this.sheet.active === SheetKind.SONG_ACTIONS) {
      if (this.sheet.lyricsMenu) {
        if (this.sheet.lyricsSubmenu !== LyricsSubmenu.NONE) {
          this.sheet.lyricsSubmenu = LyricsSubmenu.NONE;
          return true;
        }
        if (this.sheet.lyricsMenuStandalone) {
          this.sheet.close();
        }
        this.sheet.lyricsMenuStandalone = false;
        this.sheet.lyricsMenu = false;
        this.sheet.lyricsSubmenu = LyricsSubmenu.NONE;
        this.sheet.lyricsSourceLoading = '';
        return true;
      }
      this.sheet.close();
      return true;
    }
    if (this.sheet.active !== SheetKind.NONE) {
      const parent: SheetKind = this.sheet.parent;
      this.sheet.parent = SheetKind.NONE;
      if (parent === SheetKind.NONE) {
        this.sheet.close();
      } else {
        this.sheet.show(parent, SheetKind.NONE);
      }
      return true;
    }
    // 播放页在最上层：返回手势先退出播放页，保留底层二级页/搜索结果状态。
    if (this.pageIndex > 0) {
      this.pageNav.toPage(0);
      return true;
    }
    if (this.state.showSearchBar) {
      this.closeSearch();
      return true;
    }

    if (this.selection.manageMode) {
      this.exitManage();
      return true;
    }
    if (this.isSoleNasConnectionRoot()) {
      return false;
    }
    if (this.isDetailView()) {
      this.closeDetailView();
      return true;
    }
    return false;
  }

  /** 监听软键盘高度，用于把新建歌单面板顶到键盘上方。*/
  private initKeyboardWatcher(): void {
    this.windowController.initKeyboardWatcher();
  }

  /** 读取状态栏高度，避免各页写死 44vp 在不同设备上偏高或偏低。*/
  private initSafeTop(): void {
    this.windowController.initSafeTop();
  }

  private hasCurrent(): boolean {
    return this.vm.currentSong() !== undefined;
  }

  private currentSongId(): string {
    const song: Song | undefined = this.vm.currentSong();
    return song !== undefined ? song.id : '';
  }

  private currentTitle(): string {
    const song: Song | undefined = this.vm.currentSong();
    return song !== undefined ? I18n.displaySongTitle(song.title) : '';
  }

  private currentArtist(): string {
    const song: Song | undefined = this.vm.currentSong();
    return song !== undefined ? I18n.displayArtist(song.artist) : '';
  }

  private currentCover(): string {
    const song: Song | undefined = this.vm.currentSong();
    return song !== undefined ? song.coverPath : '';
  }

  private coverVersionForUi(): number {
    return this.vm.coverVersion;
  }

  private currentCoverForUi(): string {
    return this.currentCover();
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

  private backgroundSongId(): string {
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

  // ---------------- 搜索 / 分组 ----------------

  private isSearching(): boolean {
    return this.state.appliedSearchText.trim().length > 0;
  }

  /** 搜索输入：显示即时更新，全库筛选延迟 150ms 合并。*/
  private onSearchInput(value: string): void {
    this.state.searchText = value;
    this.searchDebouncer.schedule(() => {
      if (this.state.appliedSearchText !== this.state.searchText) {
        this.state.appliedSearchText = this.state.searchText;
      }
    });
  }

  /** 清空搜索：输入与已应用文本同时清理，避免残留旧筛选。*/
  private clearSearchText(): void {
    this.searchDebouncer.cancel();
    this.state.searchText = '';
    if (this.state.appliedSearchText.length > 0) {
      this.state.appliedSearchText = '';
    }
  }

  private currentUiKey(): string {
    const favorite: Playlist | undefined = this.vm.playlistManager.getPlaylist(FAVORITE_PLAYLIST_ID);
    const favoriteCount: number = favorite !== undefined ? favorite.songIds.length : 0;
    return `${this.state.viewMode}|${this.vm.currentIndex}|${this.currentSongId()}|${this.backgroundSongId()}|` +
      `${favoriteCount}|${this.vm.coverVersion}|${this.selection.manageMode}|` +
      `${this.selection.selectedIds.join(',')}`;
  }

  /** 把 @Trace 数据的即时派生结果同步进 LazyForEach 数据源；内容未变化时跳过。 */
  private syncSources(): void {
    this.dataSourceSync.syncSources();
    if (this.state.viewMode === LibraryView.NAS) {
      this.rebuildNasDetailIndex();
    }
  }

  private syncVisibleItemStates(): void {
    this.dataSourceSync.syncVisibleItemStates();
  }

  private rebuildNasDetailIndex(): void {
    this.nasDetailIndexById = new Map<string, number>();
    const songs: Song[] = this.detailSources[LibraryView.NAS].toArray();
    for (let i = 0; i < songs.length; i++) {
      this.nasDetailIndexById.set(songs[i].id, i);
    }
  }

  /** 元数据只刷新目标行；数据源对象已过期时置脏，稍后统一校正。 */
  private notifyNasMetadataRow(songId: string): void {
    const live: Song | undefined = this.nasAdapter.currentSong(songId);
    const index: number | undefined = this.nasDetailIndexById.get(songId);
    if (live !== undefined && index !== undefined &&
      this.detailSources[LibraryView.NAS].getData(index) === live) {
      this.detailSources[LibraryView.NAS].notifyRange(index, index);
      return;
    }
    this.nasDetailDirty = true;
    this.scheduleNasDetailReconcile();
  }

  private scheduleNasDetailReconcile(): void {
    if (this.nasDetailReconcileTimer >= 0) {
      clearTimeout(this.nasDetailReconcileTimer);
    }
    this.nasDetailReconcileTimer = setTimeout(() => {
      this.nasDetailReconcileTimer = -1;
      this.flushNasDetailReconcile();
    }, NAS_DETAIL_RECONCILE_MS);
  }

  private flushNasDetailReconcile(): void {
    if (!this.nasDetailDirty) {
      return;
    }
    this.nasDetailDirty = false;
    if (this.state.viewMode !== LibraryView.NAS || !this.isDetailView()) {
      return;
    }
    const songs: Song[] = this.detailPresenter.detailSongs(LibraryView.NAS, true);
    this.detailSources[LibraryView.NAS].setItemsIfChanged(songs);
    this.rebuildNasDetailIndex();
    const first: number = Math.max(0, this.detailVisibleFirst[LibraryView.NAS]);
    const last: number = this.detailVisibleLast[LibraryView.NAS];
    this.detailSources[LibraryView.NAS].notifyRange(first, last);
  }

  @Monitor('state.viewMode','state.appliedSearchText','state.selectedPlaylistId','state.selectedGroupKeys','state.detailSortModes','state.detailSortAscending','appState.languageVersion')
  onListInputChanged(mon?: IMonitor): void {
    this.syncSources();
    this.syncVisibleItemStates();
  }

  /** 歌单结构变化：刷新数据源；Index 读取 @Trace 字段自动重渲染空状态。 */
  @Monitor('vm.playlistVersion')
  onPlaylistStructureChanged(mon?: IMonitor): void {
    this.syncSources();
    this.syncVisibleItemStates();
  }

  /** 云同步刷新 NAS 连接后重算标签；0→1 自动显示 NAS，1→0 自动隐藏。 */
  @Monitor('vm.nasConnectionsSeq')
  onNasConnectionsSynced(mon?: IMonitor): void {
    this.ensureGroupDetailValid();
    this.syncSources();
    this.syncVisibleItemStates();
    this.refreshNasTabsAfterConnectionsChanged();
  }

  /** 登录重试成功后控制器切到 BROWSE：此时补做 NAS 二级页入场。 */
  @Monitor('vm.nasImporter.view')
  onNasImporterViewChanged(mon?: IMonitor): void {
    if (this.vm.nasImporter.view !== WebDavImportView.BROWSE) {
      this.nasBrowseEntryHandledId = '';
      return;
    }
    this.enterNasBrowseAfterConnect(this.vm.nasImporter.activeConnectionId);
  }

  private normalizeSourceFilter(value: number): number {
    return normalizeSourceFilter(value);
  }

  /** 来源变化：持久化并让所有列表缓存失效后重建当前页。*/
  @Monitor('state.sourceFilter')
  onSourceFilterChanged(mon?: IMonitor): void {
    CacheService.getInstance().putNumber(SOURCE_FILTER_KEY, this.state.sourceFilter);
    this.invalidateBlockedListCaches();
    this.onListInputChanged();
  }

  /** 云端可用性变化：重算来源过滤，立即显示/隐藏入口并刷新当前列表。 */
  @Monitor('vm.cloudSourceFilterAvailable')
  onCloudSourceFilterAvailableChanged(mon?: IMonitor): void {
    this.invalidateBlockedListCaches();
    this.onListInputChanged();
    this.refreshMetaSongReference();
  }

  /** 屏蔽名单变化时同步刷新播放页专辑/歌手菜单的计数。 */
  @Monitor('vm.blockedIds')
  onBlockedIdsChangedForMeta(mon?: IMonitor): void {
    this.refreshMetaSongReference();
  }

  /** 单击来源入口：全部 → 本地 → 云端 → 全部。*/
  private cycleSourceFilter(): void {
    const next: number = nextSourceFilter(this.state.sourceFilter);
    this.state.sourceFilter = next;
    this.toast(I18n.t(sourceFilterToastKey(next)), TOAST_SHORT_MS);
  }

  private toggleGroupSort(): void {
    const mode: number = this.state.viewMode;
    const next: boolean[] = this.state.groupSortAscending.slice();
    next[mode] = !next[mode];
    this.state.groupSortAscending = next;
    saveGroupSortAscending(CacheService.getInstance(), next);
    this.syncSources();
    this.syncVisibleItemStates();
  }

  private matchesSource(song: Song): boolean {
    return songMatchesSource(song, this.state.sourceFilter);
  }

  private applySourceFilter(songs: Song[]): Song[] {
    if (!this.vm.cloudSourceFilterAvailable) {
      // 云同步关闭/未登录：本地模式，cloudOnly 在列表、详情与计数中统一隐藏。
      return songs.filter((song: Song): boolean => !song.cloudOnly);
    }
    if (this.state.sourceFilter === SongSourceFilter.ALL) {
      return songs;
    }
    return songs.filter((song: Song) => this.matchesSource(song));
  }

  /** 列表输入变化：派生即时重算，只需让可见项重新取状态。*/
  private invalidateBlockedListCaches(): void {
    this.dataSourceSync.invalidate();
  }

  private refreshBlockedSources(): void {
    this.invalidateBlockedListCaches();
    this.onListInputChanged();
  }

  @Monitor('vm.libraryVersion')
  onLibraryChanged(mon?: IMonitor): void {
    this.refreshSongReferences();
    this.invalidateBlockedListCaches();
    this.onListInputChanged();
  }

  /** 歌曲数组被整体替换但未推进版本时，兜底同步 LazyForEach 数据源。 */
  @Monitor('vm.songs')
  onSongsChanged(mon?: IMonitor): void {
    this.syncSources();
  }

  /** 歌单数组被整体替换但未推进版本时，兜底同步列表。 */
  @Monitor('vm.playlists')
  onPlaylistsReplaced(mon?: IMonitor): void {
    this.syncSources();
    this.syncVisibleItemStates();
  }

  /** 屏蔽名单数组替换：派生列表和歌单摘要一起失效。 */
  @Monitor('vm.blockedIds')
  onBlockedIdsReplaced(mon?: IMonitor): void {
    this.refreshBlockedSources();
  }

  /** 云端封面分批恢复：只通知可见行刷新，避免整表重建导致滚动/切标签卡顿。*/
  @Monitor('vm.coverVersion')
  onCoverVersionChanged(mon?: IMonitor): void {
    this.syncVisibleItemStates();
    this.scheduleGroupCoverRefresh();
    this.schedulePlaylistCoverRefresh();
  }

  /** 云端下载/同步状态变化：刷新可见歌曲项的下载 loading 与云角标。 */
  @Monitor('vm.cloudBadge', 'vm.cloudAudioDownloadingIds')
  onCloudSyncStatusChanged(mon?: IMonitor): void {
    // 云角标变化不一定改变 currentUiKey，强制让可见项重取角标状态。
    this.dataSourceSync.invalidate();
    this.syncVisibleItemStates();
  }

  /** 歌单根列表可见时，节流刷新卡片封面与摘要（首曲封面可能异步补齐）。 */
  private schedulePlaylistCoverRefresh(): void {
    this.dataSourceSync.schedulePlaylistCoverRefresh();
  }

  /** 当前在歌手/专辑/文件夹根列表时，节流触发分组重建以刷新分组封面。 */
  private scheduleGroupCoverRefresh(): void {
    this.dataSourceSync.scheduleGroupCoverRefresh();
  }

  /** 曲库变化后刷新菜单冻结歌曲的引用与分组统计。 */
  private refreshMetaSongReference(): void {
    const metaSong: Song | undefined = this.sheet.metaSong;
    if (metaSong === undefined) {
      return;
    }
    const live: Song | undefined = this.vm.songById(metaSong.id);
    if (live === undefined) {
      if (this.sheet.active === SheetKind.SONG_META ||
        this.sheet.active === SheetKind.GROUP_SONGS) {
        this.sheet.close();
      }
      return;
    }
    this.sheet.metaSong = live;
    this.sheet.metaAlbumKey = groupKeyOfSong(live, LibraryView.ALBUMS);
    this.sheet.metaArtistKey = groupKeyOfSong(live, LibraryView.ARTISTS);
    this.sheet.metaAlbumCount = this.groupSongCount(LibraryView.ALBUMS, this.sheet.metaAlbumKey);
    this.sheet.metaArtistCount = this.groupSongCount(LibraryView.ARTISTS, this.sheet.metaArtistKey);
  }

  /** 曲库变化后把操作面板/歌曲信息持有的 Song 换成曲库中的最新对象。*/
  private refreshSongReferences(): void {
    if (this.sheet.actionSong !== undefined) {
      const liveAction: Song | undefined = this.vm.songById(this.sheet.actionSong.id);
      if (liveAction !== undefined) {
        this.sheet.actionSong = liveAction;
      }
    }
    this.refreshMetaSongReference();
    if (this.sheet.infoSong.id.length === 0) {
      return;
    }
    const liveInfo: Song | undefined = this.vm.songById(this.sheet.infoSong.id);
    if (liveInfo !== undefined) {
      this.sheet.infoSong = liveInfo;
      return;
    }
    // 歌曲已被同步删除：关闭歌曲信息面板，避免继续展示已删除对象。
    if (this.sheet.active === SheetKind.SONG_INFO) {
      this.sheet.close();
    }
  }

  /** 列表页可见性变化：播放页/设置页停留时暂缓统计排序与列表重建。*/
  @Monitor('pageIndex','sheet.active')
  onLibraryVisibilityChanged(mon?: IMonitor): void {
    this.vm.setLibraryListVisible(this.pageIndex === 0 && this.sheet.active !== SheetKind.SETTINGS);
    if (this.sheet.active === SheetKind.NONE && this.state.viewMode === LibraryView.NAS) {
      this.vm.nasImporter.refreshConnections();
      this.ensureGroupDetailValid();
      this.syncSources();
      this.syncVisibleItemStates();
      this.refreshNasTabsAfterConnectionsChanged();
    }
  }

  @Monitor('state.listRowsLayout')
  onLayoutChanged(mon?: IMonitor): void {
    this.songsSource.reload();
    for (let i = 0; i < this.detailSources.length; i++) {
      this.detailSources[i].reload();
    }
  }

  // ---- 派生：直接读取 @Trace 数据即时计算，build 读取即建立 V2 依赖 ----

  private filteredSongs(mode: number = this.state.viewMode): Song[] {
    return this.listPresenter.filteredSongs(mode);
  }

  /** 本地曲库是否为空；读取歌曲数组，云同步合并首批歌曲后空态自动切到列表。 */
  private isLibraryEmpty(): boolean {
    return this.vm.songs.length === 0;
  }

  /** 上传云端入口仅在已登录且云同步开关开启时可用。 */
  private cloudUploadAvailable(): boolean {
    return this.vm.cloudSourceFilterAvailable && this.appState.cloudSyncEnabled;
  }

  private currentSongUploadable(): boolean {
    return this.cloudUploadAvailable() &&
      isLocalOnlyUploadable(this.vm.currentSong(), this.vm.cloudBadge);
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

  private buildGroups(mode: number = this.state.viewMode): SongGroup[] {
    return this.listPresenter.buildGroups(mode);
  }

  private playAllSongsForView(): Song[] {
    return this.listPresenter.playAllSongsForView();
  }

  private playAllCountForView(): number {
    return this.listPresenter.playAllCountForView();
  }

  private playAllFromCurrentDisplay(): void {
    if (this.state.viewMode === LibraryView.NAS) {
      return;
    }
    const songs: Song[] = this.playAllSongsForView();
    if (songs.length === 0) {
      return;
    }
    this.vm.playSongs(songs);
  }

  private indexLetters(mode: number = this.state.viewMode): string[] {
    const next: string[] = this.listPresenter.indexLetters(mode);
    if (mode < 0 || mode >= this.indexLettersCache.length) {
      return next;
    }
    // 内容不变时复用同一数组：滚动中切换高亮字母会重算页面参数，新数组会让 AlphabetIndexer 重置条目。
    const prev: string[] = this.indexLettersCache[mode];
    if (sameStringArray(prev, next)) {
      return prev;
    }
    this.indexLettersCache[mode] = next;
    return next;
  }

  /** 二级页首字母：仅在详情页显式按歌名排序时显示，避免同字母歌曲不连续。*/
  private detailIndexLetters(mode: number): string[] {
    return this.detailPresenter.detailIndexLetters(mode,
      mode === LibraryView.NAS ? this.detailSources[LibraryView.NAS].toArray() : undefined);
  }

  /** 二级页索引侧基础预留：索引可见时为索引槽宽度，否则为页面留白。 */
  private detailPaddingRight(mode: number): number {
    return this.detailIndexLetters(mode).length > 0
      ? INDEX_BAR_RESERVED_WIDTH : Theme.PAGE_PADDING;
  }

  /** 二级页点击字母：使用首字母下标缓存，避免每次拖动都扫描全列表。*/
  private jumpToDetailLetterNow(mode: number, letter: string): void {
    const target: number = this.detailPresenter.detailLetterFirstIndex(mode, letter,
      mode === LibraryView.NAS ? this.detailSources[LibraryView.NAS].toArray() : undefined);
    if (target < 0) {
      return;
    }
    try {
      this.detailScrollers[mode].scrollToIndex(target, false, ScrollAlign.START);
    } catch (err) { // silent-ok: 字母定位失败时保持当前滚动位置
    }
  }

  private gridSongs(): Song[] {
    return this.listPresenter.gridSongs();
  }

  /** 根列表可见范围：歌曲页联动网格字母索引，分组页联动分组首字母。 */
  private onRootVisibleRange(mode: number, first: number, last: number): void {
    if (mode === LibraryView.SONGS) {
      this.songsVisibleFirst = first;
      this.songsVisibleLast = last;
      this.onGridScrollIndex(first);
      return;
    }
    const groups: SongGroup[] = this.buildGroups(mode);
    let visibleFirst: number = first;
    let visibleLast: number = last;
    if (mode === LibraryView.NAS && groups.length > 0) {
      // NAS 根列表末尾有「添加连接」磁贴，不能保存成连接数组下标。
      const maxIndex: number = groups.length - 1;
      visibleFirst = Math.min(first, maxIndex);
      visibleLast = Math.min(last, maxIndex);
    }
    this.rootVisibleFirst[mode] = visibleFirst;
    this.rootVisibleLast[mode] = visibleLast;
    if (this.indexTouch.isTouching() || this.indexTouch.isScrollGuarded()) {
      return;
    }
    if (visibleFirst < 0 || visibleFirst >= groups.length) {
      return;
    }
    const groupedByName: boolean = isInitialGroupedMode(mode);
    const letter: string = groupedByName ? PinyinHelper.initial(groups[visibleFirst].title) : groups[visibleFirst].key;
    this.indexTouch.scheduleActiveLetter(mode, letter);
  }

  private onGridScrollIndex(start: number): void {
    if (this.indexTouch.isTouching() || this.indexTouch.isScrollGuarded()) {
      return;
    }
    if (this.indexLetters(LibraryView.SONGS).length === 0) {
      return;
    }
    const index: number = start;
    if (index < 0 || index >= this.songsSource.totalCount()) {
      return;
    }
    const song: Song = this.songsSource.getData(index);
    if (song === undefined) {
      return;
    }
    const letter: string = PinyinHelper.initial(song.title);
    this.indexTouch.scheduleActiveLetter(LibraryView.SONGS, letter);
  }

  private onPlaylistScrollIndex(start: number, last: number): void {
    const items: Playlist[] = this.visiblePlaylists();
    // 末尾还有一个「新建歌单」磁贴；恢复位置时不能保存越界索引。
    this.rootVisibleFirst[LibraryView.PLAYLISTS] =
      items.length > 0 ? Math.min(start, items.length - 1) : 0;
    this.rootVisibleLast[LibraryView.PLAYLISTS] =
      items.length > 0 ? Math.min(last, items.length - 1) : 0;
    if (this.indexTouch.isTouching() || this.indexTouch.isScrollGuarded()) {
      return;
    }
    if (this.indexLetters(LibraryView.PLAYLISTS).length === 0) {
      return;
    }
    const index: number = start;
    if (index < 0 || index >= items.length) {
      return;
    }
    const playlist: Playlist = items[index];
    // 置顶收藏无字母归属，保持当前高亮。
    if (playlist.id === FAVORITE_PLAYLIST_ID) {
      return;
    }
    const letter: string = PinyinHelper.initial(I18n.displayPlaylistName(playlist));
    this.indexTouch.scheduleActiveLetter(LibraryView.PLAYLISTS, letter);
  }

  private scrollToGridGroup(groups: SongGroup[], groupIndex: number, smooth: boolean = true): void {
    if (groupIndex < 0 || groupIndex >= groups.length) {
      return;
    }
    let songIndex: number = 0;
    for (let i = 0; i < groupIndex; i++) {
      songIndex += groups[i].songs.length;
    }
    try {
      this.pageScrollers[LibraryView.SONGS].scrollToIndex(songIndex, smooth, ScrollAlign.START);
    } catch (err) { // silent-ok: 分组定位失败时保持当前滚动位置
    }
  }

  /** 实际执行索引定位；不修改高亮，由松手/非触摸路径统一提交。*/
  private applyIndexJump(mode: number, letter: string, detail: boolean): void {
    if (detail) {
      this.jumpToDetailLetterNow(mode, letter);
      return;
    }
    if (mode === LibraryView.PLAYLISTS) {
      this.jumpToPlaylistLetterNow(letter);
      return;
    }
    const groups: SongGroup[] = this.buildGroups(mode);
    const groupedByName: boolean = isInitialGroupedMode(mode);
    let target: number = -1;
    for (let i = 0; i < groups.length; i++) {
      const key: string = groupedByName ? PinyinHelper.initial(groups[i].title) : groups[i].key;
      if (key === letter) {
        target = i;
        break;
      }
      if (target < 0 && letter !== '#' && key > letter) {
        target = i;
      }
    }
    if (target >= 0) {
      if (mode === LibraryView.SONGS) {
        this.scrollToGridGroup(groups, target, false);
      } else {
        this.scrollToGroup(mode, groups, target, false);
      }
    }
  }

  /** 歌单页按名称首字母跳转；置顶的「我的收藏」不参与字母定位。*/
  private jumpToPlaylistLetterNow(letter: string): void {
    const items: Playlist[] = this.visiblePlaylists();
    const start: number = items.length > 0 && items[0].id === FAVORITE_PLAYLIST_ID ? 1 : 0;
    let target: number = -1;
    for (let i = start; i < items.length; i++) {
      const key: string = PinyinHelper.initial(I18n.displayPlaylistName(items[i]));
      if (key === letter) {
        target = i;
        break;
      }
      if (target < 0 && letter !== '#' && key > letter) {
        target = i;
      }
    }
    if (target >= 0) {
      this.scrollToFlatIndex(LibraryView.PLAYLISTS, target, false);
    }
  }

  /** 歌手/专辑/文件夹根页：每组一行，点击进入二级歌曲页。*/
  private isGroupListMode(mode: number = this.state.viewMode): boolean {
    return mode === LibraryView.ARTISTS || mode === LibraryView.ALBUMS ||
      mode === LibraryView.FOLDERS || mode === LibraryView.NAS;
  }

  /** 歌手/专辑/文件夹二级页是否打开。*/
  private isGroupDetail(mode: number = this.state.viewMode): boolean {
    return this.isGroupListMode(mode) && this.state.selectedGroupKeys[mode].length > 0;
  }

  /** 歌手/专辑/文件夹/歌单共用同一套二级页。*/
  private isDetailView(mode: number = this.state.viewMode): boolean {
    return this.isPlaylistDetail() || this.isGroupDetail(mode);
  }

  private setActiveLetter(mode: number, letter: string): void {
    const next: string[] = this.state.pageActiveLetters.slice();
    next[mode] = letter;
    this.state.pageActiveLetters = next;
  }

  /** 打开分组二级页；与歌单详情保持同一套状态。*/
  private openGroup(group: SongGroup): void {
    if (this.state.viewMode === LibraryView.NAS) {
      this.openNasConnection(group);
      return;
    }
    this.getUIContext().getFocusController().clearFocus();
    const next: string[] = this.state.selectedGroupKeys.slice();
    next[this.state.viewMode] = group.key;
    this.state.selectedGroupKeys = next;
    if (this.state.viewMode === LibraryView.ALBUMS) {
      this.vm.trackNumbers.ensureForSongs(group.songs);
    }
    this.clearSearchText();
    this.state.showSearchBar = false;
    this.setActiveLetter(this.state.viewMode, '');
    this.detailVisibleFirst[this.state.viewMode] = 0;
    this.detailVisibleLast[this.state.viewMode] = 24;
    this.resetDetailScroll(this.state.viewMode);
  }

  private openNasConnection(group: SongGroup): void {
    const connection: WebDavConnection | undefined =
      this.nasAdapter.connectionForGroupKey(group.key, this.vm.nasImporter.connections);
    if (connection === undefined) {
      return;
    }
    if (this.vm.nasImporter.connectingConnectionId === connection.id) {
      return;
    }
    const token: number = ++this.nasOpenToken;
    this.getUIContext().getFocusController().clearFocus();
    if (this.selection.manageMode) {
      this.selection.exit();
    }
    this.vm.nasImporter.connectAndBrowse(connection).then(() => {
      if (token !== this.nasOpenToken) {
        return;
      }
      if (this.state.viewMode !== LibraryView.NAS ||
        this.vm.nasImporter.activeConnectionId !== connection.id ||
        this.vm.nasImporter.view !== WebDavImportView.BROWSE) {
        this.clearNasDetailKey();
        this.vm.nasImporter.closeBrowse();
        this.syncSources();
        this.syncVisibleItemStates();
        return;
      }
      this.enterNasBrowseAfterConnect(connection.id);
    }).catch((err: BusinessError) => {
      if (token !== this.nasOpenToken) {
        return;
      }
      noteFailure('Index', 'openNasConnection', err);
      this.clearNasDetailKey();
      this.vm.nasImporter.closeBrowse();
      this.syncSources();
      this.syncVisibleItemStates();
    });
  }

  /** 连接成功且仍停留在 NAS 浏览态时进入二级页；打开连接与登录重试共用，只执行一次。 */
  private enterNasBrowseAfterConnect(connectionId: string): void {
    if (connectionId.length === 0 ||
      this.state.viewMode !== LibraryView.NAS ||
      this.vm.nasImporter.activeConnectionId !== connectionId ||
      this.vm.nasImporter.view !== WebDavImportView.BROWSE ||
      this.nasBrowseEntryHandledId === connectionId) {
      return;
    }
    this.nasBrowseEntryHandledId = connectionId;
    const nextKeys: string[] = this.state.selectedGroupKeys.slice();
    nextKeys[LibraryView.NAS] = connectionId;
    this.state.selectedGroupKeys = nextKeys;
    this.applyNasEntrySortMode();
    this.setActiveLetter(LibraryView.NAS, '');
    this.detailVisibleFirst[LibraryView.NAS] = 0;
    this.detailVisibleLast[LibraryView.NAS] = 24;
    this.resetDetailScroll(LibraryView.NAS);
    if (this.nasMetadata !== undefined) {
      this.nasMetadata.reset();
    }
    this.clearSearchText();
    this.state.showSearchBar = false;
    this.syncSources();
    this.syncVisibleItemStates();
    this.ensureNasMetadataForRange(this.detailVisibleFirst[LibraryView.NAS],
      this.detailVisibleLast[LibraryView.NAS]);
  }

  private clearNasDetailKey(): void {
    this.nasBrowseEntryHandledId = '';
    const next: string[] = this.state.selectedGroupKeys.slice();
    next[LibraryView.NAS] = '';
    this.state.selectedGroupKeys = next;
    this.nasAdapter.resetBrowsing();
    if (this.nasMetadata !== undefined) {
      this.nasMetadata.reset();
    }
  }

  private closeNasDetail(): void {
    if (this.vm.nasImporter.currentPath !== '/') {
      this.clearSearchText();
      if (this.nasMetadata !== undefined) {
        this.nasMetadata.reset();
      }
      this.vm.nasImporter.goParent().then(() => {
        this.syncSources();
        this.syncVisibleItemStates();
      }).catch((err: BusinessError) => {
        noteFailure('Index', 'closeNasDetail', err);
      });
      return;
    }
    if (this.isSoleNasConnectionRoot()) {
      this.exitApplication();
      return;
    }
    this.vm.nasImporter.closeBrowse();
    this.clearNasDetailKey();
    this.clearSearchText();
    this.setActiveLetter(LibraryView.NAS, '');
    this.syncSources();
    this.syncVisibleItemStates();
  }

  private closeGroupDetail(): void {
    const next: string[] = this.state.selectedGroupKeys.slice();
    next[this.state.viewMode] = '';
    this.state.selectedGroupKeys = next;
    this.clearSearchText();
    this.setActiveLetter(this.state.viewMode, '');
  }

  /** 二级页返回：歌单详情与分组详情走同一入口。*/
  private closeDetailView(): void {
    if (this.state.viewMode === LibraryView.NAS) {
      this.closeNasDetail();
      return;
    }
    if (this.isPlaylistDetail()) {
      this.closePlaylist();
    } else {
      this.closeGroupDetail();
    }
  }

  /** 当前二级页对应的分组；根列表返回 undefined。mode 必须是页面自身的分类。*/
  private currentGroup(mode: number = this.state.viewMode): SongGroup | undefined {
    if (!this.isGroupDetail(mode)) {
      return undefined;
    }
    if (mode === LibraryView.NAS) {
      const key: string = this.state.selectedGroupKeys[LibraryView.NAS];
      if (key.length === 0 || this.vm.nasImporter.activeConnectionId !== key) {
        return undefined;
      }
      return this.nasAdapter.currentGroup(key, this.vm.nasImporter.activeConnectionName,
        this.vm.nasImporter.currentPath, this.vm.nasImporter.entries);
    }
    const groups: SongGroup[] = this.listPresenter.buildGroups(mode);
    for (let i = 0; i < groups.length; i++) {
      if (groups[i].key === this.state.selectedGroupKeys[mode]) {
        return groups[i];
      }
    }
    return undefined;
  }

  /** 平铺列表按条目滚动。*/
  private scrollToFlatIndex(mode: number, itemIndex: number, smooth: boolean = true): void {
    if (itemIndex < 0) {
      return;
    }
    try {
      this.pageScrollers[mode].scrollToIndex(itemIndex, smooth, ScrollAlign.START);
    } catch (err) { // silent-ok: 条目定位失败时保持当前滚动位置
    }
  }

  /** 根列表按分组行滚动：每组固定占一个列表项。*/
  private scrollToGroup(mode: number, groups: SongGroup[], index: number, smooth: boolean = true): void {
    if (index < 0 || index >= groups.length) {
      return;
    }
    this.scrollToFlatIndex(mode, index, smooth);
  }

  /** 定位失败：提示原因并驱动悬浮定位按钮短暂显示失败图标。 */
  private reportLocateFailure(messageKey: string): void {
    this.locateFailureVersion++;
    this.toast(I18n.t(messageKey), LOCATE_FAIL_FEEDBACK_MS);
  }

  /** 定位到当前播放歌曲：根分组页打开对应二级页，二级页内直接居中歌曲。*/
  private locateCurrentSong(): void {
    if (!this.hasCurrent()) {
      return;
    }
    const mode: number = this.state.viewMode;
    const currentId: string = this.currentSongId();
    if (mode === LibraryView.SONGS) {
      this.gridSongs();
      const flatIndex: number = this.listPresenter.flattenedIndexOf(currentId);
      if (flatIndex >= 0) {
        this.locateScrollTo(this.pageScrollers[mode], flatIndex, this.songsVisibleFirst,
          this.songsVisibleLast, this.songsSource.totalCount());
        return;
      }
      this.reportLocateFailure('current_song_not_in_list');
      return;
    }
    if (mode === LibraryView.PLAYLISTS) {
      this.locateInPlaylists();
      return;
    }
    if (this.isGroupDetail(mode)) {
      const index: number = this.detailSongIndex(currentId);
      if (index >= 0) {
        this.scrollDetailToSong(mode, index);
        return;
      }
      this.reportLocateFailure('current_song_not_in_list');
      return;
    }
    const groups: SongGroup[] = this.buildGroups(mode);
    for (let g = 0; g < groups.length; g++) {
      const songs: Song[] = groups[g].songs;
      for (let i = 0; i < songs.length; i++) {
        if (songs[i].id === currentId) {
          const groupKey: string = groups[g].key;
          this.openGroup(groups[g]);
          this.delayedUiTasks.schedule(() => {
            const index: number = this.detailSongIndex(currentId);
            if (index >= 0) {
              this.scrollDetailToSong(mode, index);
            } else if (this.isGroupDetail(mode) && this.state.selectedGroupKeys[mode] === groupKey) {
              this.reportLocateFailure('current_song_not_in_list');
            }
          }, DETAIL_SCROLL_DELAY_MS);
          return;
        }
      }
    }
    this.reportLocateFailure('current_song_not_in_list');
  }

  /** 歌单页定位：切到包含当前歌曲的歌单并居中；不在任何歌单内时提示。*/
  private locateInPlaylists(): void {
    const songId: string = this.currentSongId();
    let target: Playlist | undefined = undefined;
    for (let i = 0; i < this.vm.playlists.length; i++) {
      const playlist: Playlist = this.vm.playlists[i];
      if (playlist.songIds.indexOf(songId) >= 0) {
        target = playlist;
        break;
      }
    }
    if (target === undefined) {
      this.reportLocateFailure('current_song_not_in_any_playlist');
      return;
    }
    const targetId: string = target.id;
    if (this.state.selectedPlaylistId === targetId) {
      const index: number = this.detailSongIndex(songId);
      if (index >= 0) {
        this.scrollPlaylistSong(index);
      } else {
        this.reportLocateFailure('current_song_not_in_list');
      }
      return;
    }
    this.openPlaylist(targetId);
    this.delayedUiTasks.schedule(() => {
      const index: number = this.detailSongIndex(songId);
      if (index >= 0) {
        this.scrollPlaylistSong(index);
      } else if (this.isPlaylistDetail() && this.state.selectedPlaylistId === targetId) {
        this.reportLocateFailure('current_song_not_in_list');
      }
    }, DETAIL_SCROLL_DELAY_MS);
  }

  private scrollPlaylistSong(index: number): void {
    this.scrollDetailToSong(LibraryView.PLAYLISTS, index);
  }

  private detailSongIndex(songId: string): number {
    const songs: Song[] = this.detailSongs();
    for (let i = 0; i < songs.length; i++) {
      if (songs[i].id === songId) {
        return i;
      }
    }
    return -1;
  }

  private scrollDetailToSong(mode: number, index: number): void {
    this.locateScrollTo(this.detailScrollers[mode], index, this.detailVisibleFirst[mode],
      this.detailVisibleLast[mode], this.detailSongs().length);
  }

  /**
   * 定位滚动并居中。smooth 的 scrollToIndex 会加载并布局动画经过的每一项，
   * 远距离时先无动画跳到目标附近，等一次布局后再平滑居中，动画最多经过约一屏多。
   */
  private locateScrollTo(scroller: Scroller, target: number, first: number, last: number,
    total: number): void {
    const token: number = ++this.locateScrollToken;
    const plan: LocateScrollPlan = planLocateScroll(target, first, last, total);
    if (plan.preJumpIndex < 0) {
      this.smoothCenterTo(scroller, target);
      return;
    }
    try {
      scroller.scrollToIndex(plan.preJumpIndex, false,
        plan.preJumpAlignEnd ? ScrollAlign.END : ScrollAlign.START);
    } catch (err) { // silent-ok: 预跳转失败时仍尝试平滑居中
    }
    this.delayedUiTasks.schedule(() => {
      if (token !== this.locateScrollToken) {
        return;
      }
      this.smoothCenterTo(scroller, target);
    }, LOCATE_SMOOTH_AFTER_JUMP_MS);
  }

  private smoothCenterTo(scroller: Scroller, target: number): void {
    try {
      scroller.scrollToIndex(target, true, ScrollAlign.CENTER);
    } catch (err) { // silent-ok: 列表未就绪时定位失败，保持当前滚动位置
    }
  }

  /** 打开二级页时让详情列表从顶部开始，不继承上一次详情的滚动位置。*/
  private resetDetailScroll(mode: number): void {
    try {
      this.detailScrollers[mode].scrollToIndex(0, false);
    } catch (err) { // silent-ok: 二级页重置滚动失败不影响内容展示
    }
  }

  /** 歌曲/歌单/分组页及 NAS 目录详情提供定位按钮。*/
  private canLocateCurrent(): boolean {
    if (!this.hasCurrent() || this.selection.manageMode) {
      return false;
    }
    if (this.vm.isOnlinePlayback()) {
      const song: Song | undefined = this.vm.currentSong();
      return this.state.viewMode === LibraryView.NAS &&
        this.isDetailView(LibraryView.NAS) &&
        song !== undefined && song.onlineOnly &&
        song.remoteConnectionId === this.vm.nasImporter.activeConnectionId;
    }
    return this.state.viewMode === LibraryView.SONGS || this.state.viewMode === LibraryView.PLAYLISTS ||
      this.state.viewMode === LibraryView.FOLDERS || this.state.viewMode === LibraryView.ARTISTS ||
      this.state.viewMode === LibraryView.ALBUMS;
  }

  private canShowLocateButton(): boolean {
    // 所有半模态打开期间保持定位按钮挂载，由系统弹层覆盖；
    // 关闭后直接恢复原位置，避免重新挂载时再次读取坐标造成重绘。
    return !this.isCompactScreen && this.canLocateCurrent();
  }

  /**
   * 定位按钮挂在根 Stack 最上层，始终悬浮在歌曲列表之上，避免被列表内容压住。
   * 是否属于列表页由 dockReveal 决定（不透明度跟随翻页），这里只判断内容条件。
   * 保证按钮在滑动过程中常驻，不重新挂载。
   */
  private groupKeyOf(group: SongGroup, mode: number = this.state.viewMode): string {
    const first: string = group.songs.length > 0 ? group.songs[0].id : '';
    const last: string = group.songs.length > 0 ? group.songs[group.songs.length - 1].id : '';
    return `${mode}-${group.key}-${group.songs.length}-${first}-${last}-${group.title}-${group.subtitle}-` +
      `${group.showCount}-${group.countText}-${group.iconName}-${this.state.groupSortAscending[mode]}-` +
      `${this.vm.sortMode}-${this.vm.sortAscending}-${this.appState.languageVersion}`;
  }

  // ---------------- 歌单 ----------------

  private currentPlaylist(): Playlist | undefined {
    return this.vm.playlistManager.getPlaylist(this.state.selectedPlaylistId);
  }

  private isPlaylistDetail(mode: number = this.state.viewMode): boolean {
    return mode === LibraryView.PLAYLISTS && this.state.selectedPlaylistId.length > 0;
  }

  private managePlaylists(): boolean {
    return this.state.viewMode === LibraryView.PLAYLISTS && !this.isPlaylistDetail();
  }

  private manageConnections(): boolean {
    return this.state.viewMode === LibraryView.NAS && !this.isDetailView();
  }

  private nasConnectionIds(): string[] {
    const groups: SongGroup[] = this.nasAdapter.connectionGroups(
      this.vm.nasImporter.connections, this.state.appliedSearchText,
      this.state.groupSortAscending[LibraryView.NAS]);
    const ids: string[] = [];
    for (let i = 0; i < groups.length; i++) {
      ids.push(groups[i].key);
    }
    return ids;
  }

  private detailSongs(applySource: boolean = true): Song[] {
    return this.detailPresenter.detailSongs(this.state.viewMode, applySource);
  }

  private detailSongCountForUi(mode: number): number {
    return this.detailPresenter.detailSongCountForUi(mode);
  }

  /** NAS 二级页可播放歌曲：保持当前排序/搜索结果，排除子文件夹。 */
  private nasPlayableSongs(): Song[] {
    return this.nasAdapter.audioSongs(this.detailSongs());
  }

  private actionRowPlayAllCount(): number {
    if (this.state.viewMode === LibraryView.NAS) {
      return this.isDetailView() ? this.nasPlayableSongs().length : 0;
    }
    return this.isDetailView()
      ? this.detailSongCountForUi(this.state.viewMode)
      : this.playAllCountForView();
  }

  private detailHasSongsNoSourceForUi(mode: number): boolean {
    return this.detailPresenter.detailHasSongsNoSourceForUi(mode);
  }

  /** 云同步不可用时，当前歌单是否含被隐藏的 cloudOnly 歌曲。 */
  private detailHasHiddenCloudSongs(mode: number): boolean {
    if (this.vm.cloudSourceFilterAvailable || !this.isPlaylistDetail(mode)) {
      return false;
    }
    // 建立 V2 依赖：歌单成员/曲库/选中歌单变化后空态即时重算。
    this.vm.playlistVersion;
    const playlist: Playlist | undefined = this.currentPlaylist();
    if (playlist === undefined || playlist.songIds.length === 0) {
      return false;
    }
    const songs: Song[] = this.vm.songs;
    for (let i = 0; i < songs.length; i++) {
      if (songs[i].cloudOnly && playlist.songIds.indexOf(songs[i].id) >= 0) {
        return true;
      }
    }
    return false;
  }

  private visiblePlaylists(): Playlist[] {
    return this.detailPresenter.visiblePlaylists();
  }

  private playlistsEmptyForUi(): boolean {
    return this.vm.playlists.length === 0;
  }

  private visiblePlaylistsEmptyForUi(): boolean {
    return this.detailPresenter.visiblePlaylistsEmptyForUi();
  }

  private playlistSummary(playlist: Playlist): NightSeaPlaylistSummary {
    const summary: NightSeaPlaylistSummary | undefined =
      this.detailPresenter.playlistSummaries().get(playlist.id);
    return summary !== undefined ? summary : EMPTY_PLAYLIST_SUMMARY;
  }

  private pageTitle(): string {
    if (this.selection.manageMode) {
      return I18n.t('selected_items', this.selection.selectedIds.length);
    }
    if (this.isSoleNasConnectionRoot()) {
      return I18n.t('tab_nas');
    }
    if (this.isPlaylistDetail()) {
      const playlist: Playlist | undefined = this.currentPlaylist();
      return playlist !== undefined ? I18n.displayPlaylistName(playlist) : I18n.t('playlist');
    }
    if (this.isGroupDetail()) {
      const group: SongGroup | undefined = this.currentGroup();
      return group !== undefined ? group.title : I18n.t('home_title');
    }
    return I18n.t('home_title');
  }

  private openPlaylist(id: string): void {
    this.getUIContext().getFocusController().clearFocus();
    this.state.selectedPlaylistId = id;
    this.clearSearchText();
    this.state.showSearchBar = false;
    this.setActiveLetter(LibraryView.PLAYLISTS, '');
    this.detailVisibleFirst[LibraryView.PLAYLISTS] = 0;
    this.detailVisibleLast[LibraryView.PLAYLISTS] = 24;
    this.resetDetailScroll(LibraryView.PLAYLISTS);
  }

  private closePlaylist(): void {
    this.state.selectedPlaylistId = '';
    this.clearSearchText();
    this.setActiveLetter(LibraryView.PLAYLISTS, '');
    this.picker.closeSongPicker();
    this.picker.pickerSearch = '';
  }

  /** 「我的收藏」是固定歌单，不提供重命名。*/
  /** 取消新建/重命名：若从「添加到歌单」进入，则回到选择面板并保留勾选。*/
  /** 保存整个当前播放队列到歌单。*/
  /** 管理模式：把选中歌曲从当前歌单移出，不删除本地文件。*/
  private removeSelectedFromPlaylist(): void {
    if (this.selection.selectedIds.length === 0) {
      return;
    }
    const ids: string[] = this.selection.selectedIds.slice();
    const removed: number = this.vm.playlistManager.removeSongsFromPlaylist(this.state.selectedPlaylistId, ids);
    this.exitManage();
    if (removed > 0) {
      this.toast(I18n.t('applied_changes', I18n.t('applied_removed', removed)), TOAST_NORMAL_MS);
    }
  }

  /** 该歌曲是否已在当前歌单中。*/
  /** 已在歌单里的歌曲点选后进入「待移出」，再次点击撤销。*/
  /** 选歌面板副标题：只提示本次待移出的歌曲，待添加数量不再展示。*/
  // ---------------- 选歌面板 ----------------

  /** 选歌面板数据版本：分组/过滤由面板内部完成，这里只传轻量版本号。*/
  // ---------------- 页面切换 ----------------

  /** 某一页对播放控件层的目标不透明度：列表页为 0，播放页/歌词页为 1。*/
  private dockTarget(page: number): number {
    return page > 0 ? 1 : 0;
  }

  /** 播放控件层的尺寸/位置：竖屏统一贴底，横屏分栏时改用嵌入模式。*/
  private dockHeightVp(): number {
    return playerDockHeightVp(this.layoutHeightVp(), this.isCompactScreen);
  }

  /** 播放页和歌词页共用的渐隐高度，由歌词页顶部歌曲信息决定。*/
  private sharedFadeHeight(): number {
    const base: number = this.safeTop + EDGE_FADE_TOP_BASE;
    if (this.state.lyricHeaderBottomVp > 0) {
      return Math.max(base, this.state.lyricHeaderBottomVp + EDGE_FADE_INFO_TAIL);
    }
    return base;
  }

  private updateLyricHeaderBottom(bottom: number): void {
    if (Math.abs(bottom - this.state.lyricHeaderBottomVp) > LAYOUT_EPSILON) {
      this.state.lyricHeaderBottomVp = bottom;
    }
  }

  /** 外屏短屏歌词页隐藏头部：停稳后不再绘制左上角小封面，避免悬浮残影。*/
  private coverHiddenOnCompactLyrics(): boolean {
    return this.isCompactScreen && this.pageIndex === 2 && !this.morphActive &&
      this.openProgress < 0 && this.returnProgress < 0;
  }

  /** 矮宽屏：限制底部面板高度，避免超出屏幕。*/
  private compactWide(): boolean {
    return this.isWide && this.layoutHeightVp() < COMPACT_HEIGHT_VP;
  }

  private morphX(): number {
    if (this.openProgress >= 0) {
      const start: number = this.miniCoverFrame.x - this.rootOriginX;
      const end: number = this.playerCoverFrame.x;
      return start + (end - start) * this.openProgress;
    }
    if (this.returnProgress >= 0) {
      const start: number = this.returnFromLyrics
        ? Theme.PAGE_PADDING
        : this.playerCoverFrame.x;
      const end: number = this.miniCoverFrame.x - this.rootOriginX;
      return start + (end - start) * this.returnProgress;
    }
    const start: number = this.playerCoverFrame.x;
    return start + (Theme.PAGE_PADDING - start) * this.coverMorph;
  }

  private morphY(): number {
    if (this.openProgress >= 0) {
      const start: number = this.miniCoverFrame.y - this.rootOriginY;
      const end: number = this.playerCoverFrame.y;
      return start + (end - start) * this.openProgress;
    }
    if (this.returnProgress >= 0) {
      const start: number = this.returnFromLyrics
        ? this.safeTop + Theme.LYRIC_HEADER_SPACE
        : this.playerCoverFrame.y;
      const end: number = this.miniCoverFrame.y - this.rootOriginY;
      return start + (end - start) * this.returnProgress;
    }
    const start: number = this.playerCoverFrame.y;
    const end: number = this.safeTop + Theme.LYRIC_HEADER_SPACE;
    return start + (end - start) * this.coverMorph;
  }

  private morphSize(): number {
    if (this.openProgress >= 0) {
      return Theme.MINI_COVER + (this.playerCoverFrame.size - Theme.MINI_COVER) * this.openProgress;
    }
    if (this.returnProgress >= 0) {
      const start: number = this.returnFromLyrics
        ? Theme.LYRIC_HEADER_COVER_SIZE : this.playerCoverFrame.size;
      return start + (Theme.MINI_COVER - start) * this.returnProgress;
    }
    return this.playerCoverFrame.size +
      (Theme.LYRIC_HEADER_COVER_SIZE - this.playerCoverFrame.size) * this.coverMorph;
  }

  private morphRadius(): number {
    // 按圆角与尺寸的比例插值，让圆角矩形在收缩/放大过程中逐步变成圆形
    const playerRatio: number = Theme.R_COVER / Math.max(1, this.playerCoverFrame.size);
    const lyricRatio: number = Theme.R_THUMB / Theme.LYRIC_HEADER_COVER_SIZE;
    const miniRatio: number = Theme.MINI_COVER_RADIUS / Theme.MINI_COVER;
    if (this.openProgress >= 0) {
      const ratio: number = miniRatio + (playerRatio - miniRatio) * this.openProgress;
      return ratio * this.morphSize();
    }
    if (this.returnProgress >= 0) {
      const startRatio: number = this.returnFromLyrics ? lyricRatio : playerRatio;
      const ratio: number = startRatio + (miniRatio - startRatio) * this.returnProgress;
      return ratio * this.morphSize();
    }
    const ratio: number = playerRatio + (lyricRatio - playerRatio) * this.coverMorph;
    return ratio * this.morphSize();
  }

  /** 迷你播放器封面图片有 1.08 的内容放大，飞行时同步插值，保证落点与迷你封面一致。*/
  private morphContentScale(): number {
    if (this.openProgress >= 0) {
      return Theme.MINI_COVER_CONTENT_SCALE + (1 - Theme.MINI_COVER_CONTENT_SCALE) * this.openProgress;
    }
    if (this.returnProgress >= 0) {
      return 1 + (Theme.MINI_COVER_CONTENT_SCALE - 1) * this.returnProgress;
    }
    return 1;
  }

  /** 播放页封面尺寸（vp），与 PlayerView 的计算保持一致。*/
  private playerCoverDimension(): number {
    return coverDimensionVp(this.layoutWidthVp(), this.layoutHeightVp(), this.sideBySide());
  }

  /** 启动从迷你播放器展开到播放页的共享封面动画。*/
  private startOpenHero(): void {
    if (this.openProgress !== 0 || this.returnProgress >= 0 || this.pageIndex !== 1 ||
      this.playerCoverFrame.size <= 0) {
      return;
    }
    this.getUIContext().animateTo({
      duration: Theme.D_TRANSITION,
      curve: Theme.EASE,
      onFinish: () => {
        this.openProgress = -1;
        this.morphActive = false;
        this.coverMorph = 0;
        // 打开动画结束后恢复封面显隐状态；若期间已返回列表，则交给返回动画收尾。
        if (this.pageIndex > 0) {
          this.miniCoverHidden = false;
        }
      }
    }, () => {
      this.openProgress = 1;
    });
  }

  private openPlayer(): void {
    this.pageNav.toPage(1);
    this.vm.lyrics.ensureLyricsForCurrent();
  }

  /** 播放页下滑关闭：复用返回手势的收起动画；Hero/翻页动画进行中忽略。 */
  private collapsePlayerFromSwipe(): void {
    if (this.pageIndex !== 1 || this.morphActive || this.clickMorphTarget >= 0 ||
      this.openProgress >= 0 || this.returnProgress >= 0) {
      return;
    }
    this.pageNav.toPage(0);
  }

  private openLyrics(): void {
    if (this.sideBySide()) {
      this.vm.lyrics.ensureLyricsForCurrent();
      return;
    }
    this.pageNav.toPage(2);
    this.vm.lyrics.ensureLyricsForCurrent();
  }

  private openLyricsMenuFromLyricsPage(): void {
    const song: Song | undefined = this.vm.currentSong();
    if (song === undefined) {
      return;
    }
    this.sheet.requestOpen(() => {
      this.sheet.lyricsSubmenu = LyricsSubmenu.NONE;
      this.sheet.lyricsMenuStandalone = true;
      this.vm.ensureDesktopLyricSupport();
      this.songActions.openLyricsMenu(song);
    });
  }

  /** 播放页点击歌名/歌手：打开“专辑与歌手”入口菜单。 */
  private openSongMetaFromPlayer(): void {
    const song: Song | undefined = this.vm.currentSong();
    if (song === undefined || song.onlineOnly) {
      return;
    }
    this.sheet.requestOpen(() => {
      this.sheet.metaSong = song;
      this.sheet.metaAlbumKey = groupKeyOfSong(song, LibraryView.ALBUMS);
      this.sheet.metaArtistKey = groupKeyOfSong(song, LibraryView.ARTISTS);
      this.sheet.metaAlbumCount = this.groupSongCount(LibraryView.ALBUMS, this.sheet.metaAlbumKey);
      this.sheet.metaArtistCount = this.groupSongCount(LibraryView.ARTISTS, this.sheet.metaArtistKey);
      this.sheet.metaGroupMode = -1;
      this.sheet.metaGroupKey = '';
      this.sheet.show(SheetKind.SONG_META, SheetKind.NONE);
    });
  }

  private preparePlayerMenuAction(): Song | undefined {
    const song: Song | undefined = this.vm.currentSong();
    if (song === undefined || song.onlineOnly) {
      return undefined;
    }
    this.sheet.actionSong = song;
    this.sheet.lyricsMenu = false;
    this.sheet.actionPlaylistId = '';
    this.sheet.parent = SheetKind.NONE;
    return song;
  }

  private openPlayerMenuPlaylist(): void {
    const song: Song | undefined = this.preparePlayerMenuAction();
    if (song === undefined) {
      return;
    }
    this.sheet.requestOpen(() => {
      this.picker.pickerSongIds = [song.id];
      this.sheet.show(SheetKind.PLAYLIST_PICKER, SheetKind.NONE);
    });
  }

  private sharePlayerMenuSong(): void {
    if (this.preparePlayerMenuAction() === undefined) {
      return;
    }
    this.songActions.share();
  }

  private uploadPlayerMenuSong(): void {
    if (this.preparePlayerMenuAction() === undefined) {
      return;
    }
    this.songActions.uploadCloud();
  }

  private openPlayerMenuInfo(): void {
    const song: Song | undefined = this.preparePlayerMenuAction();
    if (song === undefined) {
      return;
    }
    this.sheet.requestOpen(() => {
      this.sheet.infoSong = song;
      this.sheet.show(SheetKind.SONG_INFO, SheetKind.NONE);
    });
  }

  /** 播放页在线菜单：下载当前 NAS 歌曲并导入本地曲库。 */
  private downloadPlayerMenuOnlineSong(): void {
    const song: Song | undefined = this.vm.currentSong();
    if (song === undefined || !song.onlineOnly) {
      return;
    }
    this.downloadNasSong(song);
  }

  /** 播放页在线菜单：打开在线歌曲信息（不经过本地歌曲动作菜单）。 */
  private openPlayerMenuOnlineInfo(): void {
    const song: Song | undefined = this.vm.currentSong();
    if (song === undefined || !song.onlineOnly) {
      return;
    }
    this.sheet.requestOpen(() => {
      this.sheet.infoSong = song;
      this.sheet.show(SheetKind.SONG_INFO, SheetKind.NONE);
    });
  }

  /** 菜单内选择专辑/歌手：在同一半模态内进入歌曲列表。 */
  private openMetaGroup(mode: number, key: string): void {
    if (key.length === 0 || this.groupSongCount(mode, key) === 0) {
      return;
    }
    this.sheet.requestOpen(() => {
      this.sheet.metaGroupMode = mode;
      this.sheet.metaGroupKey = key;
      this.sheet.show(SheetKind.GROUP_SONGS, SheetKind.SONG_META);
    });
  }

  /** 菜单统计与列表共用的可见歌曲源：排除屏蔽；云同步不可用时隐藏 cloudOnly。 */
  private visibleGroupSongs(): Song[] {
    let songs: Song[] = filterSongs(this.vm.songs, '', this.vm.blockedIds);
    if (!this.vm.cloudSourceFilterAvailable) {
      songs = songs.filter((song: Song): boolean => !song.cloudOnly);
    }
    return songs;
  }

  private groupSongCount(mode: number, key: string): number {
    if (key.length === 0) {
      return 0;
    }
    const songs: Song[] = this.visibleGroupSongs();
    let count: number = 0;
    for (let i = 0; i < songs.length; i++) {
      if (groupKeyOfSong(songs[i], mode) === key) {
        count++;
      }
    }
    return count;
  }

  /** 二级菜单歌曲列表：仅当前模式匹配的歌曲，按当前库排序。 */
  private metaGroupSongs(): Song[] {
    if (this.sheet.active !== SheetKind.GROUP_SONGS || this.sheet.metaGroupKey.length === 0) {
      return [];
    }
    const mode: number = this.sheet.metaGroupMode;
    if (mode !== LibraryView.ARTISTS && mode !== LibraryView.ALBUMS) {
      return [];
    }
    const songs: Song[] = this.visibleGroupSongs();
    const matched: Song[] = [];
    for (let i = 0; i < songs.length; i++) {
      if (groupKeyOfSong(songs[i], mode) === this.sheet.metaGroupKey) {
        matched.push(songs[i]);
      }
    }
    return this.vm.sortSongList(matched, this.vm.sortMode, this.vm.sortAscending);
  }

  /** 简单顶层面板：关闭动画期间自动排队，结束后再打开。 */
  private requestShowSheet(kind: SheetKind, parent: SheetKind = SheetKind.NONE): void {
    this.sheet.requestOpen(() => {
      this.sheet.show(kind, parent);
    });
  }

  private openSettings(): void {
    this.sheet.requestOpen(() => {
      this.settingsController.reset();
      this.sheet.show(SheetKind.SETTINGS, SheetKind.NONE);
    });
  }

  private closeSettings(): void {
    this.sheet.close();
    this.settingsController.reset();
    this.vm.nasImporter.refreshConnections();
    this.ensureGroupDetailValid();
    this.syncSources();
    this.syncVisibleItemStates();
    this.refreshNasTabsAfterConnectionsChanged();
  }

  private tabIndexForMode(mode: number): number {
    return tabIndexForMode(this.state.tabOrder, mode);
  }

  private modeAtTabIndex(index: number): number {
    return modeAtTabIndex(this.state.tabOrder, index);
  }

  private hasNasConnections(): boolean {
    return this.vm.nasImporter.connections.length > 0;
  }

  private hasSoleNasConnection(): boolean {
    return this.vm.nasImporter.connections.length === 1;
  }

  private firstNonNasMode(): number {
    for (let i = 0; i < this.state.tabOrder.length; i++) {
      if (this.state.tabOrder[i] !== LibraryView.NAS) {
        return this.state.tabOrder[i];
      }
    }
    return LibraryView.SONGS;
  }

  private sameTabOrder(left: number[], right: number[]): boolean {
    if (left.length !== right.length) {
      return false;
    }
    for (let i = 0; i < left.length; i++) {
      if (left[i] !== right[i]) {
        return false;
      }
    }
    return true;
  }

  private applyNasTabVisibility(): void {
    const next: number[] = visibleTabOrder(this.fullTabOrder, this.hasNasConnections());
    if (!this.sameTabOrder(next, this.state.tabOrder)) {
      this.state.tabOrder = next;
    }
  }

  private refreshNasTabsAfterConnectionsChanged(): void {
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
    this.initialTabsIndex = position;
    this.delayedUiTasks.schedule(() => {
      try {
        this.libraryTabsController.changeIndex(position);
        if (!this.selection.manageMode) {
          this.viewTabsScroller.scrollToIndex(position, true, ScrollAlign.AUTO);
        }
      } catch (err) { // silent-ok: 标签顺序变化时控制器可能尚未完成重排
      }
    }, 0);
  }

  private leaveNasForHiddenTabs(): void {
    this.selection.exit();
    this.vm.nasImporter.closeBrowse();
    this.clearNasDetailKey();
    this.clearSearchText();
    this.state.showSearchBar = false;
    if (this.nasMetadata !== undefined) {
      this.nasMetadata.reset();
    }
    this.syncSources();
    this.syncVisibleItemStates();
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

  private maybeEnterSoleNasConnection(): void {
    if (this.state.viewMode !== LibraryView.NAS || !this.hasSoleNasConnection() ||
      this.selection.manageMode || this.isGroupDetail(LibraryView.NAS)) {
      return;
    }
    const groups: SongGroup[] = this.nasAdapter.connectionGroups(
      this.vm.nasImporter.connections, '', this.state.groupSortAscending[LibraryView.NAS]);
    if (groups.length === 1) {
      this.openNasConnection(groups[0]);
    }
  }

  private isSoleNasDetail(): boolean {
    return this.state.viewMode === LibraryView.NAS && this.hasSoleNasConnection() &&
      this.isGroupDetail(LibraryView.NAS);
  }

  private isSoleNasConnectionRoot(): boolean {
    return this.isSoleNasDetail() && this.vm.nasImporter.currentPath === '/';
  }

  private exitApplication(): void {
    const context: common.UIAbilityContext =
      this.getUIContext().getHostContext() as common.UIAbilityContext;
    context.terminateSelf().catch((err: BusinessError) => {
      noteFailure('Index', 'terminateSelf', err);
    });
  }

  private loadTabOrder(): number[] {
    return loadTabOrder(CacheService.getInstance());
  }

  private saveTabOrder(): void {
    saveTabOrder(CacheService.getInstance(), this.fullTabOrder);
  }

  /** 标签拖动结束后提交顺序，并保持当前分类页不变。*/
  private reorderLibraryTabs(order: number[]): void {
    const currentVisible: number[] = this.state.tabOrder;
    const nextVisible: number[] = normalizeVisibleTabOrder(order, currentVisible);
    const nextFull: number[] = this.hasNasConnections()
      ? nextVisible.slice()
      : mergeHiddenTabOrder(this.fullTabOrder, nextVisible, LibraryView.NAS);
    if (this.sameTabOrder(nextFull, this.fullTabOrder)) {
      return;
    }
    const oldPosition: number = this.state.tabOrder.indexOf(this.state.viewMode);
    const nextStateOrder: number[] = visibleTabOrder(nextFull, this.hasNasConnections());
    const position: number = nextStateOrder.indexOf(this.state.viewMode);
    const selectedMoved: boolean = oldPosition !== position;
    if (selectedMoved) {
      this.tabAnimationDuration = 0;
    }
    this.tabReorderGuard = true;
    this.fullTabOrder = nextFull;
    this.state.tabOrder = nextStateOrder;
    this.initialTabsIndex = position >= 0 ? position : 0;
    this.saveTabOrder();
    // ForEach 重排时 Tabs 可能短暂按旧位置渲染，下一帧把当前分类页拉回正确位置。
    this.delayedUiTasks.schedule(() => {
      try {
        this.libraryTabsController.changeIndex(position);
        if (!this.selection.manageMode) {
          this.viewTabsScroller.scrollToIndex(position, true, ScrollAlign.AUTO);
        }
        if (selectedMoved) {
          this.delayedUiTasks.schedule(() => {
            this.tabAnimationDuration = TAB_ANIMATION_DURATION_MS;
          }, TAB_RESTORE_DELAY_MS);
        }
      } catch (err) {
        if (selectedMoved) {
          this.tabAnimationDuration = TAB_ANIMATION_DURATION_MS;
        }
      }
    }, 0);
    this.delayedUiTasks.schedule(() => {
      this.tabReorderGuard = false;
    }, TAB_REORDER_GUARD_MS);
  }

  /** 点击顶部分类标签：先同步高亮，再驱动 Tabs 切换。*/
  private switchLibraryTab(mode: number): void {
    if (this.tabReorderGuard || this.state.tabOrder.indexOf(mode) < 0) {
      return;
    }
    const position: number = this.tabIndexForMode(mode);
    if (position < 0 || position >= this.state.tabOrder.length) {
      return;
    }
    this.onLibraryTabChange(position);
    this.libraryTabsController.changeIndex(position);
  }

  /** Tabs 开始切换（含跟手滑动结束）时同步顶栏高亮与页面状态。*/
  private onLibraryTabChange(index: number): void {
    this.dataSourceSync.cancelCoverRefresh();
    if (this.tabReorderGuard) {
      return;
    }
    if (index < 0 || index >= this.state.tabOrder.length) {
      return;
    }
    const mode: number = this.modeAtTabIndex(index);
    if (this.state.viewMode === mode) {
      return;
    }
    if (this.state.viewMode !== LibraryView.NAS) {
      this.lastNonNasMode = this.state.viewMode;
    }
    if (this.state.viewMode === LibraryView.NAS && this.nasMetadata !== undefined) {
      this.nasMetadata.reset();
    }
    this.state.viewMode = mode;
    this.clearSearchText();
    if (mode === LibraryView.NAS) {
      this.applyNasEntrySortMode();
      this.vm.nasImporter.ensureOpen();
      this.ensureGroupDetailValid();
      this.syncSources();
      this.syncVisibleItemStates();
      this.ensureNasMetadataForRange(this.detailVisibleFirst[LibraryView.NAS],
        this.detailVisibleLast[LibraryView.NAS]);
      this.delayedUiTasks.schedule(() => {
        this.maybeEnterSoleNasConnection();
      }, 0);
    }
    this.sheet.close();
    if (mode === LibraryView.PLAYLISTS && !this.isPlaylistDetail()) {
      // 离开歌单页期间可能有封面补齐：回到歌单根列表时刷新卡片摘要与可见项。
      this.playlistsSource.setItemsIfChanged(this.detailPresenter.visiblePlaylists());
      this.playlistsSource.notifyRange(this.rootVisibleFirst[LibraryView.PLAYLISTS],
        this.rootVisibleLast[LibraryView.PLAYLISTS]);
      this.vm.cloudLibrary.refreshPlaylistsNow().catch((err: BusinessError) => {
        noteFailure('Index', 'refreshPlaylistsNow', err);
      });
    }
    // 切标签期间暂停后台封面恢复，避免与列表重建封面解码抢主线程。
    this.vm.covers.setCoverRestorePaused(true);
    setTimeout(() => {
      this.vm.covers.setCoverRestorePaused(false);
    }, TAB_SWITCH_COVER_PAUSE_MS);
    if (!this.selection.manageMode) {
      try {
        // AUTO：标签已完整可见时不滚动，被屏幕边缘裁切时只移动到刚好完整显示。
        this.viewTabsScroller.scrollToIndex(index, true, ScrollAlign.AUTO);
      } catch (err) { // silent-ok: 标签已可见时无需滚动，失败可忽略
      }
    }
  }

  private togglePlaybackIfCurrent(song: Song): boolean {
    if (!this.isCurrentSong(song)) {
      return false;
    }
    this.vm.toggle();
    return true;
  }

  private playFromList(song: Song): void {
    if (this.togglePlaybackIfCurrent(song)) {
      return;
    }
    const index: number = this.vm.songs.indexOf(song);
    if (index >= 0) {
      // 从音乐库点歌时退出歌单队列，按音乐库顺序继续
      this.vm.clearPlayQueue();
      this.vm.playIndex(index);
    }
  }

  /** 歌单详情点歌：保留歌单队列，从点击的歌曲开始继续。*/
  private playFromPlaylist(song: Song): void {
    if (this.togglePlaybackIfCurrent(song)) {
      return;
    }
    if (this.state.selectedPlaylistId.length > 0 &&
      this.vm.playPlaylistSong(this.state.selectedPlaylistId, song.id)) {
      return;
    }
    this.playFromList(song);
  }

  /** NAS 二级页：文件夹进入下一层，音频普通点击不响应。 */
  private playDetailSongOrOpenFolder(song: Song): void {
    if (this.state.viewMode !== LibraryView.NAS) {
      this.playFromDetail(song);
      return;
    }
    const entry: WebDavEntry | undefined = this.nasAdapter.entryForSong(song);
    if (entry === undefined) {
      return;
    }
    if (!entry.isDirectory) {
      const songs: Song[] = this.detailSongs()
        .filter((item: Song): boolean => !this.nasAdapter.isDirectorySong(item));
      if (songs.length > 0) {
        this.vm.playNasOnline(songs, song.id);
      }
      return;
    }
    if (this.selection.manageMode) {
      this.selection.exit();
    }
    this.clearSearchText();
    this.state.showSearchBar = false;
    if (this.nasMetadata !== undefined) {
      this.nasMetadata.reset();
    }
    this.vm.nasImporter.enter(entry).then(() => {
      this.syncSources();
      this.syncVisibleItemStates();
      this.ensureNasMetadataForRange(this.detailVisibleFirst[LibraryView.NAS],
        this.detailVisibleLast[LibraryView.NAS]);
    }).catch((err: BusinessError) => {
      noteFailure('Index', 'enterNasFolder', err);
    });
  }

  /** 二级页点歌：歌单按歌单队列播放，歌手/专辑/文件夹按当前分组队列播放。*/
  private playFromDetail(song: Song): void {
    if (this.togglePlaybackIfCurrent(song)) {
      return;
    }
    if (this.isPlaylistDetail()) {
      this.playFromPlaylist(song);
      return;
    }
    if (!this.vm.playSongsFrom(this.detailSongs(), song.id)) {
      this.playFromList(song);
    }
  }

  /** 全部播放当前二级页歌曲：队列按当前列表顺序。*/
  private playDetailAll(): void {
    if (this.state.viewMode === LibraryView.NAS) {
      if (!this.isDetailView()) {
        return;
      }
      const songs: Song[] = this.nasPlayableSongs();
      if (songs.length === 0) {
        this.toast(I18n.t('no_songs_title'), TOAST_SHORT_MS);
        return;
      }
      this.vm.playNasOnline(songs, songs[0].id);
      return;
    }
    const source: Song[] = this.detailSources[this.state.viewMode].toArray();
    const songs: Song[] = source.length > 0 ? source : this.detailSongs();
    if (songs.length === 0) {
      const message: string = this.isSearching()
        ? I18n.t('no_matching_song_title')
        : (this.isPlaylistDetail() ? I18n.t('playlist_has_no_songs') : I18n.t('no_songs_title'));
      this.toast(message, TOAST_SHORT_MS);
      return;
    }
    this.vm.playSongs(songs);
  }

  /**
   * 下拉刷新：刷新头按最短显示时间立即收起，本地云表重载与云端同步转后台；
   * 同步完成后的 sync listener 会再次刷新列表与封面。
   */
  private onPullRefresh(): void {
    this.state.listRefreshing = true;
    if (this.state.viewMode === LibraryView.NAS) {
      if (this.nasMetadata !== undefined) {
        this.nasMetadata.reset();
      }
      if (this.isDetailView()) {
        this.vm.nasImporter.refreshCurrentPath().then(() => {
          this.syncSources();
          this.syncVisibleItemStates();
          this.ensureNasMetadataForRange(this.detailVisibleFirst[LibraryView.NAS],
            this.detailVisibleLast[LibraryView.NAS]);
          this.finishNasRefresh();
        }).catch((err: BusinessError) => {
          noteFailure('Index', 'refreshNasPath', err);
          this.finishNasRefresh();
        });
      } else {
        this.vm.nasImporter.refreshConnections();
        this.syncSources();
        this.syncVisibleItemStates();
        this.refreshNasTabsAfterConnectionsChanged();
        this.finishNasRefresh();
      }
      return;
    }
    this.vm.cloudLibrary.refreshLibraryFromCloudForPull();
    setTimeout(() => {
      this.state.listRefreshing = false;
      this.vm.covers.refreshMissingCovers();
    }, REFRESH_INDICATOR_MIN_MS);
  }

  private finishNasRefresh(): void {
    setTimeout(() => {
      this.state.listRefreshing = false;
    }, REFRESH_INDICATOR_MIN_MS);
  }

  build() {
    Stack() {
      this.RootContent()

      if (this.vm.nasImporter.authPromptVisible) {
        WebDavLoginPrompt({
          controller: this.vm.nasImporter,
          keyboardHeight: this.keyboardHeight
        })
          .zIndex(20)
          // 遮罩与卡片淡入淡出，不使用系统模态的底部上滑转场。
          .transition(TransitionEffect.OPACITY.animation({
            duration: NAS_LOGIN_FADE_MS,
            curve: Theme.EASE
          }))
      }

      // Debug 构建才渲染的右上角斜向标识。
      DebugBadge()
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  RootContent() {
    Stack() {
      Background({
        vm: this.vm,
        songId: this.backgroundSongId(),
        coverVersion: this.coverVersionForUi(),
        uiVersion: this.vm.backgroundSongVersion
      })

      // 根层原点标记：封面实测坐标是窗口坐标，需要换算成根层坐标后再定位共享封面
      Column()
        .width(1)
        .height(1)
        .position({ x: 0, y: 0 })
        .hitTestBehavior(HitTestMode.None)
        .onAreaChange((oldValue: Area, newValue: Area) => {
          this.rootOriginX = Number(newValue.globalPosition.x);
          this.rootOriginY = Number(newValue.globalPosition.y);
        })

      // 列表页常驻，避免进入播放页后被销毁导致滚动位置丢失。
      LibraryPageView({
        vm: this.vm,
        selection: this.selection,
        picker: this.picker,
        state: this.state,
        rootHost: this.rootHost,
        headerHost: this.headerHost,
        actionRowHost: this.actionRowHost,
        host: this.pageHost,
        songActions: this.songActions,
        indexTouch: this.indexTouch,
        songsSource: this.songsSource,
        groupSources: this.groupSources,
        playlistsSource: this.playlistsSource,
        detailSources: this.detailSources,
        pageScrollers: this.pageScrollers,
        detailScrollers: this.detailScrollers,
        tabsController: this.libraryTabsController,
        viewTabsScroller: this.viewTabsScroller,
        pageIndex: this.pageIndex,
        sheetOpen: this.sheet.active !== SheetKind.NONE,
        initialTabsIndex: this.initialTabsIndex,
        tabAnimationDuration: this.tabAnimationDuration,
        refreshing: this.state.listRefreshing,
        layoutSwitching: this.layoutSwitching,
        compactScreen: this.isCompactScreen,
        safeTop: this.safeTop,
        languageVersion: this.appState.languageVersion,
        cloudUploadAvailable: this.cloudUploadAvailable()
      })

      if (this.pageIndex > 0) {
        PlayerStageView({
          vm: this.vm,
          sideBySide: this.sideBySide(),
          safeTop: this.safeTop,
          windowWidthVp: this.layoutWidthVp(),
          windowHeightVp: this.layoutHeightVp(),
          rootOriginX: this.rootOriginX,
          rootOriginY: this.rootOriginY,
          compactScreen: this.isCompactScreen,
          currentSongId: this.currentSongId(),
          edgeFadeHeight: this.sharedFadeHeight(),
          swiperController: this.swiperController,
          pageDotsController: this.pageDotsController,
          onOpenLyrics: () => {
            this.openLyrics();
          },
          onOpenSongMeta: () => {
            this.openSongMetaFromPlayer();
          },
          onCoverFrame: (frame: CoverFrame) => {
            if (this.openProgress >= 0) {
              this.playerCoverFrame = frame;
              this.startOpenHero();
              return;
            }
            // 播放页上报的是根层坐标，任何页面/窗口尺寸下都稳定；返回动画期间不覆盖终点帧。
            if (this.returnProgress >= 0) {
              return;
            }
            this.playerCoverFrame = frame;
          },
          onHeaderInfoBottom: (bottom: number) => {
            this.updateLyricHeaderBottom(bottom);
          },
          onOpenLyricsMenu: () => {
            this.openLyricsMenuFromLyricsPage();
          },
          onPageIndexChange: (index: number) => {
            this.pageIndex = index + 1;
            if (index === 1) {
              this.vm.lyrics.ensureLyricsForCurrent();
            }
            if (this.clickMorphTarget >= 0) {
              if (index + 1 !== this.clickMorphTarget) {
                this.clickMorphTarget = -1;
                this.coverMorph = index === 1 ? 1 : 0;
                this.morphActive = false;
              }
              return;
            }
            this.coverMorph = index === 1 ? 1 : 0;
            this.morphActive = false;
          },
          onContentScroll: (selectedIndex: number, index: number, position: number,
            mainAxisLength: number) => {
            if (index === 1) {
              if (this.clickMorphTarget >= 0) {
                return;
              }
              const morphProgress: number = Math.min(1, Math.max(0, 1 - position));
              this.coverMorph = morphProgress;
              this.morphActive = morphProgress > 0.001 && morphProgress < 0.999;
            }
          },
          onShowQueue: () => {
            this.requestShowSheet(SheetKind.QUEUE);
          },
          onOpenSpeed: () => {
            this.requestShowSheet(SheetKind.SPEED);
          },
          onCollapsePlayer: () => {
            this.collapsePlayerFromSwipe();
          }
        })
      }

      RootOverlayView({
        pageIndex: this.pageIndex,
        morphActive: this.morphActive,
        openProgress: this.openProgress,
        returnProgress: this.returnProgress,
        hasCurrent: this.hasCurrent(),
        playerCoverSize: this.playerCoverFrame.size,
        miniCoverSize: this.miniCoverFrame.size,
        coverPath: this.currentCoverForUi(),
        coverDimension: this.morphSize(),
        coverDecodeDimension: this.playerCoverDimension(),
        coverRadius: this.morphRadius(),
        coverScale: this.morphContentScale(),
        coverX: this.morphX(),
        coverY: this.morphY(),
        coverHiddenOnCompactLyrics: this.coverHiddenOnCompactLyrics(),
        onCoverClick: () => {
          if (this.morphActive || this.sideBySide()) {
            return;
          }
          if (this.pageIndex === 1) {
            this.openLyrics();
          } else if (this.pageIndex === 2) {
            this.openPlayer();
          }
        }
      })

      if (this.pageIndex > 0) {
        Row() {
          PlayerTopBar({
            lyricsActive: !this.sideBySide() && this.pageIndex === 2,
            backLabel: !this.sideBySide() && this.pageIndex === 2
              ? I18n.t('collapse_lyrics') : I18n.t('collapse_player'),
            showDots: !this.sideBySide(),
            dotsController: this.pageDotsController,
            songId: this.currentSongId(),
            canUpload: this.currentSongUploadable(),
            showMenu: this.hasCurrent(),
            onlineOnly: this.vm.isOnlinePlayback(),
            onBack: () => {
              this.pageNav.toPage(0);
            },
            onMenuAddToPlaylist: () => {
              this.openPlayerMenuPlaylist();
            },
            onMenuShare: () => {
              this.sharePlayerMenuSong();
            },
            onMenuUpload: () => {
              this.uploadPlayerMenuSong();
            },
            onMenuDownloadImport: () => {
              this.downloadPlayerMenuOnlineSong();
            },
            onMenuInfo: () => {
              if (this.vm.isOnlinePlayback()) {
                this.openPlayerMenuOnlineInfo();
              } else {
                this.openPlayerMenuInfo();
              }
            }
          })
        }
        .width('100%')
        .padding({
          left: Theme.PAGE_PADDING,
          right: Theme.PAGE_PADDING,
          top: this.safeTop
        })
        .position({ x: 0, y: 0 })
        .hitTestBehavior(HitTestMode.Default)
        .zIndex(3)
        .transition(TransitionEffect.IDENTITY)
      }

      if (!this.sideBySide()) {
        PlayerDock({
          vm: this.vm,
          compact: this.isCompactScreen,
          windowHeightVp: this.layoutHeightVp(),
          windowWidthVp: this.layoutWidthVp(),
          lyricsReveal: this.coverMorph,
          onShowList: () => {
            this.requestShowSheet(SheetKind.QUEUE);
          },
          onOpenSpeed: () => {
            this.requestShowSheet(SheetKind.SPEED);
          },
          onOpenLyricsMenu: () => {
            this.openLyricsMenuFromLyricsPage();
          }
        })
          .width('100%')
          .height(this.dockHeightVp())
          .position({ x: 0, y: '100%' })
          .translate({
            y: -this.dockHeightVp() + (1 - this.dockReveal) * DOCK_REVEAL_LIFT
          })
          .opacity(this.dockReveal)
          .visibility(this.dockReveal > 0.001 ? Visibility.Visible : Visibility.Hidden)
          .hitTestBehavior(this.dockReveal > 0.9 ? HitTestMode.Default : HitTestMode.None)
          .zIndex(3)
      }

      if (this.canShowLocateButton()) {
        LibraryLocateButton({
          dockReveal: this.dockReveal,
          rootOriginX: this.rootOriginX,
          rootOriginY: this.rootOriginY,
          safeTop: this.safeTop,
          windowWidthVp: this.layoutWidthVp(),
          windowHeightVp: this.layoutHeightVp(),
          holdingSide: gripState.holdingSide,
          locateFailureVersion: this.locateFailureVersion,
          onLocate: () => {
            this.locateCurrentSong();
          }
        })
      }

      if (this.pageIndex === 0 && this.hasCurrent() && !this.selection.manageMode) {
        Column() {
          Column() {
            MiniPlayer({
              vm: this.vm,
              title: this.currentTitle(),
              artist: this.currentArtist(),
              cover: this.currentCoverForUi(),
              miniCoverHidden: this.miniCoverHidden,
              currentSongId: this.currentSongId(),
              onOpenPlayer: () => {
                this.openPlayer();
              },
              onOpenQueue: () => {
                this.requestShowSheet(SheetKind.QUEUE);
              },
              onCoverArea: (x: number, y: number, size: number) => {
                if (this.pageIndex === 0 &&
                  (this.returnProgress < 0 || this.pageNav.isReturnHeroPending())) {
                  this.miniCoverFrame = { x: x, y: y, size: size };
                  // 返回动画等待中的首次测量：用折叠后的新终点立即启动。
                  this.pageNav.startReturnHero();
                }
              }
            })
          }
          .width('100%')
          .constraintSize({ maxWidth: MINI_PLAYER_MAX_WIDTH })
        }
        .width(this.miniPlayerShellWidth())
        .position({ x: this.miniPlayerShellX(), y: '100%' })
        .translate({ y: -MINI_PLAYER_LIFT })
        .padding({ bottom: LIST_BOTTOM_PADDING })
        .hitTestBehavior(HitTestMode.Default)
        .zIndex(1)
        .transition(TransitionEffect.OPACITY.animation({ duration: Theme.D_TRANSITION, curve: Theme.EASE }))
      }

      if (this.vm.saveAsPreparingLyrics) {
        Stack({ alignContent: Alignment.Center }) {
          Column({ space: 12 }) {
            LoadingProgress()
              .width(36)
              .height(36)
              .color(Theme.ACCENT)
            Text(I18n.t('save_as_lyrics_loading'))
              .fontSize(Theme.F_SECONDARY)
              .fontColor(Theme.TEXT_1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .width(128)
          .height(128)
          .padding(12)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(Theme.BG_ELEV)
          .borderRadius(Theme.R_CARD)
          .hitTestBehavior(HitTestMode.Block)
          .accessibilityGroup(true)
          .accessibilityText(I18n.t('save_as_lyrics_loading'))
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.Block)
        .zIndex(10)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.BG_BASE)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .onAreaChange((oldValue: Area, newValue: Area) => {
      this.applyWindowSize(Number(newValue.width), Number(newValue.height));
    })
    .bindSheet(this.sheetPresenter.isAnySheetOpen(), this.SheetContent(), {
      // 宽屏/横屏默认会退化为可点击底层的跟手弹窗，这里固定为底部弹窗并禁用外层交互，
      // 保证弹层打开时无法点到底层按钮，与手机行为一致。
      preferType: SheetType.BOTTOM,
      enableOutsideInteractive: false,
      width: this.sheetPresenter.sheetWidth(),
      height: this.sheetPresenter.sheetHeight(),
      detents: this.sheetPresenter.sheetDetents(),
      keyboardAvoidMode: this.sheetPresenter.sheetKeyboardAvoidMode(),
      dragBar: true,
      showClose: false,
      backgroundColor: Immersive.isAvailable() ? Color.Transparent : Theme.BG_ELEV,
      systemMaterial: Immersive.sheet(),
      onWillDismiss: (action: DismissSheetAction) => {
        this.sheetPresenter.handleWillDismiss(action);
      },
      // 注册 onWillDismiss 后，下拉关闭默认会先回弹到完全展开的高度再下滑消失。
      // 这里注册回调但不调用 springBack()，取消关闭前的回弹，实现松手即下滑关闭。
      onWillSpringBackWhenDismiss: (springBackAction: SpringBackAction) => {
      },
      onWillDisappear: () => {
        this.sheet.beginDismiss();
      },
      onDisappear: () => {
        const result: SheetDismissResult = this.sheet.finishDismiss();
        this.sheetPresenter.closeAllSheets();
        if (result.closedKind === SheetKind.EDIT_PLAYLIST) {
          this.picker.closeSongPicker();
        }
        if (result.closedKind === SheetKind.SETTINGS) {
          this.refreshBlockedSources();
        }
        if (result.closedKind === SheetKind.WEBDAV_IMPORT) {
          this.vm.webdavImporter.cancel();
          this.vm.nasImporter.refreshConnections();
          this.refreshNasTabsAfterConnectionsChanged();
        }
        const reopen: (() => void) | undefined = result.reopenAction;
        if (reopen !== undefined) {
          this.delayedUiTasks.schedule(reopen, 0);
        }
      }
    })
  }


  @Builder
  SheetContent() {
    if (this.sheet.active === SheetKind.SETTINGS) {
      SettingsPage({
        vm: this.vm,
        appState: this.appState,
        safeBottom: this.safeBottom,
        windowWidthVp: this.layoutWidthVp(),
        landscape: this.isLandscape,
        languageVersion: this.appState.languageVersion,
        keyboardHeight: this.keyboardHeight,
        controller: this.settingsController,
        onBack: () => {
          this.closeSettings();
        }
      })
    } else {
      SheetHostView({
      vm: this.vm,
      picker: this.picker,
      songActions: this.songActions,
      session: this.sheet,
      keyboardHeight: this.keyboardHeight,
      windowHeightVp: this.layoutHeightVp(),
      languageVersion: this.appState.languageVersion,
      compactWide: this.compactWide(),
      compactScreen: this.isCompactScreen,
      safeTop: this.safeTop,
      safeBottom: this.safeBottom,
      cloudUploadAvailable: this.cloudUploadAvailable(),
      currentSongId: this.currentSongId(),
      metaGroupSongs: this.metaGroupSongs(),
      onOpenMetaGroup: (mode: number, key: string): void => {
        this.openMetaGroup(mode, key);
      },
      sortMode: this.sortSheetMode(),
      sortAscending: this.sortSheetAscending(),
      showTrackNumber: this.showTrackNumberSort(),
      nasSort: this.state.viewMode === LibraryView.NAS,
      playlistSortMode: this.state.playlistSortMode,
      playlistSortAscending: this.state.playlistSortAscending,
      onToggleSortDirection: () => {
        this.toggleSortDirection();
      },
      onSortSelect: (mode: SongSortMode, ascending: boolean) => {
        if (this.isDetailView()) {
          this.setDetailSort(mode, ascending);
        } else {
          this.vm.sortSongs(mode, ascending);
        }
      },
      onPlaylistSortToggle: () => {
        this.togglePlaylistSortDirection();
      },
      onPlaylistSortSelect: (mode: number, ascending: boolean) => {
        this.selectPlaylistSort(mode, ascending);
      },
      onToast: (message: string, duration: number) => {
        this.toast(message, duration);
      }
    })
    }
  }

  private hideCompactLibraryHeader(): boolean {
    return this.appState.foldableDevice && !this.appState.foldExpanded && this.isCompactScreen &&
      !this.isDetailView() && !this.state.showSearchBar;
  }

  /** 迷你播放器外壳宽度：窗口宽减去两侧页边距，最大 600vp。*/
  private miniPlayerShellWidth(): number {
    const base: number = this.layoutWidthVp();
    return Math.max(0, Math.min(base - Theme.PAGE_PADDING * 2, MINI_PLAYER_MAX_WIDTH));
  }

  /** 迷你播放器外壳水平位置：在根布局内居中。*/
  private miniPlayerShellX(): number {
    const base: number = this.layoutWidthVp();
    return Math.max(0, (base - this.miniPlayerShellWidth()) / 2);
  }

  private libraryHeaderBaseHeight(): number {
    const titleHeight: number = this.hideCompactLibraryHeader() ? 0 : HEADER_CONTROL_SIZE;
    const tabsHeight: number = TAB_BAR_TOP_MARGIN + HEADER_CONTROL_SIZE;
    return this.safeTop + titleHeight + tabsHeight;
  }

  private rootTopInset(): number {
    return this.libraryHeaderBaseHeight();
  }

  private floatingHeaderHeight(): number {
    return this.rootTopInset();
  }

  /** 当前分类页上方是否盖有二级页/选歌面板：覆盖层打开时根列表只隐藏不销毁。*/
  private libraryOverlayOpen(mode: number): boolean {
    if (mode === LibraryView.PLAYLISTS) {
      return this.isPlaylistDetail();
    }
    return this.isGroupDetail(mode);
  }

  private rootGridPaddingRight(mode: number): number {
    return this.gridMetrics.rightPadding(mode);
  }

  private rootGridColumnsTemplate(mode: number): string {
    if (mode === LibraryView.SONGS) {
      return this.gridMetrics.templateFor(this.state.listRowsLayout
        ? this.gridMetrics.collectionColumns() : this.gridMetrics.gridColumns());
    }
    return this.gridMetrics.templateFor(this.state.listRowsLayout
      ? this.gridMetrics.collectionColumns() : this.gridMetrics.collectionColumnsCount(mode));
  }

  /** 曲库列表末尾留白：至少让出底部安全区，有迷你播放器/管理栏时沿用 104vp。 */
  private libraryListEndOffset(): number {
    const safeClearance: number = this.safeBottom + Theme.LIST_END_SAFE_GAP;
    if (this.selection.manageMode) {
      return Math.max(Theme.LIST_END_MANAGE, safeClearance);
    }
    return Math.max(this.hasCurrent() ? Theme.LIST_END_MINI : 0, safeClearance);
  }

  private rootGridContentEndOffset(): number {
    return this.libraryListEndOffset();
  }

  private rootGridLayoutVersion(mode: number): number {
    return mode === LibraryView.SONGS && this.state.listRowsLayout ? 1 : 0;
  }


  /** 进入 NAS 页面：详情排序切回远端文件顺序；方向沿用现有状态/首次默认升序。 */
  private applyNasEntrySortMode(): void {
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

  /** NAS 没有本地播放统计：最近播放/播放次数回退到添加时间。 */
  private nasSortMode(mode: SongSortMode): SongSortMode {
    if (mode === SongSortMode.RECENT || mode === SongSortMode.PLAY_COUNT) {
      return SongSortMode.ADDED_AT;
    }
    return mode;
  }

  /** NAS 名称排序后按方向分组：升序文件夹在前，降序文件在前。 */
  private sortSongListForUi(songs: Song[], mode: SongSortMode, ascending: boolean): Song[] {
    const nasView: boolean = this.state.viewMode === LibraryView.NAS;
    if (nasView && mode === SongSortMode.REMOTE_ORDER) {
      return orderNasRemoteResults(songs, ascending);
    }
    const effectiveMode: SongSortMode = nasView ? this.nasSortMode(mode) : mode;
    const sorted: Song[] = this.vm.sortSongList(songs, effectiveMode, ascending);
    if (!nasView || effectiveMode !== SongSortMode.TITLE) {
      return sorted;
    }
    return orderNasNameResults(sorted, ascending,
      (song: Song): boolean => this.nasAdapter.isDirectorySong(song));
  }

  /** 排序面板当前生效的方式：二级页优先使用局部排序，未设置时沿用曲库。*/
  private sortSheetMode(): number {
    let mode: number = this.vm.sortMode;
    if (this.isDetailView()) {
      const local: number = this.state.detailSortModes[this.state.viewMode];
      if (local >= 0) {
        mode = local;
      }
    }
    return this.state.viewMode === LibraryView.NAS
      ? this.nasSortMode(sortModeFromNumber(mode))
      : mode;
  }

  /** 音轨号只在专辑二级页提供；歌曲/歌手/文件夹/歌单排序面板保持不变。 */
  private showTrackNumberSort(): boolean {
    return this.state.viewMode === LibraryView.ALBUMS && this.isGroupDetail();
  }

  private sortSheetAscending(): boolean {
    if (this.isDetailView() && this.state.detailSortModes[this.state.viewMode] >= 0) {
      return this.state.detailSortAscending[this.state.viewMode];
    }
    return this.vm.sortAscending;
  }

  /** 二级页设置局部排序：只影响当前目录，不改变曲库顺序。*/
  private setDetailSort(mode: SongSortMode, ascending: boolean): void {
    const index: number = this.state.viewMode;
    const nextModes: number[] = this.state.detailSortModes.slice();
    nextModes[index] = mode;
    this.state.detailSortModes = nextModes;
    const nextAscending: boolean[] = this.state.detailSortAscending.slice();
    nextAscending[index] = ascending;
    this.state.detailSortAscending = nextAscending;
    saveDetailSort(CacheService.getInstance(), index, mode, ascending);
    // 两个数组都更新完再刷新，避免依赖中间状态。
    this.syncSources();
    this.dataSourceSync.invalidate();
    this.syncVisibleItemStates();
  }

  private applyPlaylistSort(mode: number, ascending: boolean): void {
    this.state.playlistSortMode = mode;
    this.state.playlistSortAscending = ascending;
    savePlaylistSortMode(CacheService.getInstance(), mode);
    savePlaylistSortAscending(CacheService.getInstance(), ascending);
    this.playlistsSource.setItems(this.detailPresenter.visiblePlaylists());
    this.syncVisibleItemStates();
  }

  private togglePlaylistSortDirection(): void {
    this.applyPlaylistSort(this.state.playlistSortMode, !this.state.playlistSortAscending);
  }

  private selectPlaylistSort(mode: number, ascending: boolean): void {
    this.applyPlaylistSort(mode, ascending);
    this.sheet.close();
  }

  private toggleSortDirection(): void {
    const ascending: boolean = !this.sortSheetAscending();
    if (this.isDetailView()) {
      this.setDetailSort(sortModeFromNumber(this.sortSheetMode()), ascending);
      return;
    }
    const mode: SongSortMode = this.state.viewMode === LibraryView.NAS
      ? this.nasSortMode(this.vm.sortMode)
      : this.vm.sortMode;
    this.vm.sortSongs(mode, ascending);
  }

  private confirmUnblockAll(): void {
    const count: number = this.vm.blocklist.blockedSongs().length;
    if (count === 0) {
      return;
    }
    this.getUIContext().showAlertDialog({
      title: I18n.t('restore_all'),
      message: I18n.t('restore_all_confirm_message', count),
      autoCancel: true,
      primaryButton: {
        value: I18n.t('cancel'),
        action: () => {
        }
      },
      secondaryButton: {
        value: I18n.t('restore_all'),
        fontColor: Theme.DANGER,
        action: () => {
          this.vm.blocklist.unblockAll();
        }
      }
    });
  }

  private confirmBlockSong(song: Song): void {
    this.getUIContext().showAlertDialog({
      title: I18n.t('block_song_title'),
      message: I18n.t('block_song_message', I18n.displaySongTitle(song.title)),
      autoCancel: true,
      primaryButton: {
        value: I18n.t('cancel'),
        action: () => {
        }
      },
      secondaryButton: {
        value: I18n.t('block'),
        fontColor: Theme.DANGER,
        action: () => {
          const changed: boolean = this.vm.blocklist.blockSong(song.id);
          this.refreshBlockedSources();
          this.ensureGroupDetailValid();
          this.toast(changed ? I18n.t('blocked_song') : I18n.t('already_blocked'), TOAST_NORMAL_MS);
        }
      }
    });
  }

  private enterManage(): void {
    if (this.selection.manageMode) {
      return;
    }
    this.saveManageScroll();
    this.getUIContext().getFocusController().clearFocus();
    this.selection.enter();
    const scroller: Scroller | null = this.manageSavedScroller;
    if (scroller !== null && this.manageSavedAtTop) {
      this.delayedUiTasks.schedule(() => {
        try {
          scroller.scrollEdge(Edge.Top);
        } catch (err) { // silent-ok: 进入管理态回顶失败时保持原位置
        }
      }, 0);
    }
  }

  /** 管理页出现时立即回顶，退出时恢复到进入前的位置。 */
  private saveManageScroll(): void {
    const scroller: Scroller = this.activeListScroller();
    this.manageSavedScroller = scroller;
    this.manageSavedFirst = this.activeListFirstIndex();
    try {
      this.manageSavedOffsetY = scroller.currentOffset().yOffset;
    } catch (err) {
      this.manageSavedOffsetY = 0;
    }
    this.manageSavedAtTop = this.manageSavedFirst <= 0 && this.manageSavedOffsetY <= 0.5;
    this.manageSavedSearchText = this.state.appliedSearchText;
  }

  private restoreManageScroll(): void {
    const scroller: Scroller | null = this.manageSavedScroller;
    if (scroller === null) {
      return;
    }
    const savedSearch: string = this.manageSavedSearchText;
    this.manageSavedSearchText = '';
    if (this.state.appliedSearchText !== savedSearch) {
      this.manageSavedScroller = null;
      return;
    }
    const first: number = this.manageSavedFirst;
    const offsetY: number = this.manageSavedOffsetY;
    const atTop: boolean = this.manageSavedAtTop;
    this.manageSavedScroller = null;
    this.delayedUiTasks.schedule(() => {
      try {
        if (atTop) {
          scroller.scrollEdge(Edge.Top);
        } else {
          scroller.scrollTo({ xOffset: 0, yOffset: offsetY, animation: false });
        }
      } catch (err) {
        try {
          scroller.scrollToIndex(first, false, ScrollAlign.START);
        } catch (err2) { // silent-ok: 恢复管理前位置失败时放弃回滚
        }
      }
    }, 0);
  }

  private activeListScroller(): Scroller {
    if ((this.state.viewMode === LibraryView.PLAYLISTS && this.isPlaylistDetail()) || this.isGroupDetail()) {
      return this.detailScrollers[this.state.viewMode];
    }
    return this.pageScrollers[this.state.viewMode];
  }

  private activeListFirstIndex(): number {
    if ((this.state.viewMode === LibraryView.PLAYLISTS && this.isPlaylistDetail()) || this.isGroupDetail()) {
      return this.detailVisibleFirst[this.state.viewMode];
    }
    if (this.state.viewMode === LibraryView.SONGS) {
      return this.songsVisibleFirst;
    }
    return this.rootVisibleFirst[this.state.viewMode];
  }

  private downloadSelectedNasEntries(): void {
    this.downloadNasEntries(this.nasAdapter.entriesForSelectedIds(this.selection.selectedIds), true);
  }

  private downloadNasSong(song: Song): void {
    const entry: WebDavEntry | undefined = this.nasAdapter.entryForSong(song);
    if (entry === undefined || entry.isDirectory) {
      this.toast(I18n.t('webdav_import_failed'), TOAST_DEFAULT_MS);
      return;
    }
    this.downloadNasEntries([entry], false);
  }

  private downloadNasEntries(entries: WebDavEntry[], exitManage: boolean): void {
    if (entries.length === 0) {
      return;
    }
    if (exitManage) {
      this.selection.exit();
    }
    this.vm.nasImporter.downloadEntries(entries).catch((err: BusinessError) => {
      noteFailure('Index', 'downloadNasEntries', err);
    });
  }

  private async deleteNasConnections(ids: string[]): Promise<void> {
    const targets: WebDavConnection[] = [];
    for (let i = 0; i < ids.length; i++) {
      for (let j = 0; j < this.vm.nasImporter.connections.length; j++) {
        const connection: WebDavConnection = this.vm.nasImporter.connections[j];
        if (connection.id === ids[i]) {
          targets.push(connection);
          break;
        }
      }
    }
    this.nasConnectionsChanging = true;
    try {
      for (let i = 0; i < targets.length; i++) {
        try {
          await this.vm.nasImporter.deleteConnection(targets[i]);
        } catch (err) {
          noteFailure('Index', 'deleteNasConnection', err);
        }
      }
    } finally {
      this.nasConnectionsChanging = false;
    }
    this.refreshNasTabsAfterConnectionsChanged();
    this.ensureGroupDetailValid();
    this.syncSources();
    this.syncVisibleItemStates();
  }

  private enterManageFromGroup(group: SongGroup): void {
    if (!this.manageConnections()) {
      return;
    }
    if (this.selection.manageMode) {
      this.selection.toggle(group.key);
      return;
    }
    this.enterManage();
    this.selection.toggle(group.key);
  }

  /** 长按歌曲进入管理模式，并选中该歌曲。*/
  private enterManageFromSong(song: Song): void {
    if (this.state.viewMode === LibraryView.NAS && this.nasAdapter.isDirectorySong(song)) {
      return;
    }
    if (this.selection.manageMode) {
      this.selection.toggle(song.id);
      return;
    }
    this.enterManage();
    this.selection.toggle(song.id);
  }

  private toggleSearch(): void {
    if (this.state.showSearchBar) {
      this.closeSearch();
      return;
    }
    this.getUIContext().animateTo({ duration: Theme.D_TRANSITION, curve: Theme.EASE }, () => {
      this.state.showSearchBar = true;
    });
    this.delayedUiTasks.schedule(() => {
      this.getUIContext().getFocusController().requestFocus('headerSearchInput');
    }, SEARCH_FOCUS_DELAY_MS);
  }

  private closeSearch(): void {
    this.getUIContext().getFocusController().clearFocus();
    this.getUIContext().animateTo({ duration: Theme.D_TRANSITION, curve: Theme.EASE }, () => {
      this.state.showSearchBar = false;
    });
    this.clearSearchText();
  }

  /** 管理模式：把选中歌曲加入「我的收藏」。*/
  private exitManage(): void {
    this.selection.exit();
    this.restoreManageScroll();
  }

  /** 分组被删空后自动退回根列表，避免停留在空二级页。*/
  private ensureGroupDetailValid(): void {
    const next: string[] = this.state.selectedGroupKeys.slice();
    let changed: boolean = false;
    for (let mode = 0; mode < next.length; mode++) {
      if (!this.isGroupListMode(mode) || next[mode].length === 0) {
        continue;
      }
      if (mode === LibraryView.NAS) {
        const active: boolean = this.vm.nasImporter.activeConnectionId === next[mode] &&
          this.vm.nasImporter.view === WebDavImportView.BROWSE;
        if (!this.groupExists(mode, next[mode]) || !active) {
          next[mode] = '';
          changed = true;
          this.vm.nasImporter.closeBrowse();
          this.nasAdapter.resetBrowsing();
        }
        continue;
      }
      if (!this.groupExists(mode, next[mode])) {
        next[mode] = '';
        changed = true;
      }
    }
    if (changed) {
      this.state.selectedGroupKeys = next;
    }
  }

  private groupExists(mode: number, key: string): boolean {
    if (mode === LibraryView.NAS) {
      for (let i = 0; i < this.vm.nasImporter.connections.length; i++) {
        if (this.vm.nasImporter.connections[i].id === key) {
          return true;
        }
      }
      return false;
    }
    const groups: SongGroup[] = this.listPresenter.buildGroups(mode);
    for (let i = 0; i < groups.length; i++) {
      if (groups[i].key === key) {
        return true;
      }
    }
    return false;
  }

}
