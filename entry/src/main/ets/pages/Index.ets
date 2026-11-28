import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { KeyboardAvoidMode, UIContext, window } from '@kit.ArkUI';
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
import { COMPACT_HEIGHT_VP, coverDimensionVp } from '../common/DisplaySize';
import {
  isCompactWindow, isLandscapeWindow, isWideWindow, resolveWindowHeightVp, resolveWindowWidthVp,
  SIDE_BY_SIDE_MIN_HEIGHT_VP
} from '../common/WindowMetrics';
import { LAYOUT_EPSILON } from '../common/LayoutConstants';
import { Background } from '../components/Background';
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
import { PlayerDock, playerDockHeightVp } from '../components/PlayerDock';
import { PlayerTopBar } from '../components/PlayerTopBar';
import { EDGE_FADE_TOP_BASE, EDGE_FADE_INFO_TAIL } from '../components/PageEdgeFade';
import { I18n } from '../common/I18n';
import { ArrayDataSource } from '../common/ArrayDataSource';
import { Debouncer } from '../common/Debouncer';
import { DebugBadge } from '../components/DebugBadge';
import {
  DEFAULT_TAB_ORDER, LibraryView, SheetKind, SongGroup, SongSourceFilter,
  sourceFilterIconName, sourceFilterToastKey, VIEW_TABS
} from './index/LibraryTypes';
import {
  computeDetailIndex, initialLettersFromGroups, playlistInitialLetters, sortInitialLetters
} from './index/LibraryIndexLetters';
import { modeAtTabIndex, normalizeTabOrder, tabIndexForMode } from './index/LibraryTabs';
import { LibraryListModel } from './index/LibraryListModel';
import { GridMetrics } from './index/GridMetrics';
import { PageTransitionController } from './index/PageTransitionController';
import { IndexTouchController } from './index/IndexTouchController';
import { SongActionController } from './index/SongActionController';
import { SelectionActionController, SelectionActionHost } from './index/SelectionActionController';
import { NightSeaPlaylistSummary, PlaylistSummaryCache } from './index/PlaylistSummaryCache';
import { nextSourceFilter, normalizeSourceFilter, songMatchesSource } from './index/LibrarySourceFilter';
import { loadTabOrder, saveTabOrder } from './index/LibraryTabStorage';
import { ManageBar } from '../components/library/ManageBar';
import { AddPlaylistTile } from '../components/library/AddPlaylistTile';
import { PlaylistSongEditor } from '../components/library/PlaylistSongEditor';
import { LibraryLocateButton } from '../components/library/LibraryLocateButton';
import { MiniPlayer } from '../components/library/MiniPlayer';
import { PlaylistsView } from './index/components/PlaylistsView';
import { CategoryDetailView } from './index/components/CategoryDetailView';
import { SongListView } from './index/components/SongListView';
import { LibraryHeaderView } from './index/components/LibraryHeaderView';
import { PlayerStageView } from './index/components/PlayerStageView';
import { RootOverlayView } from './index/components/RootOverlayView';
import { SettingsPage } from './SettingsPage';
import { LibrarySelection } from './index/LibrarySelection';
import { PlaylistPickerController, PlaylistPickerHost } from './index/PlaylistPickerController';
import { SheetHostView } from './index/sheets/SheetHostView';
import {
  COMPACT_SHEET_MIN_HEIGHT, COMPACT_SHEET_TOP_RESERVE, DOCK_REVEAL_LIFT, GRID_GAP, GRID_ROW_GAP,
  HEADER_CONTROL_SIZE,
  INDEX_BAR_RESERVED_WIDTH,
  INDEX_MIN_GROUPS, LIBRARY_TAB_ORDER_KEY, LIST_BOTTOM_PADDING, LIST_ROWS_LAYOUT_KEY,
  MINI_PLAYER_LIFT, MINI_PLAYER_MAX_WIDTH, SOURCE_FILTER_KEY, TAB_BAR_TOP_MARGIN, TRANSITION_OFFSET_Y
} from './index/LibraryConstants';
import {
  comparePinyinAsc, filterSongs, groupSongs, isInitialGroupedMode, matchesSongQuery
} from './index/LibraryData';

/** 切换分类标签时暂停后台封面恢复的时长，避开标签跟手动画。*/
const TAB_SWITCH_COVER_PAUSE_MS: number = 350;
/** 快速滑动时首字母高亮的最小刷新间隔，避免每帧替换 @State 数组。*/

/** 搜索输入防抖：连续输入只在停顿后重算筛选与分组。*/
/** 分组封面异步补齐时节流重建间隔，避免批量恢复封面时频繁重建全部歌手/专辑/文件夹。 */
const GROUP_COVER_REFRESH_MS: number = 800;
/** 歌单卡片封面/摘要节流刷新间隔，避免封面批量恢复时频繁重建歌单列表。 */
const PLAYLIST_COVER_REFRESH_MS: number = 1200;


@Entry
@Component
struct Index {
  @State @Watch('onListInputChanged') private vm: PlayerViewModel = PlayerViewModel.getInstance();
  @State @Watch('onLibraryVisibilityChanged') private pageIndex: number = 0;
  /** 播放页/歌词页滑动进度：0 = 播放页，1 = 歌词页。*/
  @State private coverMorph: number = 0;
  /** 滑动过程中由根层共享封面接管，避免两页各画一份。*/
  @State private morphActive: boolean = false;
  @State private playerCoverFrame: CoverFrame = { x: 0, y: 0, size: 0 };
  /** 从列表进入播放页时共享封面从迷你播放器展开的进度；-1 表示未进行。*/
  @State private openProgress: number = -1;
  /** 返回上一级时共享封面从当前页飞回迷你播放器的进度：-1 表示未进行。*/
  @State private returnProgress: number = -1;
  @State private miniCoverFrame: CoverFrame = { x: 0, y: 0, size: 0 };
  @State private miniCoverHidden: boolean = false;
  /** 返回动画的起点页：true 表示从歌词页返回。*/
  @State private returnFromLyrics: boolean = false;
  /** 根 Stack 在窗口中的原点，用于把 onAreaChange 的窗口坐标换算成根层坐标。*/
  @State private rootOriginX: number = 0;
  @State private rootOriginY: number = 0;
  /** 根 Stack 布局宽度（vp），用于把迷你播放器外壳限制在实际胶囊范围内。*/
  @State private rootWidth: number = 0;
  @State @Watch('onLibraryVisibilityChanged') private showSettings: boolean = false;
  /** 本次进入设置页时是否自动展开音乐文件夹面板。*/
  @State private settingsInitialFolderSheet: boolean = false;
  /** 导入菜单选择“同步文件夹”后，等待 sheet 关闭再进入设置页。*/
  private pendingOpenFolderSettings: boolean = false;
  private swiperController: SwiperController = new SwiperController();
  /** 播放页/歌词页外部导航点控制器，与顶部栏 IndicatorComponent 共享同一实例。*/
  private pageDotsController: IndicatorComponentController = new IndicatorComponentController();
  /** 点击封面触发的翻页目标页：-1 表示当前没有点击触发的封面动画。*/
  private clickMorphTarget: number = -1;
  private listModel: LibraryListModel = new LibraryListModel();
  private gridMetrics: GridMetrics = new GridMetrics();
  private pageNav: PageTransitionController = new PageTransitionController();
  private indexTouch: IndexTouchController = new IndexTouchController();
  private songActions: SongActionController = new SongActionController();
  private selectionActions: SelectionActionController = this.buildSelectionActionHost();
  /** 右侧字母索引缓存：一次 build 内多处读取时不再重复计算。*/
  private indexLettersCache: string[][] = [[], [], [], [], []];
  private indexLettersKeys: string[] = ['', '', '', '', ''];
  private songsSource: ArrayDataSource<Song> = new ArrayDataSource<Song>();
  /** 歌手/专辑/文件夹根列表数据源：按需构建，避免一次性渲染全部分组。*/
  private groupSources: ArrayDataSource<SongGroup>[] = [
    new ArrayDataSource<SongGroup>(), new ArrayDataSource<SongGroup>(), new ArrayDataSource<SongGroup>(),
    new ArrayDataSource<SongGroup>(), new ArrayDataSource<SongGroup>()
  ];
  private groupSourceKeys: string[] = ['', '', '', '', ''];
  private playlistsSource: ArrayDataSource<Playlist> = new ArrayDataSource<Playlist>();
  private playlistsSourceKey: string = '';
  /** 歌曲页分组后的扁平列表缓存：滚动索引与定位不再重建数组。*/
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
  /** 布局切换过程中忽略重排产生的临时索引，保留切换前的顶部位置。*/
  @State private layoutSwitching: boolean = false;
  private layoutSwitchTimer: number = -1;
  private groupCoverRefreshTimer: number = -1;
  private playlistCoverRefreshTimer: number = -1;
  @State private playlistCoverVersion: number = 0;
  /** 歌单/文件夹/歌手/专辑根列表各自的首个可见项。*/
  private rootVisibleFirst: number[] = [0, 0, 0, 0, 0];
  private detailVisibleFirst: number[] = [0, 0, 0, 0, 0];
  private manageSavedScroller: Scroller | null = null;
  private manageSavedFirst: number = 0;
  private manageSavedOffsetY: number = 0;
  private manageSavedAtTop: boolean = true;
  private detailVisibleLast: number[] = [24, 24, 24, 24, 24];
  private lastUiStateKey: string = '';
  /** 五个分类页各自持有独立滚动器，Tabs 跟手滑动时各页滚动位置互不影响。*/
  private pageScrollers: ListScroller[] = [
    new ListScroller(), new ListScroller(), new ListScroller(), new ListScroller(), new ListScroller()
  ];
  /** 二级页独立滚动器：避免打开详情时覆盖根列表的滚动位置。*/
  private detailScrollers: ListScroller[] = [
    new ListScroller(), new ListScroller(), new ListScroller(), new ListScroller(), new ListScroller()
  ];
  private libraryTabsController: TabsController = new TabsController();
  /** 顶部分类标签的横向滚动器：切换标签时自动把高亮标签完整滚入可视区。*/
  private viewTabsScroller: ListScroller = new ListScroller();
  @State private selection: LibrarySelection =
    new LibrarySelection(() => this.syncVisibleItemStates());
  @State private activeSheet: SheetKind = SheetKind.NONE;

  @State @Watch('onListInputChanged') private viewMode: number = LibraryView.SONGS;
  /** 全局来源筛选；持久化，非法值启动时归一为 ALL。*/
  @State @Watch('onSourceFilterChanged') private sourceFilter: number = SongSourceFilter.ALL;
  /** 分组根列表的名称排序方向（文件夹/歌手/专辑共享）。 */
  @State private groupSortAscending: boolean = true;
  /** 歌单根列表排序：0 名称，1 创建时间。 */
  @State private playlistSortMode: number = 0;
  @State private playlistSortAscending: boolean = true;
  /** 系统语言变化版本号：驱动文案、分组与列表 key 刷新。*/
  @StorageProp('languageVersion') @Watch('onListInputChanged') private languageVersion: number = 0;
  /** 接续成功后请求打开播放页：值为时间戳，用于区分多次接续。*/
  @StorageProp('playerOpenVersion') @Watch('onPlayerOpenRequest') private playerOpenVersion: number = 0;
  private handledPlayerOpenVersion: number = 0;
  /** 屏蔽名单变更版本：任何页面屏蔽/恢复后强制重建歌曲列表与分组缓存。*/
  @StorageLink('blockedVersion') @Watch('onBlockedChanged') private blockedVersion: number = 0;
  /** 曲库版本镜像：导入/删除/同步后可靠触发列表与字母索引刷新。*/
  @StorageProp('libraryVersion') @Watch('onLibraryChanged') private libraryVersionMirror: number = 0;
  /** 封面版本镜像：云端封面分批恢复时只刷新可见行，不重建整个列表。*/
  @StorageProp('coverVersion') @Watch('onCoverVersionChanged') private coverVersionMirror: number = 0;
  /** 歌单结构版本镜像：创建/删除/重命名/增删歌曲后刷新歌单列表与详情源。 */
  @StorageProp('playlistVersion') @Watch('onPlaylistStructureChanged') private playlistVersionMirror: number = 0;
  @StorageProp('cloudSyncStatusVersion') @Watch('onCloudSyncStatusChanged')
  private cloudSyncStatusVersionMirror: number = 0;
  /** 云端来源筛选可用性：登录/开关变化后立即显示或隐藏来源切换入口。 */
  @StorageProp('cloudSourceFilterAvailable') @Watch('onCloudSourceFilterAvailableChanged')
  private cloudSourceFilterAvailableMirror: boolean = false;

  /** 五个分类页各自的字母索引选中项。*/
  @State private pageActiveLetters: string[] = ['', '', '', '', ''];
  /** 二级页各自的局部排序方式（-1 = 沿用曲库排序）与方向。*/
  @State @Watch('onListInputChanged') private detailSortModes: number[] = [-1, -1, -1, -1, -1];
  @State @Watch('onListInputChanged') private detailSortAscending: boolean[] =
    [true, true, true, true, true];
  /** 二级页字母索引缓存：避免同一帧内反复排序详情列表。*/
  private detailIndexKeys: string[] = ['', '', '', '', ''];
  private detailIndexCache: string[][] = [[], [], [], [], []];
  /** 二级页首字母到第一首歌下标的缓存；快速拖动时不再逐字母扫描全列表。*/
  private detailLetterFirstIndex: Map<string, number>[] = [
    new Map<string, number>(), new Map<string, number>(), new Map<string, number>(),
    new Map<string, number>(), new Map<string, number>()
  ];
  /** 仅用于下拉时展示统计信息的 Refresh 状态，不触发真实刷新。*/
  @State private listRefreshing: boolean = false;
  /** 搜索输入框即时文本：只负责显示，不直接驱动全库筛选。*/
  @State private searchText: string = '';
  /** 防抖后的搜索词：筛选、分组、字母索引与缓存键统一使用它。*/
  @State @Watch('onListInputChanged') private appliedSearchText: string = '';
  private searchDebouncer: Debouncer = new Debouncer(150);
  @State private showSearchBar: boolean = false;
  /** 列表卡片重建版本：窗口宽度变化时自增，让 LazyForEach 用新尺寸重建可见项。 */
  @State private layoutEpoch: number = 0;
  /** 歌词页顶部歌曲信息底部（vp）：播放页/歌词页共用它的渐隐高度。*/
  @State private lyricHeaderBottomVp: number = 0;
  /** 全局列表布局：false=大封面网格，true=细长列表；歌曲页、二级页与分类根列表共用并持久化。*/
  @State @Watch('onLayoutChanged') private listRowsLayout: boolean = true;
  /** 顶栏标签显示顺序；元素仍是 LibraryView 枚举值。*/
  @State private tabOrder: number[] = DEFAULT_TAB_ORDER.slice();
  /** 当前 Tabs 位置：作为 index 参数在重渲染时保持当前分类；不驱动翻页动画。*/
  private initialTabsIndex: number = 0;
  /** 标签重排导致当前页位置变化时临时关闭翻页动画。*/
  @State private tabAnimationDuration: number = 280;
  /** 标签拖动重排后短暂忽略 Tabs 位置事件，避免 ForEach 重排的过渡位置改写 viewMode。*/
  private tabOrderChangeGuard: boolean = false;
  @State @Watch('onListInputChanged') private selectedPlaylistId: string = '';
  /** 歌手/专辑/文件夹各页各自打开的二级分组 key；空表示根列表。*/
  @State @Watch('onListInputChanged') private selectedGroupKeys: string[] = ['', '', '', '', ''];
  @State private keyboardHeight: number = 0;
  private mainWindow: window.Window | undefined = undefined;
  private pickerHost: PlaylistPickerHost = this.buildPickerHost();
  @State private picker: PlaylistPickerController =
    new PlaylistPickerController(this.pickerHost, this.vm.playlistManager, this.selection);
  private actionSong: Song | undefined = undefined;
  /** 歌曲操作面板是否展示「歌词」二级菜单。*/
  @State private songActionsLyricsMenu: boolean = false;
  @State private lyricsMenuStandalone: boolean = false;
  /** 正在请求的在线歌词源；非空时对应选项显示加载图标。*/
  @State private lyricsSourceLoading: string = '';
  /** 二级面板的返回目标；打开「加入歌单」「歌曲信息」时指回歌曲操作面板。*/
  @State private sheetParent: SheetKind = SheetKind.NONE;
  @State private infoSong: Song = new Song();
  /** 歌单页显示顺序缓存：避免一次 build 内多次排序与拼音比较。*/
  private visiblePlaylistsCache: Playlist[] = [];
  private visiblePlaylistsKey: string = '';
  private playlistSummaries: PlaylistSummaryCache = new PlaylistSummaryCache();
  @State private safeTop: number = 44;
  /** 底部系统手势/导航条高度，供底部面板抬高按钮避免贴边。*/
  @State private safeBottom: number = 0;
  /** 播放控件层不透明度：0=列表页隐藏，1=播放页/歌词页显示，滑动过程中跟随手指插值。*/
  @State private dockReveal: number = 0;
  /** 宽屏（平板/横屏）：列表页左右分栏，播放页/歌词页让出右侧播放控件区。*/
  @State private isWide: boolean = false;
  /** 当前是否为横屏；横屏宽屏时播放页改为单页左右分栏。*/
  @State private isLandscape: boolean = false;
  /** 折叠展开状态：由 EntryAbility 的折叠监听写入；展开时播放页/歌词页使用双列。*/
  @StorageProp('foldExpanded') @Watch('onFoldExpandedChanged') private foldExpanded: boolean = false;
  @StorageProp('foldableDevice') private foldableDevice: boolean = false;
  /** 外屏/小窗口短屏（窗口高度 < 520vp）：播放页、弹窗与空态使用紧凑布局。*/
  @State private isCompactScreen: boolean = false;
  /** 当前窗口高度（vp），供短屏弹窗高度计算。*/
  @State private windowHeightVp: number = 0;
  /** 外观固定深色；浅色实现保留在 Theme 中，后续需要时再接入口。*/
  @StorageLink('appColorMode') @Watch('onColorModeChange') private colorMode: number = ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
  @State private darkMode: boolean = true;

  private buildPickerHost(): PlaylistPickerHost {
    const host: PlaylistPickerHost = {
      getUIContext: (): UIContext => this.getUIContext(),
      getActiveSheet: (): SheetKind => this.activeSheet,
      setActiveSheet: (kind: SheetKind): void => {
        this.activeSheet = kind;
      },
      getSheetParent: (): SheetKind => this.sheetParent,
      setSheetParent: (kind: SheetKind): void => {
        this.sheetParent = kind;
      },
      getSelectedPlaylistId: (): string => this.selectedPlaylistId,
      currentPlaylist: (): Playlist | undefined => this.currentPlaylist(),
      getCurrentQueueSongs: (): Song[] => this.vm.currentQueueSongs(),
      toast: (message: string, durationMs: number = TOAST_NORMAL_MS): void => {
        this.toast(message, durationMs);
      },
      clearSearch: (): void => {
        this.clearSearchText();
      },
      setShowSearchBar: (value: boolean): void => {
        this.showSearchBar = value;
      },
      exitManage: (): void => {
        this.exitManage();
      },
      setKeyboardAvoidMode: (mode: KeyboardAvoidMode): void => {
        this.getUIContext().setKeyboardAvoidMode(mode);
      },
      getLanguageVersion: (): number => this.languageVersion,
      getLibraryVersion: (): number => this.vm.libraryVersion,
      getBlockedVersion: (): number => this.vm.blockedVersion,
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
      managePlaylists: (): boolean => this.managePlaylists(),
      visiblePlaylists: (): Playlist[] => this.visiblePlaylists(),
      blockSong: (songId: string): boolean => this.vm.blocklist.blockSong(songId),
      refreshBlockedSources: (): void => {
        this.refreshBlockedSources();
      },
      ensureGroupDetailValid: (): void => {
        this.ensureGroupDetailValid();
      },
      removeSongs: (ids: string[]): Promise<void> => this.vm.libraryOps.removeSongs(ids),
      deletePlaylist: (playlistId: string): void => {
        this.vm.playlistManager.deletePlaylist(playlistId);
      },
      getSelectedPlaylistId: (): string => this.selectedPlaylistId,
      setSelectedPlaylistId: (playlistId: string): void => {
        this.selectedPlaylistId = playlistId;
      },
      toast: (message: string, duration: number): void => {
        this.toast(message, duration);
      },
      getUIContext: (): UIContext => this.getUIContext()
    };
    return new SelectionActionController(host);
  }

  aboutToAppear(): void {
    this.songActions.bind({
      getSong: (): Song | undefined => this.actionSong,
      setSong: (song: Song): void => {
        this.actionSong = song;
      },
      setActiveSheet: (sheet: SheetKind): void => {
        this.activeSheet = sheet;
      },
      setSheetParent: (sheet: SheetKind): void => {
        this.sheetParent = sheet;
      },
      setLyricsMenu: (open: boolean): void => {
        this.songActionsLyricsMenu = open;
      },
      getLyricsSourceLoading: (): string => this.lyricsSourceLoading,
      setLyricsSourceLoading: (source: string): void => {
        this.lyricsSourceLoading = source;
      },
      openPlaylistPicker: (song: Song): void => {
        this.picker.pickerSongIds = [song.id];
      },
      setInfoSong: (song: Song): void => {
        this.infoSong = song;
      },
      downloadSong: (songId: string): Promise<boolean> =>
        this.vm.cloudAudio.ensureCloudSongDownloaded(songId),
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
      pickLocalLyrics: (songId: string): void => {
        this.vm.lyrics.pickLocalLyrics(songId);
      },
      searchLyricsFromSource: (songId: string, source: string): Promise<boolean> =>
        this.vm.lyrics.searchLyricsFromSource(songId, source),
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
      getActiveLetter: (mode: number): string => this.pageActiveLetters[mode],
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
      manageMode: (): boolean => this.selection.manageMode,
      hasIndexLetters: (mode: number): boolean => this.indexLetters(mode).length > 0
    });
    this.applyThemeMode();
    this.vm.setUIContext(this.getUIContext());
    const host: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.vm.init(host);
    CacheService.getInstance().loadDefaultArtwork().catch(() => {
    });
    // 卡片冷启动可能在无 UI 时先完成 init，这里把音频回调重新绑定到 @State 代理。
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
    this.dockReveal = this.dockTarget(this.pageIndex);
    this.vm.setLibraryListVisible(this.pageIndex === 0 && !this.showSettings);
    this.onPlayerOpenRequest();
  }

  onPageShow(): void {
    // 从系统选择器/设置页返回时修复可能卡住的导入状态，并继续处理分享队列。
    this.vm.cloudLibrary.refreshSourceFilterAvailable();
    this.onListInputChanged();
    this.vm.importer.recoverStaleImportState();
    this.vm.importer.drainExternalImports();
  }

  /** 导入/同步进行中：导入入口保持菜单并提示，不静默无响应。*/
  private isImportBusy(): boolean {
    return this.vm.isImporting || this.vm.folderSyncing;
  }

  /** 目标设备接续后自动进入播放页；冷启动时值先于组件创建写入，@Watch 不会触发，这里补一次。*/
  private onPlayerOpenRequest(): void {
    if (this.playerOpenVersion <= 0 || this.playerOpenVersion === this.handledPlayerOpenVersion) {
      return;
    }
    this.handledPlayerOpenVersion = this.playerOpenVersion;
    // 接续可从后台触发：设置页/底部面板可能仍处于打开状态，先收起再进播放页。
    // 否则播放页与播控会被 showSettings 隐藏，只剩共享封面盖在设置页之上。
    this.dismissOverlaysForPlayerOpen();
    setTimeout(() => {
      this.pageNav.toPage(1);
    }, 0);
  }

  /** 接续打开播放页前收起覆盖层：设置页关闭时与返回键路径一致地刷新屏蔽名单缓存，根层底部面板一并关闭。*/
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

  /** 切换全局列表布局并持久化；歌曲页、二级页与分类根列表共用同一状态。*/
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
      this.getUIContext().animateTo({ duration: Theme.D_PRESS, curve: Theme.EASE }, () => {
        this.layoutSwitching = false;
      });
    }, 120);
  }

  aboutToDisappear(): void {
    this.searchDebouncer.cancel();
    this.indexTouch.dispose();
    if (this.layoutSwitchTimer >= 0) {
      clearTimeout(this.layoutSwitchTimer);
      this.layoutSwitchTimer = -1;
    }
    this.layoutSwitching = false;
    if (this.groupCoverRefreshTimer >= 0) {
      clearTimeout(this.groupCoverRefreshTimer);
      this.groupCoverRefreshTimer = -1;
    }
    if (this.playlistCoverRefreshTimer >= 0) {
      clearTimeout(this.playlistCoverRefreshTimer);
      this.playlistCoverRefreshTimer = -1;
    }
    if (this.mainWindow !== undefined) {
      try {
        this.mainWindow.off('keyboardHeightChange');
        this.mainWindow.off('windowSizeChange');
      } catch (err) {
      }
    }
    this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.OFFSET);
  }

  /** 根布局尺寸变化：窗口内容区是列表、播放页与弹窗的唯一尺寸来源。 */
  private applyWindowSize(widthVp: number, heightVp: number): void {
    const sideBySideBefore: boolean = this.sideBySide();
    let widthChanged: boolean = false;
    if (widthVp > 0 && Math.abs(widthVp - this.rootWidth) > 0.5) {
      this.rootWidth = widthVp;
      widthChanged = true;
    }
    if (heightVp > 0 && Math.abs(heightVp - this.windowHeightVp) > 0.5) {
      this.windowHeightVp = heightVp;
    }
    const wide: boolean = isWideWindow(this.rootWidth);
    if (wide !== this.isWide) {
      this.isWide = wide;
    }
    const landscape: boolean = isLandscapeWindow(this.rootWidth, this.windowHeightVp);
    if (landscape !== this.isLandscape) {
      this.isLandscape = landscape;
    }
    const compact: boolean = isCompactWindow(this.windowHeightVp);
    if (compact !== this.isCompactScreen) {
      this.isCompactScreen = compact;
    }
    if (widthChanged) {
      this.layoutEpoch++;
    }
    if (sideBySideBefore !== this.sideBySide()) {
      this.normalizeSideBySidePage();
    }
  }

  private layoutWidthVp(): number {
    return resolveWindowWidthVp(this.rootWidth, this.getUIContext());
  }

  private layoutHeightVp(): number {
    return resolveWindowHeightVp(this.windowHeightVp, this.getUIContext());
  }

  /** 首帧用窗口矩形兜底；内容区 onAreaChange 之后以实测值为准。 */
  private updateWindowMetricsFallback(win: window.Window): void {
    if (this.rootWidth > 0 && this.windowHeightVp > 0) {
      return;
    }
    try {
      const rect: window.Rect = win.getWindowProperties().windowRect;
      const widthVp: number = this.rootWidth > 0 ? this.rootWidth : this.toVp(rect.width);
      const heightVp: number = this.windowHeightVp > 0 ? this.windowHeightVp : this.toVp(rect.height);
      this.applyWindowSize(widthVp, heightVp);
    } catch (err) {
    }
  }

  /** 折叠展开时自动切换为双列：若正停在歌词页（第 2 页），归一化到播放页。*/
  private onFoldExpandedChanged(): void {
    this.normalizeSideBySidePage();
  }

  /** 双列：平板横屏，或大折叠展开（宽度需达到 isWide）。*/
  private sideBySide(): boolean {
    return this.isWide && (this.isLandscape || this.foldExpanded) &&
      this.layoutHeightVp() >= SIDE_BY_SIDE_MIN_HEIGHT_VP;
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
    // 外观固定深色：应用已在 EntryAbility 中屏蔽浅色模式，这里兜底，避免系统配置回调把主题切浅。
    Theme.applyMode(true);
    this.darkMode = true;
    this.updateSystemBars(true);
  }

  private onColorModeChange(): void {
    this.applyThemeMode();
  }

  /** 状态栏/导航条内容色跟随明暗切换。*/
  private updateSystemBars(dark: boolean): void {
    applySystemBars(this.mainWindow, dark);
  }

  /** 返回手势：优先关闭覆盖层，其次退出播放页并保留底层二级页/搜索状态；设置页返回到音乐列表，避免直接退出应用。*/
  onBackPress(): boolean {
    if (this.showSettings) {
      this.closeSettings();
      this.refreshBlockedSources();
      this.pageNav.toPage(0);
      return true;
    }
    if (this.activeSheet === SheetKind.CREATE) {
      this.picker.cancelCreateSheet();
      return true;
    }
    if (this.activeSheet === SheetKind.SONG_ACTIONS) {
      if (this.songActionsLyricsMenu) {
        if (this.lyricsMenuStandalone) {
          this.activeSheet = SheetKind.NONE;
        }
        this.lyricsMenuStandalone = false;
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
    if (this.picker.showSongPicker) {
      this.picker.closeSongPicker();
      return true;
    }
    // 播放页在最上层：返回手势先退出播放页，保留底层二级页/搜索结果状态。
    if (this.pageIndex > 0) {
      this.pageNav.toPage(0);
      return true;
    }
    if (this.showSearchBar) {
      this.closeSearch();
      return true;
    }

    if (this.selection.manageMode) {
      this.exitManage();
      return true;
    }
    if (this.isDetailView()) {
      this.closeDetailView();
      return true;
    }
    return false;
  }

  /** 监听软键盘高度，用于把新建歌单面板顶到键盘上方。*/
  private initKeyboardWatcher(): void {
    try {
      window.getLastWindow(this.getUIContext().getHostContext() as common.Context).then((win: window.Window) => {
        this.mainWindow = win;
        this.updateSystemBars(this.darkMode);
        this.updateSafeTop(win);
        this.updateWindowMetricsFallback(win);
        win.on('keyboardHeightChange', (height: number) => {
          this.keyboardHeight = Math.max(0, this.toVp(height));
        });
        win.on('windowSizeChange', () => {
          this.updateSafeTop(win);
          this.updateWindowMetricsFallback(win);
        });
      }).catch(() => {
      });
    } catch (err) {
    }
  }

  /** 读取状态栏高度，避免各页写死 44vp 在不同设备上偏高或偏低。*/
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

  private coverVersionForUi(): number {
    if (this.coverVersionMirror < 0) {
      return 0;
    }
    return this.coverVersionMirror;
  }

  private currentCoverForUi(): string {
    if (this.coverVersionMirror < 0) {
      return '';
    }
    return this.currentCover();
  }

  private infoSongCoverPathForUi(): string {
    if (this.coverVersionMirror < 0) {
      return '';
    }
    return this.infoSong.coverPath;
  }

  private isCurrentSong(song: Song): boolean {
    return this.hasCurrent() && this.vm.songs[this.vm.currentIndex].id === song.id;
  }

  /** 无真实当前歌曲时，默认展示当前排序下的第一首可见歌曲。*/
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

  /** 搜索输入：显示即时更新，全库筛选延迟 150ms 合并。*/
  private onSearchInput(value: string): void {
    this.searchText = value;
    this.searchDebouncer.schedule(() => {
      if (this.appliedSearchText !== this.searchText) {
        this.appliedSearchText = this.searchText;
      }
    });
  }

  /** 清空搜索：输入与已应用文本同时清理，避免残留旧筛选。*/
  private clearSearchText(): void {
    this.searchDebouncer.cancel();
    this.searchText = '';
    if (this.appliedSearchText.length > 0) {
      this.appliedSearchText = '';
    }
  }

  /** 列表缓存键：只有影响筛选/分组/封面的状态变化时才重算。*/
  private listCacheKey(mode: number = this.viewMode): string {
    return LibraryListModel.buildKey(this.languageVersion, this.vm.libraryVersion, this.vm.songs.length,
      this.appliedSearchText, mode, this.sourceFilter, this.cloudSourceFilterAvailableMirror,
      this.vm.sortMode, this.vm.sortAscending, this.vm.statsVersion, this.vm.blockedVersion,
      this.vm.playlistVersion, this.vm.coverVersion, this.cacheKeyNeedsCover(mode)) +
      `|${this.groupSortAscending}`;
  }

  /** 分类根列表（文件夹/歌手/专辑）的分组封面依赖 coverVersion；歌曲页与详情页不依赖。*/
  private cacheKeyNeedsCover(mode: number): boolean {
    return LibraryListModel.needsCoverInKey(mode, this.isDetailView(mode));
  }

  private sourceDataKey(mode: number): string {
    return `${this.languageVersion}|${this.vm.libraryVersion}|` +
      `${this.vm.songs.length}|${this.appliedSearchText}|${mode}|${this.sourceFilter}|` +
      `${this.cloudSourceFilterAvailableMirror}|${this.vm.sortMode}|${this.vm.sortAscending}|` +
      `${this.vm.statsVersion}|${this.vm.blockedVersion}|${this.groupSortAscending}`;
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
    const favorite: Playlist | undefined = this.vm.playlistManager.getPlaylist(FAVORITE_PLAYLIST_ID);
    const favoriteCount: number = favorite !== undefined ? favorite.songIds.length : 0;
    return `${this.viewMode}|${this.vm.currentIndex}|${this.currentSongId()}|${this.backgroundSongId()}|` +
      `${favoriteCount}|${this.vm.coverVersion}|${this.vm.statsVersion}|${this.selection.manageMode}|` +
      `${this.selection.selectedIds.join(',')}|${this.cloudSyncStatusVersionMirror}`;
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
      const key: string = `${this.vm.playlistVersion}|${this.vm.blockedVersion}|${this.vm.libraryVersion}|` +
        `${this.languageVersion}|${this.appliedSearchText}|${this.vm.playlists.length}`;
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

  /** 歌单结构变化：刷新数据源；Index 会因 StorageProp 变更重渲染空状态。 */
  private onPlaylistStructureChanged(): void {
    this.syncSources();
    this.syncVisibleItemStates();
  }

  private normalizeSourceFilter(value: number): number {
    return normalizeSourceFilter(value);
  }

  /** 来源变化：持久化并让所有列表缓存失效后重建当前页。*/
  private onSourceFilterChanged(): void {
    CacheService.getInstance().putNumber(SOURCE_FILTER_KEY, this.sourceFilter);
    this.invalidateBlockedListCaches();
    this.onListInputChanged();
  }

  /** 云端可用性变化：重算来源过滤，立即显示/隐藏入口并刷新当前列表。 */
  private onCloudSourceFilterAvailableChanged(): void {
    this.invalidateBlockedListCaches();
    this.onListInputChanged();
  }

  /** 单击来源入口：全部 → 本地 → 云端 → 全部。*/
  private cycleSourceFilter(): void {
    const next: number = nextSourceFilter(this.sourceFilter);
    this.sourceFilter = next;
    this.toast(I18n.t(sourceFilterToastKey(next)), TOAST_SHORT_MS);
  }

  private toggleGroupSort(): void {
    this.groupSortAscending = !this.groupSortAscending;
    this.syncSources();
    this.syncVisibleItemStates();
  }

  private matchesSource(song: Song): boolean {
    return songMatchesSource(song, this.sourceFilter);
  }

  private applySourceFilter(songs: Song[]): Song[] {
    if (!this.cloudSourceFilterAvailableMirror || this.sourceFilter === SongSourceFilter.ALL) {
      return songs;
    }
    return songs.filter((song: Song) => this.matchesSource(song));
  }

  /** 屏蔽名单变化后，歌曲、分组、二级页的缓存和 key 必须全部失效。*/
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

  /** 导入/删除/同步/语言变化：清空分组与索引缓存后重建当前列表。*/
  private onLibraryChanged(): void {
    this.refreshSongReferences();
    this.invalidateBlockedListCaches();
    this.onListInputChanged();
  }

  /** 云端封面分批恢复：只通知可见行刷新，避免整表重建导致滚动/切标签卡顿。*/
  private onCoverVersionChanged(): void {
    this.syncVisibleItemStates();
    this.scheduleGroupCoverRefresh();
    this.schedulePlaylistCoverRefresh();
  }

  /** 云端下载/同步状态变化：刷新可见歌曲项的下载 loading 与云角标。 */
  private onCloudSyncStatusChanged(): void {
    this.syncVisibleItemStates();
  }

  /** 歌单根列表可见时，节流刷新卡片封面与摘要（首曲封面可能异步补齐）。 */
  private schedulePlaylistCoverRefresh(): void {
    if (this.viewMode !== LibraryView.PLAYLISTS || this.isPlaylistDetail()) {
      return;
    }
    if (this.playlistCoverRefreshTimer >= 0) {
      return;
    }
    this.playlistCoverRefreshTimer = setTimeout(() => {
      this.playlistCoverRefreshTimer = -1;
      if (this.viewMode === LibraryView.PLAYLISTS && !this.isPlaylistDetail()) {
        this.playlistCoverVersion++;
        this.playlistsSource.setItems(this.visiblePlaylists());
      }
    }, PLAYLIST_COVER_REFRESH_MS);
  }

  /** 当前在歌手/专辑/文件夹根列表时，节流触发分组重建以刷新分组封面。 */
  private scheduleGroupCoverRefresh(): void {
    const mode: number = this.viewMode;
    if (!this.isGroupListMode(mode) || this.isGroupDetail(mode)) {
      return;
    }
    if (this.groupCoverRefreshTimer >= 0) {
      return;
    }
    this.groupCoverRefreshTimer = setTimeout(() => {
      this.groupCoverRefreshTimer = -1;
      const current: number = this.viewMode;
      if (this.isGroupListMode(current) && !this.isGroupDetail(current)) {
        this.syncSources();
      }
    }, GROUP_COVER_REFRESH_MS);
  }

  /** 曲库变化后把操作面板/歌曲信息持有的 Song 换成曲库中的最新对象。*/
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

  /** 列表页可见性变化：播放页/设置页停留时暂缓统计排序与列表重建。*/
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
    // 读取曲库/屏蔽版本镜像建立 UI 依赖：同步、屏蔽、恢复后空态、计数与列表需要跟随重建。
    if (this.libraryVersionMirror < 0 || this.blockedVersion < 0) {
      return [];
    }
    return this.listModel.songs(mode, this.listCacheKey(mode), () => this.computeFilteredSongs(mode));
  }

  /** 本地曲库是否为空；读取版本镜像，确保云同步合并首批歌曲后空态能切到列表。 */
  private isLibraryEmpty(): boolean {
    return this.libraryVersionMirror >= 0 && this.vm.songs.length === 0;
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
    const ascending: boolean = this.isGroupListMode(mode) && !this.isGroupDetail(mode)
      ? this.groupSortAscending
      : this.vm.sortAscending;
    return groupSongs(this.filteredSongs(mode), mode, this.vm.sortMode, ascending);
  }

  private playAllSongsForView(): Song[] {
    if (this.viewMode === LibraryView.SONGS) {
      return this.songsSource.totalCount() > 0 ? this.songsSource.toArray() : this.gridSongs();
    }
    if (this.viewMode === LibraryView.PLAYLISTS) {
      return this.playAllSongsForPlaylists();
    }
    const groups: SongGroup[] = this.buildGroups(this.viewMode);
    const songs: Song[] = [];
    for (let i = 0; i < groups.length; i++) {
      for (let j = 0; j < groups[i].songs.length; j++) {
        songs.push(groups[i].songs[j]);
      }
    }
    return songs;
  }

  private playAllSongsForPlaylists(): Song[] {
    const result: Song[] = [];
    const seen: Set<string> = new Set<string>();
    const lists: Playlist[] = this.visiblePlaylists();
    for (let i = 0; i < lists.length; i++) {
      const songs: Song[] = this.vm.playlistSongs(lists[i].id);
      for (let j = 0; j < songs.length; j++) {
        if (!seen.has(songs[j].id)) {
          seen.add(songs[j].id);
          result.push(songs[j]);
        }
      }
    }
    return result;
  }

  private playAllFromCurrentDisplay(): void {
    const songs: Song[] = this.playAllSongsForView();
    if (songs.length === 0) {
      return;
    }
    this.vm.playSongs(songs);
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

  /** 二级页首字母：仅在详情页显式按歌名排序时显示，避免同字母歌曲不连续。*/
  private detailIndexLetters(mode: number): string[] {
    if (!this.isDetailView(mode) || this.isSearching() || this.selection.manageMode) {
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

  /** 二级页点击字母：使用首字母下标缓存，避免每次拖动都扫描全列表。*/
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

  private onPlaylistScrollIndex(start: number): void {
    const items: Playlist[] = this.visiblePlaylists();
    // 末尾还有一个「新建歌单」磁贴；恢复位置时不能保存越界索引。
    this.rootVisibleFirst[LibraryView.PLAYLISTS] =
      items.length > 0 ? Math.min(start, items.length - 1) : 0;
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
    } catch (err) {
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
  private isGroupListMode(mode: number = this.viewMode): boolean {
    return mode === LibraryView.ARTISTS || mode === LibraryView.ALBUMS ||
      mode === LibraryView.FOLDERS;
  }

  /** 歌手/专辑/文件夹二级页是否打开。*/
  private isGroupDetail(mode: number = this.viewMode): boolean {
    return this.isGroupListMode(mode) && this.selectedGroupKeys[mode].length > 0;
  }

  /** 歌手/专辑/文件夹/歌单共用同一套二级页。*/
  private isDetailView(mode: number = this.viewMode): boolean {
    return this.isPlaylistDetail() || this.isGroupDetail(mode);
  }

  private setActiveLetter(mode: number, letter: string): void {
    const next: string[] = this.pageActiveLetters.slice();
    next[mode] = letter;
    this.pageActiveLetters = next;
  }

  /** 打开分组二级页；与歌单详情保持同一套状态。*/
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

  /** 二级页返回：歌单详情与分组详情走同一入口。*/
  private closeDetailView(): void {
    if (this.isPlaylistDetail()) {
      this.closePlaylist();
    } else {
      this.closeGroupDetail();
    }
  }

  /** 当前二级页对应的分组；根列表返回 undefined。*/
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

  /** 平铺列表按条目滚动。*/
  private scrollToFlatIndex(mode: number, itemIndex: number, smooth: boolean = true): void {
    if (itemIndex < 0) {
      return;
    }
    try {
      this.pageScrollers[mode].scrollToIndex(itemIndex, smooth, ScrollAlign.START);
    } catch (err) {
    }
  }

  /** 根列表按分组行滚动：每组固定占一个列表项。*/
  private scrollToGroup(mode: number, groups: SongGroup[], index: number, smooth: boolean = true): void {
    if (index < 0 || index >= groups.length) {
      return;
    }
    this.scrollToFlatIndex(mode, index, smooth);
  }

  /** 定位到当前播放歌曲：根分组页打开对应二级页，二级页内直接居中歌曲。*/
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

  /** 歌单页定位：切到包含当前歌曲的歌单并居中；不在任何歌单内时不动作。*/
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

  /** 打开二级页时让详情列表从顶部开始，不继承上一次详情的滚动位置。*/
  private resetDetailScroll(mode: number): void {
    try {
      this.detailScrollers[mode].scrollToIndex(0, false);
    } catch (err) {
    }
  }

  /** 歌曲页、歌单页与歌手/专辑/文件夹（根页与二级页）提供定位按钮。*/
  private canLocateCurrent(): boolean {
    if (!this.hasCurrent() || this.selection.manageMode) {
      return false;
    }
    return this.viewMode === LibraryView.SONGS || this.viewMode === LibraryView.PLAYLISTS ||
      this.viewMode === LibraryView.FOLDERS || this.viewMode === LibraryView.ARTISTS ||
      this.viewMode === LibraryView.ALBUMS;
  }

  private canShowLocateButton(): boolean {
    // 歌曲操作/队列弹层打开时保留定位按钮挂载，由系统弹层覆盖；关闭后无需重新挂载。
    const sheetAllowsLocate: boolean =
      this.activeSheet === SheetKind.NONE || this.activeSheet === SheetKind.QUEUE ||
        this.activeSheet === SheetKind.SONG_ACTIONS;
    return !this.isCompactScreen && !this.showSettings && sheetAllowsLocate &&
      !this.picker.showSongPicker && this.canLocateCurrent();
  }

  /**
   * 定位按钮挂在根 Stack 最上层，始终悬浮在歌曲列表之上，避免被列表内容压住。
   * 是否属于列表页由 dockReveal 决定（不透明度跟随翻页），这里只判断内容条件。
   * 保证按钮在滑动过程中常驻，不重新挂载。
   */
  private groupKeyOf(group: SongGroup, mode: number = this.viewMode): string {
    const first: string = group.songs.length > 0 ? group.songs[0].id : '';
    const last: string = group.songs.length > 0 ? group.songs[group.songs.length - 1].id : '';
    return `${mode}-${group.key}-${group.songs.length}-${first}-${last}-${this.vm.sortMode}-${this.vm.sortAscending}-${this.languageVersion}`;
  }

  // ---------------- 歌单 ----------------

  private currentPlaylist(): Playlist | undefined {
    return this.vm.playlistManager.getPlaylist(this.selectedPlaylistId);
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

  private detailSongCountForUi(mode: number): number {
    if (mode < 0 || this.playlistVersionMirror < 0 ||
      this.libraryVersionMirror < 0 || this.blockedVersion < 0) {
      return 0;
    }
    return this.detailSongs().length;
  }

  private detailHasSongsNoSourceForUi(mode: number): boolean {
    if (mode < 0 || this.playlistVersionMirror < 0 ||
      this.libraryVersionMirror < 0 || this.blockedVersion < 0) {
      return false;
    }
    return this.detailSongs(false).length > 0;
  }

  /** 我的收藏固定第一，其余按名称拼音升序；仅改变显示顺序，不影响持久化。*/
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
    const ascending: boolean = this.playlistSortAscending;
    const byCreated: boolean = this.playlistSortMode === 1;
    rest.sort((a: Playlist, b: Playlist) => {
      let result: number = 0;
      if (byCreated) {
        result = a.createdAt - b.createdAt;
      }
      if (result === 0) {
        result = comparePinyinAsc(I18n.displayPlaylistName(a), I18n.displayPlaylistName(b));
      }
      return ascending ? result : -result;
    });
    return pinned.concat(rest);
  }

  private visiblePlaylists(): Playlist[] {
    const key: string =
      `${this.vm.playlistVersion}|${this.languageVersion}|${this.appliedSearchText}|` +
      `${this.playlistSortMode}|${this.playlistSortAscending ? 1 : 0}`;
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

  /** 歌单行数量与封面：按歌单/曲库/屏蔽/封面版本批量重算，避免逐行扫描。*/
  private playlistsEmptyForUi(): boolean {
    return this.playlistVersionMirror >= 0 && this.vm.playlists.length === 0;
  }

  private visiblePlaylistsEmptyForUi(): boolean {
    return this.playlistVersionMirror >= 0 && this.visiblePlaylists().length === 0;
  }

  private playlistsViewDataVersion(): string {
    if (this.playlistVersionMirror < 0) {
      return '';
    }
    return `${this.playlistVersionMirror}|${this.blockedVersion}|${this.libraryVersionMirror}|` +
      `${this.playlistCoverVersion}`;
  }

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
    // 读取歌单版本镜像建立 UI 依赖，云端/本机改名后标题立即刷新。
    if (this.playlistVersionMirror < 0) {
      return I18n.t('home_title');
    }
    if (this.picker.showSongPicker) {
      return I18n.t('edit_playlist');
    }
    if (this.selection.manageMode) {
      return I18n.t('selected_items', this.selection.selectedIds.length);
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
    const removed: number = this.vm.playlistManager.removeSongsFromPlaylist(this.selectedPlaylistId, ids);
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

  private dockHeightSpec(): Length {
    return this.dockHeightVp();
  }

  /** 播放页和歌词页共用的渐隐高度，由歌词页顶部歌曲信息决定。*/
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

  /** 外屏短屏歌词页隐藏头部：停稳后不再绘制左上角小封面，避免悬浮残影。*/
  private coverHiddenOnCompactLyrics(): boolean {
    return this.isCompactScreen && this.pageIndex === 2 && !this.morphActive &&
      this.openProgress < 0 && this.returnProgress < 0;
  }

  private dockPosition(): Position {
    return { x: 0, y: '100%' };
  }

  /** 矮宽屏：限制底部面板高度，避免超出屏幕。*/
  private compactWide(): boolean {
    return this.isWide && this.layoutHeightVp() < COMPACT_HEIGHT_VP;
  }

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

  /** 迷你播放器封面图片有 1.08 的内容放大，飞行时同步插值，保证落点与迷你封面一致。*/
  private morphContentScale(): number {
    if (this.openProgress >= 0) {
      return 1.08 + (1 - 1.08) * this.openProgress;
    }
    if (this.returnProgress >= 0) {
      return 1 + (1.08 - 1) * this.returnProgress;
    }
    return 1;
  }

  /** 播放页封面尺寸（vp），与 PlayerView 的计算保持一致。*/
  private playerCoverDimension(): number {
    return coverDimensionVp(this.layoutWidthVp(), this.layoutHeightVp(), this.sideBySide());
  }

  /** 启动从迷你播放器展开到播放页的共享封面动画。*/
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
  }

  private openLyrics(): void {
    if (this.sideBySide()) {
      return;
    }
    this.pageNav.toPage(2);
  }

  private openLyricsMenuFromLyricsPage(): void {
    const song: Song | undefined = this.vm.currentSong();
    if (song === undefined) {
      return;
    }
    this.lyricsMenuStandalone = true;
    this.songActions.openLyricsMenu(song);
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

  /** 兼容旧数据：去重、忽略越界值，并补齐缺失分类。*/
  private normalizeTabOrder(values: number[]): number[] {
    return normalizeTabOrder(values, VIEW_TABS.length, DEFAULT_TAB_ORDER);
  }

  private loadTabOrder(): number[] {
    return loadTabOrder(CacheService.getInstance());
  }

  private saveTabOrder(): void {
    saveTabOrder(CacheService.getInstance(), this.tabOrder);
  }

  /** 标签拖动结束后提交顺序，并保持当前分类页不变。*/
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
    // ForEach 重排时 Tabs 可能短暂按旧位置渲染，下一帧把当前分类页拉回正确位置。
    setTimeout(() => {
      try {
        this.libraryTabsController.changeIndex(position);
        if (!this.selection.manageMode && !this.picker.showSongPicker) {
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

  /** 点击顶部分类标签：先同步高亮，再驱动 Tabs 切换。*/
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

  /** Tabs 开始切换（含跟手滑动结束）时同步顶栏高亮与页面状态。*/
  private onLibraryTabChange(index: number): void {
    if (this.groupCoverRefreshTimer >= 0) {
      clearTimeout(this.groupCoverRefreshTimer);
      this.groupCoverRefreshTimer = -1;
    }
    if (this.playlistCoverRefreshTimer >= 0) {
      clearTimeout(this.playlistCoverRefreshTimer);
      this.playlistCoverRefreshTimer = -1;
    }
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
    if (mode === LibraryView.PLAYLISTS && !this.isPlaylistDetail()) {
      // 离开歌单页期间可能有封面补齐：回到歌单根列表时刷新一次卡片摘要。
      this.playlistCoverVersion++;
      this.playlistsSource.setItems(this.visiblePlaylists());
    }
    // 切标签期间暂停后台封面恢复，避免与列表重建封面解码抢主线程。
    this.vm.covers.setCoverRestorePaused(true);
    setTimeout(() => {
      this.vm.covers.setCoverRestorePaused(false);
    }, TAB_SWITCH_COVER_PAUSE_MS);
    if (!this.selection.manageMode && !this.picker.showSongPicker) {
      try {
        // AUTO：标签已完整可见时不滚动，被屏幕边缘裁切时只移动到刚好完整显示。
        this.viewTabsScroller.scrollToIndex(index, true, ScrollAlign.AUTO);
      } catch (err) {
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
    if (this.selectedPlaylistId.length > 0 &&
      this.vm.playPlaylistSong(this.selectedPlaylistId, song.id)) {
      return;
    }
    this.playFromList(song);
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
    const source: Song[] = this.detailSources[this.viewMode].toArray();
    const songs: Song[] = source.length > 0 ? source : this.detailSongs();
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
      this.vm.covers.refreshMissingCovers();
    } finally {
      this.listRefreshing = false;
    }
  }

  build() {
    Stack() {
      // 主题切换时切换分支，强制整棵树按新令牌重建（静态颜色无法依赖响应式刷新）。
      if (this.darkMode) {
        this.RootContent()
      } else {
        this.RootContent()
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
      Background({ vm: this.vm, songId: this.backgroundSongId(), coverVersion: this.coverVersionForUi() })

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
      this.ListPage()

      if (this.pageIndex > 0) {
        PlayerStageView({
          vm: this.vm,
          pageIndex: this.pageIndex,
          sideBySide: this.sideBySide(),
          showSettings: this.showSettings,
          safeTop: this.safeTop,
          windowWidthVp: this.layoutWidthVp(),
          windowHeightVp: this.layoutHeightVp(),
          compactScreen: this.isCompactScreen,
          openProgress: this.openProgress,
          coverMorph: this.coverMorph,
          morphActive: this.morphActive,
          clickMorphTarget: this.clickMorphTarget,
          currentSongId: this.currentSongId(),
          edgeFadeHeight: this.sharedFadeHeight(),
          swiperController: this.swiperController,
          pageDotsController: this.pageDotsController,
          onOpenLyrics: () => {
            this.openLyrics();
          },
          onCoverFrame: (frame: CoverFrame) => {
            if (this.openProgress >= 0) {
              this.playerCoverFrame = frame;
              this.startOpenHero();
              return;
            }
            if (!this.morphActive && (this.sideBySide() || this.pageIndex === 1) && this.coverMorph < 0.01) {
              this.playerCoverFrame = frame;
            }
          },
          onHeaderInfoBottom: (bottom: number) => {
            this.updateLyricHeaderBottom(bottom);
          },
          onOpenLyricsMenu: () => {
            this.openLyricsMenuFromLyricsPage();
          },
          onPageIndexChange: (index: number) => {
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
            this.activeSheet = SheetKind.QUEUE;
          }
        })
      }

      RootOverlayView({
        pageIndex: this.pageIndex,
        showSettings: this.showSettings,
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
              this.pageNav.toPage(0);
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
          onShowList: () => {
            this.activeSheet = SheetKind.QUEUE;
          }
        })
          .width('100%')
          .height(this.dockHeightVp())
          .position({ x: 0, y: '100%' })
          .translate({
            y: -this.dockHeightVp() + (1 - this.dockReveal) * DOCK_REVEAL_LIFT
          })
          .opacity(this.dockReveal)
          .visibility(this.dockReveal > 0.001 && !this.showSettings ? Visibility.Visible : Visibility.Hidden)
          .hitTestBehavior(this.dockReveal > 0.9 && !this.showSettings ? HitTestMode.Default : HitTestMode.None)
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
          onLocate: () => {
            this.locateCurrentSong();
          }
        })
      }

      if (this.pageIndex === 0 && this.hasCurrent() && !this.selection.manageMode &&
        !this.picker.showSongPicker && !this.showSettings) {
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
                this.activeSheet = SheetKind.QUEUE;
              },
              onCoverArea: (x: number, y: number, size: number) => {
                if (this.pageIndex === 0 && this.returnProgress < 0) {
                  this.miniCoverFrame = { x: x, y: y, size: size };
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

      if (this.showSettings) {
        SettingsPage({
          vm: this.vm,
          safeTop: this.safeTop,
          safeBottom: this.safeBottom,
          windowWidthVp: this.layoutWidthVp(),
          windowHeightVp: this.layoutHeightVp(),
          landscape: this.isLandscape,
          initialFolderSheet: this.settingsInitialFolderSheet,
          onBack: () => {
            this.closeSettings();
            this.refreshBlockedSources();
          }
        })
          .zIndex(4)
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
      this.applyWindowSize(Number(newValue.width), Number(newValue.height));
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
        if (this.activeSheet === SheetKind.CREATE && this.picker.createParent !== SheetKind.NONE) {
          this.picker.cancelCreateSheet();
          return;
        }
        // 返回手势：歌词二级菜单回到歌曲操作面板；歌单选择/歌曲信息回到上一级菜单。
        if (action.reason === DismissReason.PRESS_BACK) {
          if (this.activeSheet === SheetKind.SONG_ACTIONS && this.songActionsLyricsMenu) {
            if (this.lyricsMenuStandalone) {
              action.dismiss();
              return;
            }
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
      // 注册 onWillDismiss 后，下拉关闭默认会先回弹到完全展开的高度再下滑消失。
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
    const width: number = this.layoutWidthVp();
    return Math.min(Theme.SHEET_MAX_WIDTH, Math.max(0, width - Theme.SHEET_SIDE_GAP * 2));
  }

  private sheetDetents(): [(SheetSize | Length), (SheetSize | Length)?, (SheetSize | Length)?] {
    return [this.sheetHeight()];
  }

  private sheetHeight(): SheetSize | Length {
    if (this.compactWide() &&
      (this.activeSheet === SheetKind.SONG_ACTIONS || this.activeSheet === SheetKind.SONG_INFO)) {
      return Math.max(COMPACT_SHEET_MIN_HEIGHT,
        this.layoutHeightVp() - this.safeTop - COMPACT_SHEET_TOP_RESERVE);
    }
    if (this.compactWide() && this.activeSheet === SheetKind.PLAYLIST_PICKER) {
      return SheetSize.LARGE;
    }
    if (this.isCompactScreen) {
      if (this.activeSheet === SheetKind.PLAYLIST_PICKER || this.activeSheet === SheetKind.QUEUE) {
        return SheetSize.LARGE;
      }
      if (this.activeSheet === SheetKind.SONG_ACTIONS || this.activeSheet === SheetKind.SONG_INFO) {
        return Math.max(200, this.layoutHeightVp() - this.safeTop - 8);
      }
      return SheetSize.FIT_CONTENT;
    }
    if (this.activeSheet === SheetKind.QUEUE || this.activeSheet === SheetKind.CREATE ||
      this.activeSheet === SheetKind.IMPORT || this.activeSheet === SheetKind.SONG_ACTIONS ||
      this.activeSheet === SheetKind.SONG_INFO || this.activeSheet === SheetKind.SORT ||
      this.activeSheet === SheetKind.PLAYLIST_SORT) {
      return SheetSize.FIT_CONTENT;
    }
    return SheetSize.MEDIUM;
  }

  private closeAllSheets(): void {
    this.activeSheet = SheetKind.NONE;
    this.picker.renamingPlaylistId = '';
    this.songActionsLyricsMenu = false;
    this.lyricsMenuStandalone = false;
    this.lyricsSourceLoading = '';
    this.sheetParent = SheetKind.NONE;
    this.picker.createParent = SheetKind.NONE;
    this.picker.pendingAddSongs = false;
    this.picker.createName = '';
    this.keyboardHeight = 0;
    this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.OFFSET);
  }

  @Builder
  SheetContent() {
    SheetHostView({
      vm: this.vm,
      picker: this.picker,
      songActions: this.songActions,
      activeSheet: this.activeSheet,
      lyricsMenu: this.songActionsLyricsMenu,
      lyricsMenuStandalone: this.lyricsMenuStandalone,
      lyricsSourceLoading: this.lyricsSourceLoading,
      sheetParent: this.sheetParent,
      keyboardHeight: this.keyboardHeight,
      windowHeightVp: this.layoutHeightVp(),
      languageVersion: this.languageVersion,
      compactWide: this.compactWide(),
      compactScreen: this.isCompactScreen,
      safeTop: this.safeTop,
      currentSongId: this.currentSongId(),
      sortMode: this.sortSheetMode(),
      sortAscending: this.sortSheetAscending(),
      playlistSortMode: this.playlistSortMode,
      playlistSortAscending: this.playlistSortAscending,
      actionSongId: this.actionSong !== undefined ? this.actionSong.id : '',
      actionSongTitle: this.actionSong !== undefined ? I18n.displaySongTitle(this.actionSong.title) : '',
      actionSongArtist: this.actionSong !== undefined ? I18n.displayArtist(this.actionSong.artist) : '',
      actionSongCloudOnly: this.actionSong !== undefined ? this.actionSong.cloudOnly : false,
      infoSongId: this.infoSong.id,
      infoSongTitle: this.infoSong.title,
      infoSongArtist: this.infoSong.artist,
      infoSongAlbum: this.infoSong.album,
      infoSongContentHash: this.infoSong.contentHash,
      infoSongFilePath: this.infoSong.filePath,
      infoSongSourcePath: this.infoSong.sourcePath,
      infoSongCoverPath: this.infoSongCoverPathForUi(),
      infoSongDurationMs: this.infoSong.durationMs,
      infoSongSize: this.infoSong.size,
      infoSongCloudOnly: this.infoSong.cloudOnly,
      infoSongLoudnessGainDb: this.infoSong.loudnessGainDb,
      infoSongLoudnessReady: this.infoSong.loudnessReady,
      infoSongLoudnessSource: this.infoSong.loudnessSource,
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
      onSyncFolder: () => {
        this.pendingOpenFolderSettings = true;
        this.activeSheet = SheetKind.NONE;
      },
      onToast: (message: string, duration: number) => {
        this.toast(message, duration);
      }
    })
  }

  @Builder
  ListPage() {
    Stack() {
      this.LibraryBody()
      this.LibraryFloatingHeader()

      if (this.selection.manageMode && this.pageIndex === 0 && !this.showSettings) {
        ManageBar({
          selectedCount: this.selection.selectedIds.length,
          managePlaylists: this.managePlaylists(),
          removeFromPlaylist: this.isPlaylistDetail(),
          onFavorite: () => {
            this.selectionActions.like();
          },
          onAddToPlaylist: () => {
            this.picker.pickerSongIds = this.selection.selectedIds.slice();
            this.sheetParent = SheetKind.NONE;
            this.activeSheet = SheetKind.PLAYLIST_PICKER;
          },
          onRemoveFromPlaylist: () => {
            this.removeSelectedFromPlaylist();
          },
          onBlock: () => {
            this.selectionActions.confirmBlock();
          },
          onDelete: () => {
            if (this.managePlaylists()) {
              this.selectionActions.confirmDeletePlaylists(this.selection.selectedIds);
            } else {
              this.selectionActions.confirmDelete(this.selection.selectedIds);
            }
          }
        })
      }

    }
    .width('100%')
    .height('100%')
    // 设置页是覆盖在整个应用之上的毛玻璃页面，列表内容需要隐藏，避免文字透出。
    // 进入播放页时保留列表自身状态（含滚动位置），仅隐藏不销毁。
    .visibility(this.showSettings || this.pageIndex > 0 ? Visibility.Hidden : Visibility.Visible)
    .hitTestBehavior(this.pageIndex === 0 && !this.showSettings ? HitTestMode.Default : HitTestMode.None)
    .transition(TransitionEffect.IDENTITY)
  }

  private hideCompactLibraryHeader(): boolean {
    return this.foldableDevice && !this.foldExpanded && this.isCompactScreen &&
      !this.isDetailView() && !this.showSearchBar &&
      !this.selection.manageMode && !this.picker.showSongPicker;
  }

  @Builder
  LibraryHeaderBlock() {
    LibraryHeaderView({
      vm: this.vm,
      selection: this.selection,
      picker: this.picker,
      allSelected: this.selectionActions.allSelected(),
      searchText: this.searchText,
      languageVersion: this.languageVersion,
      title: this.pageTitle(),
      compact: this.isCompactScreen,
      hideHeader: this.hideCompactLibraryHeader(),
      showSearchBar: this.showSearchBar,
      viewMode: this.viewMode,
      listRowsLayout: this.listRowsLayout,
      detailView: this.isDetailView(),
      playlistDetail: this.isPlaylistDetail(),
      groupDetail: this.isGroupDetail(),
      canRenamePlaylist: this.picker.canRenamePlaylist(),
      tabOrder: this.tabOrder,
      tabScroller: this.viewTabsScroller,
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
      },
      onSelectTab: (mode: number) => {
        this.switchLibraryTab(mode);
      },
      onReorderTabs: (order: number[]) => {
        this.reorderLibraryTabs(order);
      },
      onToggleSelectAll: () => {
        this.selectionActions.toggleSelectAll();
      }
    })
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
    const tabsHeight: number = (!this.selection.manageMode && !this.picker.showSongPicker)
      ? TAB_BAR_TOP_MARGIN + HEADER_CONTROL_SIZE : 0;
    return this.safeTop + titleHeight + tabsHeight;
  }

  private playAllBlockHeight(): number {
    return Theme.HIT_SIZE_LARGE + 24;
  }

  private rootTopInset(): number {
    return this.libraryHeaderBaseHeight();
  }

  private actionRowHeightForMode(mode: number): number {
    if (this.selection.manageMode || this.picker.showSongPicker) {
      return 0;
    }
    if (mode === LibraryView.PLAYLISTS && this.isPlaylistDetail()) {
      return 0;
    }
    if (this.isGroupDetail(mode)) {
      return 0;
    }
    return this.playAllBlockHeight();
  }

  private libraryTopInset(mode: number): number {
    return this.rootTopInset() + this.actionRowHeightForMode(mode);
  }

  private floatingHeaderHeight(): number {
    return this.libraryTopInset(this.viewMode);
  }

  private pageHeaderFraction(mode: number): number {
    const pageHeight: number = Math.max(1, this.layoutHeightVp());
    const header: number = this.libraryTopInset(mode);
    return Math.min(0.6, Math.max(0.05, header / pageHeight));
  }

  private floatingHeaderBlur(): number {
    return Math.max(40, Math.round(VisualLevel.glassBlur() * 2.2));
  }

  private pageTopPadding(mode: number): number {
    if (mode === LibraryView.PLAYLISTS) {
      return this.picker.showSongPicker || this.isPlaylistDetail() ? this.rootTopInset() : 0;
    }
    return this.isGroupDetail(mode) ? this.rootTopInset() : 0;
  }

  private emptyTopInset(mode: number): number {
    return this.libraryTopInset(mode);
  }

  private rootGridPaddingRight(mode: number): number {
    if (mode === LibraryView.SONGS) {
      return this.gridMetrics.rightPadding(mode);
    }
    if (this.listRowsLayout) {
      return this.gridMetrics.collectionColumns() > 1 && this.indexLetters(mode).length > 0
        ? INDEX_BAR_RESERVED_WIDTH : Theme.PAGE_PADDING;
    }
    return this.gridMetrics.rightPadding(mode);
  }

  private rootGridColumnsTemplate(mode: number): string {
    if (mode === LibraryView.SONGS) {
      return this.gridMetrics.templateFor(this.listRowsLayout
        ? this.gridMetrics.collectionColumns() : this.gridMetrics.gridColumns());
    }
    return this.gridMetrics.templateFor(this.listRowsLayout
      ? this.gridMetrics.collectionColumns() : this.gridMetrics.collectionColumnsCount(mode));
  }

  private rootGridContentEndOffset(): number {
    return this.selection.manageMode ? Theme.LIST_END_MANAGE : (this.hasCurrent() ? Theme.LIST_END_MINI : 0);
  }

  private rootGridLayoutVersion(mode: number): number {
    return mode === LibraryView.SONGS && this.listRowsLayout ? 1 : 0;
  }

  /** 悬浮页头：毛玻璃从屏幕顶端向下渐隐，列表内容从其下方穿过。 */
  @Builder
  LibraryFloatingHeader() {
    Stack({ alignContent: Alignment.Top }) {
      Stack() {
        Column()
          .width('100%')
          .height(this.floatingHeaderHeight())
          .linearGradient({
            angle: 180,
            colors: [
              [Theme.BG_TOP_STRONG, 0.0],
              [Theme.BG_TOP_SOFT, 0.55],
              [Theme.TRANSPARENT, 1.0]
            ]
          })
          .hitTestBehavior(HitTestMode.None)
      }
      .width('100%')
      .height(this.floatingHeaderHeight())
      .hitTestBehavior(HitTestMode.None)

      Column() {
        Column() {
          this.LibraryHeaderBlock()
        }
        .width('100%')
        .padding({ top: this.safeTop })

        if (this.actionRowHeightForMode(this.viewMode) > 0) {
          Column() {
            this.LibraryActionRow()
          }
          .width('100%')
        }
      }
      .width('100%')
    }
    .width('100%')
    .position({ x: 0, y: 0 })
    .zIndex(1)
  }

  @Builder
  LibraryActionRow() {
    if (this.viewMode === LibraryView.PLAYLISTS) {
      PlayAllHeader({
        count: this.playAllSongsForView().length,
        textShadow: true,
        showPlayAll: true,
        showSource: false,
        showSort: true,
        showManage: true,
        sortIconName: 'sort',
        onPlayAll: () => {
          this.playAllFromCurrentDisplay();
        },
        onSort: () => {
          this.activeSheet = SheetKind.PLAYLIST_SORT;
        },
        onManage: () => {
          this.enterManage();
        }
      })
    } else {
      PlayAllHeader({
        count: this.playAllSongsForView().length,
        textShadow: true,
        showPlayAll: true,
        showSort: true,
        showSource: this.viewMode === LibraryView.SONGS && this.cloudSourceFilterAvailableMirror,
        showManage: this.viewMode === LibraryView.SONGS,
        sortIconName: this.viewMode === LibraryView.SONGS
          ? 'sort'
          : (this.groupSortAscending ? 'sort-direction-asc' : 'sort-direction-desc'),
        sourceFilter: this.sourceFilter,
        onSource: () => {
          this.cycleSourceFilter();
        },
        onPlayAll: () => {
          this.playAllFromCurrentDisplay();
        },
        onSort: () => {
          if (this.viewMode === LibraryView.SONGS) {
            this.activeSheet = SheetKind.SORT;
          } else {
            this.toggleGroupSort();
          }
        },
        onManage: () => {
          this.enterManage();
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
      }, (mode: number) => `${mode}-${this.listRowsLayout ? 1 : 0}`)
    }
    .barHeight(0)
    .barMode(BarMode.Fixed)
    .animationDuration(this.tabAnimationDuration)
    // 管理、搜索和面板打开时禁止跟手切换，避免误触丢状态；歌单详情页允许左右滑动切换分类。
    .scrollable(!this.selection.manageMode && !this.picker.showSongPicker &&
      !this.isSearching() && this.activeSheet === SheetKind.NONE)
    .onChange((index: number) => {
      this.onLibraryTabChange(index);
    })
    .onAnimationStart((index: number, targetIndex: number) => {
      // 顶栏胶囊在页面切换动画开始时同步高亮，避免等切换结束才变色。
      this.onLibraryTabChange(targetIndex);
    })
    .width('100%')
    .height('100%')
  }

  @Builder
  LibraryPage(mode: number) {
    Column() {
      Column() {
        if (mode === LibraryView.PLAYLISTS && this.picker.showSongPicker) {
          PlaylistSongEditor({
            vm: this.vm,
            picker: this.picker,
            refreshing: this.listRefreshing,
            dataVersion: this.picker.pickerDataVersion(),
            languageVersion: this.languageVersion,
            existingIds: this.picker.pickerExistingIds,
            onToggleSong: (songId: string) => {
              this.picker.togglePickerSong(songId);
            },
            onIndexTouch: (event: TouchEvent) => {
              this.picker.onPickerIndexTouch(event);
            }
          })
        } else if (mode === LibraryView.PLAYLISTS) {
          if (this.isPlaylistDetail()) {
            this.CategoryDetail(LibraryView.PLAYLISTS)
          } else if (this.playlistsEmptyForUi()) {
            EmptyStateView({
              iconName: 'playlist',
              title: I18n.t('no_playlists_title'),
              actionLabel: I18n.t('new_playlist'),
              actionIcon: 'plus',
              compact: this.isCompactScreen,
              topPadding: this.emptyTopInset(LibraryView.PLAYLISTS),
              onAction: () => {
                this.picker.openCreateSheet(false);
              }
            })
          } else if (this.visiblePlaylistsEmptyForUi()) {
            EmptyStateView({
              iconName: 'search',
              title: I18n.t('no_matching_playlists'),
              actionLabel: I18n.t('clear_search'),
              fill: false,
              topPadding: this.emptyTopInset(LibraryView.PLAYLISTS) + 48,
              compact: true,
              onAction: () => {
                this.clearSearchText();
              }
            })
          } else {
            this.PlaylistsContent()
          }
        } else if (this.isGroupDetail(mode)) {
          this.CategoryDetail(mode)
        } else if (this.isLibraryEmpty()) {
          EmptyStateView({
            iconName: 'music',
            title: I18n.t('no_songs_title'),
            actionLabel: I18n.t('import_music'),
            actionIcon: 'plus',
            compact: this.isCompactScreen,
            topPadding: this.emptyTopInset(mode),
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
              fill: false,
              topPadding: this.emptyTopInset(mode) + 48,
              compact: true,
              onAction: () => {
                this.clearSearchText();
              }
            })
          } else if (this.sourceFilter !== SongSourceFilter.ALL && this.vm.visibleSongs().length > 0) {
            EmptyStateView({
              iconName: sourceFilterIconName(this.sourceFilter),
              title: I18n.t('source_filter_empty'),
              actionLabel: I18n.t('source_show_all'),
              actionIcon: 'refresh',
              compact: true,
              topPadding: this.emptyTopInset(mode),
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
              topPadding: this.emptyTopInset(mode),
              onAction: () => {
                this.vm.blocklist.unblockAll();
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
    .padding({ top: this.pageTopPadding(mode) })
    // 列表内容在页头下方做渐变模糊：屏幕顶端最重，到页头下缘降为 0，避免硬分界。
    .linearGradientBlur(this.floatingHeaderBlur(), {
      fractionStops: [
        [1, 0],
        [0.75, this.pageHeaderFraction(mode) * 0.7],
        [0, this.pageHeaderFraction(mode)],
        [0, 1]
      ],
      direction: GradientDirection.Bottom
    })
  }

  @Builder
  SongListSurface() {
    SongListView({
      vm: this.vm,
      selection: this.selection,
      songActions: this.songActions,
      indexTouch: this.indexTouch,
      mode: LibraryView.SONGS,
      songsSource: this.songsSource,
      scroller: this.pageScrollers[LibraryView.SONGS],
      restoreIndex: this.songsVisibleFirst,
      listRowsLayout: this.listRowsLayout,
      topInset: this.libraryTopInset(LibraryView.SONGS),
      paddingRight: this.rootGridPaddingRight(LibraryView.SONGS),
      columnsTemplate: this.rootGridColumnsTemplate(LibraryView.SONGS),
      contentEndOffset: this.rootGridContentEndOffset(),
      layoutVersion: this.rootGridLayoutVersion(LibraryView.SONGS),
      layoutSwitching: this.layoutSwitching,
      refreshing: this.listRefreshing,
      layoutEpoch: this.layoutEpoch,
      letters: this.indexLetters(LibraryView.SONGS),
      selectedLetter: this.pageActiveLetters[LibraryView.SONGS],
      coverSize: this.gridMetrics.gridCardWidth(),
      languageVersion: this.languageVersion,
      isCurrentSong: (song: Song): boolean => this.isCurrentSong(song),
      isHighlightedSong: (song: Song): boolean => this.isDefaultHighlightSong(song),
      onPullRefresh: () => {
        this.onPullRefresh();
      },
      onVisibleRange: (first: number, last: number) => {
        this.songsVisibleFirst = first;
        this.songsVisibleLast = last;
        this.onGridScrollIndex(first);
      },
      onTapSong: (song: Song) => {
        if (this.selection.manageMode) {
          this.selection.toggle(song.id);
        } else {
          this.playFromList(song);
        }
      },
      onLongPressSong: (song: Song) => {
        this.enterManageFromSong(song);
      },
      onFavoriteSong: (song: Song) => {
        this.vm.toggleFavorite(song.id);
      },
      onMoreSong: (song: Song) => {
        this.songActions.open(song);
      },
      onIndexSelect: (letter: string) => {
        this.indexTouch.onSelect(LibraryView.SONGS, letter, false);
      },
      onIndexTouch: (event: TouchEvent) => {
        this.indexTouch.onTouch(event);
      }
    })
  }

  @Builder
  SongList(mode: number) {
    SongListView({
      vm: this.vm,
      selection: this.selection,
      songActions: this.songActions,
      indexTouch: this.indexTouch,
      mode: mode,
      groupSource: this.groupSources[mode],
      scroller: this.pageScrollers[mode],
      restoreIndex: this.rootVisibleFirst[mode],
      listRowsLayout: this.listRowsLayout,
      topInset: this.libraryTopInset(mode),
      paddingRight: this.rootGridPaddingRight(mode),
      columnsTemplate: this.rootGridColumnsTemplate(mode),
      contentEndOffset: this.rootGridContentEndOffset(),
      refreshing: this.listRefreshing,
      layoutEpoch: this.layoutEpoch,
      letters: this.indexLetters(mode),
      selectedLetter: this.pageActiveLetters[mode],
      coverSize: this.gridMetrics.collectionCardWidth(mode),
      languageVersion: this.languageVersion,
      getGroupKey: (group: SongGroup): string => this.groupKeyOf(group, mode),
      onPullRefresh: () => {
        this.onPullRefresh();
      },
      onVisibleRange: (first: number, last: number) => {
        this.rootVisibleFirst[mode] = first;
        if (this.indexTouch.isTouching() || this.indexTouch.isScrollGuarded()) {
          return;
        }
        const groups: SongGroup[] = this.buildGroups(mode);
        if (first < 0 || first >= groups.length) {
          return;
        }
        const groupedByName: boolean = isInitialGroupedMode(mode);
        const letter: string = groupedByName ? PinyinHelper.initial(groups[first].title) : groups[first].key;
        this.indexTouch.scheduleActiveLetter(mode, letter);
      },
      onTapGroup: (group: SongGroup) => {
        this.openGroup(group);
      },
      onIndexSelect: (letter: string) => {
        this.indexTouch.onSelect(mode, letter, false);
      },
      onIndexTouch: (event: TouchEvent) => {
        this.indexTouch.onTouch(event);
      }
    })
  }

  @Builder
  PlaylistsContent() {
    PlaylistsView({
      vm: this.vm,
      selection: this.selection,
      playlistsSource: this.playlistsSource,
      pageScroller: this.pageScrollers[LibraryView.PLAYLISTS],
      restoreIndex: this.rootVisibleFirst[LibraryView.PLAYLISTS],
      listRowsLayout: this.listRowsLayout,
      topInset: this.libraryTopInset(LibraryView.PLAYLISTS),
      paddingRight: this.rootGridPaddingRight(LibraryView.PLAYLISTS),
      columnsTemplate: this.rootGridColumnsTemplate(LibraryView.PLAYLISTS),
      contentEndOffset: this.rootGridContentEndOffset(),
      coverSize: this.gridMetrics.collectionCardWidth(LibraryView.PLAYLISTS),
      refreshing: this.listRefreshing,
      layoutEpoch: this.layoutEpoch,
      dataVersion: this.playlistsViewDataVersion(),
      languageVersion: this.languageVersion,
      searching: this.isSearching(),
      letters: this.indexLetters(LibraryView.PLAYLISTS),
      selectedLetter: this.pageActiveLetters[LibraryView.PLAYLISTS],
      getSummary: (playlist: Playlist): NightSeaPlaylistSummary => this.playlistSummary(playlist),
      onNewPlaylist: () => {
        this.picker.openCreateSheet(false);
      },
      onRefresh: () => {
        this.onPullRefresh();
      },
      onScrollIndex: (first: number) => {
        this.onPlaylistScrollIndex(first);
      },
      isPlaylistDetail: this.isPlaylistDetail(),
      onOpenPlaylist: (playlistId: string) => {
        this.openPlaylist(playlistId);
      },
      onEnterManage: () => {
        this.enterManage();
      },
      onFavoritesBlocked: () => {
        this.toast(I18n.t('favorites_cannot_delete'), TOAST_SHORT_MS);
      },
      onIndexSelect: (letter: string) => {
        this.indexTouch.onSelect(LibraryView.PLAYLISTS, letter, false);
      },
      onIndexTouch: (event: TouchEvent) => {
        this.indexTouch.onTouch(event);
      }
    })
  }

  @Builder
  CategoryDetail(mode: number) {
    CategoryDetailView({
      vm: this.vm,
      selection: this.selection,
      picker: this.picker,
      songActions: this.songActions,
      indexTouch: this.indexTouch,
      mode: mode,
      detailSource: this.detailSources[mode],
      detailScroller: this.detailScrollers[mode],
      restoreIndex: this.detailVisibleFirst[mode],
      listRowsLayout: this.listRowsLayout,
      paddingRight: this.detailIndexLetters(mode).length > 0 && !this.selection.manageMode
        ? INDEX_BAR_RESERVED_WIDTH : Theme.PAGE_PADDING,
      columnsTemplate: this.gridMetrics.templateFor(this.listRowsLayout
        ? this.gridMetrics.collectionColumns() : this.gridMetrics.detailColumns()),
      rowsGap: this.listRowsLayout ? 0 : GRID_ROW_GAP,
      contentEndOffset: this.selection.manageMode ? Theme.LIST_END_MANAGE : (this.hasCurrent() ? Theme.LIST_END_MINI : 0),
      refreshing: this.listRefreshing,
      layoutEpoch: this.layoutEpoch,
      songCount: this.detailSongCountForUi(mode),
      hasSongsNoSource: this.detailHasSongsNoSourceForUi(mode),
      sourceFilter: this.sourceFilter,
      cloudSourceFilterAvailable: this.cloudSourceFilterAvailableMirror,
      searching: this.isSearching(),
      playlistDetail: this.isPlaylistDetail(),
      letters: this.detailIndexLetters(mode),
      selectedLetter: this.pageActiveLetters[mode],
      coverSize: this.gridMetrics.detailCardWidth(),
      languageVersion: this.languageVersion,
      isCurrentSong: (song: Song): boolean => this.isCurrentSong(song),
      isHighlightedSong: (song: Song): boolean => this.isDefaultHighlightSong(song),
      onCycleSource: () => {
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
      },
      onClearSearch: () => {
        this.clearSearchText();
      },
      onShowAllSource: () => {
        this.sourceFilter = SongSourceFilter.ALL;
      },
      onAddSongs: () => {
        this.picker.openSongPicker();
      },
      onRefresh: () => {
        this.onPullRefresh();
      },
      onVisibleRange: (first: number, last: number) => {
        this.detailVisibleFirst[mode] = first;
        this.detailVisibleLast[mode] = last;
      },
      onPlaySong: (song: Song) => {
        this.playFromDetail(song);
      },
      onLongPressSong: (song: Song) => {
        this.enterManageFromSong(song);
      }
    })
  }

  /** 排序面板当前生效的方式：二级页优先使用局部排序，未设置时沿用曲库。*/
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

  /** 二级页设置局部排序：只影响当前目录，不改变曲库顺序。*/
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

  private applyPlaylistSort(mode: number, ascending: boolean): void {
    this.playlistSortMode = mode;
    this.playlistSortAscending = ascending;
    this.visiblePlaylistsKey = '';
    this.playlistsSourceKey = '';
    this.playlistsSource.setItems(this.visiblePlaylists());
    this.syncVisibleItemStates();
  }

  private togglePlaylistSortDirection(): void {
    this.applyPlaylistSort(this.playlistSortMode, !this.playlistSortAscending);
  }

  private selectPlaylistSort(mode: number, ascending: boolean): void {
    this.applyPlaylistSort(mode, ascending);
    this.activeSheet = SheetKind.NONE;
  }

  private toggleSortDirection(): void {
    const ascending: boolean = !this.sortSheetAscending();
    if (this.isDetailView()) {
      this.setDetailSort(sortModeFromNumber(this.sortSheetMode()), ascending);
      return;
    }
    this.vm.sortSongs(this.vm.sortMode, ascending);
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
    this.showSearchBar = false;
    this.clearSearchText();
    const scroller: Scroller | null = this.manageSavedScroller;
    if (scroller !== null && this.manageSavedAtTop) {
      setTimeout(() => {
        try {
          scroller.scrollEdge(Edge.Top);
        } catch (err) {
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
  }

  private restoreManageScroll(): void {
    const scroller: Scroller | null = this.manageSavedScroller;
    if (scroller === null) {
      return;
    }
    const first: number = this.manageSavedFirst;
    const offsetY: number = this.manageSavedOffsetY;
    const atTop: boolean = this.manageSavedAtTop;
    this.manageSavedScroller = null;
    setTimeout(() => {
      try {
        if (atTop) {
          scroller.scrollEdge(Edge.Top);
        } else {
          scroller.scrollTo({ xOffset: 0, yOffset: offsetY, animation: false });
        }
      } catch (err) {
        try {
          scroller.scrollToIndex(first, false, ScrollAlign.START);
        } catch (err2) {
        }
      }
    }, 0);
  }

  private activeListScroller(): Scroller {
    if ((this.viewMode === LibraryView.PLAYLISTS && this.isPlaylistDetail()) || this.isGroupDetail()) {
      return this.detailScrollers[this.viewMode];
    }
    return this.pageScrollers[this.viewMode];
  }

  private activeListFirstIndex(): number {
    if ((this.viewMode === LibraryView.PLAYLISTS && this.isPlaylistDetail()) || this.isGroupDetail()) {
      return this.detailVisibleFirst[this.viewMode];
    }
    if (this.viewMode === LibraryView.SONGS) {
      return this.songsVisibleFirst;
    }
    return this.rootVisibleFirst[this.viewMode];
  }

  /** 长按歌曲进入管理模式，并选中该歌曲。*/
  private enterManageFromSong(song: Song): void {
    if (this.selection.manageMode) {
      this.selection.toggle(song.id);
      return;
    }
    this.enterManage();
    this.selection.toggle(song.id);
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

  /** 管理模式：把选中歌曲加入「我的收藏」。*/
  private exitManage(): void {
    this.selection.exit();
    this.restoreManageScroll();
  }

  /** 分组被删空后自动退回根列表，避免停留在空二级页。*/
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

}


