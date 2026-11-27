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
  INDEX_BAR_RESERVED_WIDTH,
  INDEX_MIN_GROUPS, LIBRARY_TAB_ORDER_KEY, LIST_BOTTOM_PADDING, LIST_ROWS_LAYOUT_KEY,
  MINI_PLAYER_LIFT, MINI_PLAYER_MAX_WIDTH, SOURCE_FILTER_KEY, TRANSITION_OFFSET_Y
} from './index/LibraryConstants';
import {
  comparePinyinAsc, filterSongs, groupSongs, isInitialGroupedMode, matchesSongQuery
} from './index/LibraryData';

/** 鍒囨崲鍒嗙被鏍囩鏃舵殏鍋滃悗鍙板皝闈㈡仮澶嶇殑鏃堕暱锛岄伩寮€鏍囩璺熸墜鍔ㄧ敾銆?*/
const TAB_SWITCH_COVER_PAUSE_MS: number = 350;
/** 蹇€熸粦鍔ㄦ椂棣栧瓧姣嶉珮浜殑鏈€灏忓埛鏂伴棿闅旓紝閬垮厤姣忓抚鏇挎崲 @State 鏁扮粍銆?*/

/** 鎼滅储杈撳叆闃叉姈锛氳繛缁緭鍏ュ彧鍦ㄥ仠椤垮悗閲嶇畻绛涢€変笌鍒嗙粍銆?*/
/** 分组封面异步补齐时节流重建间隔，避免批量恢复封面时频繁重建全部歌手/专辑/文件夹。 */
const GROUP_COVER_REFRESH_MS: number = 800;
/** 歌单卡片封面/摘要节流刷新间隔，避免封面批量恢复时频繁重建歌单列表。 */
const PLAYLIST_COVER_REFRESH_MS: number = 1200;


@Entry
@Component
struct Index {
  @State @Watch('onListInputChanged') private vm: PlayerViewModel = PlayerViewModel.getInstance();
  @State @Watch('onLibraryVisibilityChanged') private pageIndex: number = 0;
  /** 鎾斁椤?姝岃瘝椤垫粦鍔ㄨ繘搴︼細0 = 鎾斁椤碉紝1 = 姝岃瘝椤点€?*/
  @State private coverMorph: number = 0;
  /** 婊戝姩杩囩▼涓敱鏍瑰眰鍏变韩灏侀潰鎺ョ锛岄伩鍏嶄袱椤靛悇鐢讳竴浠姐€?*/
  @State private morphActive: boolean = false;
  @State private playerCoverFrame: CoverFrame = { x: 0, y: 0, size: 0 };
  /** 浠庡垪琛ㄨ繘鍏ユ挱鏀鹃〉鏃跺叡浜皝闈粠杩蜂綘鎾斁鍣ㄥ睍寮€鐨勮繘搴︼紱-1 琛ㄧず鏈繘琛屻€?*/
  @State private openProgress: number = -1;
  /** 杩斿洖涓婁竴绾ф椂鍏变韩灏侀潰浠庡綋鍓嶉〉椋炲洖杩蜂綘鎾斁鍣ㄧ殑杩涘害锛?1 琛ㄧず鏈繘琛屻€?*/
  @State private returnProgress: number = -1;
  @State private miniCoverFrame: CoverFrame = { x: 0, y: 0, size: 0 };
  @State private miniCoverHidden: boolean = false;
  /** 杩斿洖鍔ㄧ敾鐨勮捣鐐归〉锛歵rue 琛ㄧず浠庢瓕璇嶉〉杩斿洖銆?*/
  @State private returnFromLyrics: boolean = false;
  /** 鏍?Stack 鍦ㄧ獥鍙ｄ腑鐨勫師鐐癸紝鐢ㄤ簬鎶?onAreaChange 鐨勭獥鍙ｅ潗鏍囨崲绠楁垚鏍瑰眰鍧愭爣銆?*/
  @State private rootOriginX: number = 0;
  @State private rootOriginY: number = 0;
  /** 鏍?Stack 甯冨眬瀹藉害锛坴p锛夛紝鐢ㄤ簬鎶婅糠浣犳挱鏀惧櫒澶栧３闄愬埗鍦ㄥ疄闄呰兌鍥婅寖鍥淬€?*/
  @State private rootWidth: number = 0;
  @State @Watch('onLibraryVisibilityChanged') private showSettings: boolean = false;
  /** 鏈杩涘叆璁剧疆椤垫椂鏄惁鑷姩灞曞紑闊充箰鏂囦欢澶归潰鏉裤€?*/
  @State private settingsInitialFolderSheet: boolean = false;
  /** 瀵煎叆鑿滃崟閫夋嫨鈥滃悓姝ユ枃浠跺す鈥濆悗锛岀瓑寰?sheet 鍏抽棴鍐嶈繘鍏ヨ缃〉銆?*/
  private pendingOpenFolderSettings: boolean = false;
  private swiperController: SwiperController = new SwiperController();
  /** 鎾斁椤?姝岃瘝椤靛閮ㄥ鑸偣鎺у埗鍣紝涓庨《閮ㄦ爮 IndicatorComponent 鍏变韩鍚屼竴瀹炰緥銆?*/
  private pageDotsController: IndicatorComponentController = new IndicatorComponentController();
  /** 鐐瑰嚮灏侀潰瑙﹀彂鐨勭炕椤电洰鏍囬〉锛?1 琛ㄧず褰撳墠娌℃湁鐐瑰嚮瑙﹀彂鐨勫皝闈㈠姩鐢汇€?*/
  private clickMorphTarget: number = -1;
  private listModel: LibraryListModel = new LibraryListModel();
  private gridMetrics: GridMetrics = new GridMetrics();
  private pageNav: PageTransitionController = new PageTransitionController();
  private indexTouch: IndexTouchController = new IndexTouchController();
  private songActions: SongActionController = new SongActionController();
  private selectionActions: SelectionActionController = this.buildSelectionActionHost();
  /** 鍙充晶瀛楁瘝绱㈠紩缂撳瓨锛氫竴娆?build 鍐呭澶勮鍙栨椂涓嶅啀閲嶅璁＄畻銆?*/
  private indexLettersCache: string[][] = [[], [], [], [], []];
  private indexLettersKeys: string[] = ['', '', '', '', ''];
  private songsSource: ArrayDataSource<Song> = new ArrayDataSource<Song>();
  /** 姝屾墜/涓撹緫/鏂囦欢澶规牴鍒楄〃鏁版嵁婧愶細鎸夐渶鏋勫缓锛岄伩鍏嶄竴娆℃€ф覆鏌撳叏閮ㄥ垎缁勩€?*/
  private groupSources: ArrayDataSource<SongGroup>[] = [
    new ArrayDataSource<SongGroup>(), new ArrayDataSource<SongGroup>(), new ArrayDataSource<SongGroup>(),
    new ArrayDataSource<SongGroup>(), new ArrayDataSource<SongGroup>()
  ];
  private groupSourceKeys: string[] = ['', '', '', '', ''];
  private playlistsSource: ArrayDataSource<Playlist> = new ArrayDataSource<Playlist>();
  private playlistsSourceKey: string = '';
  /** 姝屾洸椤靛垎缁勫悗鐨勬墎骞冲垪琛ㄧ紦瀛橈細婊氬姩绱㈠紩涓庡畾浣嶄笉鍐嶉噸寤烘暟缁勩€?*/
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
  /** 甯冨眬鍒囨崲杩囩▼涓拷鐣ラ噸鎺掍骇鐢熺殑涓存椂绱㈠紩锛屼繚鐣欏垏鎹㈠墠鐨勯《閮ㄤ綅缃€?*/
  @State private layoutSwitching: boolean = false;
  private layoutSwitchTimer: number = -1;
  private groupCoverRefreshTimer: number = -1;
  private playlistCoverRefreshTimer: number = -1;
  @State private playlistCoverVersion: number = 0;
  /** 姝屽崟/鏂囦欢澶?姝屾墜/涓撹緫鏍瑰垪琛ㄥ悇鑷殑棣栦釜鍙椤广€?*/
  private rootVisibleFirst: number[] = [0, 0, 0, 0, 0];
  private detailVisibleFirst: number[] = [0, 0, 0, 0, 0];
  private detailVisibleLast: number[] = [24, 24, 24, 24, 24];
  private lastUiStateKey: string = '';
  /** 浜斾釜鍒嗙被椤靛悇鑷寔鏈夌嫭绔嬫粴鍔ㄥ櫒锛孴abs 璺熸墜婊戝姩鏃跺悇椤垫粴鍔ㄤ綅缃簰涓嶅奖鍝嶃€?*/
  private pageScrollers: ListScroller[] = [
    new ListScroller(), new ListScroller(), new ListScroller(), new ListScroller(), new ListScroller()
  ];
  /** 浜岀骇椤电嫭绔嬫粴鍔ㄥ櫒锛氶伩鍏嶆墦寮€璇︽儏鏃惰鐩栨牴鍒楄〃鐨勬粴鍔ㄤ綅缃€?*/
  private detailScrollers: ListScroller[] = [
    new ListScroller(), new ListScroller(), new ListScroller(), new ListScroller(), new ListScroller()
  ];
  private libraryTabsController: TabsController = new TabsController();
  /** 椤堕儴鍒嗙被鏍囩鐨勬í鍚戞粴鍔ㄥ櫒锛氬垏鎹㈡爣绛炬椂鑷姩鎶婇珮浜爣绛惧畬鏁存粴鍏ュ彲瑙嗗尯銆?*/
  private viewTabsScroller: ListScroller = new ListScroller();
  @State private selection: LibrarySelection =
    new LibrarySelection(() => this.syncVisibleItemStates());
  @State private activeSheet: SheetKind = SheetKind.NONE;

  @State @Watch('onListInputChanged') private viewMode: number = LibraryView.SONGS;
  /** 鍏ㄥ眬鏉ユ簮绛涢€夛紱鎸佷箙鍖栵紝闈炴硶鍊煎惎鍔ㄦ椂褰掍竴鍒?ALL銆?*/
  @State @Watch('onSourceFilterChanged') private sourceFilter: number = SongSourceFilter.ALL;
  /** 绯荤粺璇█鍙樺寲鐗堟湰鍙凤細椹卞姩鏂囨銆佸垎缁勪笌鍒楄〃 key 鍒锋柊銆?*/
  @StorageProp('languageVersion') @Watch('onListInputChanged') private languageVersion: number = 0;
  /** 鎺ョ画鎴愬姛鍚庤姹傛墦寮€鎾斁椤碉細鍊间负鏃堕棿鎴筹紝鐢ㄤ簬鍖哄垎澶氭鎺ョ画銆?*/
  @StorageProp('playerOpenVersion') @Watch('onPlayerOpenRequest') private playerOpenVersion: number = 0;
  private handledPlayerOpenVersion: number = 0;
  /** 灞忚斀鍚嶅崟鍙樻洿鐗堟湰锛氫换浣曢〉闈㈠睆钄?鎭㈠鍚庡己鍒堕噸寤烘瓕鏇插垪琛ㄤ笌鍒嗙粍缂撳瓨銆?*/
  @StorageLink('blockedVersion') @Watch('onBlockedChanged') private blockedVersion: number = 0;
  /** 鏇插簱鐗堟湰闀滃儚锛氬鍏?鍒犻櫎/鍚屾鍚庡彲闈犺Е鍙戝垪琛ㄤ笌瀛楁瘝绱㈠紩鍒锋柊銆?*/
  @StorageProp('libraryVersion') @Watch('onLibraryChanged') private libraryVersionMirror: number = 0;
  /** 灏侀潰鐗堟湰闀滃儚锛氫簯绔皝闈㈠垎鎵规仮澶嶆椂鍙埛鏂板彲瑙佽锛屼笉閲嶅缓鏁翠釜鍒楄〃銆?*/
  @StorageProp('coverVersion') @Watch('onCoverVersionChanged') private coverVersionMirror: number = 0;
  /** 歌单结构版本镜像：创建/删除/重命名/增删歌曲后刷新歌单列表与详情源。 */
  @StorageProp('playlistVersion') @Watch('onPlaylistStructureChanged') private playlistVersionMirror: number = 0;
  /** 云端来源筛选可用性：登录/开关变化后立即显示或隐藏来源切换入口。 */
  @StorageProp('cloudSourceFilterAvailable') @Watch('onCloudSourceFilterAvailableChanged')
  private cloudSourceFilterAvailableMirror: boolean = false;

  /** 浜斾釜鍒嗙被椤靛悇鑷殑瀛楁瘝绱㈠紩閫変腑椤广€?*/
  @State private pageActiveLetters: string[] = ['', '', '', '', ''];
  /** 浜岀骇椤靛悇鑷殑灞€閮ㄦ帓搴忔柟寮忥紙-1 = 娌跨敤鏇插簱鎺掑簭锛変笌鏂瑰悜銆?*/
  @State @Watch('onListInputChanged') private detailSortModes: number[] = [-1, -1, -1, -1, -1];
  @State @Watch('onListInputChanged') private detailSortAscending: boolean[] =
    [true, true, true, true, true];
  /** 浜岀骇椤靛瓧姣嶇储寮曠紦瀛橈細閬垮厤鍚屼竴甯у唴鍙嶅鎺掑簭璇︽儏鍒楄〃銆?*/
  private detailIndexKeys: string[] = ['', '', '', '', ''];
  private detailIndexCache: string[][] = [[], [], [], [], []];
  /** 浜岀骇椤甸瀛楁瘝鍒扮涓€棣栨瓕涓嬫爣鐨勭紦瀛橈紱蹇€熸嫋鍔ㄦ椂涓嶅啀閫愬瓧姣嶆壂鎻忓叏鍒楄〃銆?*/
  private detailLetterFirstIndex: Map<string, number>[] = [
    new Map<string, number>(), new Map<string, number>(), new Map<string, number>(),
    new Map<string, number>(), new Map<string, number>()
  ];
  /** 浠呯敤浜庝笅鎷夋椂灞曠ず缁熻淇℃伅鐨?Refresh 鐘舵€侊紝涓嶈Е鍙戠湡瀹炲埛鏂般€?*/
  @State private listRefreshing: boolean = false;
  /** 鎼滅储杈撳叆妗嗗嵆鏃舵枃鏈細鍙礋璐ｆ樉绀猴紝涓嶇洿鎺ラ┍鍔ㄥ叏搴撶瓫閫夈€?*/
  @State private searchText: string = '';
  /** 闃叉姈鍚庣殑鎼滅储璇嶏細绛涢€夈€佸垎缁勩€佸瓧姣嶇储寮曚笌缂撳瓨閿粺涓€浣跨敤瀹冦€?*/
  @State @Watch('onListInputChanged') private appliedSearchText: string = '';
  private searchDebouncer: Debouncer = new Debouncer(150);
  @State private showSearchBar: boolean = false;
  /** 列表卡片重建版本：窗口宽度变化时自增，让 LazyForEach 用新尺寸重建可见项。 */
  @State private layoutEpoch: number = 0;
  /** 姝岃瘝椤甸《閮ㄦ瓕鏇蹭俊鎭簳閮紙vp锛夛細鎾斁椤?姝岃瘝椤靛叡鐢ㄥ畠鐨勬笎闅愰珮搴︺€?*/
  @State private lyricHeaderBottomVp: number = 0;
  /** 鍏ㄥ眬鍒楄〃甯冨眬锛歠alse=澶у皝闈㈢綉鏍硷紝true=缁嗛暱鍒楄〃锛涙瓕鏇查〉銆佷簩绾ч〉涓庡垎绫绘牴鍒楄〃鍏辩敤骞舵寔涔呭寲銆?*/
  @State @Watch('onLayoutChanged') private listRowsLayout: boolean = true;
  /** 椤舵爮鏍囩鏄剧ず椤哄簭锛涘厓绱犱粛鏄?LibraryView 鏋氫妇鍊笺€?*/
  @State private tabOrder: number[] = DEFAULT_TAB_ORDER.slice();
  /** 褰撳墠 Tabs 浣嶇疆锛氫綔涓?index 鍙傛暟鍦ㄩ噸娓叉煋鏃朵繚鎸佸綋鍓嶅垎绫伙紱涓嶉┍鍔ㄧ炕椤靛姩鐢汇€?*/
  private initialTabsIndex: number = 0;
  /** 鏍囩閲嶆帓瀵艰嚧褰撳墠椤典綅缃彉鍖栨椂涓存椂鍏抽棴缈婚〉鍔ㄧ敾銆?*/
  @State private tabAnimationDuration: number = 280;
  /** 鏍囩鎷栧姩閲嶆帓鍚庣煭鏆傚拷鐣?Tabs 浣嶇疆浜嬩欢锛岄伩鍏?ForEach 閲嶆帓鐨勮繃娓′綅缃敼鍐?viewMode銆?*/
  private tabOrderChangeGuard: boolean = false;
  @State @Watch('onListInputChanged') private selectedPlaylistId: string = '';
  /** 姝屾墜/涓撹緫/鏂囦欢澶瑰悇椤靛悇鑷墦寮€鐨勪簩绾у垎缁?key锛涚┖琛ㄧず鏍瑰垪琛ㄣ€?*/
  @State @Watch('onListInputChanged') private selectedGroupKeys: string[] = ['', '', '', '', ''];
  @State private keyboardHeight: number = 0;
  private mainWindow: window.Window | undefined = undefined;
  private pickerHost: PlaylistPickerHost = this.buildPickerHost();
  @State private picker: PlaylistPickerController =
    new PlaylistPickerController(this.pickerHost, this.vm.playlistManager, this.selection);
  private actionSong: Song | undefined = undefined;
  /** 姝屾洸鎿嶄綔闈㈡澘鏄惁灞曠ず銆屾瓕璇嶃€嶄簩绾ц彍鍗曘€?*/
  @State private songActionsLyricsMenu: boolean = false;
  @State private lyricsMenuStandalone: boolean = false;
  /** 姝ｅ湪璇锋眰鐨勫湪绾挎瓕璇嶆簮锛涢潪绌烘椂瀵瑰簲閫夐」鏄剧ず鍔犺浇鍥炬爣銆?*/
  @State private lyricsSourceLoading: string = '';
  /** 浜岀骇闈㈡澘鐨勮繑鍥炵洰鏍囷紱鎵撳紑銆屽姞鍏ユ瓕鍗曘€嶃€屾瓕鏇蹭俊鎭€嶆椂鎸囧洖姝屾洸鎿嶄綔闈㈡澘銆?*/
  @State private sheetParent: SheetKind = SheetKind.NONE;
  @State private infoSong: Song = new Song();
  /** 姝屽崟椤垫樉绀洪『搴忕紦瀛橈細閬垮厤涓€娆?build 鍐呭娆℃帓搴忎笌鎷奸煶姣旇緝銆?*/
  private visiblePlaylistsCache: Playlist[] = [];
  private visiblePlaylistsKey: string = '';
  private playlistSummaries: PlaylistSummaryCache = new PlaylistSummaryCache();
  @State private safeTop: number = 44;
  /** 搴曢儴绯荤粺鎵嬪娍/瀵艰埅鏉￠珮搴︼紝渚涘簳閮ㄩ潰鏉挎姮楂樻寜閽伩鍏嶈创杈广€?*/
  @State private safeBottom: number = 0;
  /** 鎾斁鎺т欢灞備笉閫忔槑搴︼細0=鍒楄〃椤甸殣钘忥紝1=鎾斁椤?姝岃瘝椤垫樉绀猴紝婊戝姩杩囩▼涓窡闅忔墜鎸囨彃鍊笺€?*/
  @State private dockReveal: number = 0;
  /** 瀹藉睆锛堝钩鏉?妯睆锛夛細鍒楄〃椤靛乏鍙冲垎鏍忥紝鎾斁椤?姝岃瘝椤佃鍑哄彸渚ф挱鏀炬帶浠跺尯銆?*/
  @State private isWide: boolean = false;
  /** 褰撳墠鏄惁涓烘í灞忥紱妯睆瀹藉睆鏃舵挱鏀鹃〉鏀逛负鍗曢〉宸﹀彸鍒嗘爮銆?*/
  @State private isLandscape: boolean = false;
  /** 妯姌灞曞紑鐘舵€侊細鐢?EntryAbility 鐨勬姌鍙犵洃鍚啓鍏ワ紱灞曞紑鏃舵挱鏀鹃〉/姝岃瘝椤典娇鐢ㄥ弻鍒椼€?*/
  @StorageProp('foldExpanded') @Watch('onFoldExpandedChanged') private foldExpanded: boolean = false;
  @StorageProp('foldableDevice') private foldableDevice: boolean = false;
  /** 澶栧睆/灏忕獥鍙ｇ煭灞忥紙绐楀彛楂樺害 < 520vp锛夛細鎾斁椤点€佸脊绐椾笌绌烘€佷娇鐢ㄧ揣鍑戝竷灞€銆?*/
  @State private isCompactScreen: boolean = false;
  /** 褰撳墠绐楀彛楂樺害锛坴p锛夛紝渚涚煭灞忓脊绐楅珮搴﹁绠椼€?*/
  @State private windowHeightVp: number = 0;
  /** 澶栬鍥哄畾娣辫壊锛涙祬鑹插疄鐜颁繚鐣欏湪 Theme 涓紝鍚庣画闇€瑕佹椂鍐嶆帴鍏ュ彛銆?*/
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
    // 鍗＄墖鍐峰惎鍔ㄥ彲鑳藉湪鏃?UI 鏃跺厛瀹屾垚 init锛岃繖閲屾妸闊抽鍥炶皟閲嶆柊缁戝畾鍒?@State 浠ｇ悊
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
    // 浠庣郴缁熼€夋嫨鍣?璁剧疆椤佃繑鍥炴椂淇鍙兘鍗′綇鐨勫鍏ョ姸鎬侊紝骞剁户缁鐞嗗垎浜槦鍒椼€?
    this.vm.cloudLibrary.refreshSourceFilterAvailable();
    this.onListInputChanged();
    this.vm.importer.recoverStaleImportState();
    this.vm.importer.drainExternalImports();
  }

  /** 瀵煎叆/鍚屾杩涜涓細瀵煎叆鍏ュ彛淇濇寔鑿滃崟骞舵彁绀猴紝涓嶉潤榛樻棤鍝嶅簲銆?*/
  private isImportBusy(): boolean {
    return this.vm.isImporting || this.vm.folderSyncing;
  }

  /** 鐩爣璁惧鎺ョ画鍚庤嚜鍔ㄨ繘鍏ユ挱鏀鹃〉锛涘喎鍚姩鏃跺€煎厛浜庣粍浠跺垱寤哄啓鍏ワ紝@Watch 涓嶄細瑙﹀彂锛岃繖閲岃ˉ涓€娆°€?*/
  private onPlayerOpenRequest(): void {
    if (this.playerOpenVersion <= 0 || this.playerOpenVersion === this.handledPlayerOpenVersion) {
      return;
    }
    this.handledPlayerOpenVersion = this.playerOpenVersion;
    // 鎺ョ画鍙粠鍚庡彴瑙﹀彂锛氳缃〉/搴曢儴闈㈡澘鍙兘浠嶅浜庢墦寮€鐘舵€侊紝鍏堟敹璧峰啀杩涙挱鏀鹃〉锛?
    // 鍚﹀垯鎾斁椤典笌鎾帶浼氳 showSettings 闅愯棌锛屽彧鍓╁叡浜皝闈㈢洊鍦ㄨ缃〉涔嬩笂銆?
    this.dismissOverlaysForPlayerOpen();
    setTimeout(() => {
      this.pageNav.toPage(1);
    }, 0);
  }

  /** 鎺ョ画鎵撳紑鎾斁椤靛墠鏀惰捣瑕嗙洊灞傦細璁剧疆椤靛叧闂椂涓庤繑鍥為敭璺緞涓€鑷村湴鍒锋柊灞忚斀鍚嶅崟缂撳瓨锛屾牴灞傚簳閮ㄩ潰鏉夸竴骞跺叧闂€?*/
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

  /** 鍒囨崲鍏ㄥ眬鍒楄〃甯冨眬骞舵寔涔呭寲锛涙瓕鏇查〉銆佷簩绾ч〉涓庡垎绫绘牴鍒楄〃鍏辩敤鍚屼竴鐘舵€併€?*/
  private toggleListLayout(): void {
    // 鍒囨崲鏈熼棿淇濈暀 songsVisibleFirst锛孏ridSurface 浼氭寜瀹冩仮澶嶉《閮ㄤ綅缃€?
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

  /** 妯姌灞曞紑鏃惰嚜鍔ㄥ垏鎹负鍙屽垪锛氳嫢姝ｅ仠鍦ㄦ瓕璇嶉〉锛堢 2 椤碉級锛屽綊涓€鍖栧埌鎾斁椤点€?*/
  private onFoldExpandedChanged(): void {
    this.normalizeSideBySidePage();
  }

  /** 鍙屽垪锛氬钩鏉挎í灞忥紝鎴栧ぇ鎶樺彔灞曞紑锛堝搴﹂渶杈惧埌 isWide锛夈€?*/
  private sideBySide(): boolean {
    return this.isWide && (this.isLandscape || this.foldExpanded) &&
      this.layoutHeightVp() >= SIDE_BY_SIDE_MIN_HEIGHT_VP;
  }

  /** 鏃嬭浆杩涘叆妯睆鍒嗘爮鏃讹紝姝岃瘝椤电储寮曞綊涓€涓烘挱鏀鹃〉锛岄伩鍏嶅仠鐣欏湪绗?2 椤电姸鎬併€?*/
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
    // 澶栬鍥哄畾娣辫壊锛氬簲鐢ㄥ凡鍦?EntryAbility 涓睆钄芥祬鑹叉ā寮忥紝杩欓噷鍏滃簳锛岄伩鍏嶇郴缁熼厤缃洖璋冩妸涓婚鍒囨祬銆?
    Theme.applyMode(true);
    this.darkMode = true;
    this.updateSystemBars(true);
  }

  private onColorModeChange(): void {
    this.applyThemeMode();
  }

  /** 鐘舵€佹爮/瀵艰埅鏉″唴瀹硅壊璺熼殢鏄庢殫鍒囨崲銆?*/
  private updateSystemBars(dark: boolean): void {
    applySystemBars(this.mainWindow, dark);
  }

  /** 杩斿洖鎵嬪娍锛氫紭鍏堝叧闂鐩栧眰锛屽叾娆￠€€鍑烘挱鏀鹃〉骞朵繚鐣欏簳灞備簩绾ч〉/鎼滅储鐘舵€侊紱璁剧疆椤佃繑鍥炲埌闊充箰鍒楄〃锛岄伩鍏嶇洿鎺ラ€€鍑哄簲鐢ㄣ€?*/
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
    // 鎾斁椤靛湪鏈€涓婂眰锛氳繑鍥炴墜鍔垮厛閫€鍑烘挱鏀鹃〉锛屼繚鐣欏簳灞備簩绾ч〉/鎼滅储缁撴灉鐘舵€併€?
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

  /** 鐩戝惉杞敭鐩橀珮搴︼紝鐢ㄤ簬鎶婃柊寤烘瓕鍗曢潰鏉块《鍒伴敭鐩樹笂鏂广€?*/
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

  /** 璇诲彇鐘舵€佹爮楂樺害锛岄伩鍏嶅悇椤靛啓姝?44vp 鍦ㄤ笉鍚岃澶囦笂鍋忛珮鎴栧亸浣庛€?*/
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

  /** 鏃犵湡瀹炲綋鍓嶆瓕鏇叉椂锛岄粯璁ゅ睍绀哄綋鍓嶆帓搴忎笅鐨勭涓€棣栧彲瑙佹瓕鏇层€?*/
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

  // ---------------- 鎼滅储 / 鍒嗙粍 ----------------

  private isSearching(): boolean {
    return this.appliedSearchText.trim().length > 0;
  }

  /** 鎼滅储杈撳叆锛氭樉绀哄嵆鏃舵洿鏂帮紝鍏ㄥ簱绛涢€夊欢杩?150ms 鍚堝苟銆?*/
  private onSearchInput(value: string): void {
    this.searchText = value;
    this.searchDebouncer.schedule(() => {
      if (this.appliedSearchText !== this.searchText) {
        this.appliedSearchText = this.searchText;
      }
    });
  }

  /** 娓呯┖鎼滅储锛氳緭鍏ヤ笌宸插簲鐢ㄦ枃鏈悓鏃舵竻鐞嗭紝閬垮厤娈嬬暀鏃х瓫閫夈€?*/
  private clearSearchText(): void {
    this.searchDebouncer.cancel();
    this.searchText = '';
    if (this.appliedSearchText.length > 0) {
      this.appliedSearchText = '';
    }
  }

  /** 鍒楄〃缂撳瓨閿細鍙湁褰卞搷绛涢€?鍒嗙粍/灏侀潰鐨勭姸鎬佸彉鍖栨椂鎵嶉噸绠椼€?*/
  private listCacheKey(mode: number = this.viewMode): string {
    return LibraryListModel.buildKey(this.languageVersion, this.vm.libraryVersion, this.vm.songs.length,
      this.appliedSearchText, mode, this.sourceFilter, this.cloudSourceFilterAvailableMirror,
      this.vm.sortMode, this.vm.sortAscending, this.vm.statsVersion, this.vm.blockedVersion,
      this.vm.playlistVersion, this.vm.coverVersion, this.cacheKeyNeedsCover(mode));
  }

  /** 鍒嗙被鏍瑰垪琛紙鏂囦欢澶?姝屾墜/涓撹緫锛夌殑鍒嗙粍灏侀潰渚濊禆 coverVersion锛涙瓕鏇查〉涓庤鎯呴〉涓嶄緷璧栥€?*/
  private cacheKeyNeedsCover(mode: number): boolean {
    return LibraryListModel.needsCoverInKey(mode, this.isDetailView(mode));
  }

  private sourceDataKey(mode: number): string {
    return `${this.languageVersion}|${this.vm.libraryVersion}|` +
      `${this.vm.songs.length}|${this.appliedSearchText}|${mode}|${this.sourceFilter}|` +
      `${this.cloudSourceFilterAvailableMirror}|${this.vm.sortMode}|${this.vm.sortAscending}|` +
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
    const favorite: Playlist | undefined = this.vm.playlistManager.getPlaylist(FAVORITE_PLAYLIST_ID);
    const favoriteCount: number = favorite !== undefined ? favorite.songIds.length : 0;
    return `${this.viewMode}|${this.vm.currentIndex}|${this.currentSongId()}|${this.backgroundSongId()}|` +
      `${favoriteCount}|${this.vm.coverVersion}|${this.vm.statsVersion}|${this.selection.manageMode}|` +
      `${this.selection.selectedIds.join(',')}`;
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

  /** 鏉ユ簮鍙樺寲锛氭寔涔呭寲骞惰鎵€鏈夊垪琛ㄧ紦瀛樺け鏁堝悗閲嶅缓褰撳墠椤点€?*/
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

  /** 鍗曞嚮鏉ユ簮鍏ュ彛锛氬叏閮?鈫?鏈湴 鈫?浜戠 鈫?鍏ㄩ儴銆?*/
  private cycleSourceFilter(): void {
    const next: number = nextSourceFilter(this.sourceFilter);
    this.sourceFilter = next;
    this.toast(I18n.t(sourceFilterToastKey(next)), TOAST_SHORT_MS);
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

  /** 灞忚斀鍚嶅崟鍙樺寲鍚庯紝姝屾洸銆佸垎缁勩€佷簩绾ч〉鐨勭紦瀛樺拰 key 蹇呴』鍏ㄩ儴澶辨晥銆?*/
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

  /** 瀵煎叆/鍒犻櫎/鍚屾/璇█鍙樺寲锛氭竻绌哄垎缁勪笌绱㈠紩缂撳瓨鍚庨噸寤哄綋鍓嶅垪琛ㄣ€?*/
  private onLibraryChanged(): void {
    this.refreshSongReferences();
    this.invalidateBlockedListCaches();
    this.onListInputChanged();
  }

  /** 浜戠灏侀潰鍒嗘壒鎭㈠锛氬彧閫氱煡鍙琛屽埛鏂帮紝閬垮厤鏁磋〃閲嶅缓瀵艰嚧婊氬姩/鍒囨爣绛惧崱椤裤€?*/
  private onCoverVersionChanged(): void {
    this.syncVisibleItemStates();
    this.scheduleGroupCoverRefresh();
    this.schedulePlaylistCoverRefresh();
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

  /** 鏇插簱鍙樺寲鍚庢妸鎿嶄綔闈㈡澘/姝屾洸淇℃伅鎸佹湁鐨?Song 鎹㈡垚鏇插簱涓殑鏈€鏂板璞°€?*/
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
    // 姝屾洸宸茶鍚屾鍒犻櫎锛氬叧闂瓕鏇蹭俊鎭潰鏉匡紝閬垮厤缁х画灞曠ず宸插垹闄ゅ璞°€?
    if (this.activeSheet === SheetKind.SONG_INFO) {
      this.sheetParent = SheetKind.NONE;
      this.activeSheet = SheetKind.NONE;
    }
  }

  private onSelectionChanged(): void {
    this.syncVisibleItemStates();
  }

  /** 鍒楄〃椤靛彲瑙佹€у彉鍖栵細鎾斁椤?璁剧疆椤靛仠鐣欐椂鏆傜紦缁熻鎺掑簭涓庡垪琛ㄩ噸寤恒€?*/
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
    // 鏍瑰垎绫讳笉鎸夋潵婧愯繃婊わ紝閬垮厤鏂囦欢澶?姝屾墜/涓撹緫鍥犵瓫閫夋暣浣撴秷澶便€?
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
    // 姝屾洸椤靛彧鏈夋寜姝屽悕鎺掑簭鏃舵墠浼氭寜棣栧瓧姣嶅垎缁勩€?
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

  /** 浜岀骇椤甸瀛楁瘝锛氫粎鍦ㄨ鎯呴〉鏄惧紡鎸夋瓕鍚嶆帓搴忔椂鏄剧ず锛岄伩鍏嶅悓瀛楁瘝姝屾洸涓嶈繛缁€?*/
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

  /** 浜岀骇椤电偣鍑诲瓧姣嶏細浣跨敤棣栧瓧姣嶄笅鏍囩紦瀛橈紝閬垮厤姣忔鎷栧姩閮芥壂鎻忓叏鍒楄〃銆?*/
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
    // 鏈熬杩樻湁涓€涓€屾柊寤烘瓕鍗曘€嶇璐达紱鎭㈠浣嶇疆鏃朵笉鑳戒繚瀛樿秺鐣岀储寮曘€?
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
    // 缃《鏀惰棌鏃犲瓧姣嶅綊灞烇紝淇濇寔褰撳墠楂樹寒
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

  /** 瀹為檯鎵ц绱㈠紩瀹氫綅锛涗笉淇敼楂樹寒锛岀敱鏉炬墜/闈炶Е鎽歌矾寰勭粺涓€鎻愪氦銆?*/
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

  /** 姝屽崟椤垫寜鍚嶇О棣栧瓧姣嶈烦杞紱缃《鐨勩€屾垜鐨勬敹钘忋€嶄笉鍙備笌瀛楁瘝瀹氫綅銆?*/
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

  /** 姝屾墜/涓撹緫/鏂囦欢澶规牴椤碉細姣忕粍涓€琛岋紝鐐瑰嚮杩涘叆浜岀骇姝屾洸椤点€?*/
  private isGroupListMode(mode: number = this.viewMode): boolean {
    return mode === LibraryView.ARTISTS || mode === LibraryView.ALBUMS ||
      mode === LibraryView.FOLDERS;
  }

  /** 姝屾墜/涓撹緫/鏂囦欢澶逛簩绾ч〉鏄惁鎵撳紑銆?*/
  private isGroupDetail(mode: number = this.viewMode): boolean {
    return this.isGroupListMode(mode) && this.selectedGroupKeys[mode].length > 0;
  }

  /** 姝屾墜/涓撹緫/鏂囦欢澶?姝屽崟鍏辩敤鍚屼竴濂椾簩绾ч〉銆?*/
  private isDetailView(mode: number = this.viewMode): boolean {
    return this.isPlaylistDetail() || this.isGroupDetail(mode);
  }

  private setActiveLetter(mode: number, letter: string): void {
    const next: string[] = this.pageActiveLetters.slice();
    next[mode] = letter;
    this.pageActiveLetters = next;
  }

  /** 鎵撳紑鍒嗙粍浜岀骇椤碉紱涓庢瓕鍗曡鎯呬繚鎸佸悓涓€濂楃姸鎬併€?*/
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

  /** 浜岀骇椤佃繑鍥烇細姝屽崟璇︽儏涓庡垎缁勮鎯呰蛋鍚屼竴鍏ュ彛銆?*/
  private closeDetailView(): void {
    if (this.isPlaylistDetail()) {
      this.closePlaylist();
    } else {
      this.closeGroupDetail();
    }
  }

  /** 褰撳墠浜岀骇椤靛搴旂殑鍒嗙粍锛涙牴鍒楄〃杩斿洖 undefined銆?*/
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

  /** 骞抽摵鍒楄〃鎸夋潯鐩粴鍔ㄣ€?*/
  private scrollToFlatIndex(mode: number, itemIndex: number, smooth: boolean = true): void {
    if (itemIndex < 0) {
      return;
    }
    try {
      this.pageScrollers[mode].scrollToIndex(itemIndex, smooth, ScrollAlign.START);
    } catch (err) {
    }
  }

  /** 鏍瑰垪琛ㄦ寜鍒嗙粍琛屾粴鍔細姣忕粍鍥哄畾鍗犱竴涓垪琛ㄩ」銆?*/
  private scrollToGroup(mode: number, groups: SongGroup[], index: number, smooth: boolean = true): void {
    if (index < 0 || index >= groups.length) {
      return;
    }
    this.scrollToFlatIndex(mode, index, smooth);
  }

  /** 瀹氫綅鍒板綋鍓嶆挱鏀炬瓕鏇诧細鏍瑰垎缁勯〉鎵撳紑瀵瑰簲浜岀骇椤碉紝浜岀骇椤靛唴鐩存帴灞呬腑姝屾洸銆?*/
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

  /** 姝屽崟椤靛畾浣嶏細鍒囧埌鍖呭惈褰撳墠姝屾洸鐨勬瓕鍗曞苟灞呬腑锛涗笉鍦ㄤ换浣曟瓕鍗曞唴鏃朵笉鍔ㄤ綔銆?*/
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

  /** 鎵撳紑浜岀骇椤垫椂璁╄鎯呭垪琛ㄤ粠椤堕儴寮€濮嬶紝涓嶇户鎵夸笂涓€娆¤鎯呯殑婊氬姩浣嶇疆銆?*/
  private resetDetailScroll(mode: number): void {
    try {
      this.detailScrollers[mode].scrollToIndex(0, false);
    } catch (err) {
    }
  }

  /** 姝屾洸椤点€佹瓕鍗曢〉涓庢瓕鎵?涓撹緫/鏂囦欢澶癸紙鏍归〉涓庝簩绾ч〉锛夋彁渚涘畾浣嶆寜閽€?*/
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
   * 瀹氫綅鎸夐挳鎸傚湪鏍?Stack 鏈€涓婂眰锛屽缁堟偓娴湪姝屾洸鍒楄〃涔嬩笂锛岄伩鍏嶈鍒楄〃鍐呭鍘嬩綇銆?
   * 鏄惁灞炰簬鍒楄〃椤电敱 dockReveal 鍐冲畾锛堜笉閫忔槑搴﹁窡闅忕炕椤碉級锛岃繖閲屽彧鍒ゆ柇鍐呭鏉′欢锛?
   * 淇濊瘉鎸夐挳鍦ㄦ粦鍔ㄨ繃绋嬩腑甯搁┗锛屼笉閲嶆柊鎸傝浇銆?
   */
  private groupKeyOf(group: SongGroup, mode: number = this.viewMode): string {
    const first: string = group.songs.length > 0 ? group.songs[0].id : '';
    const last: string = group.songs.length > 0 ? group.songs[group.songs.length - 1].id : '';
    return `${mode}-${group.key}-${group.songs.length}-${first}-${last}-${this.vm.sortMode}-${this.vm.sortAscending}-${this.languageVersion}`;
  }

  // ---------------- 姝屽崟 ----------------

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

  /** 鎴戠殑鏀惰棌鍥哄畾绗竴锛屽叾浣欐寜鍚嶇О鎷奸煶鍗囧簭锛涗粎鏀瑰彉鏄剧ず椤哄簭锛屼笉褰卞搷鎸佷箙鍖栥€?*/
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

  /** 姝屽崟琛屾暟閲忎笌灏侀潰锛氭寜姝屽崟/鏇插簱/灞忚斀/灏侀潰鐗堟湰鎵归噺閲嶇畻锛岄伩鍏嶉€愯鎵弿銆?*/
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

  private pageSubtitle(): string {
    // 读取版本镜像建立 UI 依赖：云同步/导入/歌单/屏蔽变化后数量文案同步刷新。
    if (this.libraryVersionMirror < 0 || this.playlistVersionMirror < 0 || this.blockedVersion < 0) {
      return '';
    }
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
      return `${I18n.plural('folder_count', this.buildGroups(LibraryView.FOLDERS).length)} 共 ` +
        `${I18n.plural('song_count', this.vm.visibleSongs().length)}`;
    }
    if (this.viewMode === LibraryView.ARTISTS) {
      return `${I18n.plural('artist_count', this.buildGroups(LibraryView.ARTISTS).length)} 共 ` +
        `${I18n.plural('song_count', this.vm.visibleSongs().length)}`;
    }
    if (this.viewMode === LibraryView.ALBUMS) {
      return `${I18n.plural('album_count', this.buildGroups(LibraryView.ALBUMS).length)} 共 ` +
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
    this.picker.closeSongPicker();
    this.picker.pickerSearch = '';
  }

  /** 銆屾垜鐨勬敹钘忋€嶆槸鍥哄畾姝屽崟锛屼笉鎻愪緵閲嶅懡鍚嶃€?*/
  /** 鍙栨秷鏂板缓/閲嶅懡鍚嶏細鑻ヤ粠銆屾坊鍔犲埌姝屽崟銆嶈繘鍏ワ紝鍒欏洖鍒伴€夋嫨闈㈡澘骞朵繚鐣欏嬀閫夈€?*/
  /** 淇濆瓨鏁翠釜褰撳墠鎾斁闃熷垪鍒版瓕鍗曘€?*/
  /** 绠＄悊妯″紡锛氭妸閫変腑姝屾洸浠庡綋鍓嶆瓕鍗曠Щ鍑猴紝涓嶅垹闄ゆ湰鍦版枃浠躲€?*/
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

  /** 璇ユ瓕鏇叉槸鍚﹀凡鍦ㄥ綋鍓嶆瓕鍗曚腑銆?*/
  /** 宸插湪姝屽崟閲岀殑姝屾洸鐐归€夊悗杩涘叆銆屽緟绉诲嚭銆嶏紝鍐嶆鐐瑰嚮鎾ら攢銆?*/
  /** 閫夋瓕闈㈡澘鍓爣棰橈細鍙彁绀烘湰娆″緟绉诲嚭鐨勬瓕鏇诧紝寰呮坊鍔犳暟閲忎笉鍐嶅睍绀恒€?*/
  // ---------------- 閫夋瓕闈㈡澘 ----------------

  /** 閫夋瓕闈㈡澘鏁版嵁鐗堟湰锛氬垎缁?杩囨护鐢遍潰鏉垮唴閮ㄥ畬鎴愶紝杩欓噷鍙紶杞婚噺鐗堟湰鍙枫€?*/
  // ---------------- 椤甸潰鍒囨崲 ----------------

  /** 鏌愪竴椤靛鎾斁鎺т欢灞傜殑鐩爣涓嶉€忔槑搴︼細鍒楄〃椤典负 0锛屾挱鏀鹃〉/姝岃瘝椤典负 1銆?*/
  private dockTarget(page: number): number {
    return page > 0 ? 1 : 0;
  }

  /** 鎾斁鎺т欢灞傜殑灏哄/浣嶇疆锛氱珫灞忕粺涓€璐村簳锛屾í灞忓垎鏍忔椂鏀圭敤宓屽叆妯″紡銆?*/
  private dockHeightVp(): number {
    return playerDockHeightVp(this.layoutHeightVp(), this.isCompactScreen);
  }

  private dockHeightSpec(): Length {
    return this.dockHeightVp();
  }

  /** 鎾斁椤靛拰姝岃瘝椤靛叡鐢ㄧ殑娓愰殣楂樺害锛岀敱姝岃瘝椤甸《閮ㄦ瓕鏇蹭俊鎭喅瀹氥€?*/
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

  /** 澶栧睆鐭睆姝岃瘝椤甸殣钘忓ご閮細鍋滅ǔ鍚庝笉鍐嶇粯鍒跺乏涓婅灏忓皝闈紝閬垮厤鎮诞娈嬪奖銆?*/
  private coverHiddenOnCompactLyrics(): boolean {
    return this.isCompactScreen && this.pageIndex === 2 && !this.morphActive &&
      this.openProgress < 0 && this.returnProgress < 0;
  }

  private dockPosition(): Position {
    return { x: 0, y: '100%' };
  }

  /** 鐭灞忥細闄愬埗搴曢儴闈㈡澘楂樺害锛岄伩鍏嶈秴鍑哄睆骞曘€?*/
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
    // 鎸夊渾瑙掍笌灏哄鐨勬瘮渚嬫彃鍊硷紝璁╁渾瑙掔煩褰㈠湪鏀剁缉/鏀惧ぇ杩囩▼涓€愭鍙樻垚鍦嗗舰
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

  /** 杩蜂綘鎾斁鍣ㄥ皝闈㈠浘鐗囨湁 1.08 鐨勫唴瀹规斁澶э紝椋炶鏃跺悓姝ユ彃鍊硷紝淇濊瘉钀界偣涓庤糠浣犲皝闈竴鑷淬€?*/
  private morphContentScale(): number {
    if (this.openProgress >= 0) {
      return 1.08 + (1 - 1.08) * this.openProgress;
    }
    if (this.returnProgress >= 0) {
      return 1 + (1.08 - 1) * this.returnProgress;
    }
    return 1;
  }

  /** 鎾斁椤靛皝闈㈠昂瀵革紙vp锛夛紝涓?PlayerView 鐨勮绠椾繚鎸佷竴鑷淬€?*/
  private playerCoverDimension(): number {
    return coverDimensionVp(this.layoutWidthVp(), this.layoutHeightVp(), this.sideBySide());
  }

  /** 鍚姩浠庤糠浣犳挱鏀惧櫒灞曞紑鍒版挱鏀鹃〉鐨勫叡浜皝闈㈠姩鐢汇€?*/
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

  /** 鍏煎鏃ф暟鎹細鍘婚噸銆佸拷鐣ヨ秺鐣屽€硷紝骞惰ˉ榻愮己澶卞垎绫汇€?*/
  private normalizeTabOrder(values: number[]): number[] {
    return normalizeTabOrder(values, VIEW_TABS.length, DEFAULT_TAB_ORDER);
  }

  private loadTabOrder(): number[] {
    return loadTabOrder(CacheService.getInstance());
  }

  private saveTabOrder(): void {
    saveTabOrder(CacheService.getInstance(), this.tabOrder);
  }

  /** 鏍囩鎷栧姩缁撴潫鍚庢彁浜ら『搴忥紝骞朵繚鎸佸綋鍓嶅垎绫婚〉涓嶅彉銆?*/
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
    // ForEach 閲嶆帓鍚?Tabs 鍙兘鐭殏鎸夋棫浣嶇疆娓叉煋锛屼笅涓€甯ф妸褰撳墠鍒嗙被椤垫媺鍥炴纭綅缃€?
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

  /** 鐐瑰嚮椤堕儴鍒嗙被鏍囩锛氬厛鍚屾楂樹寒锛屽啀椹卞姩 Tabs 鍒囨崲銆?*/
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

  /** Tabs 寮€濮嬪垏鎹紙鍚窡鎵嬫粦鍔ㄧ粨鏉燂級鏃跺悓姝ラ《鏍忛珮浜笌椤甸潰鐘舵€併€?*/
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
    // Tabs 鐨?index 鍙傛暟浼氬湪 Tabs 鍥犲叾浠栫姸鎬侊紙濡傛墦寮€搴曢儴闈㈡澘锛夐噸娓叉煋鏃堕噸鏂板簲鐢紱
    // 鎸佺画鍚屾褰撳墠浣嶇疆锛岄伩鍏嶈閲嶇疆鍥為涓垎绫汇€?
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
    // 鍒囨爣绛炬湡闂存殏鍋滃悗鍙板皝闈㈡仮澶嶏紝閬垮厤涓庡垪琛ㄩ噸寤?灏侀潰瑙ｇ爜鎶富绾跨▼銆?
    this.vm.covers.setCoverRestorePaused(true);
    setTimeout(() => {
      this.vm.covers.setCoverRestorePaused(false);
    }, TAB_SWITCH_COVER_PAUSE_MS);
    if (!this.selection.manageMode && !this.picker.showSongPicker) {
      try {
        // AUTO锛氭爣绛惧凡瀹屾暣鍙鏃朵笉婊氬姩锛岃灞忓箷杈圭紭瑁佸垏鏃跺彧绉诲姩鍒板垰濂藉畬鏁存樉绀恒€?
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
      // 浠庨煶涔愬簱鐐规瓕鏃堕€€鍑烘瓕鍗曢槦鍒楋紝鎸夐煶涔愬簱椤哄簭缁х画
      this.vm.clearPlayQueue();
      this.vm.playIndex(index);
    }
  }

  /** 姝屽崟璇︽儏鐐规瓕锛氫繚鐣欐瓕鍗曢槦鍒楋紝浠庣偣鍑荤殑姝屾洸寮€濮嬬户缁€?*/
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

  /** 浜岀骇椤电偣姝岋細姝屽崟鎸夋瓕鍗曢槦鍒楁挱鏀撅紝姝屾墜/涓撹緫/鏂囦欢澶规寜褰撳墠鍒嗙粍闃熷垪鎾斁銆?*/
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

  /** 鍏ㄩ儴鎾斁褰撳墠浜岀骇椤垫瓕鏇诧細闃熷垪鎸夊綋鍓嶅垪琛ㄩ『搴忋€?*/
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
   * 涓嬫媺鍒锋柊锛氬彧琛ラ綈缂哄け灏侀潰锛涙瓕璇嶄粎鍦ㄦ挱鏀炬椂鍔犺浇銆?
   * 鍒锋柊鍔ㄧ敾绔嬪埢缁撴潫锛屼笉寮规彁绀恒€?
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
      // 涓婚鍒囨崲鏃跺垏鎹㈠垎鏀紝寮哄埗鏁存５鏍戞寜鏂颁护鐗岄噸寤猴紙闈欐€侀鑹叉棤娉曚緷璧栧搷搴斿紡鍒锋柊锛?
      if (this.darkMode) {
        this.RootContent()
      } else {
        this.RootContent()
      }
      // Debug 鏋勫缓鎵嶆覆鏌撶殑鍙充笂瑙掓枩鍚戞爣璇?
      DebugBadge()
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  RootContent() {
    Stack() {
      Background({ vm: this.vm, songId: this.backgroundSongId(), coverVersion: this.coverVersionForUi() })

      // 鏍瑰眰鍘熺偣鏍囪锛氬皝闈㈠疄娴嬪潗鏍囨槸绐楀彛鍧愭爣锛岄渶瑕佹崲绠楁垚鏍瑰眰鍧愭爣鍚庡啀瀹氫綅鍏变韩灏侀潰
      Column()
        .width(1)
        .height(1)
        .position({ x: 0, y: 0 })
        .hitTestBehavior(HitTestMode.None)
        .onAreaChange((oldValue: Area, newValue: Area) => {
          this.rootOriginX = Number(newValue.globalPosition.x);
          this.rootOriginY = Number(newValue.globalPosition.y);
        })

      // 鍒楄〃椤靛父椹伙紝閬垮厤杩涘叆鎾斁椤靛悗琚攢姣佸鑷存粴鍔ㄤ綅缃涪澶?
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
      // 瀹藉睆/妯睆榛樿浼氶€€鍖栦负鍙偣鍑诲簳灞傜殑璺熸墜寮圭獥锛岃繖閲屽浐瀹氫负搴曢儴寮圭獥骞剁鐢ㄥ灞備氦浜掞紝
      // 淇濊瘉寮瑰眰鎵撳紑鏃舵棤娉曠偣鍒板簳灞傛寜閽紝涓庢墜鏈鸿涓轰竴鑷淬€?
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
        // 浠庛€屾坊鍔犲埌姝屽崟銆嶈繘鍏ユ柊寤洪潰鏉匡細鍏抽棴鏃跺厛鍥炲埌閫夋嫨闈㈡澘銆?
        if (this.activeSheet === SheetKind.CREATE && this.picker.createParent !== SheetKind.NONE) {
          this.picker.cancelCreateSheet();
          return;
        }
        // 杩斿洖鎵嬪娍锛氭瓕璇嶄簩绾ц彍鍗曞洖鍒版瓕鏇叉搷浣滈潰鏉匡紱姝屽崟閫夋嫨/姝屾洸淇℃伅鍥炲埌涓婁竴绾ц彍鍗?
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
      // 娉ㄥ唽 onWillDismiss 鍚庯紝涓嬫媺鍏抽棴榛樿浼氬厛鍥炲脊鍒板畬鍏ㄥ睍寮€鐨勯珮搴﹀啀涓嬫粦娑堝け锛?
      // 杩欓噷娉ㄥ唽鍥炶皟浣嗕笉璋冪敤 springBack()锛屽彇娑堝叧闂墠鐨勫洖寮癸紝瀹炵幇鏉炬墜鍗充笅婊戝叧闂€?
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
      this.activeSheet === SheetKind.SONG_INFO || this.activeSheet === SheetKind.SORT) {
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
      Column() {
        this.LibraryHeaderBlock()
        this.LibraryBody()
      }
      .width('100%')
      .height('100%')
      .padding({ top: this.safeTop })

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
    // 璁剧疆椤垫槸瑕嗙洊鍦ㄦ暣涓簲鐢ㄤ箣涓婄殑姣涚幓鐠冮〉闈紝鍒楄〃鍐呭闇€瑕侀殣钘忥紝閬垮厤鏂囧瓧閫忓嚭锛?
    // 杩涘叆鎾斁椤垫椂淇濈暀鍒楄〃鑷韩鐘舵€侊紙鍚粴鍔ㄤ綅缃級锛屼粎闅愯棌涓嶉攢姣?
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

  /** 杩蜂綘鎾斁鍣ㄥ澹冲搴︼細绐楀彛瀹藉噺鍘讳袱渚ч〉杈硅窛锛屾渶澶?600vp銆?*/
  private miniPlayerShellWidth(): number {
    const base: number = this.layoutWidthVp();
    return Math.max(0, Math.min(base - Theme.PAGE_PADDING * 2, MINI_PLAYER_MAX_WIDTH));
  }

  /** 杩蜂綘鎾斁鍣ㄥ澹虫按骞充綅缃細鍦ㄦ牴甯冨眬鍐呭眳涓€?*/
  private miniPlayerShellX(): number {
    const base: number = this.layoutWidthVp();
    return Math.max(0, (base - this.miniPlayerShellWidth()) / 2);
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
    // 绠＄悊銆佹悳绱㈠拰闈㈡澘鎵撳紑鏃剁姝㈣窡鎵嬪垏鎹紝閬垮厤璇Е涓㈢姸鎬侊紱姝屽崟璇︽儏椤靛厑璁稿乏鍙虫粦鍔ㄥ垏鎹㈠垎绫?
    .scrollable(!this.selection.manageMode && !this.picker.showSongPicker &&
      !this.isSearching() && this.activeSheet === SheetKind.NONE)
    .onChange((index: number) => {
      this.onLibraryTabChange(index);
    })
    .onAnimationStart((index: number, targetIndex: number) => {
      // 椤舵爮鑳跺泭鍦ㄩ〉闈㈠垏鎹㈠姩鐢诲紑濮嬫椂鍚屾楂樹寒锛岄伩鍏嶇瓑鍒囨崲缁撴潫鎵嶅彉鑹?
      this.onLibraryTabChange(targetIndex);
    })
    .layoutWeight(1)
    .width('100%')
  }

  @Builder
  LibraryPage(mode: number) {
    Column() {
      if (!this.selection.manageMode && mode === LibraryView.SONGS) {
        PlayAllHeader({
          count: this.filteredSongs(mode).length,
          showSort: true,
          showSource: this.cloudSourceFilterAvailableMirror,
          sourceFilter: this.sourceFilter,
          onSource: () => {
            this.cycleSourceFilter();
          },
          onPlayAll: () => {
            const songs: Song[] = this.songsSource.totalCount() > 0
              ? this.songsSource.toArray()
              : this.gridSongs();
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
        if (mode === LibraryView.PLAYLISTS && this.picker.showSongPicker) {
          PlaylistSongEditor({
            vm: this.vm,
            picker: this.picker,
            refreshing: this.listRefreshing,
            dataVersion: this.picker.pickerDataVersion(),
            summary: this.picker.pickerSummary(),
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
              topPadding: 48,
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
      hintText: this.pageSubtitle(),
      listRowsLayout: this.listRowsLayout,
      paddingTop: this.selection.manageMode && !this.listRowsLayout ? Theme.PAGE_PADDING : 0,
      paddingRight: this.gridMetrics.rightPadding(LibraryView.SONGS),
      columnsTemplate: this.gridMetrics.templateFor(this.listRowsLayout
        ? this.gridMetrics.collectionColumns() : this.gridMetrics.gridColumns()),
      rowsGap: this.listRowsLayout ? 0 : GRID_ROW_GAP,
      contentEndOffset: this.selection.manageMode ? Theme.LIST_END_MANAGE : (this.hasCurrent() ? Theme.LIST_END_MINI : 0),
      layoutVersion: this.listRowsLayout ? 1 : 0,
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
      hintText: this.pageSubtitle(),
      listRowsLayout: this.listRowsLayout,
      paddingTop: this.listRowsLayout ? 0 : Theme.PAGE_PADDING,
      paddingRight: this.listRowsLayout
        ? (this.gridMetrics.collectionColumns() > 1 && this.indexLetters(mode).length > 0 ?
          INDEX_BAR_RESERVED_WIDTH : Theme.PAGE_PADDING)
        : this.gridMetrics.rightPadding(mode),
      columnsTemplate: this.gridMetrics.templateFor(this.listRowsLayout
        ? this.gridMetrics.collectionColumns() : this.gridMetrics.collectionColumnsCount(mode)),
      rowsGap: this.listRowsLayout ? 0 : GRID_ROW_GAP,
      contentEndOffset: this.selection.manageMode ? Theme.LIST_END_MANAGE : (this.hasCurrent() ? Theme.LIST_END_MINI : 0),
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
      picker: this.picker,
      playlistsSource: this.playlistsSource,
      pageScroller: this.pageScrollers[LibraryView.PLAYLISTS],
      restoreIndex: this.rootVisibleFirst[LibraryView.PLAYLISTS],
      hintText: this.pageSubtitle(),
      listRowsLayout: this.listRowsLayout,
      paddingRight: this.listRowsLayout
        ? (this.gridMetrics.collectionColumns() > 1 && this.indexLetters(LibraryView.PLAYLISTS).length > 0 ?
          INDEX_BAR_RESERVED_WIDTH : Theme.PAGE_PADDING)
        : this.gridMetrics.rightPadding(LibraryView.PLAYLISTS),
      columnsTemplate: this.gridMetrics.templateFor(this.listRowsLayout
        ? this.gridMetrics.collectionColumns() : this.gridMetrics.collectionColumnsCount(LibraryView.PLAYLISTS)),
      rowsGap: this.listRowsLayout ? 0 : GRID_ROW_GAP,
      contentEndOffset: this.selection.manageMode ? Theme.LIST_END_MANAGE : (this.hasCurrent() ? Theme.LIST_END_MINI : 0),
      coverSize: this.gridMetrics.collectionCardWidth(LibraryView.PLAYLISTS),
      refreshing: this.listRefreshing,
      layoutEpoch: this.layoutEpoch,
      compactScreen: this.isCompactScreen,
      playlistsEmpty: this.playlistsEmptyForUi(),
      visibleEmpty: this.visiblePlaylistsEmptyForUi(),
      dataVersion: this.playlistsViewDataVersion(),
      languageVersion: this.languageVersion,
      searching: this.isSearching(),
      letters: this.indexLetters(LibraryView.PLAYLISTS),
      selectedLetter: this.pageActiveLetters[LibraryView.PLAYLISTS],
      getSummary: (playlist: Playlist): NightSeaPlaylistSummary => this.playlistSummary(playlist),
      onNewPlaylist: () => {
        this.picker.openCreateSheet(false);
      },
      onClearSearch: () => {
        this.clearSearchText();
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
      hintText: this.pageSubtitle(),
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

  /** 鎺掑簭闈㈡澘褰撳墠鐢熸晥鐨勬柟寮忥細浜岀骇椤典紭鍏堜娇鐢ㄥ眬閮ㄦ帓搴忥紝鏈缃椂娌跨敤鏇插簱銆?*/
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

  /** 浜岀骇椤佃缃眬閮ㄦ帓搴忥細鍙奖鍝嶅綋鍓嶇洰褰曪紝涓嶆敼鍙樻洸搴撻『搴忋€?*/
  private setDetailSort(mode: SongSortMode, ascending: boolean): void {
    const index: number = this.viewMode;
    const nextModes: number[] = this.detailSortModes.slice();
    nextModes[index] = mode;
    this.detailSortModes = nextModes;
    const nextAscending: boolean[] = this.detailSortAscending.slice();
    nextAscending[index] = ascending;
    this.detailSortAscending = nextAscending;
    // 涓や釜鏁扮粍閮芥洿鏂板畬鍐嶅埛鏂帮紝閬垮厤渚濊禆 watch 鐨勪腑闂寸姸鎬併€?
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
    this.getUIContext().getFocusController().clearFocus();
    this.selection.enter();
    this.showSearchBar = false;
    this.clearSearchText();
  }

  /** 闀挎寜姝屾洸杩涘叆绠＄悊妯″紡锛屽苟閫変腑璇ユ瓕鏇层€?*/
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

  /** 绠＄悊妯″紡锛氭妸閫変腑姝屾洸鍔犲叆銆屾垜鐨勬敹钘忋€嶃€?*/
  private exitManage(): void {
    this.selection.exit();
  }

  /** 鍒嗙粍琚垹绌哄悗鑷姩閫€鍥炴牴鍒楄〃锛岄伩鍏嶅仠鐣欏湪绌轰簩绾ч〉銆?*/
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


