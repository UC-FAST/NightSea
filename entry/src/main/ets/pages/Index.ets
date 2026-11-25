import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { KeyboardAvoidMode, mediaquery, window } from '@kit.ArkUI';
import { showAppToast } from '../common/Toast';
import { TOAST_DEFAULT_MS, TOAST_NORMAL_MS, TOAST_SHORT_MS } from '../common/Timing';
import { applySystemBars } from '../common/WindowChrome';
import { Theme } from '../common/Theme';
import { Immersive } from '../common/Immersive';
import { VisualLevel } from '../common/VisualLevel';
import { Song, SongSortMode, sortModeFromNumber } from '../model/Song';
import { CoverFrame } from '../model/CoverFrame';
import { FAVORITE_PLAYLIST_ID, Playlist } from '../model/Playlist';
import { PinyinHelper } from '../common/PinyinHelper';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';
import { CacheService } from '../service/CacheService';
import { COMPACT_HEIGHT_VP, COMPACT_SCREEN_HEIGHT_VP, coverDimensionVp, displayWidthPx, displayHeightPx } from '../common/DisplaySize';
import { LAYOUT_EPSILON } from '../common/LayoutConstants';
import { Background } from '../components/Background';
import { CoverArt } from '../components/CoverArt';
import { SongRow } from '../components/SongRow';
import { SongCard } from '../components/SongCard';
import { CollectionCard } from '../components/CollectionCard';
import { PlaylistRow } from '../components/PlaylistRow';
import { EmptyStateView } from '../components/EmptyStateView';
import { ListSurface } from '../components/ListSurface';
import { GridSurface } from '../components/GridSurface';
import { CollectionRow } from '../components/CollectionRow';
import { PlayAllHeader } from '../components/PlayAllHeader';
import { firstCoverPath } from '../common/CoverUtil';
import { HeaderActionButton } from '../components/HeaderActionButton';
import { PlayerDock, PLAYER_DOCK_HEIGHT, playerDockHeightVp } from '../components/PlayerDock';
import { PageEdgeFade, EDGE_FADE_TOP_BASE, EDGE_FADE_INFO_TAIL } from '../components/PageEdgeFade';
import { PlayerTopBar } from '../components/PlayerTopBar';
import { PlayerPage } from './PlayerPage';
import { LyricsPage } from './LyricsPage';
import { SettingsPage } from './SettingsPage';
import { SongInfoSheet } from '../components/SongInfoSheet';
import { I18n } from '../common/I18n';
import { ArrayDataSource } from '../common/ArrayDataSource';
import { Debouncer } from '../common/Debouncer';
import { DebugBadge } from '../components/DebugBadge';
import {
  DEFAULT_TAB_ORDER, LibraryView, SheetKind, SongGroup, SongSourceFilter, sourceFilterToastKey, VIEW_TABS
} from './index/LibraryTypes';
import {
  computeDetailIndex, initialLettersFromGroups, playlistInitialLetters, sortInitialLetters
} from './index/LibraryIndexLetters';
import { modeAtTabIndex, normalizeTabOrder, tabIndexForMode } from './index/LibraryTabs';
import { LibraryListModel } from './index/LibraryListModel';
import { NightSeaPlaylistSummary, PlaylistSummaryCache } from './index/PlaylistSummaryCache';
import { nextSourceFilter, normalizeSourceFilter, songMatchesSource } from './index/LibrarySourceFilter';
import { loadTabOrder, saveTabOrder } from './index/LibraryTabStorage';
import { MiniPlayer } from '../components/library/MiniPlayer';
import { ManageBar } from '../components/library/ManageBar';
import { AddPlaylistTile } from '../components/library/AddPlaylistTile';
import { LibraryTabs } from '../components/library/LibraryTabs';
import { AlphabetIndexBar } from '../components/library/AlphabetIndexBar';
import { LibraryHeader } from '../components/library/LibraryHeader';
import { SortSheet } from './index/sheets/SortSheet';
import { QueueSheet } from './index/sheets/QueueSheet';
import { ImportSheet } from './index/sheets/ImportSheet';
import { CreatePlaylistSheet } from './index/sheets/CreatePlaylistSheet';
import { PlaylistPickerSheet } from './index/sheets/PlaylistPickerSheet';
import { SongActionSheet } from './index/sheets/SongActionSheet';
import { PlaylistSongEditor } from '../components/library/PlaylistSongEditor';
import { LibraryLocateButton } from '../components/library/LibraryLocateButton';
import {
  COLLECTION_MAX_COLUMNS, COLLECTION_MIN_COLUMNS, COLLECTION_MIN_ITEM_WIDTH, COMPACT_SHEET_MIN_HEIGHT,
  COMPACT_SHEET_TOP_RESERVE, DOCK_REVEAL_LIFT, GRID_CARD_MIN_WIDTH, GRID_CARD_MIN_WIDTH_NARROW, GRID_GAP,
  GRID_MAX_COLUMNS, GRID_MIN_AVAILABLE_WIDTH, GRID_ROW_GAP, INDEX_BAR_RESERVED_WIDTH, INDEX_JUMP_THROTTLE_MS,
  INDEX_MIN_GROUPS, LANDSCAPE_QUERY, LIBRARY_TAB_ORDER_KEY, LIST_BOTTOM_PADDING, LIST_ROWS_LAYOUT_KEY,
  MINI_PLAYER_LIFT, MINI_PLAYER_MAX_WIDTH, SOURCE_FILTER_KEY,
  QUEUE_LIST_MIN_HEIGHT, QUEUE_SHEET_BOTTOM_RESERVE, TRANSITION_OFFSET_Y, WIDE_QUERY
} from './index/LibraryConstants';
import {
  comparePinyinAsc, filterSongs, groupSongs, isInitialGroupedMode, matchesSongQuery
} from './index/LibraryData';

/** 切换分类标签时暂停后台封面恢复的时长，避开标签跟手动画。 */
const TAB_SWITCH_COVER_PAUSE_MS: number = 350;
/** 快速滑动时首字母高亮的最小刷新间隔，避免每帧替换 @State 数组。 */
const LETTER_UPDATE_THROTTLE_MS: number = 120;
/** 搜索输入防抖：连续输入只在停顿后重算筛选与分组。 */


@Entry
@Component
struct Index {
  @State @Watch('onListInputChanged') private vm: PlayerViewModel = PlayerViewModel.getInstance();
  @State @Watch('onLibraryVisibilityChanged') private pageIndex: number = 0;
  /** 播放页/歌词页滑动进度：0 = 播放页，1 = 歌词页。 */
  @State private coverMorph: number = 0;
  /** 滑动过程中由根层共享封面接管，避免两页各画一份。 */
  @State private morphActive: boolean = false;
  @State private playerCoverFrame: CoverFrame = { x: 0, y: 0, size: 0 };
  /** 从列表进入播放页时共享封面从迷你播放器展开的进度；-1 表示未进行。 */
  @State private openProgress: number = -1;
  /** 返回上一级时共享封面从当前页飞回迷你播放器的进度；-1 表示未进行。 */
  @State private returnProgress: number = -1;
  @State private miniCoverFrame: CoverFrame = { x: 0, y: 0, size: 0 };
  @State private miniCoverHidden: boolean = false;
  /** 返回动画的起点页：true 表示从歌词页返回。 */
  @State private returnFromLyrics: boolean = false;
  /** 根 Stack 在窗口中的原点，用于把 onAreaChange 的窗口坐标换算成根层坐标。 */
  @State private rootOriginX: number = 0;
  @State private rootOriginY: number = 0;
  /** 根 Stack 布局宽度（vp），用于把迷你播放器外壳限制在实际胶囊范围。 */
  @State private rootWidth: number = 0;
  @State @Watch('onLibraryVisibilityChanged') private showSettings: boolean = false;
  /** 本次进入设置页时是否自动展开音乐文件夹面板。 */
  @State private settingsInitialFolderSheet: boolean = false;
  /** 导入菜单选择“同步文件夹”后，等待 sheet 关闭再进入设置页。 */
  private pendingOpenFolderSettings: boolean = false;
  private swiperController: SwiperController = new SwiperController();
  /** 播放页/歌词页外部导航点控制器，与顶部栏 IndicatorComponent 共享同一实例。 */
  private pageDotsController: IndicatorComponentController = new IndicatorComponentController();
  /** 点击封面触发的翻页目标页；-1 表示当前没有点击触发的封面动画。 */
  private clickMorphTarget: number = -1;
  private listModel: LibraryListModel = new LibraryListModel();
  /** 右侧字母索引缓存：一次 build 内多处读取时不再重复计算。 */
  private indexLettersCache: string[][] = [[], [], [], [], []];
  private indexLettersKeys: string[] = ['', '', '', '', ''];
  private songsSource: ArrayDataSource<Song> = new ArrayDataSource<Song>();
  /** 歌手/专辑/文件夹根列表数据源：按需构建，避免一次性渲染全部分组。 */
  private groupSources: ArrayDataSource<SongGroup>[] = [
    new ArrayDataSource<SongGroup>(), new ArrayDataSource<SongGroup>(), new ArrayDataSource<SongGroup>(),
    new ArrayDataSource<SongGroup>(), new ArrayDataSource<SongGroup>()
  ];
  private groupSourceKeys: string[] = ['', '', '', '', ''];
  private playlistsSource: ArrayDataSource<Playlist> = new ArrayDataSource<Playlist>();
  private playlistsSourceKey: string = '';
  /** 歌曲页分组后的扁平列表缓存：滚动索引与定位不再重建数组。 */
  private flattenedSongs: Song[] = [];
  private flattenedSongsKey: string = '';
  private songFlatIndex: Map<string, number> = new Map<string, number>();
  private detailSources: ArrayDataSource<Song>[] = [
    new ArrayDataSource<Song>(), new ArrayDataSource<Song>(), new ArrayDataSource<Song>(),
    new ArrayDataSource<Song>(), new ArrayDataSource<Song>()
  ];
  private songsSourceKey: string = '';
  private detailSourceKeys: string[] = ['', '', '', '', '', ''];
  private songsVisibleFirst: number = 0;
  private songsVisibleLast: number = 24;
  /** 布局切换过程中忽略重排产生的临时索引，保留切换前的顶部位置。 */
  private layoutSwitching: boolean = false;
  private layoutSwitchTimer: number = -1;
  /** 歌单/文件夹/歌手/专辑根列表各自的首个可见项。 */
  private rootVisibleFirst: number[] = [0, 0, 0, 0, 0];
  private detailVisibleFirst: number[] = [0, 0, 0, 0, 0];
  private detailVisibleLast: number[] = [24, 24, 24, 24, 24];
  private lastUiStateKey: string = '';
  /** 五个分类页各自持有独立滚动器，Tabs 跟手滑动时各页滚动位置互不影响。 */
  private pageScrollers: ListScroller[] = [
    new ListScroller(), new ListScroller(), new ListScroller(), new ListScroller(), new ListScroller()
  ];
  /** 二级页独立滚动器：避免打开详情时覆盖根列表的滚动位置。 */
  private detailScrollers: ListScroller[] = [
    new ListScroller(), new ListScroller(), new ListScroller(), new ListScroller(), new ListScroller()
  ];
  private libraryTabsController: TabsController = new TabsController();
  /** 顶部分类标签的横向滚动器：切换标签时自动把高亮标签完整滚入可视区。 */
  private viewTabsScroller: ListScroller = new ListScroller();
  @State @Watch('onSelectionChanged') private manageMode: boolean = false;
  @State @Watch('onSelectionChanged') private selectedIds: string[] = [];
  /** 选中集合：管理态逐行判断不再线性扫描 selectedIds。 */
  private selectedSet: Set<string> = new Set<string>();
  @State private activeSheet: SheetKind = SheetKind.NONE;

  @State @Watch('onListInputChanged') private viewMode: number = LibraryView.SONGS;
  /** 全局来源筛选；持久化，非法值启动时归一到 ALL。 */
  @State @Watch('onSourceFilterChanged') private sourceFilter: number = SongSourceFilter.ALL;
  /** 系统语言变化版本号：驱动文案、分组与列表 key 刷新。 */
  @StorageProp('languageVersion') @Watch('onListInputChanged') private languageVersion: number = 0;
  /** 接续成功后请求打开播放页：值为时间戳，用于区分多次接续。 */
  @StorageProp('playerOpenVersion') @Watch('onPlayerOpenRequest') private playerOpenVersion: number = 0;
  private handledPlayerOpenVersion: number = 0;
  /** 屏蔽名单变更版本：任何页面屏蔽/恢复后强制重建歌曲列表与分组缓存。 */
  @StorageLink('blockedVersion') @Watch('onBlockedChanged') private blockedVersion: number = 0;
  /** 曲库版本镜像：导入/删除/同步后可靠触发列表与字母索引刷新。 */
  @StorageProp('libraryVersion') @Watch('onLibraryChanged') private libraryVersionMirror: number = 0;
  /** 封面版本镜像：云端封面分批恢复时只刷新可见行，不重建整个列表。 */
  @StorageProp('coverVersion') @Watch('onCoverVersionChanged') private coverVersionMirror: number = 0;

  /** 五个分类页各自的字母索引选中项。 */
  @State private pageActiveLetters: string[] = ['', '', '', '', ''];
  private lastLetterUpdateAt: number = 0;
  private letterUpdateTimer: number = -1;
  private pendingLetterMode: number = -1;
  private pendingLetter: string = '';
  /** 二级页各自的局部排序方式（-1 = 沿用曲库排序）与方向。 */
  @State @Watch('onListInputChanged') private detailSortModes: number[] = [-1, -1, -1, -1, -1];
  @State @Watch('onListInputChanged') private detailSortAscending: boolean[] =
    [true, true, true, true, true];
  /** 二级页字母索引缓存：避免同一帧内反复排序详情列表。 */
  private detailIndexKeys: string[] = ['', '', '', '', ''];
  private detailIndexCache: string[][] = [[], [], [], [], []];
  /** 二级页首字母到第一首歌下标的缓存；快速拖动时不再逐字母扫描全列表。 */
  private detailLetterFirstIndex: Map<string, number>[] = [
    new Map<string, number>(), new Map<string, number>(), new Map<string, number>(),
    new Map<string, number>(), new Map<string, number>()
  ];
  /** 仅用于下拉时展示统计信息的 Refresh 状态，不触发真实刷新。 */
  @State private listRefreshing: boolean = false;
  /** 搜索输入框即时文本：只负责显示，不直接驱动全库筛选。 */
  @State private searchText: string = '';
  /** 防抖后的搜索词：筛选、分组、字母索引与缓存键统一使用它。 */
  @State @Watch('onListInputChanged') private appliedSearchText: string = '';
  private searchDebouncer: Debouncer = new Debouncer(150);
  @State private showSearchBar: boolean = false;
  @State private gridWidth: number = 0;
  /** 歌词页顶部歌曲信息底部（vp）：播放页/歌词页共用它的渐隐高度。 */
  @State private lyricHeaderBottomVp: number = 0;
  /** 全局列表布局：false=大封面网格，true=细长列表；歌曲页、二级页与分类根列表共用并持久化。 */
  @State @Watch('onLayoutChanged') private listRowsLayout: boolean = true;
  /** 顶栏标签显示顺序；元素仍是 LibraryView 枚举值。 */
  @State private tabOrder: number[] = DEFAULT_TAB_ORDER.slice();
  /** 当前 Tabs 位置：作为 index 参数在重渲染时保持当前分类；不驱动翻页动画。 */
  private initialTabsIndex: number = 0;
  /** 标签重排导致当前页位置变化时临时关闭翻页动画。 */
  @State private tabAnimationDuration: number = 280;
  /** 标签拖动重排后短暂忽略 Tabs 位置事件，避免 ForEach 重排的过渡位置改写 viewMode。 */
  private tabOrderChangeGuard: boolean = false;
  private indexTouching: boolean = false;
  private indexScrollGuard: boolean = false;
  private indexGuardTimer: number = -1;
  /** 手指离开索引条后再提交高亮，避免逐字母触发整页重绘。 */
  private pendingIndexMode: number = -1;
  private pendingIndexLetter: string = '';
  /** 拖动期间的滚动目标；只保留最新字母，并按固定间隔执行。 */
  private pendingJumpMode: number = -1;
  private pendingJumpLetter: string = '';
  private pendingJumpDetail: boolean = false;
  private indexJumpTimer: number = -1;
  @State @Watch('onListInputChanged') private selectedPlaylistId: string = '';
  /** 歌手/专辑/文件夹各页各自打开的二级分组 key；空表示根列表。 */
  @State @Watch('onListInputChanged') private selectedGroupKeys: string[] = ['', '', '', '', ''];
  @State private keyboardHeight: number = 0;
  private mainWindow: window.Window | undefined = undefined;
  @State private createName: string = '';
  /** 非空时新建面板切换为重命名模式。 */
  @State private renamingPlaylistId: string = '';
  @State private pendingAddSongs: boolean = false;
  /** 当前「加入歌单」面板要操作的歌曲；与批量选择 selectedIds 解耦。 */
  @State private pickerSongIds: string[] = [];
  @State private showSongPicker: boolean = false;
  private actionSong: Song | undefined = undefined;
  /** 歌曲操作面板是否展示「歌词」二级菜单。 */
  @State private songActionsLyricsMenu: boolean = false;
  /** 正在请求的在线歌词源；非空时对应选项显示加载图标。 */
  @State private lyricsSourceLoading: string = '';
  /** 二级面板的返回目标；打开「加入歌单」「歌曲信息」时指回歌曲操作面板。 */
  private sheetParent: SheetKind = SheetKind.NONE;
  /** 新建歌单面板的返回目标（从「添加到歌单」进入时回到选择面板）。 */
  private createParent: SheetKind = SheetKind.NONE;
  @State private infoSong: Song = new Song();
  @State private pickerSelectedIds: string[] = [];
  /** 选歌列表中已在当前歌单内的歌曲 id，用于勾选态提示。 */
  @State private pickerExistingIds: string[] = [];
  /** 本次勾选取消、待移出歌单的歌曲 id。 */
  @State private pickerRemovedIds: string[] = [];
  @State private pickerSearch: string = '';
  @State private pickerActiveLetter: string = '';
  /** 歌单页显示顺序缓存：避免一次 build 内多次排序与拼音比较。 */
  private visiblePlaylistsCache: Playlist[] = [];
  private visiblePlaylistsKey: string = '';
  private playlistSummaries: PlaylistSummaryCache = new PlaylistSummaryCache();
  /** 选歌面板索引拖动期间只滚动列表，松手后再提交高亮。 */
  private pickerIndexTouching: boolean = false;
  private pickerPendingLetter: string = '';
  @State private safeTop: number = 44;
  /** 底部系统手势/导航条高度，供底部面板抬高按钮避免贴边。 */
  @State private safeBottom: number = 0;
  /** 播放控件层不透明度：0=列表页隐藏，1=播放页/歌词页显示，滑动过程中跟随手指插值。 */
  @State private dockReveal: number = 0;
  /** 宽屏（平板/横屏）：列表页左右分栏，播放页/歌词页让出右侧播放控件区。 */
  @State @Watch('onLayoutChanged') private isWide: boolean = false;
  /** 当前是否为横屏；横屏宽屏时播放页改为单页左右分栏。 */
  @State @Watch('onLayoutChanged') private isLandscape: boolean = false;
  /** 横折展开状态：由 EntryAbility 的折叠监听写入；展开时播放页/歌词页使用双列。 */
  @StorageProp('foldExpanded') @Watch('onFoldExpandedChanged') private foldExpanded: boolean = false;
  /** 外屏/小窗口短屏（窗口高度 < 520vp）：播放页、弹窗与空态使用紧凑布局。 */
  @State private isCompactScreen: boolean = false;
  /** 当前窗口高度（vp），供短屏弹窗高度计算。 */
  private windowHeightVp: number = 0;
  /** 外观固定深色；浅色实现保留在 Theme 中，后续需要时再接入口。 */
  @StorageLink('appColorMode') @Watch('onColorModeChange') private colorMode: number = ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
  @State private darkMode: boolean = true;
  private breakpointListener: mediaquery.MediaQueryListener | undefined = undefined;
  private landscapeListener: mediaquery.MediaQueryListener | undefined = undefined;

  aboutToAppear(): void {
    this.applyThemeMode();
    this.vm.setUIContext(this.getUIContext());
    const host: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.vm.init(host);
    CacheService.getInstance().loadDefaultArtwork().catch(() => {
    });
    // 卡片冷启动可能在无 UI 时先完成 init，这里把音频回调重新绑定到 @State 代理
    this.vm.attachUI(this.getUIContext());
    this.sourceFilter = this.normalizeSourceFilter(
      CacheService.getInstance().getNumber(SOURCE_FILTER_KEY, SongSourceFilter.ALL));
    this.onListInputChanged();
    this.listRowsLayout = CacheService.getInstance().getBoolean(LIST_ROWS_LAYOUT_KEY, true);
    this.tabOrder = this.loadTabOrder();
    this.viewMode = this.tabOrder.length > 0 ? this.tabOrder[0] : LibraryView.SONGS;
    this.initialTabsIndex = 0;
    this.initSafeTop();
    this.initKeyboardWatcher();
    this.initWideWatcher();
    this.dockReveal = this.dockTarget(this.pageIndex);
    this.vm.setLibraryListVisible(this.pageIndex === 0 && !this.showSettings);
    this.onPlayerOpenRequest();
  }

  onPageShow(): void {
    // 从系统选择器/设置页返回时修复可能卡住的导入状态，并继续处理分享队列。
    this.vm.refreshCloudSourceFilterAvailable();
    this.onListInputChanged();
    this.vm.recoverStaleImportState();
    this.vm.drainExternalImports();
  }

  /** 导入/同步进行中：导入入口保持菜单并提示，不静默无响应。 */
  private isImportBusy(): boolean {
    return this.vm.isImporting || this.vm.folderSyncing;
  }

  /** 目标设备接续后自动进入播放页；冷启动时值先于组件创建写入，@Watch 不会触发，这里补一次。 */
  private onPlayerOpenRequest(): void {
    if (this.playerOpenVersion <= 0 || this.playerOpenVersion === this.handledPlayerOpenVersion) {
      return;
    }
    this.handledPlayerOpenVersion = this.playerOpenVersion;
    // 接续可从后台触发：设置页/底部面板可能仍处于打开状态，先收起再进播放页，
    // 否则播放页与播控会被 showSettings 隐藏，只剩共享封面盖在设置页之上。
    this.dismissOverlaysForPlayerOpen();
    setTimeout(() => {
      this.goToPage(1);
    }, 0);
  }

  /** 接续打开播放页前收起覆盖层：设置页关闭时与返回键路径一致地刷新屏蔽名单缓存，根层底部面板一并关闭。 */
  private dismissOverlaysForPlayerOpen(): void {
    if (this.showSettings) {
      this.showSettings = false;
      this.refreshBlockedSources();
    }
    if (this.activeSheet !== SheetKind.NONE) {
      this.closeAllSheets();
    }
  }

  private toast(message: string, duration: number = TOAST_DEFAULT_MS): void {
    showAppToast(this.getUIContext(), message, duration);
  }

  private toVp(value: number): number {
    try {
      return this.getUIContext().px2vp(value);
    } catch (err) {
      return value;
    }
  }

  /** 切换全局列表布局并持久化；歌曲页、二级页与分类根列表共用同一状态。 */
  private toggleListLayout(): void {
    // 切换期间保留 songsVisibleFirst，GridSurface 会按它恢复顶部位置。
    this.layoutSwitching = true;
    this.listRowsLayout = !this.listRowsLayout;
    CacheService.getInstance().putBoolean(LIST_ROWS_LAYOUT_KEY, this.listRowsLayout);
    if (this.layoutSwitchTimer >= 0) {
      clearTimeout(this.layoutSwitchTimer);
    }
    this.layoutSwitchTimer = setTimeout(() => {
      this.layoutSwitchTimer = -1;
      this.layoutSwitching = false;
    }, 120);
  }

  aboutToDisappear(): void {
    this.searchDebouncer.cancel();
    if (this.letterUpdateTimer >= 0) {
      clearTimeout(this.letterUpdateTimer);
      this.letterUpdateTimer = -1;
    }
    if (this.layoutSwitchTimer >= 0) {
      clearTimeout(this.layoutSwitchTimer);
      this.layoutSwitchTimer = -1;
    }
    if (this.indexGuardTimer >= 0) {
      clearTimeout(this.indexGuardTimer);
      this.indexGuardTimer = -1;
    }
    if (this.indexJumpTimer >= 0) {
      clearTimeout(this.indexJumpTimer);
      this.indexJumpTimer = -1;
    }
    this.pendingJumpMode = -1;
    this.pendingJumpLetter = '';
    this.pendingIndexMode = -1;
    this.pendingIndexLetter = '';
    if (this.mainWindow !== undefined) {
      try {
        this.mainWindow.off('keyboardHeightChange');
        this.mainWindow.off('windowSizeChange');
      } catch (err) {
      }
    }
    if (this.breakpointListener !== undefined) {
      try {
        this.breakpointListener.off('change');
      } catch (err) {
      }
      this.breakpointListener = undefined;
    }
    if (this.landscapeListener !== undefined) {
      try {
        this.landscapeListener.off('change');
      } catch (err) {
      }
      this.landscapeListener = undefined;
    }
    this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.OFFSET);
  }

  /** 按窗口宽度断点切换：平板与横屏使用左右分栏布局，窄屏保持单列。 */
  private initWideWatcher(): void {
    try {
      const listener: mediaquery.MediaQueryListener = this.getUIContext().getMediaQuery().matchMediaSync(WIDE_QUERY);
      this.breakpointListener = listener;
      this.isWide = listener.matches;
      listener.on('change', (result: mediaquery.MediaQueryResult) => {
        this.isWide = result.matches;
        this.normalizeSideBySidePage();
      });

      const landscape: mediaquery.MediaQueryListener =
        this.getUIContext().getMediaQuery().matchMediaSync(LANDSCAPE_QUERY);
      this.landscapeListener = landscape;
      this.isLandscape = landscape.matches;
      landscape.on('change', (result: mediaquery.MediaQueryResult) => {
        this.isLandscape = result.matches;
        this.normalizeSideBySidePage();
      });
    } catch (err) {
    }
  }

  /** 横折展开时自动切换为双列：若正停在歌词页（第 2 页），归一化到播放页。 */
  private onFoldExpandedChanged(): void {
    this.normalizeSideBySidePage();
  }

  /** 双列：平板横屏，或大折叠展开（宽度需达到 isWide）。 */
  private sideBySide(): boolean {
    return this.isWide && (this.isLandscape || this.foldExpanded);
  }

  /** 旋转进入横屏分栏时，歌词页索引归一为播放页，避免停留在第 2 页状态。 */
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
    // 外观固定深色：应用已在 EntryAbility 中屏蔽浅色模式，这里兜底，避免系统配置回调把主题切浅。
    Theme.applyMode(true);
    this.darkMode = true;
    this.updateSystemBars(true);
  }

  private onColorModeChange(): void {
    this.applyThemeMode();
  }

  /** 状态栏/导航条内容色跟随明暗切换。 */
  private updateSystemBars(dark: boolean): void {
    applySystemBars(this.mainWindow, dark);
  }

  /** 返回手势：优先关闭覆盖层，其次退出播放页并保留底层二级页/搜索状态；设置页返回到音乐列表，避免直接退出应用。 */
  onBackPress(): boolean {
    if (this.showSettings) {
      this.closeSettings();
      this.refreshBlockedSources();
      this.goToPage(0);
      return true;
    }
    if (this.activeSheet === SheetKind.CREATE) {
      this.cancelCreateSheet();
      return true;
    }
    if (this.activeSheet === SheetKind.SONG_ACTIONS) {
      if (this.songActionsLyricsMenu) {
        this.songActionsLyricsMenu = false;
        this.lyricsSourceLoading = '';
        return true;
      }
      this.activeSheet = SheetKind.NONE;
      return true;
    }
    if (this.activeSheet !== SheetKind.NONE) {
      const parent: SheetKind = this.sheetParent;
      this.sheetParent = SheetKind.NONE;
      this.activeSheet = parent;
      return true;
    }
    if (this.showSongPicker) {
      this.closeSongPicker();
      return true;
    }
    // 播放页在最上层：返回手势先退出播放页，保留底层二级页/搜索结果状态。
    if (this.pageIndex > 0) {
      this.goToPage(0);
      return true;
    }
    if (this.showSearchBar) {
      this.closeSearch();
      return true;
    }

    if (this.manageMode) {
      this.exitManage();
      return true;
    }
    if (this.isDetailView()) {
      this.closeDetailView();
      return true;
    }
    return false;
  }

  /** 监听软键盘高度，用于把新建歌单面板顶到键盘上方。 */
  private initKeyboardWatcher(): void {
    try {
      window.getLastWindow(this.getUIContext().getHostContext() as common.Context).then((win: window.Window) => {
        this.mainWindow = win;
        this.updateSystemBars(this.darkMode);
        this.updateSafeTop(win);
        this.updateCompactScreen(win);
        win.on('keyboardHeightChange', (height: number) => {
          this.keyboardHeight = Math.max(0, this.toVp(height));
        });
        win.on('windowSizeChange', () => {
          this.updateSafeTop(win);
          this.updateCompactScreen(win);
        });
      }).catch(() => {
      });
    } catch (err) {
    }
  }

  /** 读取状态栏高度，避免各页写死 44vp 在不同设备上偏高或偏低。 */
  private initSafeTop(): void {
    try {
      window.getLastWindow(this.getUIContext().getHostContext() as common.Context).then((win: window.Window) => {
        this.updateSafeTop(win);
      }).catch(() => {
        this.safeTop = 44;
      });
    } catch (err) {
      this.safeTop = 44;
    }
  }

  private updateSafeTop(win: window.Window): void {
    try {
      const area: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      this.safeTop = this.toVp(area.topRect.height);
      this.safeBottom = this.toVp(area.bottomRect.height);
    } catch (err) {
    }
    try {
      const indicator: window.AvoidArea =
        win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      this.safeBottom = Math.max(this.safeBottom, this.toVp(indicator.bottomRect.height));
    } catch (err) {
    }
  }

  /** 窗口高度决定是否启用外屏/短屏紧凑布局；折叠切换与分屏都会走这里。 */
  private updateCompactScreen(win: window.Window): void {
    try {
      const rect: window.Rect = win.getWindowProperties().windowRect;
      const heightVp: number = this.toVp(rect.height);
      this.windowHeightVp = heightVp;
      this.isCompactScreen = heightVp > 0 && heightVp < COMPACT_SCREEN_HEIGHT_VP;
    } catch (err) {
    }
  }

  private hasCurrent(): boolean {
    return this.vm.currentIndex >= 0 && this.vm.currentIndex < this.vm.songs.length;
  }

  private currentSongId(): string {
    if (this.hasCurrent()) {
      return this.vm.songs[this.vm.currentIndex].id;
    }
    return '';
  }

  private currentTitle(): string {
    return this.hasCurrent() ? I18n.displaySongTitle(this.vm.songs[this.vm.currentIndex].title) : '';
  }

  private currentArtist(): string {
    return this.hasCurrent() ? I18n.displayArtist(this.vm.songs[this.vm.currentIndex].artist) : '';
  }

  private currentCover(): string {
    return this.hasCurrent() ? this.vm.songs[this.vm.currentIndex].coverPath : '';
  }

  private isCurrentSong(song: Song): boolean {
    return this.hasCurrent() && this.vm.songs[this.vm.currentIndex].id === song.id;
  }

  /** 无真实当前歌曲时，默认展示当前排序下的第一首可见歌曲。 */
  private defaultDisplaySong(): Song | undefined {
    if (this.hasCurrent()) {
      return this.vm.songs[this.vm.currentIndex];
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
    return this.appliedSearchText.trim().length > 0;
  }

  /** 搜索输入：显示即时更新，全库筛选延迟 150ms 合并。 */
  private onSearchInput(value: string): void {
    this.searchText = value;
    this.searchDebouncer.schedule(() => {
      if (this.appliedSearchText !== this.searchText) {
        this.appliedSearchText = this.searchText;
      }
    });
  }

  /** 清空搜索：输入与已应用文本同时清理，避免残留旧筛选。 */
  private clearSearchText(): void {
    this.searchDebouncer.cancel();
    this.searchText = '';
    if (this.appliedSearchText.length > 0) {
      this.appliedSearchText = '';
    }
  }

  /** 列表缓存键：只有影响筛选/分组/封面的状态变化时才重算。 */
  private listCacheKey(mode: number = this.viewMode): string {
    return LibraryListModel.buildKey(this.languageVersion, this.vm.libraryVersion, this.vm.songs.length,
      this.appliedSearchText, mode, this.sourceFilter, this.vm.cloudSourceFilterAvailable,
      this.vm.sortMode, this.vm.sortAscending, this.vm.statsVersion, this.vm.blockedVersion,
      this.vm.playlistVersion, this.vm.coverVersion, this.cacheKeyNeedsCover(mode));
  }

  /** 分类根列表（文件夹/歌手/专辑）的分组封面依赖 coverVersion；歌曲页与详情页不依赖。 */
  private cacheKeyNeedsCover(mode: number): boolean {
    return LibraryListModel.needsCoverInKey(mode, this.isDetailView(mode));
  }

  private sourceDataKey(mode: number): string {
    return `${this.languageVersion}|${this.vm.libraryVersion}|` +
      `${this.vm.songs.length}|${this.appliedSearchText}|${mode}|${this.sourceFilter}|` +
      `${this.vm.cloudSourceFilterAvailable}|${this.vm.sortMode}|${this.vm.sortAscending}|` +
      `${this.vm.statsVersion}|${this.vm.blockedVersion}`;
  }

  private detailSourceDataKey(mode: number): string {
    let key: string = this.sourceDataKey(mode) + '|' + this.selectedPlaylistId + '|' +
      this.selectedGroupKeys[mode] + '|' + this.detailSortModes[mode] + '|' + this.detailSortAscending[mode];
    if (this.isPlaylistDetail()) {
      key += '|' + this.vm.playlistVersion;
    }
    return key;
  }

  private currentUiKey(): string {
    const favorite: Playlist | undefined = this.vm.getPlaylist(FAVORITE_PLAYLIST_ID);
    const favoriteCount: number = favorite !== undefined ? favorite.songIds.length : 0;
    return `${this.viewMode}|${this.vm.currentIndex}|${this.currentSongId()}|${this.backgroundSongId()}|` +
      `${favoriteCount}|${this.vm.coverVersion}|${this.vm.statsVersion}|${this.manageMode}|` +
      `${this.selectedIds.join(',')}`;
  }

  private syncSources(): void {
    const mode: number = this.viewMode;
    if (mode === LibraryView.SONGS) {
      const key: string = this.sourceDataKey(mode);
      if (key !== this.songsSourceKey) {
        this.songsSourceKey = key;
        this.songsSource.setItems(this.gridSongs());
      }
      return;
    }
    if (this.isGroupListMode(mode) && !this.isGroupDetail(mode)) {
      const key: string = this.listCacheKey(mode);
      if (key !== this.groupSourceKeys[mode]) {
        this.groupSourceKeys[mode] = key;
        this.groupSources[mode].setItems(this.buildGroups(mode));
      }
      return;
    }
    if (mode === LibraryView.PLAYLISTS && !this.isPlaylistDetail()) {
      const key: string = `${this.vm.playlistVersion}|${this.languageVersion}|` +
        `${this.appliedSearchText}|${this.vm.playlists.length}`;
      if (key !== this.playlistsSourceKey) {
        this.playlistsSourceKey = key;
        this.playlistsSource.setItems(this.visiblePlaylists());
      }
      return;
    }
    if (this.isPlaylistDetail() || this.isGroupDetail(mode)) {
      const key: string = this.detailSourceDataKey(mode);
      if (key !== this.detailSourceKeys[mode]) {
        this.detailSourceKeys[mode] = key;
        this.detailSources[mode].setItems(this.detailSongs());
      }
    }
  }

  private syncVisibleItemStates(): void {
    const key: string = this.currentUiKey();
    if (key === this.lastUiStateKey) {
      return;
    }
    this.lastUiStateKey = key;
    const mode: number = this.viewMode;
    if (mode === LibraryView.SONGS) {
      this.songsSource.notifyRange(this.songsVisibleFirst, this.songsVisibleLast);
      return;
    }
    if (this.isPlaylistDetail() || this.isGroupDetail(mode)) {
      this.detailSources[mode].notifyRange(this.detailVisibleFirst[mode], this.detailVisibleLast[mode]);
    }
  }

  private onListInputChanged(): void {
    this.syncSources();
    this.syncVisibleItemStates();
  }

  private normalizeSourceFilter(value: number): number {
    return normalizeSourceFilter(value);
  }

  /** 来源变化：持久化并让所有列表缓存失效后重建当前页。 */
  private onSourceFilterChanged(): void {
    CacheService.getInstance().putNumber(SOURCE_FILTER_KEY, this.sourceFilter);
    this.invalidateBlockedListCaches();
    this.onListInputChanged();
  }

  /** 单击来源入口：全部 → 本地 → 云端 → 全部。 */
  private cycleSourceFilter(): void {
    const next: number = nextSourceFilter(this.sourceFilter);
    this.sourceFilter = next;
    this.toast(I18n.t(sourceFilterToastKey(next)), TOAST_SHORT_MS);
  }

  private matchesSource(song: Song): boolean {
    return songMatchesSource(song, this.sourceFilter);
  }

  private applySourceFilter(songs: Song[]): Song[] {
    if (!this.vm.cloudSourceFilterAvailable || this.sourceFilter === SongSourceFilter.ALL) {
      return songs;
    }
    return songs.filter((song: Song) => this.matchesSource(song));
  }

  /** 屏蔽名单变化后，歌曲、分组、二级页的缓存和 key 必须全部失效。 */
  private invalidateBlockedListCaches(): void {
    this.listModel.invalidate();
    for (let i = 0; i < this.detailSourceKeys.length; i++) {
      this.detailSourceKeys[i] = '';
      this.detailIndexKeys[i] = '';
      this.detailIndexCache[i] = [];
    }
    this.songsSourceKey = '';
    this.lastUiStateKey = '';
  }

  private refreshBlockedSources(): void {
    this.invalidateBlockedListCaches();
    this.onListInputChanged();
  }

  private onBlockedChanged(): void {
    this.refreshBlockedSources();
  }

  /** 导入/删除/同步/语言变化：清空分组与索引缓存后重建当前列表。 */
  private onLibraryChanged(): void {
    this.refreshSongReferences();
    this.invalidateBlockedListCaches();
    this.onListInputChanged();
  }

  /** 云端封面分批恢复：只通知可见行刷新，避免整表重建导致滚动/切标签卡顿。 */
  private onCoverVersionChanged(): void {
    this.syncVisibleItemStates();
  }

  /** 曲库变化后把操作面板/歌曲信息持有的 Song 换成曲库中的最新对象。 */
  private refreshSongReferences(): void {
    if (this.actionSong !== undefined) {
      const liveAction: Song | undefined = this.vm.songById(this.actionSong.id);
      if (liveAction !== undefined) {
        this.actionSong = liveAction;
      }
    }
    if (this.infoSong.id.length === 0) {
      return;
    }
    const liveInfo: Song | undefined = this.vm.songById(this.infoSong.id);
    if (liveInfo !== undefined) {
      this.infoSong = liveInfo;
      return;
    }
    // 歌曲已被同步删除：关闭歌曲信息面板，避免继续展示已删除对象。
    if (this.activeSheet === SheetKind.SONG_INFO) {
      this.sheetParent = SheetKind.NONE;
      this.activeSheet = SheetKind.NONE;
    }
  }

  private onSelectionChanged(): void {
    this.syncVisibleItemStates();
  }

  /** 列表页可见性变化：播放页/设置页停留时暂缓统计排序与列表重建。 */
  private onLibraryVisibilityChanged(): void {
    this.vm.setLibraryListVisible(this.pageIndex === 0 && !this.showSettings);
  }

  private onLayoutChanged(): void {
    this.songsSource.reload();
    for (let i = 0; i < this.detailSources.length; i++) {
      this.detailSources[i].reload();
    }
  }

  private filteredSongs(mode: number = this.viewMode): Song[] {
    return this.listModel.songs(mode, this.listCacheKey(mode), () => this.computeFilteredSongs(mode));
  }

  private computeFilteredSongs(mode: number): Song[] {
    const base: Song[] = filterSongs(this.vm.songs, this.appliedSearchText, this.vm.blockedIds);
    // 根分类不按来源过滤，避免文件夹/歌手/专辑因筛选整体消失。
    return mode === LibraryView.SONGS ? this.applySourceFilter(base) : base;
  }

  private buildGroups(mode: number = this.viewMode): SongGroup[] {
    return this.listModel.groups(mode, this.listCacheKey(mode), () => this.computeGroups(mode));
  }

  private computeGroups(mode: number): SongGroup[] {
    return groupSongs(this.filteredSongs(mode), mode, this.vm.sortMode, this.vm.sortAscending);
  }

  private indexLetters(mode: number = this.viewMode): string[] {
    if (this.isSearching() || this.isDetailView(mode)) {
      return [];
    }
    const cacheKey: string = this.listCacheKey(mode);
    if (cacheKey === this.indexLettersKeys[mode]) {
      return this.indexLettersCache[mode];
    }
    const letters: string[] = this.computeIndexLetters(mode);
    this.indexLettersKeys[mode] = cacheKey;
    this.indexLettersCache[mode] = letters;
    return letters;
  }

  private computeIndexLetters(mode: number): string[] {
    if (mode === LibraryView.PLAYLISTS) {
      if (this.visiblePlaylists().length < INDEX_MIN_GROUPS) {
        return [];
      }
      const playlistLetters: string[] = playlistInitialLetters(this.visiblePlaylists());
      return playlistLetters.length >= 2 ? playlistLetters : [];
    }
    // 歌曲页只有按歌名排序时才会按首字母分组。
    if (mode === LibraryView.SONGS && this.vm.sortMode !== SongSortMode.TITLE) {
      return [];
    }
    const groups: SongGroup[] = this.buildGroups(mode);
    if (groups.length < INDEX_MIN_GROUPS) {
      return [];
    }
    const letters: string[] = initialLettersFromGroups(groups, mode !== LibraryView.SONGS);
    return letters.length >= 2 ? letters : [];
  }

  /** 二级页首字母：仅在详情页显式按歌名排序时显示，避免同字母歌曲不连续。 */
  private detailIndexLetters(mode: number): string[] {
    if (!this.isDetailView(mode) || this.isSearching() || this.manageMode) {
      return [];
    }
    const localMode: number = this.detailSortModes[mode];
    if (localMode < 0 || sortModeFromNumber(localMode) !== SongSortMode.TITLE) {
      return [];
    }
    const key: string = this.detailSourceDataKey(mode);
    if (this.detailIndexKeys[mode] === key) {
      return this.detailIndexCache[mode];
    }
    this.detailIndexKeys[mode] = key;
    const result = computeDetailIndex(this.detailSongs(), INDEX_MIN_GROUPS);
    const firstIndex: Map<string, number> = this.detailLetterFirstIndex[mode];
    firstIndex.clear();
    result.firstIndex.forEach((index: number, letter: string) => {
      firstIndex.set(letter, index);
    });
    this.detailIndexCache[mode] = result.letters;
    return result.letters;
  }

  /** 二级页点击字母：使用首字母下标缓存，避免每次拖动都扫描全列表。 */
  private jumpToDetailLetterNow(mode: number, letter: string): void {
    const key: string = this.detailSourceDataKey(mode);
    if (this.detailIndexKeys[mode] !== key) {
      this.detailIndexLetters(mode);
    }
    const target: number | undefined = this.detailLetterFirstIndex[mode].get(letter);
    if (target === undefined) {
      return;
    }
    try {
      this.detailScrollers[mode].scrollToIndex(target, false, ScrollAlign.START);
    } catch (err) {
    }
  }

  private gridSongs(): Song[] {
    const key: string = this.listCacheKey(LibraryView.SONGS);
    if (key !== this.flattenedSongsKey) {
      this.flattenedSongsKey = key;
      const groups: SongGroup[] = this.buildGroups(LibraryView.SONGS);
      const songs: Song[] = [];
      this.songFlatIndex.clear();
      for (let i = 0; i < groups.length; i++) {
        const groupSongs: Song[] = groups[i].songs;
        for (let j = 0; j < groupSongs.length; j++) {
          this.songFlatIndex.set(groupSongs[j].id, songs.length);
          songs.push(groupSongs[j]);
        }
      }
      this.flattenedSongs = songs;
    }
    return this.flattenedSongs;
  }

  private gridRightPadding(): number {
    return this.indexLetters(LibraryView.SONGS).length > 0 && !this.manageMode
      ? INDEX_BAR_RESERVED_WIDTH : Theme.PAGE_PADDING;
  }

  private gridAvailableWidth(): number {
    const width: number = this.gridWidth > 0 ? this.gridWidth : this.toVp(displayWidthPx());
    return Math.max(GRID_MIN_AVAILABLE_WIDTH, width - Theme.PAGE_PADDING - this.gridRightPadding());
  }

  private gridMinCardWidth(): number {
    return this.isWide ? GRID_CARD_MIN_WIDTH : GRID_CARD_MIN_WIDTH_NARROW;
  }

  private templateFor(columns: number): string {
    const parts: string[] = [];
    for (let i = 0; i < columns; i++) {
      parts.push('1fr');
    }
    return parts.join(' ');
  }

  private gridColumns(): number {
    const count: number = Math.floor((this.gridAvailableWidth() + GRID_GAP) /
      (this.gridMinCardWidth() + GRID_GAP));
    return Math.max(2, Math.min(GRID_MAX_COLUMNS, count));
  }

  private gridCardWidth(): number {
    const columns: number = this.gridColumns();
    return (this.gridAvailableWidth() - GRID_GAP * (columns - 1)) / columns;
  }

  private collectionGridRightPadding(mode: number): number {
    return this.indexLetters(mode).length > 0 && !this.manageMode
      ? INDEX_BAR_RESERVED_WIDTH : Theme.PAGE_PADDING;
  }

  private collectionGridAvailableWidth(mode: number): number {
    const width: number = this.toVp(displayWidthPx());
    return Math.max(GRID_MIN_AVAILABLE_WIDTH,
      width - Theme.PAGE_PADDING - this.collectionGridRightPadding(mode));
  }

  private collectionGridColumns(mode: number): number {
    const count: number = Math.floor((this.collectionGridAvailableWidth(mode) + GRID_GAP) /
      (this.gridMinCardWidth() + GRID_GAP));
    return Math.max(2, Math.min(GRID_MAX_COLUMNS, count));
  }

  private collectionGridCardWidth(mode: number): number {
    const columns: number = this.collectionGridColumns(mode);
    return (this.collectionGridAvailableWidth(mode) - GRID_GAP * (columns - 1)) / columns;
  }

  /** 宽屏下歌单/文件夹/歌手/专辑的列数；窄屏保持单列。 */
  private collectionColumns(): number {
    if (!this.isWide) {
      return 1;
    }
    const width: number = this.toVp(displayWidthPx()) - Theme.PAGE_PADDING * 2;
    const count: number = Math.floor(width / COLLECTION_MIN_ITEM_WIDTH);
    return Math.max(COLLECTION_MIN_COLUMNS, Math.min(COLLECTION_MAX_COLUMNS, count));
  }

  /** 二级页大封面网格的可用宽度（不依赖歌曲页实测宽度）。 */
  private detailGridAvailableWidth(): number {
    const width: number = this.toVp(displayWidthPx()) - Theme.PAGE_PADDING * 2;
    return Math.max(GRID_MIN_AVAILABLE_WIDTH, width);
  }

  private detailGridColumns(): number {
    const count: number = Math.floor((this.detailGridAvailableWidth() + GRID_GAP) /
      (this.gridMinCardWidth() + GRID_GAP));
    return Math.max(2, Math.min(GRID_MAX_COLUMNS, count));
  }

  private detailGridCardWidth(): number {
    const columns: number = this.detailGridColumns();
    return (this.detailGridAvailableWidth() - GRID_GAP * (columns - 1)) / columns;
  }

  private onGridScrollIndex(start: number): void {
    if (this.indexTouching || this.indexScrollGuard) {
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
    this.scheduleActiveLetter(LibraryView.SONGS, letter);
  }

  private onPlaylistScrollIndex(start: number): void {
    const items: Playlist[] = this.visiblePlaylists();
    // 末尾还有一个「新建歌单」磁贴；恢复位置时不能保存越界索引。
    this.rootVisibleFirst[LibraryView.PLAYLISTS] =
      items.length > 0 ? Math.min(start, items.length - 1) : 0;
    if (this.indexTouching || this.indexScrollGuard) {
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
    // 置顶收藏无字母归属，保持当前高亮
    if (playlist.id === FAVORITE_PLAYLIST_ID) {
      return;
    }
    const letter: string = PinyinHelper.initial(I18n.displayPlaylistName(playlist));
    this.scheduleActiveLetter(LibraryView.PLAYLISTS, letter);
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
    } catch (err) {
    }
  }

  private onIndexTouch(event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      this.indexTouching = true;
      this.indexScrollGuard = false;
      if (this.indexGuardTimer >= 0) {
        clearTimeout(this.indexGuardTimer);
        this.indexGuardTimer = -1;
      }
      if (this.indexJumpTimer >= 0) {
        clearTimeout(this.indexJumpTimer);
        this.indexJumpTimer = -1;
      }
      this.pendingIndexMode = -1;
      this.pendingIndexLetter = '';
      this.pendingJumpMode = -1;
      this.pendingJumpLetter = '';
      this.pendingJumpDetail = false;
      return;
    }
    if (event.type !== TouchType.Up && event.type !== TouchType.Cancel) {
      return;
    }
    this.indexTouching = false;
    this.indexScrollGuard = true;
    // 先补齐最终滚动，再提交最终高亮；guard 已在滚动前生效，避免列表回写覆盖。
    this.flushIndexJump();
    this.commitPendingIndexLetter();
    if (this.indexGuardTimer >= 0) {
      clearTimeout(this.indexGuardTimer);
    }
    this.indexGuardTimer = setTimeout(() => {
      this.indexScrollGuard = false;
      this.indexGuardTimer = -1;
    }, 420);
  }

  /** 索引字母变化入口：拖动期间只记录/节流，松手后再提交高亮。 */
  private onIndexSelect(mode: number, letter: string, detail: boolean): void {
    this.pendingIndexMode = mode;
    this.pendingIndexLetter = letter;
    if (!this.indexTouching) {
      this.commitPendingIndexLetter();
      this.applyIndexJump(mode, letter, detail);
      return;
    }
    this.scheduleIndexJump(mode, letter, detail);
  }

  private scheduleIndexJump(mode: number, letter: string, detail: boolean): void {
    this.pendingJumpMode = mode;
    this.pendingJumpLetter = letter;
    this.pendingJumpDetail = detail;
    if (this.indexJumpTimer >= 0) {
      return;
    }
    this.indexJumpTimer = setTimeout(() => {
      this.indexJumpTimer = -1;
      this.flushIndexJump();
    }, INDEX_JUMP_THROTTLE_MS);
  }

  private flushIndexJump(): void {
    if (this.indexJumpTimer >= 0) {
      clearTimeout(this.indexJumpTimer);
      this.indexJumpTimer = -1;
    }
    const mode: number = this.pendingJumpMode;
    const letter: string = this.pendingJumpLetter;
    const detail: boolean = this.pendingJumpDetail;
    this.pendingJumpMode = -1;
    this.pendingJumpLetter = '';
    this.pendingJumpDetail = false;
    if (mode < 0 || letter.length === 0) {
      return;
    }
    this.applyIndexJump(mode, letter, detail);
  }

  private commitPendingIndexLetter(): void {
    const mode: number = this.pendingIndexMode;
    const letter: string = this.pendingIndexLetter;
    this.pendingIndexMode = -1;
    this.pendingIndexLetter = '';
    if (mode < 0 || mode >= this.pageActiveLetters.length || letter.length === 0 ||
      letter === this.pageActiveLetters[mode]) {
      return;
    }
    this.setActiveLetter(mode, letter);
  }

  /** 实际执行索引定位；不修改高亮，由松手/非触摸路径统一提交。 */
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

  /** 歌单页按名称首字母跳转；置顶的「我的收藏」不参与字母定位。 */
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

  /** 歌手/专辑/文件夹根页：每组一行，点击进入二级歌曲页。 */
  private isGroupListMode(mode: number = this.viewMode): boolean {
    return mode === LibraryView.ARTISTS || mode === LibraryView.ALBUMS ||
      mode === LibraryView.FOLDERS;
  }

  /** 歌手/专辑/文件夹二级页是否打开。 */
  private isGroupDetail(mode: number = this.viewMode): boolean {
    return this.isGroupListMode(mode) && this.selectedGroupKeys[mode].length > 0;
  }

  /** 歌手/专辑/文件夹/歌单共用同一套二级页。 */
  private isDetailView(mode: number = this.viewMode): boolean {
    return this.isPlaylistDetail() || this.isGroupDetail(mode);
  }

  private setActiveLetter(mode: number, letter: string): void {
    const next: string[] = this.pageActiveLetters.slice();
    next[mode] = letter;
    this.pageActiveLetters = next;
  }

  /** 滚动中合并首字母高亮更新，停止后再补最后一次。 */
  private scheduleActiveLetter(mode: number, letter: string): void {
    if (mode < 0 || mode >= this.pageActiveLetters.length || letter.length === 0 ||
      letter === this.pageActiveLetters[mode]) {
      return;
    }
    this.pendingLetterMode = mode;
    this.pendingLetter = letter;
    const elapsed: number = Date.now() - this.lastLetterUpdateAt;
    if (elapsed >= LETTER_UPDATE_THROTTLE_MS) {
      this.flushActiveLetter();
      return;
    }
    if (this.letterUpdateTimer >= 0) {
      return;
    }
    this.letterUpdateTimer = setTimeout(() => {
      this.letterUpdateTimer = -1;
      this.flushActiveLetter();
    }, LETTER_UPDATE_THROTTLE_MS - elapsed);
  }

  private flushActiveLetter(): void {
    if (this.letterUpdateTimer >= 0) {
      clearTimeout(this.letterUpdateTimer);
      this.letterUpdateTimer = -1;
    }
    const mode: number = this.pendingLetterMode;
    const letter: string = this.pendingLetter;
    this.pendingLetterMode = -1;
    this.pendingLetter = '';
    if (mode < 0 || letter.length === 0 || letter === this.pageActiveLetters[mode]) {
      return;
    }
    this.lastLetterUpdateAt = Date.now();
    this.setActiveLetter(mode, letter);
  }

  /** 打开分组二级页；与歌单详情保持同一套状态。 */
  private openGroup(group: SongGroup): void {
    this.getUIContext().getFocusController().clearFocus();
    const next: string[] = this.selectedGroupKeys.slice();
    next[this.viewMode] = group.key;
    this.selectedGroupKeys = next;
    this.clearSearchText();
    this.showSearchBar = false;
    this.setActiveLetter(this.viewMode, '');
    this.detailVisibleFirst[this.viewMode] = 0;
    this.detailVisibleLast[this.viewMode] = 24;
    this.resetDetailScroll(this.viewMode);
  }

  private closeGroupDetail(): void {
    const next: string[] = this.selectedGroupKeys.slice();
    next[this.viewMode] = '';
    this.selectedGroupKeys = next;
    this.clearSearchText();
    this.setActiveLetter(this.viewMode, '');
  }

  /** 二级页返回：歌单详情与分组详情走同一入口。 */
  private closeDetailView(): void {
    if (this.isPlaylistDetail()) {
      this.closePlaylist();
    } else {
      this.closeGroupDetail();
    }
  }

  /** 当前二级页对应的分组；根列表返回 undefined。 */
  private currentGroup(): SongGroup | undefined {
    if (!this.isGroupDetail()) {
      return undefined;
    }
    const groups: SongGroup[] = this.buildGroups(this.viewMode);
    for (let i = 0; i < groups.length; i++) {
      if (groups[i].key === this.selectedGroupKeys[this.viewMode]) {
        return groups[i];
      }
    }
    return undefined;
  }

  /** 平铺列表按条目滚动。 */
  private scrollToFlatIndex(mode: number, itemIndex: number, smooth: boolean = true): void {
    if (itemIndex < 0) {
      return;
    }
    try {
      this.pageScrollers[mode].scrollToIndex(itemIndex, smooth, ScrollAlign.START);
    } catch (err) {
    }
  }

  /** 根列表按分组行滚动：每组固定占一个列表项。 */
  private scrollToGroup(mode: number, groups: SongGroup[], index: number, smooth: boolean = true): void {
    if (index < 0 || index >= groups.length) {
      return;
    }
    this.scrollToFlatIndex(mode, index, smooth);
  }

  /** 定位到当前播放歌曲：根分组页打开对应二级页，二级页内直接居中歌曲。 */
  private locateCurrentSong(): void {
    if (!this.hasCurrent()) {
      return;
    }
    const mode: number = this.viewMode;
    const currentId: string = this.currentSongId();
    if (mode === LibraryView.SONGS) {
      this.gridSongs();
      const flatIndex: number | undefined = this.songFlatIndex.get(currentId);
      if (flatIndex !== undefined) {
        try {
          this.pageScrollers[mode].scrollToIndex(flatIndex, true, ScrollAlign.CENTER);
        } catch (err) {
        }
        return;
      }
      this.toast(I18n.t('current_song_not_in_list'), TOAST_SHORT_MS);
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
      this.toast(I18n.t('current_song_not_in_list'), TOAST_SHORT_MS);
      return;
    }
    const groups: SongGroup[] = this.buildGroups(mode);
    for (let g = 0; g < groups.length; g++) {
      const songs: Song[] = groups[g].songs;
      for (let i = 0; i < songs.length; i++) {
        if (songs[i].id === currentId) {
          this.openGroup(groups[g]);
          setTimeout(() => {
            const index: number = this.detailSongIndex(currentId);
            if (index >= 0) {
              this.scrollDetailToSong(mode, index);
            }
          }, 80);
          return;
        }
      }
    }
    this.toast(I18n.t('current_song_not_in_list'), TOAST_SHORT_MS);
  }

  /** 歌单页定位：切到包含当前歌曲的歌单并居中；不在任何歌单内时不动作。 */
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
      return;
    }
    if (this.selectedPlaylistId === target.id) {
      const index: number = this.detailSongIndex(songId);
      if (index >= 0) {
        this.scrollPlaylistSong(index);
      }
      return;
    }
    this.openPlaylist(target.id);
    setTimeout(() => {
      const index: number = this.detailSongIndex(songId);
      if (index >= 0) {
        this.scrollPlaylistSong(index);
      }
    }, 80);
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
    try {
      this.detailScrollers[mode].scrollToIndex(index, true, ScrollAlign.CENTER);
    } catch (err) {
    }
  }

  /** 打开二级页时让详情列表从顶部开始，不继承上一次详情的滚动位置。 */
  private resetDetailScroll(mode: number): void {
    try {
      this.detailScrollers[mode].scrollToIndex(0, false);
    } catch (err) {
    }
  }

  /** 歌曲页、歌单页与歌手/专辑/文件夹（根页与二级页）提供定位按钮。 */
  private canLocateCurrent(): boolean {
    if (!this.hasCurrent() || this.manageMode) {
      return false;
    }
    return this.viewMode === LibraryView.SONGS || this.viewMode === LibraryView.PLAYLISTS ||
      this.viewMode === LibraryView.FOLDERS || this.viewMode === LibraryView.ARTISTS ||
      this.viewMode === LibraryView.ALBUMS;
  }

  private canShowLocateButton(): boolean {
    return !this.isCompactScreen && !this.showSettings && this.activeSheet === SheetKind.NONE &&
      !this.showSongPicker && this.canLocateCurrent();
  }

  /**
   * 定位按钮挂在根 Stack 最上层，始终悬浮在歌曲列表之上，避免被列表内容压住。
   * 是否属于列表页由 dockReveal 决定（不透明度跟随翻页），这里只判断内容条件，
   * 保证按钮在滑动过程中常驻，不重新挂载。
   */
  private groupKeyOf(group: SongGroup, mode: number = this.viewMode): string {
    const first: string = group.songs.length > 0 ? group.songs[0].id : '';
    const last: string = group.songs.length > 0 ? group.songs[group.songs.length - 1].id : '';
    return `${mode}-${group.key}-${group.songs.length}-${first}-${last}-${this.vm.sortMode}-${this.vm.sortAscending}-${this.languageVersion}`;
  }

  // ---------------- 歌单 ----------------

  private currentPlaylist(): Playlist | undefined {
    return this.vm.getPlaylist(this.selectedPlaylistId);
  }

  private isPlaylistDetail(): boolean {
    return this.viewMode === LibraryView.PLAYLISTS && this.selectedPlaylistId.length > 0;
  }

  private managePlaylists(): boolean {
    return this.viewMode === LibraryView.PLAYLISTS && !this.isPlaylistDetail();
  }

  private detailSongs(applySource: boolean = true): Song[] {
    let songs: Song[] = [];
    if (this.isPlaylistDetail()) {
      songs = this.vm.playlistSongs(this.selectedPlaylistId);
      if (this.isSearching()) {
        songs = songs.filter((song: Song) => matchesSongQuery(song, this.appliedSearchText));
      }
    } else {
      const group: SongGroup | undefined = this.currentGroup();
      songs = group !== undefined ? group.songs : [];
    }
    if (applySource) {
      songs = this.applySourceFilter(songs);
    }
    const mode: number = this.detailSortModes[this.viewMode];
    if (mode >= 0) {
      return this.vm.sortSongList(songs, sortModeFromNumber(mode), this.detailSortAscending[this.viewMode]);
    }
    return songs;
  }

  /** 我的收藏固定第一，其余按名称拼音升序；仅改变显示顺序，不影响持久化。 */
  private sortPlaylistsForDisplay(list: Playlist[]): Playlist[] {
    const pinned: Playlist[] = [];
    const rest: Playlist[] = [];
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === FAVORITE_PLAYLIST_ID) {
        pinned.push(list[i]);
      } else {
        rest.push(list[i]);
      }
    }
    rest.sort((a: Playlist, b: Playlist) =>
      comparePinyinAsc(I18n.displayPlaylistName(a), I18n.displayPlaylistName(b)));
    return pinned.concat(rest);
  }

  private visiblePlaylists(): Playlist[] {
    const key: string = `${this.vm.playlistVersion}|${this.languageVersion}|${this.appliedSearchText}`;
    if (key === this.visiblePlaylistsKey) {
      return this.visiblePlaylistsCache;
    }
    let result: Playlist[] = [];
    if (!this.isSearching()) {
      result = this.sortPlaylistsForDisplay(this.vm.playlists);
    } else {
      const query: string = this.appliedSearchText.trim();
      result = this.sortPlaylistsForDisplay(this.vm.playlists.filter((playlist: Playlist) =>
        PinyinHelper.matches(I18n.displayPlaylistName(playlist), query) ||
        PinyinHelper.matches(playlist.name, query)));
    }
    this.visiblePlaylistsKey = key;
    this.visiblePlaylistsCache = result;
    return result;
  }

  /** 歌单行数量与封面：按歌单/曲库/屏蔽/封面版本批量重算，避免逐行扫描。 */
  private ensurePlaylistSummaries(): void {
    const key: string = `${this.vm.playlistVersion}|${this.vm.blockedVersion}|` +
      `${this.vm.libraryVersion}|${this.vm.coverVersion}`;
    this.playlistSummaries.ensure(key, this.vm.playlists,
      (playlistId: string) => this.vm.playlistSongs(playlistId));
  }

  private playlistSummary(playlist: Playlist): NightSeaPlaylistSummary {
    this.ensurePlaylistSummaries();
    return this.playlistSummaries.get(playlist);
  }

  private pageTitle(): string {
    if (this.showSongPicker) {
      return I18n.t('edit_playlist');
    }
    if (this.manageMode) {
      return I18n.t('selected_items', this.selectedIds.length);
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

  private pageSubtitle(): string {
    if (this.isDetailView()) {
      return I18n.plural('song_count', this.detailSongs().length);
    }
    if (this.viewMode === LibraryView.PLAYLISTS) {
      return I18n.plural('playlist_count', this.vm.playlists.length);
    }
    if (this.isSearching()) {
      return I18n.plural('search_result_count', this.filteredSongs().length);
    }
    if (this.viewMode === LibraryView.FOLDERS) {
      return `${I18n.plural('folder_count', this.buildGroups(LibraryView.FOLDERS).length)} · ` +
        `${I18n.plural('song_count', this.vm.visibleSongs().length)}`;
    }
    if (this.viewMode === LibraryView.ARTISTS) {
      return `${I18n.plural('artist_count', this.buildGroups(LibraryView.ARTISTS).length)} · ` +
        `${I18n.plural('song_count', this.vm.visibleSongs().length)}`;
    }
    if (this.viewMode === LibraryView.ALBUMS) {
      return `${I18n.plural('album_count', this.buildGroups(LibraryView.ALBUMS).length)} · ` +
        `${I18n.plural('song_count', this.vm.visibleSongs().length)}`;
    }
    return I18n.plural('song_count', this.vm.visibleSongs().length);
  }

  private openPlaylist(id: string): void {
    this.getUIContext().getFocusController().clearFocus();
    this.selectedPlaylistId = id;
    this.clearSearchText();
    this.showSearchBar = false;
    this.setActiveLetter(LibraryView.PLAYLISTS, '');
    this.detailVisibleFirst[LibraryView.PLAYLISTS] = 0;
    this.detailVisibleLast[LibraryView.PLAYLISTS] = 24;
    this.resetDetailScroll(LibraryView.PLAYLISTS);
  }

  private closePlaylist(): void {
    this.selectedPlaylistId = '';
    this.clearSearchText();
    this.setActiveLetter(LibraryView.PLAYLISTS, '');
    this.closeSongPicker();
    this.pickerSearch = '';
  }

  private openPlaylistNameSheet(renamingId: string, addSongs: boolean, initialName: string): void {
    this.renamingPlaylistId = renamingId;
    this.pendingAddSongs = addSongs;
    this.createName = initialName;
    this.keyboardHeight = 0;
    this.createParent = this.activeSheet === SheetKind.PLAYLIST_PICKER
      ? SheetKind.PLAYLIST_PICKER : SheetKind.NONE;
    this.activeSheet = SheetKind.CREATE;
    // 面板自行跟随键盘高度上移，关闭系统自动避让，避免二次位移
    this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.NONE);
  }

  private openCreateSheet(addSongs: boolean): void {
    this.openPlaylistNameSheet('', addSongs, '');
  }

  /** 「我的收藏」是固定歌单，不提供重命名。 */
  private canRenamePlaylist(): boolean {
    const playlist: Playlist | undefined = this.currentPlaylist();
    return playlist !== undefined && playlist.id !== FAVORITE_PLAYLIST_ID;
  }

  private openRenameSheet(): void {
    const playlist: Playlist | undefined = this.currentPlaylist();
    if (playlist === undefined || playlist.id === FAVORITE_PLAYLIST_ID) {
      return;
    }
    this.openPlaylistNameSheet(playlist.id, false, I18n.displayPlaylistName(playlist));
  }

  private closeCreateSheet(): void {
    this.activeSheet = SheetKind.NONE;
    this.renamingPlaylistId = '';
    this.createParent = SheetKind.NONE;
    this.pendingAddSongs = false;
    this.createName = '';
    this.keyboardHeight = 0;
    this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.OFFSET);
  }

  /** 取消新建/重命名：若从「添加到歌单」进入，则回到选择面板并保留勾选。 */
  private cancelCreateSheet(): void {
    const parent: SheetKind = this.createParent;
    this.renamingPlaylistId = '';
    this.createParent = SheetKind.NONE;
    this.pendingAddSongs = false;
    this.createName = '';
    this.keyboardHeight = 0;
    this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.OFFSET);
    this.activeSheet = parent;
  }

  private confirmCreatePlaylist(): void {
    const newName: string = this.createName.trim();
    if (newName.length === 0) {
      this.toast(I18n.t('playlist_name_required'), TOAST_NORMAL_MS);
      return;
    }
    if (this.renamingPlaylistId.length > 0) {
      const targetId: string = this.renamingPlaylistId;
      const current: Playlist | undefined = this.vm.getPlaylist(targetId);
      if (current !== undefined && current.name === newName) {
        // 名称未变化：直接关闭，不提示“已重命名”。
        this.closeCreateSheet();
        return;
      }
      if (!this.vm.renamePlaylist(targetId, newName)) {
        this.toast(I18n.t('playlist_name_exists'), TOAST_NORMAL_MS);
        return;
      }
      this.createName = '';
      this.closeCreateSheet();
      this.toast(I18n.t('renamed_playlist', newName), TOAST_NORMAL_MS);
      return;
    }
    const playlist: Playlist | undefined = this.vm.createPlaylist(newName);
    if (playlist === undefined) {
      this.toast(I18n.t('playlist_name_exists'), TOAST_NORMAL_MS);
      return;
    }
    if (this.pendingAddSongs && this.pickerSongIds.length > 0) {
      this.vm.addSongsToPlaylist(playlist.id, this.pickerSongIds);
    }
    this.pendingAddSongs = false;
    this.pickerSongIds = [];
    this.setSelectedIds([]);
    this.manageMode = false;
    this.createName = '';
    this.closeCreateSheet();
    this.toast(I18n.t('created_playlist', playlist.name), TOAST_NORMAL_MS);
  }

  private addSelectedToPlaylist(playlistId: string): void {
    if (this.pickerSongIds.length === 0) {
      return;
    }
    const added: number = this.vm.addSongsToPlaylist(playlistId, this.pickerSongIds);
    this.activeSheet = SheetKind.NONE;
    this.pickerSongIds = [];
    this.setSelectedIds([]);
    this.manageMode = false;
    this.toast(added > 0 ? I18n.plural('added_song_count', added)
      : I18n.t('songs_already_in_playlist'), TOAST_NORMAL_MS);
  }

  /** 保存整个当前播放队列到歌单。 */
  private openQueueSavePicker(): void {
    const songs: Song[] = this.vm.currentQueueSongs();
    if (songs.length === 0) {
      return;
    }
    this.pickerSongIds = songs.map((song: Song) => song.id);
    this.sheetParent = SheetKind.QUEUE;
    this.activeSheet = SheetKind.PLAYLIST_PICKER;
  }

  /** 管理模式：把选中歌曲从当前歌单移出，不删除本地文件。 */
  private removeSelectedFromPlaylist(): void {
    if (this.selectedIds.length === 0) {
      return;
    }
    const ids: string[] = this.selectedIds.slice();
    const removed: number = this.vm.removeSongsFromPlaylist(this.selectedPlaylistId, ids);
    this.exitManage();
    if (removed > 0) {
      this.toast(I18n.t('applied_changes', I18n.t('applied_removed', removed)), TOAST_NORMAL_MS);
    }
  }

  private isPickerSelected(id: string): boolean {
    return this.pickerSelectedIds.indexOf(id) >= 0;
  }

  /** 该歌曲是否已在当前歌单中。 */
  private isPickerExisting(id: string): boolean {
    return this.pickerExistingIds.indexOf(id) >= 0;
  }

  private isPickerRemoved(id: string): boolean {
    return this.pickerRemovedIds.indexOf(id) >= 0;
  }

  /** 已在歌单里的歌曲点选后进入「待移出」，再次点击撤销。 */
  private toggleExistingSong(id: string): void {
    if (this.isPickerRemoved(id)) {
      this.pickerRemovedIds = this.pickerRemovedIds.filter((value: string) => value !== id);
    } else {
      this.pickerRemovedIds = this.pickerRemovedIds.concat([id]);
    }
  }

  private togglePickerSong(id: string): void {
    if (this.isPickerExisting(id)) {
      this.toggleExistingSong(id);
      return;
    }
    if (this.isPickerSelected(id)) {
      this.pickerSelectedIds = this.pickerSelectedIds.filter((value: string) => value !== id);
    } else {
      this.pickerSelectedIds = this.pickerSelectedIds.concat([id]);
    }
  }

  /** 选歌面板副标题：只提示本次待移出的歌曲，待添加数量不再展示。 */
  private pickerSummary(): string {
    const removing: number = this.pickerRemovedIds.length;
    return removing > 0 ? I18n.t('pending_remove', removing) : '';
  }

  private openSongPicker(): void {
    if (this.manageMode) {
      this.exitManage();
    }
    this.getUIContext().getFocusController().clearFocus();
    const playlist: Playlist | undefined = this.vm.getPlaylist(this.selectedPlaylistId);
    this.pickerExistingIds = playlist !== undefined ? playlist.songIds.slice() : [];
    this.pickerSelectedIds = [];
    this.pickerRemovedIds = [];
    this.pickerSearch = '';
    this.pickerIndexTouching = false;
    this.pickerPendingLetter = '';
    this.pickerActiveLetter = '';
    this.clearSearchText();
    this.showSearchBar = false;
    this.showSongPicker = true;
  }

  private closeSongPicker(): void {
    this.getUIContext().getFocusController().clearFocus();
    this.showSongPicker = false;
    this.pickerSelectedIds = [];
    this.pickerExistingIds = [];
    this.pickerRemovedIds = [];
    this.pickerSearch = '';
    this.pickerActiveLetter = '';
    this.pickerIndexTouching = false;
    this.pickerPendingLetter = '';
  }

  private confirmSongPicker(): void {
    const added: number = this.vm.addSongsToPlaylist(this.selectedPlaylistId, this.pickerSelectedIds);
    const removed: number = this.vm.removeSongsFromPlaylist(this.selectedPlaylistId, this.pickerRemovedIds);
    this.closeSongPicker();
    if (added === 0 && removed === 0) {
      return;
    }
    const parts: string[] = [];
    if (added > 0) {
      parts.push(I18n.t('applied_added', added));
    }
    if (removed > 0) {
      parts.push(I18n.t('applied_removed', removed));
    }
    this.toast(I18n.t('applied_changes', parts.join(I18n.t('list_separator'))), TOAST_NORMAL_MS);
  }

  // ---------------- 选歌面板 ----------------

  /** 选歌面板数据版本：分组/过滤由面板内部完成，这里只传轻量版本号。 */
  private pickerDataVersion(): string {
    return `${this.vm.libraryVersion}|${this.vm.blockedVersion}|${this.vm.sortMode}|` +
      `${this.vm.sortAscending}|${this.languageVersion}`;
  }

  private onPickerIndexTouch(event: TouchEvent): void {
    if (event.type === TouchType.Down) {
      this.pickerIndexTouching = true;
      this.pickerPendingLetter = '';
      return;
    }
    if (event.type !== TouchType.Up && event.type !== TouchType.Cancel) {
      return;
    }
    this.pickerIndexTouching = false;
    const letter: string = this.pickerPendingLetter;
    this.pickerPendingLetter = '';
    if (letter.length > 0 && letter !== this.pickerActiveLetter) {
      this.pickerActiveLetter = letter;
    }
  }

  // ---------------- 页面切换 ----------------

  /** 某一页对播放控件层的目标不透明度：列表页为 0，播放页/歌词页为 1。 */
  private dockTarget(page: number): number {
    return page > 0 ? 1 : 0;
  }

  /** 播放控件层的尺寸/位置：竖屏统一贴底，横屏分栏时改用嵌入模式。 */
  private dockHeightVp(): number {
    return playerDockHeightVp(this.toVp(displayHeightPx()), this.isCompactScreen);
  }

  private dockHeightSpec(): Length {
    return this.dockHeightVp();
  }

  /** 播放页和歌词页共用的渐隐高度，由歌词页顶部歌曲信息决定。 */
  private sharedFadeHeight(): number {
    const base: number = this.safeTop + EDGE_FADE_TOP_BASE;
    if (this.lyricHeaderBottomVp > 0) {
      return Math.max(base, this.lyricHeaderBottomVp + EDGE_FADE_INFO_TAIL);
    }
    return base;
  }

  private updateLyricHeaderBottom(bottom: number): void {
    if (Math.abs(bottom - this.lyricHeaderBottomVp) > LAYOUT_EPSILON) {
      this.lyricHeaderBottomVp = bottom;
    }
  }

  /** 外屏短屏歌词页隐藏头部：停稳后不再绘制左上角小封面，避免悬浮残影。 */
  private coverHiddenOnCompactLyrics(): boolean {
    return this.isCompactScreen && this.pageIndex === 2 && !this.morphActive &&
      this.openProgress < 0 && this.returnProgress < 0;
  }

  private dockPosition(): Position {
    return { x: 0, y: '100%' };
  }

  /** 矮宽屏：限制底部面板高度，避免超出屏幕。 */
  private compactWide(): boolean {
    return this.isWide && this.toVp(displayHeightPx()) < COMPACT_HEIGHT_VP;
  }

  private goToPage(index: number): void {
    const maxPage: number = this.sideBySide() ? 1 : 2;
    const target: number = index <= 0 ? 0 : (index >= maxPage ? maxPage : index);
    if (target === 0) {
      if (this.pageIndex === 0) {
        return;
      }
      this.clickMorphTarget = -1;
      // 只有封面参与动画：列表直接出现，封面飞回迷你播放器
      this.dockReveal = 0;
      this.returnFromLyrics = this.pageIndex === 2;
      if (this.playerCoverFrame.size > 0 && this.miniCoverFrame.size > 0) {
        this.returnProgress = 0;
        this.morphActive = true;
        this.miniCoverHidden = true;
        this.pageIndex = 0;
        this.getUIContext().animateTo({
          duration: Theme.D_TRANSITION,
          curve: Theme.EASE,
          onFinish: () => {
            this.returnProgress = -1;
            this.morphActive = false;
            this.miniCoverHidden = false;
            this.coverMorph = 0;
          }
        }, () => {
          this.returnProgress = 1;
        });
      } else {
        this.pageIndex = 0;
      }
      return;
    }
    const previous: number = this.pageIndex;
    const fromList: boolean = previous === 0;
    if (fromList) {
      // 只有封面参与动画：页面直接切到播放页，封面从迷你播放器展开
      this.dockReveal = 1;
      if (this.miniCoverFrame.size > 0) {
        this.openProgress = 0;
        this.morphActive = true;
        this.pageIndex = target;
        setTimeout(() => {
          this.startOpenHero();
        }, 16);
      } else {
        this.getUIContext().animateTo({ duration: Theme.D_TRANSITION, curve: Theme.EASE }, () => {
          this.pageIndex = target;
        });
      }
    } else {
      this.pageIndex = target;
      this.dockReveal = 1;
      if (previous !== target) {
        // 点击封面切歌词：共享封面按与 Swiper 相同的时长推进
        if (previous === 1 && target === 2 && this.playerCoverFrame.size > 0) {
          this.coverMorph = 0;
          this.morphActive = true;
          this.clickMorphTarget = 2;
          this.getUIContext().animateTo({
            duration: Theme.D_TRANSITION,
            curve: Theme.EASE,
            onFinish: () => {
              if (this.pageIndex === 2) {
                this.morphActive = false;
                this.coverMorph = 1;
              }
              if (this.clickMorphTarget === 2) {
                this.clickMorphTarget = -1;
              }
            }
          }, () => {
            this.coverMorph = 1;
          });
        } else if (previous === 2 && target === 1 && this.playerCoverFrame.size > 0) {
          this.coverMorph = 1;
          this.morphActive = true;
          this.clickMorphTarget = 1;
          this.getUIContext().animateTo({
            duration: Theme.D_TRANSITION,
            curve: Theme.EASE,
            onFinish: () => {
              if (this.pageIndex === 1) {
                this.morphActive = false;
                this.coverMorph = 0;
              }
              if (this.clickMorphTarget === 1) {
                this.clickMorphTarget = -1;
              }
            }
          }, () => {
            this.coverMorph = 0;
          });
        }
        this.swiperController.changeIndex(target - 1, true);
      }
    }
  }

  /** 播放页封面 → 歌词页头部小封面：按滑动进度插值位置。 */
  private morphX(): number {
    if (this.openProgress >= 0) {
      const start: number = this.miniCoverFrame.x - this.rootOriginX;
      const end: number = this.playerCoverFrame.x - this.rootOriginX;
      return start + (end - start) * this.openProgress;
    }
    if (this.returnProgress >= 0) {
      const start: number = this.returnFromLyrics
        ? Theme.PAGE_PADDING
        : this.playerCoverFrame.x - this.rootOriginX;
      const end: number = this.miniCoverFrame.x - this.rootOriginX;
      return start + (end - start) * this.returnProgress;
    }
    const start: number = this.playerCoverFrame.x - this.rootOriginX;
    return start + (Theme.PAGE_PADDING - start) * this.coverMorph;
  }

  private morphY(): number {
    if (this.openProgress >= 0) {
      const start: number = this.miniCoverFrame.y - this.rootOriginY;
      const end: number = this.playerCoverFrame.y - this.rootOriginY;
      return start + (end - start) * this.openProgress;
    }
    if (this.returnProgress >= 0) {
      const start: number = this.returnFromLyrics
        ? this.safeTop + 48
        : this.playerCoverFrame.y - this.rootOriginY;
      const end: number = this.miniCoverFrame.y - this.rootOriginY;
      return start + (end - start) * this.returnProgress;
    }
    const start: number = this.playerCoverFrame.y - this.rootOriginY;
    const end: number = this.safeTop + 48;
    return start + (end - start) * this.coverMorph;
  }

  private morphSize(): number {
    if (this.openProgress >= 0) {
      return 44 + (this.playerCoverFrame.size - 44) * this.openProgress;
    }
    if (this.returnProgress >= 0) {
      const start: number = this.returnFromLyrics ? 48 : this.playerCoverFrame.size;
      return start + (44 - start) * this.returnProgress;
    }
    return this.playerCoverFrame.size + (48 - this.playerCoverFrame.size) * this.coverMorph;
  }

  private morphRadius(): number {
    // 按圆角与尺寸的比例插值，让圆角矩形在收缩/放大过程中逐步变成圆形
    const playerRatio: number = Theme.R_COVER / Math.max(1, this.playerCoverFrame.size);
    const lyricRatio: number = Theme.R_THUMB / 48;
    if (this.openProgress >= 0) {
      const ratio: number = 0.5 + (playerRatio - 0.5) * this.openProgress;
      return ratio * this.morphSize();
    }
    if (this.returnProgress >= 0) {
      const startRatio: number = this.returnFromLyrics ? lyricRatio : playerRatio;
      const ratio: number = startRatio + (0.5 - startRatio) * this.returnProgress;
      return ratio * this.morphSize();
    }
    const ratio: number = playerRatio + (lyricRatio - playerRatio) * this.coverMorph;
    return ratio * this.morphSize();
  }

  /** 迷你播放器封面图片有 1.08 的内容放大，飞行时同步插值，保证落点与迷你封面一致。 */
  private morphContentScale(): number {
    if (this.openProgress >= 0) {
      return 1.08 + (1 - 1.08) * this.openProgress;
    }
    if (this.returnProgress >= 0) {
      return 1 + (1.08 - 1) * this.returnProgress;
    }
    return 1;
  }

  /** 播放页封面尺寸（vp），与 PlayerView 的计算保持一致。 */
  private playerCoverDimension(): number {
    const width: number = this.getUIContext().px2vp(displayWidthPx());
    const height: number = this.getUIContext().px2vp(displayHeightPx());
    return coverDimensionVp(width, height, this.sideBySide());
  }

  /** 启动从迷你播放器展开到播放页的共享封面动画。 */
  private startOpenHero(): void {
    if (this.openProgress !== 0 || this.playerCoverFrame.size <= 0) {
      return;
    }
    this.getUIContext().animateTo({
      duration: Theme.D_TRANSITION,
      curve: Theme.EASE,
      onFinish: () => {
        this.openProgress = -1;
        this.morphActive = false;
        this.coverMorph = 0;
      }
    }, () => {
      this.openProgress = 1;
    });
  }

  private openPlayer(): void {
    this.goToPage(1);
  }

  private openLyrics(): void {
    if (this.sideBySide()) {
      return;
    }
    this.goToPage(2);
  }

  private openSettings(openFolderSheet: boolean = false): void {
    this.settingsInitialFolderSheet = openFolderSheet;
    this.getUIContext().animateTo({ duration: Theme.D_TRANSITION, curve: Theme.EASE }, () => {
      this.showSettings = true;
    });
  }

  private closeSettings(): void {
    this.settingsInitialFolderSheet = false;
    this.getUIContext().animateTo({ duration: Theme.D_TRANSITION, curve: Theme.EASE }, () => {
      this.showSettings = false;
    });
  }

  private tabIndexForMode(mode: number): number {
    return tabIndexForMode(this.tabOrder, mode);
  }

  private modeAtTabIndex(index: number): number {
    return modeAtTabIndex(this.tabOrder, index);
  }

  /** 兼容旧数据：去重、忽略越界值，并补齐缺失分类。 */
  private normalizeTabOrder(values: number[]): number[] {
    return normalizeTabOrder(values, VIEW_TABS.length, DEFAULT_TAB_ORDER);
  }

  private loadTabOrder(): number[] {
    return loadTabOrder(CacheService.getInstance());
  }

  private saveTabOrder(): void {
    saveTabOrder(CacheService.getInstance(), this.tabOrder);
  }

  /** 标签拖动结束后提交顺序，并保持当前分类页不变。 */
  private reorderLibraryTabs(order: number[]): void {
    const next: number[] = this.normalizeTabOrder(order);
    let changed: boolean = next.length !== this.tabOrder.length;
    if (!changed) {
      for (let i = 0; i < next.length; i++) {
        if (next[i] !== this.tabOrder[i]) {
          changed = true;
          break;
        }
      }
    }
    if (!changed) {
      return;
    }
    const oldPosition: number = this.tabIndexForMode(this.viewMode);
    const position: number = next.indexOf(this.viewMode);
    const selectedMoved: boolean = oldPosition !== position;
    if (selectedMoved) {
      this.tabAnimationDuration = 0;
    }
    this.tabOrderChangeGuard = true;
    this.tabOrder = next;
    this.initialTabsIndex = position >= 0 ? position : 0;
    this.saveTabOrder();
    // ForEach 重排后 Tabs 可能短暂按旧位置渲染，下一帧把当前分类页拉回正确位置。
    setTimeout(() => {
      try {
        this.libraryTabsController.changeIndex(position);
        if (!this.manageMode && !this.showSongPicker) {
          this.viewTabsScroller.scrollToIndex(position, true, ScrollAlign.AUTO);
        }
        if (selectedMoved) {
          setTimeout(() => {
            this.tabAnimationDuration = 280;
          }, 120);
        }
      } catch (err) {
        if (selectedMoved) {
          this.tabAnimationDuration = 280;
        }
      }
    }, 0);
    setTimeout(() => {
      this.tabOrderChangeGuard = false;
    }, 360);
  }

  /** 点击顶部分类标签：先同步高亮，再驱动 Tabs 切换。 */
  private switchLibraryTab(mode: number): void {
    if (this.tabOrderChangeGuard) {
      return;
    }
    const position: number = this.tabIndexForMode(mode);
    if (position < 0 || position >= this.tabOrder.length) {
      return;
    }
    this.onLibraryTabChange(position);
    this.libraryTabsController.changeIndex(position);
  }

  /** Tabs 开始切换（含跟手滑动结束）时同步顶栏高亮与页面状态。 */
  private onLibraryTabChange(index: number): void {
    if (this.tabOrderChangeGuard) {
      return;
    }
    if (index < 0 || index >= this.tabOrder.length) {
      return;
    }
    // Tabs 的 index 参数会在 Tabs 因其他状态（如打开底部面板）重渲染时重新应用；
    // 持续同步当前位置，避免被重置回首个分类。
    this.initialTabsIndex = index;
    const mode: number = this.modeAtTabIndex(index);
    if (this.viewMode === mode) {
      return;
    }
    this.viewMode = mode;
    this.clearSearchText();
    this.activeSheet = SheetKind.NONE;
    // 切标签期间暂停后台封面恢复，避免与列表重建/封面解码抢主线程。
    this.vm.setCoverRestorePaused(true);
    setTimeout(() => {
      this.vm.setCoverRestorePaused(false);
    }, TAB_SWITCH_COVER_PAUSE_MS);
    if (!this.manageMode && !this.showSongPicker) {
      try {
        // AUTO：标签已完整可见时不滚动，被屏幕边缘裁切时只移动到刚好完整显示。
        this.viewTabsScroller.scrollToIndex(index, true, ScrollAlign.AUTO);
      } catch (err) {
      }
    }
  }

  private playFromList(song: Song): void {
    const index: number = this.vm.songs.indexOf(song);
    if (index >= 0) {
      // 从音乐库点歌时退出歌单队列，按音乐库顺序继续
      this.vm.clearPlayQueue();
      this.vm.playIndex(index);
    }
  }

  /** 歌单详情点歌：保留歌单队列，从点击的歌曲开始继续。 */
  private playFromPlaylist(song: Song): void {
    if (this.selectedPlaylistId.length > 0 &&
      this.vm.playPlaylistSong(this.selectedPlaylistId, song.id)) {
      return;
    }
    this.playFromList(song);
  }

  /** 二级页点歌：歌单按歌单队列播放，歌手/专辑/文件夹按当前分组队列播放。 */
  private playFromDetail(song: Song): void {
    if (this.isPlaylistDetail()) {
      this.playFromPlaylist(song);
      return;
    }
    if (!this.vm.playSongsFrom(this.detailSongs(), song.id)) {
      this.playFromList(song);
    }
  }

  /** 全部播放当前二级页歌曲：队列按当前列表顺序。 */
  private playDetailAll(): void {
    const songs: Song[] = this.detailSongs();
    if (songs.length === 0) {
      this.toast(I18n.t('playlist_has_no_songs'), TOAST_SHORT_MS);
      return;
    }
    this.vm.playSongs(songs);
    this.openPlayer();
  }

  /**
   * 下拉刷新：只补齐缺失封面；歌词仅在播放时加载。
   * 刷新动画立刻结束，不弹提示。
   */
  private onPullRefresh(): void {
    try {
      this.vm.refreshMissingCovers();
    } finally {
      this.listRefreshing = false;
    }
  }

  build() {
    Stack() {
      // 主题切换时切换分支，强制整棵树按新令牌重建（静态颜色无法依赖响应式刷新）
      if (this.darkMode) {
        this.RootContent()
      } else {
        this.RootContent()
      }
      // Debug 构建才渲染的右上角斜向标识
      DebugBadge()
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  RootContent() {
    Stack() {
      Background({ vm: this.vm, songId: this.backgroundSongId(), coverVersion: this.vm.coverVersion })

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

      // 列表页常驻，避免进入播放页后被销毁导致滚动位置丢失
      this.ListPage()

      if (this.pageIndex > 0) {
        if (this.sideBySide()) {
          // 横屏单页分栏：左栏=播放页+播放控件，右栏=纯歌词
          Row() {
            Stack() {
              PageEdgeFade({
                topHeight: this.sharedFadeHeight(),
                bottomHeight: this.sharedFadeHeight()
              })

              Column() {
                PlayerPage({
                  vm: this.vm,
                  safeTop: this.safeTop,
                  wide: true,
                  embedded: true,
                  edgeFadeHeight: this.sharedFadeHeight(),
                  compactScreen: this.isCompactScreen,
                  onOpenLyrics: () => {
                    this.openLyrics();
                  },
                  onCoverFrame: (frame: CoverFrame) => {
                    if (this.openProgress >= 0) {
                      this.playerCoverFrame = frame;
                      this.startOpenHero();
                      return;
                    }
                    if (!this.morphActive && this.coverMorph < 0.01) {
                      this.playerCoverFrame = frame;
                    }
                  }
                })
                  .width('100%')

                PlayerDock({
                  vm: this.vm,
                  embedded: true,
                  onShowList: () => {
                    this.activeSheet = SheetKind.QUEUE;
                  }
                })
                  .width('100%')
                  .height(PLAYER_DOCK_HEIGHT)
              }
              .width('100%')
              .height('100%')
              .justifyContent(FlexAlign.Center)
            }
            .layoutWeight(1)
            .height('100%')

            LyricsPage({
              vm: this.vm,
              safeTop: this.safeTop,
              wide: true,
              embedded: true,
              compactScreen: this.isCompactScreen,
              edgeFadeHeight: this.sharedFadeHeight(),
              lyricsVersion: this.vm.lyricsContentVersion,
              onHeaderInfoBottom: (bottom: number) => {
                this.updateLyricHeaderBottom(bottom);
              },
              currentLyricIndex: this.vm.currentLyricIndex,
              songId: this.currentSongId()
            })
              .width('50%')
              .height('100%')
          }
          .width('100%')
          .height('100%')
          // 过渡期间盖在淡出的列表之上，避免播放页从列表文字后面透出。
          .zIndex(1)
          // 设置页与播放页共用同一套背景，设置页打开时隐藏页面内容，避免透出封面
          .visibility(this.showSettings ? Visibility.Hidden : Visibility.Visible)
          .transition(TransitionEffect.IDENTITY)
        } else {
          Swiper(this.swiperController) {
            PlayerPage({
              vm: this.vm,
              safeTop: this.safeTop,
              wide: false,
              edgeFadeHeight: this.sharedFadeHeight(),
              compactScreen: this.isCompactScreen,
              onOpenLyrics: () => {
                this.openLyrics();
              },
              onCoverFrame: (frame: CoverFrame) => {
                if (this.openProgress >= 0) {
                  this.playerCoverFrame = frame;
                  this.startOpenHero();
                  return;
                }
                // 只在播放页完全停稳时记录封面位置；滑动尾段封面已随页面移出屏幕，不能作为起点
                if (!this.morphActive && this.pageIndex === 1 && this.coverMorph < 0.01) {
                  this.playerCoverFrame = frame;
                }
              }
            })

            LyricsPage({
              vm: this.vm,
              safeTop: this.safeTop,
              wide: false,
              compactScreen: this.isCompactScreen,
              edgeFadeHeight: this.sharedFadeHeight(),
              lyricsVersion: this.vm.lyricsContentVersion,
              onHeaderInfoBottom: (bottom: number) => {
                this.updateLyricHeaderBottom(bottom);
              },
              currentLyricIndex: this.vm.currentLyricIndex,
              songId: this.currentSongId()
            })
          }
          .loop(false)
          // 首/尾页到头即停：避免回弹把整页拖走、露出根层背景并裁切封面/标题
          .effectMode(EdgeEffect.None)
          .indicator(this.pageDotsController)
          .duration(Theme.D_TRANSITION)
          .curve(Theme.EASE)
          .width('100%')
          .height('100%')
          // 过渡期间盖在淡出的列表之上，避免播放页从列表文字后面透出。
          .zIndex(1)
          // 设置页与播放页共用同一套背景，设置页打开时隐藏页面内容，避免透出封面
          .visibility(this.showSettings ? Visibility.Hidden : Visibility.Visible)
          .onChange((index: number) => {
            this.pageIndex = index + 1;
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
          })
          // 播放页/歌词页滑动时按页面完成度驱动共享封面
          .onContentDidScroll((selectedIndex: number, index: number, position: number,
            mainAxisLength: number) => {
            if (index === 1) {
              if (this.clickMorphTarget >= 0) {
                return;
              }
              const morphProgress: number = Math.min(1, Math.max(0, 1 - position));
              this.coverMorph = morphProgress;
              this.morphActive = morphProgress > 0.001 && morphProgress < 0.999;
            }
          })
          // 只有封面做路径与缩放动画，页面其余内容直接切换。
          .transition(TransitionEffect.IDENTITY)
        }
      }

      // 播放页↔歌词页、播放页→列表：共享封面常驻一层，显隐并随进度移动/缩放
      if (this.hasCurrent() &&
        (this.playerCoverFrame.size > 0 || (this.openProgress >= 0 && this.miniCoverFrame.size > 0)) &&
        (this.pageIndex > 0 || this.returnProgress >= 0 || this.openProgress >= 0)) {
        CoverArt({
          path: this.currentCover(),
          dimension: this.morphSize(),
          decodeDimension: this.playerCoverDimension(),
          radius: this.morphRadius(),
          contentScale: this.morphContentScale(),
          version: this.vm.coverVersion
        })
          .position({ x: this.morphX(), y: this.morphY() })
          // 设置页打开时不绘制共享封面：避免接续等导航状态变化把封面盖到设置页之上
          .visibility(!this.showSettings && !this.coverHiddenOnCompactLyrics() &&
            (this.pageIndex >= 1 || this.morphActive || this.openProgress >= 0 ||
            this.returnProgress >= 0) ? Visibility.Visible : Visibility.Hidden)
          .transition(TransitionEffect.IDENTITY)
          // 共享封面盖在 Swiper 之上：只保留点击，横向拖动交给下层 Swiper 跟手翻页
          .hitTestBehavior(HitTestMode.Transparent)
          .onClick(() => {
            if (this.morphActive || this.sideBySide()) {
              return;
            }
            if (this.pageIndex === 1) {
              this.openLyrics();
            } else if (this.pageIndex === 2) {
              this.openPlayer();
            }
          })
          .zIndex(2)
      }

      // 播放页/歌词页共用顶部栏：挂在 Swiper 之外，翻页时不重建、不闪烁
      if (this.pageIndex > 0 && !this.showSettings) {
        Row() {
          PlayerTopBar({
            lyricsActive: !this.sideBySide() && this.pageIndex === 2,
            backLabel: !this.sideBySide() && this.pageIndex === 2
              ? I18n.t('collapse_lyrics') : I18n.t('collapse_player'),
            showDots: !this.sideBySide(),
            dotsController: this.pageDotsController,
            castVisible: this.vm.castAvailable,
            castActive: this.vm.castActive,
            onCast: () => {
              this.vm.openCastPicker();
            },
            onBack: () => {
              this.goToPage(0);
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
        // 页面容器 zIndex 更高，顶栏和播放控件需要压在其上。
        .zIndex(2)
        .transition(TransitionEffect.IDENTITY)
      }

      // 播放控件固定在 Swiper 之外，播放页与歌词页切换时不重建、不位移；
      // 「我的音乐」列表页隐藏，列表页与播放页滑动时按 dockReveal 淡入淡出。
      // 横屏单页分栏的控件已嵌入左栏，不再使用绝对定位浮层。
      if (!this.sideBySide()) {
        PlayerDock({
          vm: this.vm,
          compact: this.isCompactScreen,
          onShowList: () => {
            this.activeSheet = SheetKind.QUEUE;
          }
        })
          .width('100%')
          .height(this.dockHeightSpec())
          .position(this.dockPosition())
          .translate({
            y: -this.dockHeightVp() + (1 - this.dockReveal) * DOCK_REVEAL_LIFT
          })
          .opacity(this.dockReveal)
          .visibility(this.dockReveal > 0.001 && !this.showSettings ? Visibility.Visible : Visibility.Hidden)
          .hitTestBehavior(this.dockReveal > 0.9 && !this.showSettings ? HitTestMode.Default : HitTestMode.None)
          .zIndex(2)
      }

      // 定位当前播放歌曲：挂在根 Stack 最上层，始终悬浮在歌曲列表之上，不被列表内容压住；
      // 与播放控件层相反，翻页时随列表页一起淡出淡入
      if (this.canShowLocateButton()) {
        LibraryLocateButton({
          dockReveal: this.dockReveal,
          rootOriginX: this.rootOriginX,
          rootOriginY: this.rootOriginY,
          safeTop: this.safeTop,
          onLocate: () => {
            this.locateCurrentSong();
          }
        })
      }

      if (this.pageIndex === 0 && this.hasCurrent() && !this.manageMode && !this.showSongPicker &&
        !this.showSettings) {
        Column() {
          Column() {
            this.MiniPlayerBlock()
          }
          .width('100%')
          .constraintSize({ maxWidth: MINI_PLAYER_MAX_WIDTH })
        }
        .width(this.miniPlayerShellWidth())
        .position({ x: this.miniPlayerShellX(), y: '100%' })
        .translate({ y: -MINI_PLAYER_LIFT })
        .padding({ bottom: LIST_BOTTOM_PADDING })
        // 只在实际胶囊范围内拦截触摸，左右空白交给下层列表
        .hitTestBehavior(HitTestMode.Default)
        // 外壳淡出以保留封面用于共享元素取样。
        .transition(TransitionEffect.OPACITY.animation({ duration: Theme.D_TRANSITION, curve: Theme.EASE }))
      }

      if (this.showSettings) {
        SettingsPage({
          vm: this.vm,
          safeTop: this.safeTop,
          safeBottom: this.safeBottom,
          landscape: this.isLandscape,
          initialFolderSheet: this.settingsInitialFolderSheet,
          onBack: () => {
            this.closeSettings();
            this.refreshBlockedSources();
          }
        })
          .transition(TransitionEffect.OPACITY
            .combine(TransitionEffect.translate({ y: TRANSITION_OFFSET_Y }))
            .animation({ duration: Theme.D_TRANSITION, curve: Theme.EASE }))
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
      const width: number = Number(newValue.width);
      if (width > 0 && Math.abs(width - this.rootWidth) > 0.5) {
        this.rootWidth = width;
      }
    })
    .bindSheet(this.isAnySheetOpen(), this.SheetContent(), {
      // 宽屏/横屏默认会退化为可点击底层的跟手弹窗，这里固定为底部弹窗并禁用外层交互，
      // 保证弹层打开时无法点到底层按钮，与手机行为一致。
      preferType: SheetType.BOTTOM,
      enableOutsideInteractive: false,
      width: this.sheetWidth(),
      height: this.sheetHeight(),
      detents: this.sheetDetents(),
      dragBar: true,
      showClose: false,
      backgroundColor: Immersive.isAvailable() ? Color.Transparent : Theme.BG_ELEV,
      systemMaterial: Immersive.sheet(),
      onWillDismiss: (action: DismissSheetAction) => {
        // 从「添加到歌单」进入新建面板：关闭时先回到选择面板。
        if (this.activeSheet === SheetKind.CREATE && this.createParent !== SheetKind.NONE) {
          this.cancelCreateSheet();
          return;
        }
        // 返回手势：歌词二级菜单回到歌曲操作面板；歌单选择/歌曲信息回到上一级菜单
        if (action.reason === DismissReason.PRESS_BACK) {
          if (this.activeSheet === SheetKind.SONG_ACTIONS && this.songActionsLyricsMenu) {
            this.songActionsLyricsMenu = false;
            this.lyricsSourceLoading = '';
            return;
          }
          if (this.sheetParent === SheetKind.SONG_ACTIONS &&
            (this.activeSheet === SheetKind.SONG_INFO || this.activeSheet === SheetKind.PLAYLIST_PICKER)) {
            this.sheetParent = SheetKind.NONE;
            this.songActionsLyricsMenu = false;
            this.activeSheet = SheetKind.SONG_ACTIONS;
            return;
          }
        }
        action.dismiss();
      },
      // 注册 onWillDismiss 后，下拉关闭默认会先回弹到完全展开的高度再下滑消失；
      // 这里注册回调但不调用 springBack()，取消关闭前的回弹，实现松手即下滑关闭。
      onWillSpringBackWhenDismiss: (springBackAction: SpringBackAction) => {
      },
      onDisappear: () => {
        this.closeAllSheets();
        if (this.pendingOpenFolderSettings) {
          this.pendingOpenFolderSettings = false;
          this.openSettings(true);
        }
      }
    })
  }


  private isAnySheetOpen(): boolean {
    return this.activeSheet !== SheetKind.NONE;
  }

  private sheetWidth(): Dimension {
    if (!this.isLandscape) {
      return '100%';
    }
    const width: number = this.toVp(displayWidthPx());
    return Math.min(Theme.SHEET_MAX_WIDTH, Math.max(0, width - Theme.SHEET_SIDE_GAP * 2));
  }

  private sheetDetents(): [(SheetSize | Length), (SheetSize | Length)?, (SheetSize | Length)?] {
    return [this.sheetHeight()];
  }

  private sheetHeight(): SheetSize | Length {
    if (this.compactWide() &&
      (this.activeSheet === SheetKind.SONG_ACTIONS || this.activeSheet === SheetKind.SONG_INFO)) {
      return Math.max(COMPACT_SHEET_MIN_HEIGHT,
        this.toVp(displayHeightPx()) - this.safeTop - COMPACT_SHEET_TOP_RESERVE);
    }
    if (this.compactWide() && this.activeSheet === SheetKind.PLAYLIST_PICKER) {
      return SheetSize.LARGE;
    }
    if (this.isCompactScreen) {
      if (this.activeSheet === SheetKind.PLAYLIST_PICKER || this.activeSheet === SheetKind.QUEUE) {
        return SheetSize.LARGE;
      }
      if (this.activeSheet === SheetKind.SONG_ACTIONS || this.activeSheet === SheetKind.SONG_INFO) {
        const screenHeight: number = this.windowHeightVp > 0
          ? this.windowHeightVp : this.toVp(displayHeightPx());
        return Math.max(200, screenHeight - this.safeTop - 8);
      }
      return SheetSize.FIT_CONTENT;
    }
    if (this.activeSheet === SheetKind.QUEUE || this.activeSheet === SheetKind.CREATE ||
      this.activeSheet === SheetKind.IMPORT || this.activeSheet === SheetKind.SONG_ACTIONS ||
      this.activeSheet === SheetKind.SONG_INFO || this.activeSheet === SheetKind.SORT) {
      return SheetSize.FIT_CONTENT;
    }
    return SheetSize.MEDIUM;
  }

  private closeAllSheets(): void {
    this.activeSheet = SheetKind.NONE;
    this.renamingPlaylistId = '';
    this.songActionsLyricsMenu = false;
    this.lyricsSourceLoading = '';
    this.sheetParent = SheetKind.NONE;
    this.createParent = SheetKind.NONE;
    this.pendingAddSongs = false;
    this.createName = '';
    this.keyboardHeight = 0;
    this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.OFFSET);
  }

  @Builder
  SheetContent() {
    if (this.activeSheet === SheetKind.SORT) {
      SortSheet({
        sortMode: this.sortSheetMode(),
        ascending: this.sortSheetAscending(),
        onClose: () => {
          this.activeSheet = SheetKind.NONE;
        },
        onToggleDirection: () => {
          this.toggleSortDirection();
        },
        onSelect: (mode: SongSortMode, ascending: boolean) => {
          if (this.isDetailView()) {
            this.setDetailSort(mode, ascending);
          } else {
            this.vm.sortSongs(mode, ascending);
          }
          this.activeSheet = SheetKind.NONE;
        }
      })
    } else if (this.activeSheet === SheetKind.QUEUE) {
      QueueSheet({
        vm: this.vm,
        queueVersion: this.vm.queueVersion,
        currentSongId: this.currentSongId(),
        coverVersion: this.vm.coverVersion,
        listHeight: this.queueListHeight(),
        languageVersion: this.languageVersion,
        onClose: () => {
          this.activeSheet = SheetKind.NONE;
        },
        onClear: () => {
          this.vm.clearPlayQueueByUser();
          this.toast(I18n.t('cleared_queue'), TOAST_SHORT_MS);
        },
        onSaveToPlaylist: () => {
          this.openQueueSavePicker();
        },
        onPlay: (songId: string) => {
          this.vm.playSongById(songId);
        },
        onRemove: (song: Song) => {
          this.vm.removeFromQueue(song.id);
        }
      })
    } else if (this.activeSheet === SheetKind.IMPORT) {
      ImportSheet({
        folderSupported: this.vm.canPickMusicFolder(),
        onClose: () => {
          this.activeSheet = SheetKind.NONE;
        },
        onImportFiles: () => {
          if (this.isImportBusy()) {
            this.toast(I18n.t('import_in_progress'), TOAST_DEFAULT_MS);
            return;
          }
          this.activeSheet = SheetKind.NONE;
          this.vm.importSongs();
        },
        onImportFolder: () => {
          if (this.isImportBusy()) {
            this.toast(I18n.t('import_in_progress'), TOAST_DEFAULT_MS);
            return;
          }
          if (!this.vm.canPickMusicFolder()) {
            this.toast(I18n.t('folder_unsupported'), TOAST_DEFAULT_MS);
            return;
          }
          this.activeSheet = SheetKind.NONE;
          this.vm.addMusicFolder();
        },
        onSyncFolder: () => {
          this.pendingOpenFolderSettings = true;
          this.activeSheet = SheetKind.NONE;
        }
      })
    } else if (this.activeSheet === SheetKind.CREATE) {
      CreatePlaylistSheet({
        name: this.createName,
        renaming: this.renamingPlaylistId.length > 0,
        subtitle: this.pendingAddSongs
          ? I18n.plural('new_playlist_selection', this.pickerSongIds.length) : '',
        keyboardHeight: this.keyboardHeight,
        onCancel: () => {
          this.cancelCreateSheet();
        },
        onConfirm: () => {
          this.confirmCreatePlaylist();
        }
      })
    } else if (this.activeSheet === SheetKind.PLAYLIST_PICKER) {
      PlaylistPickerSheet({
        vm: this.vm,
        selectedCount: this.pickerSongIds.length,
        showBack: this.sheetParent === SheetKind.SONG_ACTIONS || this.sheetParent === SheetKind.QUEUE,
        languageVersion: this.languageVersion,
        onBack: () => {
          const parent: SheetKind = this.sheetParent;
          this.sheetParent = SheetKind.NONE;
          this.pickerSongIds = [];
          this.songActionsLyricsMenu = false;
          this.activeSheet = parent === SheetKind.QUEUE ? SheetKind.QUEUE : SheetKind.SONG_ACTIONS;
        },
        onClose: () => {
          this.pickerSongIds = [];
          this.activeSheet = SheetKind.NONE;
        },
        onNewPlaylist: () => {
          this.openCreateSheet(true);
        },
        onPick: (playlistId: string) => {
          this.addSelectedToPlaylist(playlistId);
        }
      })
    } else if (this.activeSheet === SheetKind.SONG_ACTIONS) {
      if (this.compactWide() || this.isCompactScreen) {
        Scroll() {
          SongActionSheet({
            songId: this.actionSong !== undefined ? this.actionSong.id : '',
            title: this.actionSong !== undefined ? I18n.displaySongTitle(this.actionSong.title) : '',
            artist: this.actionSong !== undefined ? I18n.displayArtist(this.actionSong.artist) : '',
            lyricsMenu: this.songActionsLyricsMenu,
            lyricsSourceLoading: this.lyricsSourceLoading,
            lyricsSourceVersion: this.vm.lyricsSourceVersion,
            cloudOnly: this.actionSong !== undefined ? this.actionSong.cloudOnly : false,
            onClose: () => {
              this.activeSheet = SheetKind.NONE;
            },
            onBackLyrics: () => {
              this.songActionsLyricsMenu = false;
            },
            onNext: () => {
              this.actionSongNext();
            },
            onAddToQueue: () => {
              this.actionSongQueue();
            },
            onAddToPlaylist: () => {
              this.actionSongPlaylist();
            },
            onShare: () => {
              this.actionSongShare();
            },
            onSaveAs: () => {
              this.actionSongSaveAs();
            },
            onOpenLyricsMenu: () => {
              this.songActionsLyricsMenu = true;
            },
            onOpenInfo: () => {
              this.actionSongInfo();
            },
            onBlock: () => {
              this.actionSongBlock();
            },
            onDelete: () => {
              this.actionSongDelete();
            },
            onPickLocalLyrics: () => {
              this.actionSongLyrics();
            },
            onPickLyricsSource: (source: string) => {
              this.actionSongLyricsSource(source);
            },
            onClearLyrics: () => {
              this.actionSongClearLyrics();
            }
          })
        }
        .width('100%')
        .height('100%')
        .scrollBar(BarState.Off)
      } else {
        SongActionSheet({
          songId: this.actionSong !== undefined ? this.actionSong.id : '',
          title: this.actionSong !== undefined ? I18n.displaySongTitle(this.actionSong.title) : '',
          artist: this.actionSong !== undefined ? I18n.displayArtist(this.actionSong.artist) : '',
          lyricsMenu: this.songActionsLyricsMenu,
          lyricsSourceLoading: this.lyricsSourceLoading,
          lyricsSourceVersion: this.vm.lyricsSourceVersion,
          cloudOnly: this.actionSong !== undefined ? this.actionSong.cloudOnly : false,
          onClose: () => {
            this.activeSheet = SheetKind.NONE;
          },
          onBackLyrics: () => {
            this.songActionsLyricsMenu = false;
          },
          onNext: () => {
            this.actionSongNext();
          },
          onAddToQueue: () => {
            this.actionSongQueue();
          },
          onAddToPlaylist: () => {
            this.actionSongPlaylist();
          },
          onShare: () => {
            this.actionSongShare();
          },
          onSaveAs: () => {
            this.actionSongSaveAs();
          },
          onOpenLyricsMenu: () => {
            this.songActionsLyricsMenu = true;
          },
          onOpenInfo: () => {
            this.actionSongInfo();
          },
          onBlock: () => {
            this.actionSongBlock();
          },
          onDelete: () => {
            this.actionSongDelete();
          },
          onPickLocalLyrics: () => {
            this.actionSongLyrics();
          },
          onPickLyricsSource: (source: string) => {
            this.actionSongLyricsSource(source);
          },
          onClearLyrics: () => {
            this.actionSongClearLyrics();
          }
        })
      }
    } else if (this.activeSheet === SheetKind.SONG_INFO) {
      if (this.compactWide() || this.isCompactScreen) {
        Scroll() {
          this.SongInfoContent()
        }
        .width('100%')
        .height('100%')
        .scrollBar(BarState.Off)
      } else {
        this.SongInfoContent()
      }
    } else {
      Column()
        .width('100%')
        .height(1)
    }
  }

  @Builder
  SongInfoContent() {
    SongInfoSheet({
      songId: this.infoSong.id,
      title: this.infoSong.title,
      artist: this.infoSong.artist,
      album: this.infoSong.album,
      contentHash: this.infoSong.contentHash,
      filePath: this.infoSong.filePath,
      sourcePath: this.infoSong.sourcePath,
      coverPath: this.infoSong.coverPath,
      initialDurationMs: this.infoSong.durationMs,
      initialFileSize: this.infoSong.size,
      playCount: this.vm.playCount(this.infoSong.id),
      cloudOnly: this.infoSong.cloudOnly,
      sourceVersion: this.vm.lyricsSourceVersion,
      coverVersion: this.vm.coverVersion,
      libraryVersion: this.vm.libraryVersion,
      loudnessGainDb: this.infoSong.loudnessGainDb,
      loudnessReady: this.infoSong.loudnessReady,
      loudnessSource: this.infoSong.loudnessSource,
      volumeBalance: this.vm.volumeBalance,
      loudnessVersion: this.vm.loudnessVersion,
      showBack: this.sheetParent === SheetKind.SONG_ACTIONS,
      onBack: () => {
        this.sheetParent = SheetKind.NONE;
        this.songActionsLyricsMenu = false;
        this.activeSheet = SheetKind.SONG_ACTIONS;
      },
      onRefreshCover: () => this.vm.refreshCover(this.infoSong.id),
      onClose: () => {
        this.activeSheet = SheetKind.NONE;
      }
    })
  }

  @Builder
  ListPage() {
    Stack() {
      Column() {
        this.ListHeaderBlock()
        this.ViewTabsBlock()
        this.LibraryBody()
      }
      .width('100%')
      .height('100%')
      .padding({ top: this.safeTop })

      if (this.manageMode && this.pageIndex === 0 && !this.showSettings) {
        ManageBar({
          selectedCount: this.selectedIds.length,
          managePlaylists: this.managePlaylists(),
          removeFromPlaylist: this.isPlaylistDetail(),
          onFavorite: () => {
            this.likeSelectedSongs();
          },
          onAddToPlaylist: () => {
            this.pickerSongIds = this.selectedIds.slice();
            this.sheetParent = SheetKind.NONE;
            this.activeSheet = SheetKind.PLAYLIST_PICKER;
          },
          onRemoveFromPlaylist: () => {
            this.removeSelectedFromPlaylist();
          },
          onBlock: () => {
            this.confirmBlockSelectedSongs();
          },
          onDelete: () => {
            if (this.managePlaylists()) {
              this.confirmDeletePlaylists(this.selectedIds);
            } else {
              this.confirmDelete(this.selectedIds);
            }
          }
        })
      }

    }
    .width('100%')
    .height('100%')
    // 设置页是覆盖在整个应用之上的毛玻璃页面，列表内容需要隐藏，避免文字透出；
    // 进入播放页时保留列表自身状态（含滚动位置），仅隐藏不销毁
    .visibility(this.showSettings || this.pageIndex > 0 ? Visibility.Hidden : Visibility.Visible)
    .hitTestBehavior(this.pageIndex === 0 && !this.showSettings ? HitTestMode.Default : HitTestMode.None)
    .transition(TransitionEffect.IDENTITY)
  }

  @Builder
  ListHeaderBlock() {
    LibraryHeader({
      vm: this.vm,
      searchText: this.searchText,
      languageVersion: this.languageVersion,
      title: this.pageTitle(),
      compact: this.isCompactScreen,
      showSearchBar: this.showSearchBar,
      showSongPicker: this.showSongPicker,
      manageMode: this.manageMode,
      viewMode: this.viewMode,
      listRowsLayout: this.listRowsLayout,
      allSelected: this.allSelected(),
      detailView: this.isDetailView(),
      playlistDetail: this.isPlaylistDetail(),
      groupDetail: this.isGroupDetail(),
      canRenamePlaylist: this.canRenamePlaylist(),
      onCloseSongPicker: () => {
        this.closeSongPicker();
      },
      onExitManage: () => {
        this.exitManage();
      },
      onConfirmSongPicker: () => {
        this.confirmSongPicker();
      },
      onToggleSelectAll: () => {
        this.toggleSelectAll();
      },
      onOpenSongPicker: () => {
        this.openSongPicker();
      },
      onOpenRenameSheet: () => {
        this.openRenameSheet();
      },
      onToggleSearch: () => {
        this.toggleSearch();
      },
      onCloseSearch: () => {
        this.closeSearch();
      },
      onOpenImport: () => {
        this.activeSheet = SheetKind.IMPORT;
      },
      onToggleListLayout: () => {
        this.toggleListLayout();
      },
      onOpenSettings: () => {
        this.openSettings();
      },
      onCloseDetailView: () => {
        this.closeDetailView();
      },
      onSearchChange: (value: string) => {
        this.onSearchInput(value);
      }
    })
  }

  /** 迷你播放器外壳宽度：窗口宽减去两侧页边距，最大 600vp。 */
  private miniPlayerShellWidth(): number {
    const base: number = this.rootWidth > 0 ? this.rootWidth : this.toVp(displayWidthPx());
    return Math.max(0, Math.min(base - Theme.PAGE_PADDING * 2, MINI_PLAYER_MAX_WIDTH));
  }

  /** 迷你播放器外壳水平位置：在根布局内居中。 */
  private miniPlayerShellX(): number {
    const base: number = this.rootWidth > 0 ? this.rootWidth : this.toVp(displayWidthPx());
    return Math.max(0, (base - this.miniPlayerShellWidth()) / 2);
  }

  @Builder
  MiniPlayerBlock() {
    MiniPlayer({
      vm: this.vm,
      title: this.currentTitle(),
      artist: this.currentArtist(),
      cover: this.currentCover(),
      miniCoverHidden: this.miniCoverHidden,
      onOpenPlayer: () => {
        this.openPlayer();
      },
      onOpenQueue: () => {
        this.activeSheet = SheetKind.QUEUE;
      },
      onCoverArea: (x: number, y: number, size: number) => {
        if (this.pageIndex === 0 && this.returnProgress < 0) {
          // onAreaChange 的窗口坐标不含祖先 translate，组件已补回迷你播放器上移量
          this.miniCoverFrame = { x: x, y: y, size: size };
        }
      }
    })
  }

  @Builder
  ViewTabsBlock() {
    if (!this.manageMode && !this.showSongPicker) {
      LibraryTabs({
        tabOrder: this.tabOrder,
        viewMode: this.viewMode,
        languageVersion: this.languageVersion,
        scroller: this.viewTabsScroller,
        onSelect: (mode: number) => {
          this.switchLibraryTab(mode);
        },
        onReorder: (order: number[]) => {
          this.reorderLibraryTabs(order);
        }
      })
    }
  }

  @Builder
  LibraryBody() {
    Tabs({
      barPosition: BarPosition.Start,
      controller: this.libraryTabsController,
      index: this.initialTabsIndex
    }) {
      ForEach(this.tabOrder, (mode: number) => {
        TabContent() {
          this.LibraryPage(mode)
        }
      }, (mode: number) => `${mode}`)
    }
    .barHeight(0)
    .barMode(BarMode.Fixed)
    .animationDuration(this.tabAnimationDuration)
    // 管理、搜索和面板打开时禁止跟手切换，避免误触丢状态；歌单详情页允许左右滑动切换分类
    .scrollable(!this.manageMode && !this.showSongPicker &&
      !this.isSearching() && this.activeSheet === SheetKind.NONE)
    .onChange((index: number) => {
      this.onLibraryTabChange(index);
    })
    .onAnimationStart((index: number, targetIndex: number) => {
      // 顶栏胶囊在页面切换动画开始时同步高亮，避免等切换结束才变色
      this.onLibraryTabChange(targetIndex);
    })
    .layoutWeight(1)
    .width('100%')
  }

  @Builder
  LibraryPage(mode: number) {
    Column() {
      if (!this.manageMode && mode === LibraryView.SONGS) {
        PlayAllHeader({
          count: this.filteredSongs(mode).length,
          showSort: true,
          showSource: this.vm.cloudSourceFilterAvailable,
          sourceFilter: this.sourceFilter,
          onSource: () => {
            this.cycleSourceFilter();
          },
          onPlayAll: () => {
            const songs: Song[] = this.filteredSongs(mode);
            if (songs.length > 0) {
              this.vm.playSongs(songs);
            }
          },
          onSort: () => {
            this.activeSheet = SheetKind.SORT;
          },
          onManage: () => {
            this.enterManage();
          }
        })
      }

      Column() {
        if (mode === LibraryView.PLAYLISTS && this.showSongPicker) {
          PlaylistSongEditor({
            vm: this.vm,
            searchText: this.pickerSearch,
            refreshing: this.listRefreshing,
            dataVersion: this.pickerDataVersion(),
            activeLetter: this.pickerActiveLetter,
            summary: this.pickerSummary(),
            languageVersion: this.languageVersion,
            existingIds: this.pickerExistingIds,
            selectedIds: this.pickerSelectedIds,
            removedIds: this.pickerRemovedIds,
            onToggleSong: (songId: string) => {
              this.togglePickerSong(songId);
            },
            onIndexTouch: (event: TouchEvent) => {
              this.onPickerIndexTouch(event);
            },
            onClearSearch: () => {
              this.pickerSearch = '';
            }
          })
        } else if (mode === LibraryView.PLAYLISTS) {
          if (this.isPlaylistDetail()) {
            this.CategoryDetail(LibraryView.PLAYLISTS)
          } else {
            this.PlaylistsContent()
          }
        } else if (this.isGroupDetail(mode)) {
          this.CategoryDetail(mode)
        } else if (this.vm.songs.length === 0) {
          EmptyStateView({
            iconName: 'music',
            title: I18n.t('no_songs_title'),
            actionLabel: I18n.t('import_music'),
            actionIcon: 'plus',
            compact: this.isCompactScreen,
            onAction: () => {
              this.activeSheet = SheetKind.IMPORT;
            }
          })
        } else if (this.filteredSongs(mode).length === 0) {
          if (this.isSearching()) {
            EmptyStateView({
              iconName: 'search',
              title: I18n.t('no_matching_songs'),
              actionLabel: I18n.t('clear_search'),
              compact: true,
              onAction: () => {
                this.clearSearchText();
              }
            })
          } else if (this.sourceFilter !== SongSourceFilter.ALL && this.vm.visibleSongs().length > 0) {
            EmptyStateView({
              iconName: 'cloud',
              title: I18n.t('source_filter_empty'),
              actionLabel: I18n.t('source_show_all'),
              actionIcon: 'refresh',
              compact: true,
              onAction: () => {
                this.sourceFilter = SongSourceFilter.ALL;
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
                this.vm.unblockAll();
              }
            })
          }
        } else if (mode === LibraryView.SONGS) {
          this.SongListSurface()
        } else {
          this.SongList(mode)
        }
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  LibrarySongRow(song: Song, detailMode: boolean) {
    SongRow({
      title: song.title,
      artist: song.artist,
      album: song.album,
      coverPath: song.coverPath,
      coverVersion: this.vm.coverVersion,
      isCurrent: this.isCurrentSong(song),
      highlighted: this.isDefaultHighlightSong(song),
      selectable: this.manageMode,
      isFavorite: this.vm.isFavorite(song.id),
      showActions: true,
      cloudState: this.vm.cloudSyncBadgeState(song),
      downloading: this.vm.isCloudSongDownloading(song.id),
      selected: this.isSelected(song.id),
      onFavorite: () => {
        this.vm.toggleFavorite(song.id);
      },
      onMore: () => {
        this.openSongActions(song);
      },
      onLongPress: () => {
        this.enterManageFromSong(song);
      },
      onTap: () => {
        if (this.manageMode) {
          this.toggleSelect(song.id);
        } else if (detailMode) {
          this.playFromDetail(song);
        } else {
          this.playFromList(song);
        }
      }
    })
  }

  @Builder
  LibrarySongCard(song: Song, detailMode: boolean) {
    SongCard({
      title: song.title,
      artist: song.artist,
      album: song.album,
      coverPath: song.coverPath,
      coverVersion: this.vm.coverVersion,
      coverSize: detailMode ? this.detailGridCardWidth() : this.gridCardWidth(),
      isCurrent: this.isCurrentSong(song),
      highlighted: this.isDefaultHighlightSong(song),
      selectable: this.manageMode,
      selected: this.isSelected(song.id),
      isFavorite: this.vm.isFavorite(song.id),
      showActions: !this.manageMode,
      cloudState: this.vm.cloudSyncBadgeState(song),
      downloading: this.vm.isCloudSongDownloading(song.id),
      onFavorite: () => {
        this.vm.toggleFavorite(song.id);
      },
      onMore: () => {
        this.openSongActions(song);
      },
      onLongPress: () => {
        this.enterManageFromSong(song);
      },
      onTap: () => {
        if (this.manageMode) {
          this.toggleSelect(song.id);
        } else if (detailMode) {
          this.playFromDetail(song);
        } else {
          this.playFromList(song);
        }
      }
    })
  }

  /** 歌曲页列表/网格共用同一个 Grid 与 Scroller，切换布局时不会重建、不会先回到顶部。 */
  @Builder
  SongListSurface() {
    Stack({ alignContent: Alignment.TopEnd }) {
      GridSurface({
        scroller: this.pageScrollers[LibraryView.SONGS],
        restoreIndex: this.songsVisibleFirst,
        layoutVersion: this.listRowsLayout ? 1 : 0,
        pullToRefresh: true,
        hintText: this.pageSubtitle(),
        paddingTop: this.manageMode && !this.listRowsLayout ? Theme.PAGE_PADDING : 0,
        paddingRight: this.gridRightPadding(),
        columnsTemplate: this.templateFor(this.listRowsLayout ? this.collectionColumns() : this.gridColumns()),
        columnsGap: GRID_GAP,
        rowsGap: this.listRowsLayout ? 0 : GRID_ROW_GAP,
        contentEndOffset: this.manageMode ? Theme.LIST_END_MANAGE : (this.hasCurrent() ? Theme.LIST_END_MINI : 0),
        refreshing: this.listRefreshing,
        onRefresh: () => {
          this.onPullRefresh();
        },
        onScrollStart: () => {
          this.vm.setCoverRestorePaused(true);
        },
        onScrollStop: () => {
          this.vm.setCoverRestorePaused(false);
        },
        onScrollIndex: (first: number, last: number) => {
          if (this.layoutSwitching) {
            return;
          }
          this.songsVisibleFirst = first;
          this.songsVisibleLast = last;
          this.onGridScrollIndex(first);
        }
      }) {
        LazyForEach(this.songsSource, (song: Song) => {
          GridItem() {
            if (this.listRowsLayout) {
              this.LibrarySongRow(song, false)
            } else {
              this.LibrarySongCard(song, false)
            }
          }
        }, (song: Song) => `${song.id}-${this.languageVersion}`)
      }

      if (!this.manageMode && this.indexLetters(LibraryView.SONGS).length > 0) {
        this.IndexBar(LibraryView.SONGS, this.indexLetters(LibraryView.SONGS))
      }
    }
    .layoutWeight(1)
    .width('100%')
    .onAreaChange((oldValue: Area, newValue: Area) => {
      const width: number = Number(newValue.width);
      if (width > 0 && Math.abs(width - this.gridWidth) > LAYOUT_EPSILON) {
        this.gridWidth = width;
        this.songsSource.reload();
      }
    })
  }

  @Builder
  SongList(mode: number) {
    Stack({ alignContent: Alignment.TopEnd }) {
      GridSurface({
        scroller: this.pageScrollers[mode],
        restoreIndex: this.rootVisibleFirst[mode],
        pullToRefresh: true,
        hintText: this.pageSubtitle(),
        paddingTop: this.listRowsLayout ? 0 : Theme.PAGE_PADDING,
        paddingRight: this.listRowsLayout
          ? (this.collectionColumns() > 1 && this.indexLetters(mode).length > 0 ? INDEX_BAR_RESERVED_WIDTH : Theme.PAGE_PADDING)
          : this.collectionGridRightPadding(mode),
        columnsTemplate: this.templateFor(this.listRowsLayout
          ? this.collectionColumns() : this.collectionGridColumns(mode)),
        columnsGap: GRID_GAP,
        rowsGap: this.listRowsLayout ? 0 : GRID_ROW_GAP,
        contentEndOffset: this.manageMode ? Theme.LIST_END_MANAGE : (this.hasCurrent() ? Theme.LIST_END_MINI : 0),
        refreshing: this.listRefreshing,
        onRefresh: () => {
          this.onPullRefresh();
        },
        onScrollStart: () => {
          this.vm.setCoverRestorePaused(true);
        },
        onScrollStop: () => {
          this.vm.setCoverRestorePaused(false);
        },
        onScrollIndex: (first: number, last: number) => {
          this.rootVisibleFirst[mode] = first;
          // 字母索引触摸/随后的平滑滚动期间，不让列表滚动回写选中态，
          // 否则会与手指选中的字母互相覆盖，造成选中字母抖动。
          if (this.indexTouching || this.indexScrollGuard) {
            return;
          }
          const groups: SongGroup[] = this.buildGroups(mode);
          const groupIndex: number = first;
          if (groupIndex < 0 || groupIndex >= groups.length) {
            return;
          }
          const groupedByName: boolean = isInitialGroupedMode(mode);
          const letter: string = groupedByName ? PinyinHelper.initial(groups[groupIndex].title) : groups[groupIndex].key;
          this.scheduleActiveLetter(mode, letter);
        }
      }) {
        LazyForEach(this.groupSources[mode], (group: SongGroup) => {
          GridItem() {
            if (this.listRowsLayout) {
              this.GroupHeader(mode, group)
            } else {
              this.GroupCard(mode, group)
            }
          }
        }, (group: SongGroup) => `${mode}-${this.groupKeyOf(group, mode)}-${this.languageVersion}`)
      }

      if (!this.manageMode && this.indexLetters(mode).length > 0) {
        this.IndexBar(mode, this.indexLetters(mode))
      }
    }
    .layoutWeight(1)
    .width('100%')
  }


  @Builder
  IndexBar(mode: number, letters: string[]) {
    AlphabetIndexBar({
      letters: letters,
      selectedLetter: this.pageActiveLetters[mode],
      onSelect: (letter: string) => {
        this.onIndexSelect(mode, letter, false);
      },
      onIndexTouch: (event: TouchEvent) => {
        this.onIndexTouch(event);
      }
    })
  }

  @Builder
  DetailIndexBar(mode: number, letters: string[]) {
    AlphabetIndexBar({
      letters: letters,
      selectedLetter: this.pageActiveLetters[mode],
      onSelect: (letter: string) => {
        this.onIndexSelect(mode, letter, true);
      },
      onIndexTouch: (event: TouchEvent) => {
        this.onIndexTouch(event);
      }
    })
  }

  /** 歌曲页分组表头为空（字母由右侧索引条展示）；歌手/专辑/文件夹每组一行即入口。 */
  @Builder
  GroupHeader(mode: number, group: SongGroup) {
    CollectionRow({
      title: group.title,
      subtitle: mode === LibraryView.ALBUMS ? group.subtitle : '',
      countText: I18n.plural('song_count_short', group.songs.length),
      coverPath: group.coverPath,
      coverVersion: this.vm.coverVersion,
      trailingInset: Theme.PAGE_PADDING,
      onTap: () => {
        if (this.manageMode) {
          return;
        }
        this.openGroup(group);
      }
    })
  }

  @Builder
  GroupCard(mode: number, group: SongGroup) {
    CollectionCard({
      title: group.title,
      subtitle: mode === LibraryView.ALBUMS ? group.subtitle : '',
      countText: I18n.plural('song_count_short', group.songs.length),
      coverPath: group.coverPath,
      coverVersion: this.vm.coverVersion,
      coverSize: this.collectionGridCardWidth(mode),
      onTap: () => {
        if (this.manageMode) {
          return;
        }
        this.openGroup(group);
      }
    })
  }

  @Builder
  PlaylistsContent() {
    if (this.vm.playlists.length === 0) {
      EmptyStateView({
        iconName: 'playlist',
        title: I18n.t('no_playlists_title'),
        actionLabel: I18n.t('new_playlist'),
        actionIcon: 'plus',
        compact: this.isCompactScreen,
        onAction: () => {
          this.openCreateSheet(false);
        }
      })
    } else if (this.visiblePlaylists().length === 0) {
      EmptyStateView({
        iconName: 'search',
        title: I18n.t('no_matching_playlists'),
        actionLabel: I18n.t('clear_search'),
        compact: true,
        onAction: () => {
          this.clearSearchText();
        }
      })
    } else {
      Stack({ alignContent: Alignment.TopEnd }) {
        GridSurface({
          scroller: this.pageScrollers[LibraryView.PLAYLISTS],
          restoreIndex: this.rootVisibleFirst[LibraryView.PLAYLISTS],
          pullToRefresh: true,
          hintText: this.pageSubtitle(),
          paddingTop: this.listRowsLayout ? 0 : Theme.PAGE_PADDING,
          paddingRight: this.listRowsLayout
            ? (this.collectionColumns() > 1 && this.indexLetters(LibraryView.PLAYLISTS).length > 0 ?
              INDEX_BAR_RESERVED_WIDTH : Theme.PAGE_PADDING)
            : this.collectionGridRightPadding(LibraryView.PLAYLISTS),
          columnsTemplate: this.templateFor(this.listRowsLayout
            ? this.collectionColumns() : this.collectionGridColumns(LibraryView.PLAYLISTS)),
          columnsGap: GRID_GAP,
          rowsGap: this.listRowsLayout ? 0 : GRID_ROW_GAP,
          contentEndOffset: this.manageMode ? Theme.LIST_END_MANAGE : (this.hasCurrent() ? Theme.LIST_END_MINI : 0),
          refreshing: this.listRefreshing,
          onRefresh: () => {
            this.onPullRefresh();
          },
          onScrollStart: () => {
            this.vm.setCoverRestorePaused(true);
          },
          onScrollStop: () => {
            this.vm.setCoverRestorePaused(false);
          },
          onScrollIndex: (first: number, last: number) => {
            this.onPlaylistScrollIndex(first);
          }
        }) {
          LazyForEach(this.playlistsSource, (playlist: Playlist) => {
            GridItem() {
              if (this.listRowsLayout) {
                this.PlaylistItem(playlist)
              } else {
                this.PlaylistCard(playlist)
              }
            }
          }, (playlist: Playlist) =>
            `${playlist.id}-${playlist.songIds.length}-${this.languageVersion}`)

          if (!this.manageMode && !this.isSearching()) {
            GridItem() {
              AddPlaylistTile({
                grid: !this.listRowsLayout,
                coverSize: this.collectionGridCardWidth(LibraryView.PLAYLISTS),
                onTap: () => {
                  this.openCreateSheet(false);
                }
              })
            }
          }
        }

        if (!this.manageMode && this.indexLetters(LibraryView.PLAYLISTS).length > 0) {
          this.IndexBar(LibraryView.PLAYLISTS, this.indexLetters(LibraryView.PLAYLISTS))
        }
      }
      .layoutWeight(1)
      .width('100%')
    }
  }

  @Builder
  PlaylistItem(playlist: Playlist) {
    PlaylistRow({
      name: I18n.displayPlaylistName(playlist),
      songCount: this.playlistSummary(playlist).count,
      coverPath: this.playlistSummary(playlist).cover,
      coverVersion: this.vm.coverVersion,
      favorite: playlist.id === FAVORITE_PLAYLIST_ID,
      selectable: this.manageMode,
      selected: this.isSelected(playlist.id),
      cloudState: this.vm.playlistCloudState(playlist),
      onTap: () => {
        if (this.manageMode) {
          if (playlist.id === FAVORITE_PLAYLIST_ID) {
            this.toast(I18n.t('favorites_cannot_delete'), TOAST_SHORT_MS);
          } else {
            this.toggleSelect(playlist.id);
          }
        } else {
          this.openPlaylist(playlist.id);
        }
      },
      onLongPress: () => {
        if (this.manageMode || this.isPlaylistDetail()) {
          return;
        }
        this.enterManage();
        if (playlist.id !== FAVORITE_PLAYLIST_ID) {
          this.toggleSelect(playlist.id);
        }
      }
    })
  }

  @Builder
  PlaylistCard(playlist: Playlist) {
    CollectionCard({
      title: I18n.displayPlaylistName(playlist),
      countText: I18n.plural('song_count_short', this.playlistSummary(playlist).count),
      coverPath: this.playlistSummary(playlist).cover,
      coverVersion: this.vm.coverVersion,
      coverSize: this.collectionGridCardWidth(LibraryView.PLAYLISTS),
      favorite: playlist.id === FAVORITE_PLAYLIST_ID,
      selectable: this.manageMode,
      selected: this.isSelected(playlist.id),
      cloudState: this.vm.playlistCloudState(playlist),
      onTap: () => {
        if (this.manageMode) {
          if (playlist.id === FAVORITE_PLAYLIST_ID) {
            this.toast(I18n.t('favorites_cannot_delete'), TOAST_SHORT_MS);
          } else {
            this.toggleSelect(playlist.id);
          }
        } else {
          this.openPlaylist(playlist.id);
        }
      },
      onLongPress: () => {
        if (this.manageMode || this.isPlaylistDetail()) {
          return;
        }
        this.enterManage();
        if (playlist.id !== FAVORITE_PLAYLIST_ID) {
          this.toggleSelect(playlist.id);
        }
      }
    })
  }

  /** 歌手/专辑/文件夹/歌单详情共用的二级页：播放全部 + 歌曲列表。 */
  @Builder
  CategoryDetail(mode: number) {
    Column() {
      if (!this.manageMode) {
        PlayAllHeader({
          count: this.detailSongs().length,
          showSort: true,
          showSource: this.vm.cloudSourceFilterAvailable,
          sourceFilter: this.sourceFilter,
          onSource: () => {
            this.cycleSourceFilter();
          },
          onPlayAll: () => {
            this.playDetailAll();
          },
          onSort: () => {
            this.activeSheet = SheetKind.SORT;
          },
          onManage: () => {
            this.enterManage();
          }
        })
      }

      if (this.detailSongs().length === 0) {
        if (this.isSearching()) {
          if (this.isPlaylistDetail()) {
            EmptyStateView({
              iconName: 'search',
              title: I18n.t('no_matching_song_title'),
              actionLabel: I18n.t('clear_search'),
              compact: true,
              onAction: () => {
                this.clearSearchText();
              }
            })
          } else {
            EmptyStateView({
              iconName: 'music',
              title: I18n.t('no_songs_title'),
              compact: true
            })
          }
        } else if (this.sourceFilter !== SongSourceFilter.ALL && this.detailSongs(false).length > 0) {
          EmptyStateView({
            iconName: 'cloud',
            title: I18n.t('source_filter_empty'),
            actionLabel: I18n.t('source_show_all'),
            actionIcon: 'refresh',
            compact: true,
            onAction: () => {
              this.sourceFilter = SongSourceFilter.ALL;
            }
          })
        } else if (this.isPlaylistDetail()) {
          EmptyStateView({
            iconName: 'playlist',
            title: I18n.t('playlist_empty_title'),
            actionLabel: I18n.t('add_songs'),
            actionIcon: 'plus',
            compact: true,
            onAction: () => {
              this.openSongPicker();
            }
          })
        } else {
          EmptyStateView({
            iconName: 'music',
            title: I18n.t('no_songs_title'),
            compact: true
          })
        }
      } else {
        Stack({ alignContent: Alignment.TopEnd }) {
          GridSurface({
            scroller: this.detailScrollers[mode],
            restoreIndex: this.detailVisibleFirst[mode],
            pullToRefresh: true,
            hintText: this.pageSubtitle(),
            paddingTop: this.manageMode && !this.listRowsLayout ? Theme.PAGE_PADDING : 0,
            paddingRight: this.detailIndexLetters(mode).length > 0 && !this.manageMode
              ? INDEX_BAR_RESERVED_WIDTH : Theme.PAGE_PADDING,
            columnsTemplate: this.templateFor(this.listRowsLayout
              ? this.collectionColumns() : this.detailGridColumns()),
            columnsGap: GRID_GAP,
            rowsGap: this.listRowsLayout ? 0 : GRID_ROW_GAP,
            contentEndOffset: this.manageMode ? Theme.LIST_END_MANAGE : (this.hasCurrent() ? Theme.LIST_END_MINI : 0),
            refreshing: this.listRefreshing,
            onRefresh: () => {
              this.onPullRefresh();
            },
            onScrollStart: () => {
              this.vm.setCoverRestorePaused(true);
            },
            onScrollStop: () => {
              this.vm.setCoverRestorePaused(false);
            },
            onScrollIndex: (first: number, last: number) => {
              this.detailVisibleFirst[mode] = first;
              this.detailVisibleLast[mode] = last;
              if (this.indexTouching || this.indexScrollGuard || this.detailIndexLetters(mode).length === 0) {
                return;
              }
              const source: ArrayDataSource<Song> = this.detailSources[mode];
              if (first < 0 || first >= source.totalCount()) {
                return;
              }
              const song: Song = source.getData(first);
              if (song === undefined) {
                return;
              }
              const letter: string = PinyinHelper.initial(song.title);
              this.scheduleActiveLetter(mode, letter);
            }
          }) {
            LazyForEach(this.detailSources[mode], (song: Song, index: number) => {
              GridItem() {
                if (this.listRowsLayout) {
                  this.LibrarySongRow(song, true)
                } else {
                  this.LibrarySongCard(song, true)
                }
              }
            }, (song: Song, index: number) => `${mode}-${song.id}-${index}-${this.languageVersion}`)
          }

          if (!this.manageMode && this.detailIndexLetters(mode).length > 0) {
            this.DetailIndexBar(mode, this.detailIndexLetters(mode))
          }
        }
        .layoutWeight(1)
        .width('100%')
      }
    }
    .layoutWeight(1)
    .width('100%')
  }

  /** 排序面板当前生效的方式：二级页优先使用局部排序，未设置时沿用曲库。 */
  private sortSheetMode(): number {
    if (this.isDetailView()) {
      const local: number = this.detailSortModes[this.viewMode];
      if (local >= 0) {
        return local;
      }
    }
    return this.vm.sortMode;
  }

  private sortSheetAscending(): boolean {
    if (this.isDetailView() && this.detailSortModes[this.viewMode] >= 0) {
      return this.detailSortAscending[this.viewMode];
    }
    return this.vm.sortAscending;
  }

  /** 二级页设置局部排序：只影响当前目录，不改变曲库顺序。 */
  private setDetailSort(mode: SongSortMode, ascending: boolean): void {
    const index: number = this.viewMode;
    const nextModes: number[] = this.detailSortModes.slice();
    nextModes[index] = mode;
    this.detailSortModes = nextModes;
    const nextAscending: boolean[] = this.detailSortAscending.slice();
    nextAscending[index] = ascending;
    this.detailSortAscending = nextAscending;
    // 两个数组都更新完再刷新，避免依赖 watch 的中间状态。
    this.detailSourceKeys[index] = '';
    this.detailIndexKeys[index] = '';
    this.syncSources();
    this.lastUiStateKey = '';
    this.syncVisibleItemStates();
  }

  private toggleSortDirection(): void {
    const ascending: boolean = !this.sortSheetAscending();
    if (this.isDetailView()) {
      this.setDetailSort(sortModeFromNumber(this.sortSheetMode()), ascending);
      return;
    }
    this.vm.sortSongs(this.vm.sortMode, ascending);
  }

  private openSongActions(song: Song): void {
    this.actionSong = song;
    this.songActionsLyricsMenu = false;
    this.lyricsSourceLoading = '';
    this.sheetParent = SheetKind.NONE;
    this.activeSheet = SheetKind.SONG_ACTIONS;
  }

  private async actionSongNext(): Promise<void> {
    const song: Song | undefined = this.actionSong;
    if (song === undefined) {
      return;
    }
    this.activeSheet = SheetKind.NONE;
    if (song.cloudOnly && !(await this.vm.ensureCloudSongDownloaded(song.id))) {
      return;
    }
    this.vm.playNextInQueue(song.id);
    this.toast(I18n.t('set_play_next'), TOAST_SHORT_MS);
  }

  private async actionSongQueue(): Promise<void> {
    const song: Song | undefined = this.actionSong;
    if (song === undefined) {
      return;
    }
    this.activeSheet = SheetKind.NONE;
    if (song.cloudOnly && !(await this.vm.ensureCloudSongDownloaded(song.id))) {
      return;
    }
    const already: boolean = this.vm.isInPlayQueue(song.id);
    const added: boolean = this.vm.addToQueueEnd(song.id);
    if (!added) {
      this.toast(I18n.t('added_to_queue'), TOAST_SHORT_MS);
      return;
    }
    this.toast(already ? I18n.t('queue_song_already_present') : I18n.t('added_to_queue'), TOAST_SHORT_MS);
  }

  private actionSongPlaylist(): void {
    const song: Song | undefined = this.actionSong;
    if (song === undefined) {
      return;
    }
    this.pickerSongIds = [song.id];
    this.songActionsLyricsMenu = false;
    this.sheetParent = SheetKind.SONG_ACTIONS;
    this.activeSheet = SheetKind.PLAYLIST_PICKER;
  }

  private actionSongShare(): void {
    const song: Song | undefined = this.actionSong;
    if (song === undefined) {
      return;
    }
    this.activeSheet = SheetKind.NONE;
    this.vm.shareSong(song);
  }

  private actionSongSaveAs(): void {
    const song: Song | undefined = this.actionSong;
    if (song === undefined) {
      return;
    }
    this.activeSheet = SheetKind.NONE;
    this.vm.saveSongAs(song);
  }

  private actionSongInfo(): void {
    const song: Song | undefined = this.actionSong;
    if (song === undefined) {
      return;
    }
    this.infoSong = song;
    this.songActionsLyricsMenu = false;
    this.sheetParent = SheetKind.SONG_ACTIONS;
    this.activeSheet = SheetKind.SONG_INFO;
  }

  private actionSongLyrics(): void {
    const song: Song | undefined = this.actionSong;
    if (song === undefined) {
      return;
    }
    this.songActionsLyricsMenu = false;
    this.activeSheet = SheetKind.NONE;
    this.vm.pickLocalLyrics(song.id);
  }

  /** 选择在线歌词源：菜单内显示加载图标，完成后保持当前菜单便于查看来源或继续换源。 */
  private async actionSongLyricsSource(source: string): Promise<void> {
    const song: Song | undefined = this.actionSong;
    if (song === undefined || this.lyricsSourceLoading.length > 0) {
      return;
    }
    this.lyricsSourceLoading = source;
    await this.vm.searchLyricsFromSource(song.id, source);
    if (this.lyricsSourceLoading !== source || this.actionSong === undefined ||
      this.actionSong.id !== song.id) {
      return;
    }
    this.lyricsSourceLoading = '';
  }

  private actionSongClearLyrics(): void {
    const song: Song | undefined = this.actionSong;
    if (song === undefined) {
      return;
    }
    this.songActionsLyricsMenu = false;
    this.activeSheet = SheetKind.NONE;
    this.vm.clearLyricsForSong(song.id);
  }

  private actionSongBlock(): void {
    const song: Song | undefined = this.actionSong;
    if (song === undefined) {
      return;
    }
    this.activeSheet = SheetKind.NONE;
    this.confirmBlockSong(song);
  }

  private actionSongDelete(): void {
    const song: Song | undefined = this.actionSong;
    if (song === undefined) {
      return;
    }
    this.activeSheet = SheetKind.NONE;
    this.confirmDelete([song.id]);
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
          const changed: boolean = this.vm.blockSong(song.id);
          this.refreshBlockedSources();
          this.ensureGroupDetailValid();
          this.toast(changed ? I18n.t('blocked_song') : I18n.t('already_blocked'), TOAST_NORMAL_MS);
        }
      }
    });
  }

  /** 播放列表统一展开到固定最大高度，歌曲少时也保持同样的面板高度。 */
  private queueListHeight(): number {
    const maxHeight: number = this.toVp(displayHeightPx()) - this.safeTop - QUEUE_SHEET_BOTTOM_RESERVE;
    return Math.max(QUEUE_LIST_MIN_HEIGHT, maxHeight);
  }

  private enterManage(): void {
    this.getUIContext().getFocusController().clearFocus();
    this.manageMode = true;
    this.setSelectedIds([]);
    this.showSearchBar = false;
    this.clearSearchText();
  }

  /** 长按歌曲进入管理模式，并选中该歌曲。 */
  private enterManageFromSong(song: Song): void {
    if (this.manageMode) {
      this.toggleSelect(song.id);
      return;
    }
    this.enterManage();
    this.toggleSelect(song.id);
  }

  private toggleSearch(): void {
    if (this.showSearchBar) {
      this.closeSearch();
      return;
    }
    this.getUIContext().animateTo({ duration: Theme.D_TRANSITION, curve: Theme.EASE }, () => {
      this.showSearchBar = true;
    });
    setTimeout(() => {
      this.getUIContext().getFocusController().requestFocus('headerSearchInput');
    }, 120);
  }

  private closeSearch(): void {
    this.getUIContext().getFocusController().clearFocus();
    this.getUIContext().animateTo({ duration: Theme.D_TRANSITION, curve: Theme.EASE }, () => {
      this.showSearchBar = false;
    });
    this.clearSearchText();
  }

  /** 管理模式：把选中歌曲加入「我的收藏」。 */
  private likeSelectedSongs(): void {
    let count: number = 0;
    for (let i = 0; i < this.selectedIds.length; i++) {
      const songId: string = this.selectedIds[i];
      if (!this.vm.isFavorite(songId)) {
        this.vm.toggleFavorite(songId);
        count++;
      }
    }
    this.exitManage();
    this.toast(count > 0 ? I18n.plural('favorited_count', count)
      : I18n.t('all_favorited'), TOAST_NORMAL_MS);
  }

  private exitManage(): void {
    this.manageMode = false;
    this.setSelectedIds([]);
  }

  /** 分组被删空后自动退回根列表，避免停留在空二级页。 */
  private ensureGroupDetailValid(): void {
    const next: string[] = this.selectedGroupKeys.slice();
    let changed: boolean = false;
    for (let mode = 0; mode < next.length; mode++) {
      if (!this.isGroupListMode(mode) || next[mode].length === 0) {
        continue;
      }
      if (!this.groupExists(mode, next[mode])) {
        next[mode] = '';
        changed = true;
      }
    }
    if (changed) {
      this.selectedGroupKeys = next;
    }
  }

  private groupExists(mode: number, key: string): boolean {
    const groups: SongGroup[] = this.buildGroups(mode);
    for (let i = 0; i < groups.length; i++) {
      if (groups[i].key === key) {
        return true;
      }
    }
    return false;
  }

  private isSelected(id: string): boolean {
    return this.selectedSet.has(id);
  }

  private setSelectedIds(next: string[]): void {
    this.selectedIds = next;
    this.selectedSet.clear();
    for (let i = 0; i < next.length; i++) {
      this.selectedSet.add(next[i]);
    }
  }

  private toggleSelect(id: string): void {
    if (this.isSelected(id)) {
      this.setSelectedIds(this.selectedIds.filter((value: string) => value !== id));
    } else {
      this.setSelectedIds(this.selectedIds.concat([id]));
    }
  }

  private confirmBlockSelectedSongs(): void {
    if (this.selectedIds.length === 0) {
      return;
    }
    const count: number = this.selectedIds.length;
    this.getUIContext().showAlertDialog({
      title: I18n.t('block_song_title'),
      message: I18n.plural('block_selected_message', count),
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
          this.blockSelectedSongs();
        }
      }
    });
  }

  /** 把选中歌曲加入屏蔽名单；可在「设置 → 屏蔽 → 屏蔽名单」中恢复。 */
  private blockSelectedSongs(): void {
    const ids: string[] = this.selectedIds.slice();
    let count: number = 0;
    for (let i = 0; i < ids.length; i++) {
      if (this.vm.blockSong(ids[i])) {
        count++;
      }
    }
    this.exitManage();
    this.refreshBlockedSources();
    this.ensureGroupDetailValid();
    this.toast(count > 0 ? I18n.plural('blocked_count', count)
      : I18n.t('all_blocked'), TOAST_DEFAULT_MS);
  }

  /** 管理态全选：二级页只作用于当前分组/歌单，根列表作用于筛选后的歌曲。 */
  private selectableSongs(): Song[] {
    if (this.isDetailView()) {
      return this.detailSongs();
    }
    return this.filteredSongs();
  }

  /** 管理态全选只作用于当前可见（搜索/文件夹筛选后）的歌曲或歌单。 */
  private selectableIds(): string[] {
    const ids: string[] = [];
    if (this.managePlaylists()) {
      const lists: Playlist[] = this.visiblePlaylists();
      for (let i = 0; i < lists.length; i++) {
        if (lists[i].id !== FAVORITE_PLAYLIST_ID) {
          ids.push(lists[i].id);
        }
      }
      return ids;
    }
    const songs: Song[] = this.selectableSongs();
    for (let i = 0; i < songs.length; i++) {
      ids.push(songs[i].id);
    }
    return ids;
  }

  private allSelected(): boolean {
    const targets: string[] = this.selectableIds();
    if (targets.length === 0 || this.selectedIds.length !== targets.length) {
      return false;
    }
    for (let i = 0; i < targets.length; i++) {
      if (!this.selectedSet.has(targets[i])) {
        return false;
      }
    }
    return true;
  }

  private toggleSelectAll(): void {
    if (this.allSelected()) {
      this.setSelectedIds([]);
      return;
    }
    this.setSelectedIds(this.selectableIds());
  }

  private async confirmDelete(ids: string[]): Promise<void> {
    if (ids.length === 0) {
      return;
    }
    const count: number = ids.length;
    const message: string = count === 1
      ? I18n.t('delete_song_message_one')
      : I18n.plural('delete_song_message_many', count);
    try {
      const result = await this.getUIContext().getPromptAction().showDialog({
        title: I18n.t('delete_song_title'),
        message: message,
        buttons: [
          { text: I18n.t('cancel'), color: Theme.TEXT_2 },
          { text: I18n.t('delete'), color: Theme.DANGER }
        ]
      });
      if (result.index === 1) {
        this.performDelete(ids);
      }
    } catch (err) {
    }
  }

  private performDelete(ids: string[]): void {
    this.setSelectedIds([]);
    this.manageMode = false;
    this.vm.removeSongs(ids).then(() => {
      this.ensureGroupDetailValid();
    }).catch(() => {
    });
  }

  private confirmDeletePlaylists(ids: string[]): void {
    const targets: string[] = ids.filter((id: string) => id !== FAVORITE_PLAYLIST_ID);
    if (targets.length === 0) {
      this.toast(I18n.t('favorites_cannot_delete'), TOAST_SHORT_MS);
      return;
    }
    const count: number = targets.length;
    this.getUIContext().showAlertDialog({
      title: I18n.t('delete_playlists_title'),
      message: count === 1
        ? I18n.t('delete_playlist_message_one')
        : I18n.plural('delete_playlists_message_many', count),
      autoCancel: true,
      primaryButton: {
        value: I18n.t('cancel'),
        action: () => {
        }
      },
      secondaryButton: {
        value: I18n.t('delete'),
        fontColor: Theme.DANGER,
        action: () => {
          for (let i = 0; i < targets.length; i++) {
            this.vm.deletePlaylist(targets[i]);
            if (this.selectedPlaylistId === targets[i]) {
              this.selectedPlaylistId = '';
            }
          }
          this.setSelectedIds([]);
          this.manageMode = false;
        }
      }
    });
  }
}


