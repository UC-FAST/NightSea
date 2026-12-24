import { AppUiState, appUiState } from '../viewmodel/AppUiState';
import { common } from '@kit.AbilityKit';
import { KeyboardAvoidMode, UIContext } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { noteFailure } from '../common/BackgroundFailure';
import { LIST_LAYOUT_SETTLE_MS } from '../common/UiTiming';
import { TAB_ANIMATION_DURATION_MS } from '../common/TabTiming';
import { Theme } from '../common/Theme';
import { Immersive } from '../common/Immersive';
import { Song, SongSortMode } from '../model/Song';
import { CoverFrame } from '../model/CoverFrame';
import {
  PLAYER_DISMISS_SWIPE_START_DISTANCE_VP, resolvePlayerDismissSwipe
} from '../common/PlayerDismissRules';
import { CoverSwipeTarget } from '../model/CoverSwipeTarget';
import { PlayerViewModel } from '../viewmodel/PlayerViewModel';
import { coverSlideState } from '../viewmodel/CoverSlideState';
import { gripState } from '../viewmodel/GripState';
import { LibraryStorageService } from '../service/LibraryStorageService';
import { PLAYER_COMPACT_HEIGHT_VP, coverDimensionVp } from '../common/DisplaySize';
import { LAYOUT_EPSILON } from '../common/LayoutConstants';
import { Background } from '../components/Background';
import {
  PlayerDock, PLAYER_DOCK_TOP_PADDING, PLAYER_SPEED_ENTRY_HEIGHT, playerDockBodyHeightVp, playerDockHeightVp
} from '../components/PlayerDock';
import { PlaybackSpeedEntryBar } from '../components/PlaybackSpeedEntryBar';
import { PlayerTopBar } from '../components/PlayerTopBar';
import { EDGE_FADE_TOP_BASE, EDGE_FADE_INFO_TAIL } from '../components/PageEdgeFade';
import { I18n } from '../common/I18n';
import { DebugBadge } from '../components/DebugBadge';
import { LibraryView, SheetKind } from '../common/library/LibraryTypes';
import { PageTransitionController } from './index/PageTransitionController';
import { IndexWindowController, IndexWindowHost } from './index/IndexWindowController';
import { IndexAssembly, IndexPageOps, IndexStateRefs } from './index/IndexAssembly';
import { isDetailViewIn, isNasTabPageActive } from './index/IndexViewQueries';
import { LibraryLocateButton } from '../components/library/LibraryLocateButton';
import { MiniPlayer } from '../components/library/MiniPlayer';
import { PlayerStageView } from './index/components/PlayerStageView';
import { CoverMorphOverlay } from './index/components/CoverMorphOverlay';
import { MorphState } from './index/MorphState';
import { heroCoverRadius, heroLerp } from './index/CoverMorphGeometry';
import { LibraryPageView } from './index/components/LibraryPageView';
import { SettingsPage } from './SettingsPage';
import { SettingsPanelController } from './settings/SettingsPanelController';
import { NasLoginPrompt } from './index/sheets/nas/NasLoginPrompt';
import { LibrarySelection } from '../viewmodel/LibrarySelection';
import { PlaylistPickerController } from '../viewmodel/controllers/PlaylistPickerController';
import { SheetHostView } from './index/sheets/SheetHostView';
import { SheetSession } from './index/sheets/SheetSession';
import { LibraryViewState } from '../viewmodel/LibraryViewState';
import {
  DOCK_REVEAL_LIFT,
  LIST_BOTTOM_PADDING, LIST_ROWS_LAYOUT_KEY,
  MINI_PLAYER_LIFT, MINI_PLAYER_MAX_WIDTH
} from '../common/library/LibraryConstants';

/** NAS 登录框遮罩与卡片淡入淡出时长。 */
const NAS_LOGIN_FADE_MS: number = 220;

/**
 * 曲库主页面：只保留 @Local 状态绑定、生命周期/@Monitor 与 build。
 * 搜索排序、滚动定位、Tabs、管理态、弹层路由与浏览流程由 `index/IndexAssembly` 装配的控制器承担。
 */
@Entry
@ComponentV2
struct Index {
  @Local private vm: PlayerViewModel = PlayerViewModel.getInstance();
  @Local private appState: AppUiState = appUiState;
  @Local private pageIndex: number = 0;
  /** Swiper 拖动/回落过程中歌词页已露出：提前激活歌词页直接居中，滑入时不再看到旧位置。 */
  @Local private lyricsRevealed: boolean = false;
  @Local private pageVisible: boolean = false;
  /** 播放页/歌词页滑动进度与共享封面接管状态；高频写入只驱动共享封面层与 Dock。 */
  private readonly morphState: MorphState = new MorphState();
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
  private pageNav: PageTransitionController = new PageTransitionController();
  /** 布局切换过程中忽略重排产生的临时索引，保留切换前的顶部位置。*/
  @Local private layoutSwitching: boolean = false;
  private layoutSwitchTimer: number = -1;
  @Local private selection: LibrarySelection =
    new LibrarySelection(() => this.assembly.syncVisibleItemStates());
  /** 底部弹层统一会话：active / parent / 操作歌曲 / 歌曲信息。 */
  @Local private sheet: SheetSession = new SheetSession();

  /** 曲库浏览器视图状态：搜索/排序/Tab/详情选择统一收敛。 */
  @Local private state: LibraryViewState = new LibraryViewState();
  /** 设置半模态内部二级面板状态。 */
  private settingsController: SettingsPanelController = new SettingsPanelController();
  /** 数据源、presenter、流程控制器与子组件 Host 的装配。 */
  private readonly assembly: IndexAssembly = new IndexAssembly(
    new IndexStateRefs(this.vm, this.appState, this.state, this.selection, this.sheet, this.settingsController),
    this.buildPageOps());
  @Local private picker: PlaylistPickerController = this.assembly.picker;
  /** 接续成功后请求打开播放页：已处理的序号，用于去重多次接续请求。*/
  private handledPlayerOpenRequestId: number = 0;
  /** 当前 Tabs 位置：作为 index 参数传给 Tabs，切换标签后保持当前分类。*/
  @Local private initialTabsIndex: number = 0;
  /** 标签重排导致当前页位置变化时临时关闭翻页动画。*/
  @Local private tabAnimationDuration: number = TAB_ANIMATION_DURATION_MS;
  @Local private keyboardHeight: number = 0;
  private readonly windowHost: IndexWindowHost = this.buildWindowHost();
  private readonly windowController: IndexWindowController = new IndexWindowController(this.windowHost);
  @Local private safeTop: number = 44;
  /** 底部系统手势/导航条高度，供底部面板抬高按钮避免贴边。*/
  @Local private safeBottom: number = 0;
  /** 播放控件层不透明度：0=列表页隐藏，1=播放页/歌词页显示，滑动过程中跟随手指插值。*/
  @Local private dockReveal: number = 0;
  /** 定位失败信号版本：递增后驱动悬浮定位按钮短暂显示失败图标。 */
  @Local private locateFailureVersion: number = 0;
  /** 宽屏（平板/横屏）：列表页左右分栏，播放页/歌词页让出右侧播放控件区。*/
  @Local private isWide: boolean = false;
  /** 当前是否为横屏；横屏宽屏时播放页改为单页左右分栏。*/
  @Local private isLandscape: boolean = false;
  /** 外屏/小窗口短屏（窗口高度 < 520vp）：播放页、弹窗与空态使用紧凑布局。*/
  @Local private isCompactScreen: boolean = false;
  /** 当前窗口高度（vp），供短屏弹窗高度计算。*/
  @Local private windowHeightVp: number = 0;

  /** 装配层访问页面组件的唯一入口：UIContext、窗口 @Local 读数与只能由组件写入的 @Local。 */
  private buildPageOps(): IndexPageOps {
    const ops: IndexPageOps = {
      getUIContext: (): UIContext => this.getUIContext(),
      isWide: (): boolean => this.isWide,
      isLandscape: (): boolean => this.isLandscape,
      isCompactScreen: (): boolean => this.isCompactScreen,
      isCompactWide: (): boolean => this.compactWide(),
      getSafeTop: (): number => this.safeTop,
      getSafeBottom: (): number => this.safeBottom,
      layoutWidthVp: (): number => this.layoutWidthVp(),
      layoutHeightVp: (): number => this.layoutHeightVp(),
      resetKeyboard: (): void => {
        this.keyboardHeight = 0;
        this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.OFFSET);
      },
      setInitialTabsIndex: (index: number): void => {
        this.initialTabsIndex = index;
      },
      setTabAnimationDuration: (duration: number): void => {
        this.tabAnimationDuration = duration;
      },
      bumpLocateFailure: (): void => {
        this.locateFailureVersion++;
      },
      exitApplication: (): void => {
        this.exitApplication();
      }
    };
    return ops;
  }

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

  aboutToAppear(): void {
    this.assembly.bindHosts();
    this.pageNav.bind({
      getPageIndex: (): number => this.pageIndex,
      setPageIndex: (value: number): void => {
        this.pageIndex = value;
        this.lyricsRevealed = false;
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
        this.setMorphActive(value);
      },
      setMiniCoverHidden: (value: boolean): void => {
        this.miniCoverHidden = value;
      },
      setCoverMorph: (value: number): void => {
        this.setMorphCover(value);
      },
      setOpenProgress: (value: number): void => {
        this.openProgress = value;
      },
      playerCoverSize: (): number => this.playerCoverFrame.size,
      miniCoverSize: (): number => this.miniCoverFrame.size,
      isSideBySide: (): boolean => this.sideBySide(),
      isCoverTransitionActive: (): boolean => this.openProgress >= 0 || this.returnProgress >= 0 ||
        this.morphState.morphActive || this.clickMorphTarget >= 0,
      startOpenHero: (): void => {
        this.startOpenHero();
      },
      changeSwiperIndex: (index: number, animated: boolean): void => {
        this.swiperController.changeIndex(index, animated);
      },
      getUIContext: (): UIContext => this.getUIContext()
    });
    this.assembly.bindGridMetrics();
    this.applyThemeMode();
    this.vm.setUIContext(this.getUIContext());
    this.vm.setNasTabPageActiveProvider((): boolean => this.nasTabPageActive());
    const host: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.vm.init(host);
    coverSlideState.syncCurrentSong(this.assembly.currentSongId());
    this.assembly.browse.ensureNasMetadataController();
    LibraryStorageService.getInstance().data.cover.loadDefaultArtwork().catch((err: BusinessError) => {
      noteFailure('Index', 'loadDefaultArtwork', err);
    });
    // 卡片冷启动可能在无 UI 时先完成 init，这里把音频回调重新绑定到 @Local 代理。
    this.vm.rebindUiAndAudioCallbacks(this.getUIContext());
    this.assembly.search.loadPersisted();
    this.onListInputChanged();
    this.state.listRowsLayout = LibraryStorageService.getInstance().getBoolean(LIST_ROWS_LAYOUT_KEY, true);
    this.assembly.tabs.restore();
    this.initSafeTop();
    this.initKeyboardWatcher();
    this.dockReveal = this.dockTarget(this.pageIndex);
    this.vm.setLibraryListVisible(this.pageIndex === 0 && this.sheet.active !== SheetKind.SETTINGS);
    this.onPlayerOpenRequest();
    this.assembly.router.openExternalLyricsPicker();
    this.assembly.delayedUiTasks.schedule(() => {
      this.assembly.tabs.maybeEnterSoleNasConnection();
    }, 0);
  }

  onPageShow(): void {
    this.pageVisible = true;
    // 从系统选择器/设置页返回时修复可能卡住的导入状态，并继续处理分享队列。
    this.vm.cloudLibrary.refreshSourceFilterAvailable();
    this.onListInputChanged();
    this.vm.importer.recoverStaleImportState();
    this.vm.importer.drainExternalImports();
    this.assembly.router.openExternalLyricsPicker();
    this.vm.onPageShown();
    this.windowController.refreshSafeArea();
    if (this.sideBySide() ? this.pageIndex > 0 : this.pageIndex === 2) {
      this.vm.lyrics.ensureLyricsForCurrent();
    }
  }

  onPageHide(): void {
    this.pageVisible = false;
  }

  /** 目标设备接续后自动进入播放页；冷启动时值先于组件创建写入，@Monitor 不会触发，这里补一次。*/
  @Monitor('vm.continuationOpenPlayerRequestId')
  onPlayerOpenRequest(mon?: IMonitor): void {
    const seq: number = this.vm.continuationOpenPlayerRequestId;
    if (seq <= 0 || seq === this.handledPlayerOpenRequestId) {
      return;
    }
    this.handledPlayerOpenRequestId = seq;
    // 接续可从后台触发：设置页/底部面板可能仍处于打开状态，先收起再进播放页。
    // 否则播放页与播控会被覆盖层挡住。
    this.assembly.router.dismissOverlaysForPlayerOpen();
    this.assembly.delayedUiTasks.schedule(() => {
      this.pageNav.toPage(1);
    }, 0);
  }

  @Monitor('vm.externalLyricsSeq')
  onExternalLyricsRequest(): void {
    this.assembly.router.openExternalLyricsPicker();
  }

  /** 设置全局列表布局并持久化；歌曲页、二级页与分类根列表共用同一状态。*/
  private setListRowsLayout(listRows: boolean): void {
    if (this.state.listRowsLayout === listRows) {
      return;
    }
    // 切换期间保留 songsVisibleFirst，GridSurface 会按它恢复顶部位置。
    this.layoutSwitching = true;
    this.state.listRowsLayout = listRows;
    LibraryStorageService.getInstance().putBoolean(LIST_ROWS_LAYOUT_KEY, listRows);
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
    this.assembly.search.dispose();
    this.assembly.indexTouch.dispose();
    this.pageNav.dispose();
    this.assembly.delayedUiTasks.dispose();
    this.assembly.tabs.dispose();
    this.assembly.nasUpload.dispose();
    this.vm.setNasTabPageActiveProvider((): boolean => false);
    this.vm.nasTabController.cancelAuthPrompt();
    if (this.layoutSwitchTimer >= 0) {
      clearTimeout(this.layoutSwitchTimer);
      this.layoutSwitchTimer = -1;
    }
    this.assembly.browse.disposeReconcile();
    this.layoutSwitching = false;
    this.assembly.dataSourceSync.dispose();
    this.windowController.dispose();
    this.assembly.browse.disposeMetadata();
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
    this.lyricsRevealed = false;
    this.setMorphCover(0);
    this.setMorphActive(false);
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
    if (this.assembly.nasUpload.authPromptVisible) {
      if (this.assembly.nasUpload.authPromptEditing || this.keyboardHeight > 0) {
        this.getUIContext().getFocusController().clearFocus();
        return true;
      }
      this.assembly.nasUpload.cancelAuthPrompt();
      return true;
    }
    if (this.vm.nasTabController.authPromptVisible && this.nasTabPageActive()) {
      // 键盘弹起时第一次返回只收键盘，保留登录框；再次返回才关闭。
      if (this.vm.nasTabController.authPromptEditing || this.keyboardHeight > 0) {
        this.getUIContext().getFocusController().clearFocus();
        return true;
      }
      this.vm.nasTabController.cancelAuthPrompt();
      return true;
    }
    if (this.vm.continuationAuthPrompt.authPromptVisible) {
      if (this.vm.continuationAuthPrompt.authPromptEditing || this.keyboardHeight > 0) {
        this.getUIContext().getFocusController().clearFocus();
        return true;
      }
      this.vm.continuationAuthPrompt.cancelAuthPrompt();
      return true;
    }
    if (this.assembly.router.handleBack()) {
      return true;
    }
    // 播放页在最上层：返回手势先退出播放页，保留底层二级页/搜索结果状态。
    if (this.pageIndex > 0) {
      this.pageNav.toPage(0);
      return true;
    }
    if (this.state.showSearchBar) {
      this.assembly.search.closeSearch();
      return true;
    }

    if (this.selection.manageMode) {
      this.assembly.manage.exitManage();
      return true;
    }
    if (this.assembly.tabs.isSoleNasConnectionRoot()) {
      return false;
    }
    if (isDetailViewIn(this.state, this.state.viewMode)) {
      this.assembly.browse.closeDetailView();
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

  private exitApplication(): void {
    const context: common.UIAbilityContext =
      this.getUIContext().getHostContext() as common.UIAbilityContext;
    context.terminateSelf().catch((err: BusinessError) => {
      noteFailure('Index', 'terminateSelf', err);
    });
  }

  // ---------------- 列表数据源同步（@Monitor） ----------------

  @Monitor('state.viewMode','state.appliedSearchText','state.selectedPlaylistId','state.selectedGroupKeys','state.detailSortModes','state.detailSortAscending','appState.languageVersion')
  onListInputChanged(mon?: IMonitor): void {
    this.assembly.syncSources();
    this.assembly.syncVisibleItemStates();
  }

  /** 歌单结构变化：刷新数据源；Index 读取 @Trace 字段自动重渲染空状态。 */
  @Monitor('vm.playlistVersion')
  onPlaylistStructureChanged(mon?: IMonitor): void {
    this.assembly.syncSources();
    this.assembly.syncVisibleItemStates();
  }

  /** 云同步刷新 NAS 连接后重算标签；0→1 自动显示 NAS，1→0 自动隐藏。 */
  @Monitor('vm.nasConnectionsSeq')
  onNasConnectionsSynced(mon?: IMonitor): void {
    this.assembly.browse.ensureGroupDetailValid();
    this.assembly.syncSources();
    this.assembly.syncVisibleItemStates();
    this.assembly.tabs.refreshNasTabsAfterConnectionsChanged();
  }

  /** 登录重试成功后控制器切到 BROWSE：此时补做 NAS 二级页入场。 */
  @Monitor('vm.nasTabController.view')
  onNasBrowseViewChanged(mon?: IMonitor): void {
    this.assembly.browse.onNasBrowseViewChanged();
  }

  /** 来源变化：持久化并让所有列表缓存失效后重建当前页。*/
  @Monitor('state.sourceFilter')
  onSourceFilterChanged(mon?: IMonitor): void {
    this.assembly.search.persistSourceFilter();
    this.assembly.invalidateVisibleItemKeys();
    this.onListInputChanged();
  }

  /** 云端可用性变化：重算来源过滤，立即显示/隐藏入口并刷新当前列表。 */
  @Monitor('vm.cloudLibraryAvailable')
  onCloudLibraryAvailableChanged(mon?: IMonitor): void {
    this.assembly.invalidateVisibleItemKeys();
    this.onListInputChanged();
    this.assembly.router.refreshMetaSongReference();
  }

  @Monitor('vm.libraryVersion')
  onLibraryChanged(mon?: IMonitor): void {
    this.assembly.router.refreshSongReferences();
    this.assembly.invalidateVisibleItemKeys();
    this.onListInputChanged();
  }

  /** 歌曲数组被整体替换但未推进版本时，兜底同步 LazyForEach 数据源。 */
  @Monitor('vm.songs')
  onSongsChanged(mon?: IMonitor): void {
    this.assembly.syncSources();
  }

  /** 歌单数组被整体替换但未推进版本时，兜底同步列表。 */
  @Monitor('vm.playlists')
  onPlaylistsReplaced(mon?: IMonitor): void {
    this.assembly.syncSources();
    this.assembly.syncVisibleItemStates();
  }

  /** 屏蔽名单数组替换：同步播放页专辑/歌手菜单计数，并失效派生列表和歌单摘要。 */
  @Monitor('vm.blocklistIds')
  onBlocklistIdsReplaced(mon?: IMonitor): void {
    this.assembly.router.refreshMetaSongReference();
    this.assembly.refreshSourcesAndVisibleItems();
  }

  /** 当前歌曲身份变化时更新封面推拉方向：显式操作方向优先，否则按新旧曲相邻关系推断。 */
  @Monitor('vm.backgroundSongVersion')
  onCoverSongChanged(mon?: IMonitor): void {
    const newId: string = this.assembly.currentSongId();
    const previous: Song | undefined = this.vm.peekPreviousSong();
    const next: Song | undefined = this.vm.peekNextSong();
    coverSlideState.onSongChanged(newId,
      previous !== undefined ? previous.id : '',
      next !== undefined ? next.id : '');
  }

  @Monitor('vm.coverVersion')
  onCoverVersionChanged(mon?: IMonitor): void {
    this.assembly.syncVisibleItemStates();
    this.assembly.dataSourceSync.scheduleGroupCoverRefresh();
    this.assembly.dataSourceSync.schedulePlaylistCoverRefresh();
  }

  /** 云端下载/同步状态变化：刷新可见歌曲项的下载 loading 与云角标。 */
  @Monitor('vm.cloudBadge', 'vm.cloudAudioDownloadingIds')
  onCloudBadgeChanged(mon?: IMonitor): void {
    // 云角标变化不一定改变 currentUiKey，强制让可见项重取角标状态。
    this.assembly.dataSourceSync.invalidate();
    this.assembly.syncVisibleItemStates();
  }

  /** 列表页可见性变化：播放页/设置页停留时暂缓统计排序与列表重建。*/
  /** NAS 标签页登录框与失败 Toast 仅在该页前台可见且无半模态遮挡时弹出。 */
  private nasTabPageActive(): boolean {
    return isNasTabPageActive(this.state.viewMode, this.pageIndex, this.pageVisible,
      this.sheet.active !== SheetKind.NONE);
  }

  @Monitor('state.viewMode', 'pageIndex', 'sheet.active', 'pageVisible')
  onNasTabPopupContextChanged(): void {
    if (!this.nasTabPageActive()) {
      this.vm.nasTabController.cancelAuthPrompt();
    }
  }

  @Monitor('pageIndex','sheet.active')
  onLibraryVisibilityChanged(mon?: IMonitor): void {
    this.vm.setLibraryListVisible(this.pageIndex === 0 && this.sheet.active !== SheetKind.SETTINGS);
    if (this.sheet.active === SheetKind.NONE && this.state.viewMode === LibraryView.NAS) {
      this.vm.nasTabController.refreshConnections();
      this.assembly.browse.ensureGroupDetailValid();
      this.assembly.syncSources();
      this.assembly.syncVisibleItemStates();
      this.assembly.tabs.refreshNasTabsAfterConnectionsChanged();
    }
  }

  @Monitor('state.listRowsLayout')
  onLayoutChanged(mon?: IMonitor): void {
    this.assembly.songsSource.reload();
    for (let i = 0; i < this.assembly.detailSources.length; i++) {
      this.assembly.detailSources[i].reload();
    }
    this.assembly.tabs.onTabContentLayoutChanged();
  }

  // ---------------- 当前歌曲 / 播放页 ----------------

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

  /** 播放页大封面与歌词页顶部小封面在稳定态启用切歌推拉；英雄展开/返回与滑动 morph 期间关闭。 */
  private coverSlideEnabled(): boolean {
    return (this.pageIndex === 1 || this.pageIndex === 2) && !this.morphState.morphActive &&
      this.openProgress < 0 && this.returnProgress < 0;
  }

  /** 播放页封面长按拖给小艺：仅播放页稳定态启用（含透传到底层 PlayerPage 的下半封面）。 */
  private coverDragEnabledForUi(): boolean {
    return this.pageIndex === 1 && !this.morphState.morphActive &&
      this.openProgress < 0 && this.returnProgress < 0;
  }

  /** 封面跟手切歌预览目标：读取相对当前 offset 步的可播歌曲，不改变队列/随机游标。 */
  private coverSwipeTarget(offset: number): CoverSwipeTarget {
    const song: Song | undefined = this.vm.peekRelativeSong(offset);
    const target: CoverSwipeTarget = new CoverSwipeTarget();
    if (song !== undefined) {
      target.songId = song.id;
      target.coverPath = song.coverPath;
    }
    return target;
  }

  /** 封面跟手切歌提交：先登记切歌方向，再一次切到预览时确定的目标曲（可跨多首）。 */
  private commitCoverSwipe(offset: number, targetSongId: string): void {
    if (offset === 0 || targetSongId.length === 0) {
      return;
    }
    coverSlideState.arm(offset);
    this.vm.playSongById(targetSongId);
  }

  /** 某一页对播放控件层的目标不透明度：列表页为 0，播放页/歌词页为 1。*/
  private dockTarget(page: number): number {
    return page > 0 ? 1 : 0;
  }

  /** 播放控件层的尺寸/位置：竖屏统一贴底，横屏分栏时改用嵌入模式。*/
  private dockHeightVp(): number {
    return playerDockHeightVp(this.layoutHeightVp(), this.isCompactScreen);
  }

  /** 非分栏底部控件主体高度/位置：非紧凑模式倍速行由独立透明图层承载。 */
  private dockBodyHeightVp(): number {
    return playerDockBodyHeightVp(this.layoutHeightVp(), this.isCompactScreen);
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

  /** 矮宽屏：限制底部面板高度，避免超出屏幕。*/
  private compactWide(): boolean {
    return this.isWide && this.layoutHeightVp() < PLAYER_COMPACT_HEIGHT_VP;
  }

  private setMorphCover(value: number): void {
    if (Math.abs(this.morphState.coverMorph - value) > 0.001) {
      this.morphState.coverMorph = value;
    }
  }

  private setMorphActive(value: boolean): void {
    if (this.morphState.morphActive !== value) {
      this.morphState.morphActive = value;
    }
  }

  /** 播放页封面尺寸（vp），与 PlayerView 的计算保持一致。*/
  private playerCoverDimension(): number {
    return coverDimensionVp(this.layoutWidthVp(), this.layoutHeightVp(), this.sideBySide());
  }

  /** 共享封面是否处于打开/返回英雄转场：仅此时由 Index 逐帧计算几何并下发原始数值。 */
  private heroActive(): boolean {
    return this.openProgress >= 0 || this.returnProgress >= 0;
  }

  private heroProgress(): number {
    return this.openProgress >= 0 ? this.openProgress : Math.max(0, this.returnProgress);
  }

  private miniCoverRootX(): number {
    return this.miniCoverFrame.x - this.rootOriginX;
  }

  private miniCoverRootY(): number {
    return this.miniCoverFrame.y - this.rootOriginY;
  }

  private heroX(): number {
    if (this.openProgress >= 0) {
      return heroLerp(this.miniCoverRootX(), this.playerCoverFrame.x, this.heroProgress());
    }
    if (this.returnProgress >= 0) {
      const start: number = this.returnFromLyrics ? Theme.PAGE_PADDING : this.playerCoverFrame.x;
      return heroLerp(start, this.miniCoverRootX(), this.heroProgress());
    }
    return 0;
  }

  private heroY(): number {
    if (this.openProgress >= 0) {
      return heroLerp(this.miniCoverRootY(), this.playerCoverFrame.y, this.heroProgress());
    }
    if (this.returnProgress >= 0) {
      const start: number = this.returnFromLyrics
        ? this.safeTop + Theme.LYRIC_HEADER_SPACE
        : this.playerCoverFrame.y;
      return heroLerp(start, this.miniCoverRootY(), this.heroProgress());
    }
    return 0;
  }

  private heroSize(): number {
    if (this.openProgress >= 0) {
      return heroLerp(Theme.MINI_COVER, this.playerCoverFrame.size, this.heroProgress());
    }
    if (this.returnProgress >= 0) {
      const start: number = this.returnFromLyrics
        ? Theme.LYRIC_HEADER_COVER_SIZE : this.playerCoverFrame.size;
      return heroLerp(start, Theme.MINI_COVER, this.heroProgress());
    }
    return 0;
  }

  private heroRadius(): number {
    const miniRatio: number = Theme.MINI_COVER_RADIUS / Theme.MINI_COVER;
    const playerRatio: number = Theme.R_COVER / Math.max(1, this.playerCoverFrame.size);
    if (this.openProgress >= 0) {
      return heroCoverRadius(miniRatio, playerRatio, Theme.MINI_COVER, this.playerCoverFrame.size,
        this.heroProgress());
    }
    if (this.returnProgress >= 0) {
      const startRatio: number = this.returnFromLyrics
        ? Theme.R_THUMB / Theme.LYRIC_HEADER_COVER_SIZE : playerRatio;
      const startSize: number = this.returnFromLyrics
        ? Theme.LYRIC_HEADER_COVER_SIZE : this.playerCoverFrame.size;
      return heroCoverRadius(startRatio, miniRatio, startSize, Theme.MINI_COVER, this.heroProgress());
    }
    return 0;
  }

  private heroScale(): number {
    if (this.openProgress >= 0) {
      return heroLerp(Theme.MINI_COVER_CONTENT_SCALE, 1, this.heroProgress());
    }
    if (this.returnProgress >= 0) {
      return heroLerp(1, Theme.MINI_COVER_CONTENT_SCALE, this.heroProgress());
    }
    return 1;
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
        this.setMorphActive(false);
        this.setMorphCover(0);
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

  /** 播放页/歌词页下滑关闭：复用返回手势的收起动画；Hero/翻页动画进行中忽略。 */
  private collapsePlayerFromSwipe(): void {
    if ((this.pageIndex !== 1 && this.pageIndex !== 2) || this.morphState.morphActive ||
      this.clickMorphTarget >= 0 || this.openProgress >= 0 || this.returnProgress >= 0) {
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

  build() {
    Stack() {
      this.RootContent()

      if (this.vm.nasTabController.authPromptVisible && this.nasTabPageActive()) {
        NasLoginPrompt({
          controller: this.vm.nasTabController,
          keyboardHeight: this.keyboardHeight
        })
          .zIndex(20)
          // 遮罩与卡片淡入淡出，不使用系统模态的底部上滑转场。
          .transition(TransitionEffect.OPACITY.animation({
            duration: NAS_LOGIN_FADE_MS,
            curve: Theme.EASE
          }))
      } else if (this.assembly.nasUpload.authPromptVisible) {
        NasLoginPrompt({
          controller: this.assembly.nasUpload,
          keyboardHeight: this.keyboardHeight
        })
          .zIndex(20)
          .transition(TransitionEffect.OPACITY.animation({
            duration: NAS_LOGIN_FADE_MS,
            curve: Theme.EASE
          }))
      } else if (this.vm.continuationAuthPrompt.authPromptVisible) {
        NasLoginPrompt({
          controller: this.vm.continuationAuthPrompt,
          keyboardHeight: this.keyboardHeight
        })
          .zIndex(20)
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
        songId: this.assembly.backgroundSongId(),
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
        rootHost: this.assembly.rootHost,
        headerHost: this.assembly.headerHost,
        actionRowHost: this.assembly.actionRowHost,
        host: this.assembly.pageHost,
        songActions: this.assembly.songActions,
        indexTouch: this.assembly.indexTouch,
        songsSource: this.assembly.songsSource,
        groupSources: this.assembly.groupSources,
        playlistsSource: this.assembly.playlistsSource,
        detailSources: this.assembly.detailSources,
        pageScrollers: this.assembly.pageScrollers,
        detailScrollers: this.assembly.detailScrollers,
        tabsController: this.assembly.libraryTabsController,
        viewTabsScroller: this.assembly.viewTabsScroller,
        pageIndex: this.pageIndex,
        sheetOpen: this.sheet.active !== SheetKind.NONE,
        initialTabsIndex: this.initialTabsIndex,
        tabAnimationDuration: this.tabAnimationDuration,
        refreshing: this.state.listRefreshing,
        layoutSwitching: this.layoutSwitching,
        compactScreen: this.isCompactScreen,
        safeTop: this.safeTop,
        languageVersion: this.appState.languageVersion,
        fontScaleVersion: this.appState.fontScaleVersion,
        cloudUploadAvailable: this.assembly.cloudUploadAvailable(),
        nasConnectionCount: this.assembly.nasConnectionCount()
      })

      if (this.pageIndex > 0) {
        PlayerStageView({
          vm: this.vm,
          sideBySide: this.sideBySide(),
          lyricsActive: this.sideBySide() || this.pageIndex === 2 || this.lyricsRevealed,
          safeTop: this.safeTop,
          windowWidthVp: this.layoutWidthVp(),
          windowHeightVp: this.layoutHeightVp(),
          rootOriginX: this.rootOriginX,
          rootOriginY: this.rootOriginY,
          compactScreen: this.isCompactScreen,
          coverDragEnabled: this.coverDragEnabledForUi(),
          shareActive: this.pageVisible,
          currentSongId: this.assembly.currentSongId(),
          edgeFadeHeight: this.sharedFadeHeight(),
          swiperController: this.swiperController,
          pageDotsController: this.pageDotsController,
          onOpenLyrics: () => {
            this.openLyrics();
          },
          onOpenSongMeta: () => {
            this.assembly.router.openSongMetaFromPlayer();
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
            this.assembly.router.openLyricsMenuFromLyricsPage();
          },
          onPageIndexChange: (index: number) => {
            this.pageIndex = index + 1;
            this.lyricsRevealed = false;
            if (index === 1) {
              this.vm.lyrics.ensureLyricsForCurrent();
            }
            if (this.clickMorphTarget >= 0) {
              if (index + 1 !== this.clickMorphTarget) {
                this.clickMorphTarget = -1;
                this.setMorphCover(index === 1 ? 1 : 0);
                this.setMorphActive(false);
              }
              return;
            }
            this.setMorphCover(index === 1 ? 1 : 0);
            this.setMorphActive(false);
          },
          onContentScroll: (selectedIndex: number, index: number, position: number,
            mainAxisLength: number) => {
            if (index === 1) {
              if (this.clickMorphTarget >= 0) {
                return;
              }
              const morphProgress: number = Math.min(1, Math.max(0, 1 - position));
              this.setMorphCover(morphProgress);
              this.setMorphActive(morphProgress > 0.001 && morphProgress < 0.999);
              const revealed: boolean = morphProgress > 0.001;
              if (revealed !== this.lyricsRevealed) {
                this.lyricsRevealed = revealed;
              }
            }
          },
          onShowQueue: () => {
            this.assembly.router.requestShowSheet(SheetKind.QUEUE);
          },
          onCollapsePlayer: () => {
            this.collapsePlayerFromSwipe();
          }
        })
      }

      CoverMorphOverlay({
        morph: this.morphState,
        pageIndex: this.pageIndex,
        sideBySide: this.sideBySide(),
        coverDragEnabled: this.coverDragEnabledForUi(),
        openProgress: this.openProgress,
        returnProgress: this.returnProgress,
        heroActive: this.heroActive(),
        heroX: this.heroX(),
        heroY: this.heroY(),
        heroSize: this.heroSize(),
        heroRadius: this.heroRadius(),
        heroScale: this.heroScale(),
        playerCoverFrame: this.playerCoverFrame,
        safeTop: this.safeTop,
        compactScreen: this.isCompactScreen,
        hasCurrent: this.assembly.hasCurrent(),
        currentSongId: this.assembly.currentSongId(),
        coverPath: this.currentCoverForUi(),
        coverDecodeDimension: this.playerCoverDimension(),
        coverVersion: this.coverVersionForUi(),
        slideOnPathChange: this.coverSlideEnabled(),
        slideDirection: coverSlideState.direction,
        foregroundSyncSeq: this.vm.coverForegroundSyncSeq,
        onCoverClick: () => {
          if (this.morphState.morphActive || this.sideBySide()) {
            return;
          }
          if (this.pageIndex === 1) {
            this.openLyrics();
          } else if (this.pageIndex === 2) {
            this.openPlayer();
          }
        },
        onCoverSwipeTarget: (offset: number): CoverSwipeTarget => this.coverSwipeTarget(offset),
        onCoverSwipeCommit: (offset: number, targetSongId: string): void => {
          this.commitCoverSwipe(offset, targetSongId);
        },
        onCoverSwipeDown: () => {
          this.collapsePlayerFromSwipe();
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
            songId: this.assembly.currentSongId(),
            canUpload: this.assembly.currentSongUploadable(),
            canUploadNas: this.assembly.currentSongNasUploadable(),
            showMenu: this.assembly.hasCurrent(),
            remoteOnly: this.vm.isNasPlayback(),
            onBack: () => {
              this.pageNav.toPage(0);
            },
            onMenuAddToPlaylist: () => {
              this.assembly.router.openPlayerMenuPlaylist();
            },
            onMenuShare: () => {
              this.assembly.router.sharePlayerMenuSong();
            },
            onMenuUpload: () => {
              this.assembly.router.uploadPlayerMenuSong();
            },
            onMenuUploadNas: () => {
              this.assembly.router.uploadPlayerMenuNasSong();
            },
            onMenuUploadMenu: (cloudEnabled: boolean, nasEnabled: boolean) => {
              this.assembly.router.uploadPlayerMenuTargets(cloudEnabled, nasEnabled);
            },
            onMenuDownloadImport: () => {
              this.assembly.router.downloadPlayerMenuNasSong();
            },
            onMenuInfo: () => {
              if (this.vm.isNasPlayback()) {
                this.assembly.router.openPlayerMenuNasInfo();
              } else {
                this.assembly.router.openPlayerMenuInfo();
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
        .hitTestBehavior(HitTestMode.Transparent)
        .gesture(
          PanGesture({
            fingers: 1,
            direction: PanDirection.Down,
            distance: PLAYER_DISMISS_SWIPE_START_DISTANCE_VP
          })
            .onActionEnd((event: GestureEvent) => {
              if (resolvePlayerDismissSwipe(event.offsetY, event.velocityY)) {
                this.collapsePlayerFromSwipe();
              }
            })
        )
        .zIndex(3)
        .transition(TransitionEffect.IDENTITY)
      }

      if (!this.sideBySide()) {
        PlayerDock({
          vm: this.vm,
          compact: this.isCompactScreen,
          windowHeightVp: this.layoutHeightVp(),
          onShowList: () => {
            this.assembly.router.requestShowSheet(SheetKind.QUEUE);
          }
        })
          .width('100%')
          .height(this.dockBodyHeightVp())
          .position({ x: 0, y: '100%' })
          .translate({
            y: -this.dockBodyHeightVp() + (1 - this.dockReveal) * DOCK_REVEAL_LIFT
          })
          .opacity(this.dockReveal)
          .visibility(this.dockReveal > 0.001 ? Visibility.Visible : Visibility.Hidden)
          .hitTestBehavior(this.dockReveal > 0.9 ? HitTestMode.Default : HitTestMode.None)
          .zIndex(3)
      }

      // 倍速入口行独立为透明顶层：空白区域手势透传给下层 Swiper/PlayerPage/LyricsPage 列表。
      if (!this.sideBySide() && !this.isCompactScreen) {
        PlaybackSpeedEntryBar({
          vm: this.vm,
          windowWidthVp: this.layoutWidthVp(),
          morph: this.morphState,
          active: this.dockReveal > 0.9,
          onOpenLyricsMenu: () => {
            this.assembly.router.openLyricsMenuFromLyricsPage();
          }
        })
          .width('100%')
          .height(PLAYER_SPEED_ENTRY_HEIGHT)
          .position({ x: 0, y: '100%' })
          .translate({
            y: -this.dockHeightVp() + PLAYER_DOCK_TOP_PADDING + (1 - this.dockReveal) * DOCK_REVEAL_LIFT
          })
          .opacity(this.dockReveal)
          .visibility(this.dockReveal > 0.001 ? Visibility.Visible : Visibility.Hidden)
          .hitTestBehavior(this.dockReveal > 0.9 ? HitTestMode.Transparent : HitTestMode.None)
          .zIndex(3)
      }

      LibraryLocateButton({
        visible: this.assembly.scroll.canShowLocateButton(),
        dockReveal: this.dockReveal,
        rootOriginX: this.rootOriginX,
        rootOriginY: this.rootOriginY,
        safeTop: this.safeTop,
        windowWidthVp: this.layoutWidthVp(),
        windowHeightVp: this.layoutHeightVp(),
        holdingSide: gripState.holdingSide,
        locateFailureVersion: this.locateFailureVersion,
        onLocate: () => {
          this.assembly.scroll.locateCurrentSong();
        }
      })

      if (this.pageIndex === 0 && this.assembly.hasCurrent() && !this.selection.manageMode) {
        Column() {
          Column() {
            MiniPlayer({
              vm: this.vm,
              title: this.currentTitle(),
              artist: this.currentArtist(),
              cover: this.currentCoverForUi(),
              miniCoverHidden: this.miniCoverHidden,
              currentSongId: this.assembly.currentSongId(),
              onOpenPlayer: () => {
                this.openPlayer();
              },
              onOpenQueue: () => {
                this.assembly.router.requestShowSheet(SheetKind.QUEUE);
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
        .position({ x: this.miniPlayerShellX(), y: Math.max(0, this.layoutHeightVp() - MINI_PLAYER_LIFT) })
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
    .bindSheet(this.assembly.sheetPresenter.isAnySheetOpen(), this.SheetContent(), {
      // 宽屏/横屏默认会退化为可点击底层的跟手弹窗，这里固定为底部弹窗并禁用外层交互，
      // 保证弹层打开时无法点到底层按钮，与手机行为一致。
      preferType: SheetType.BOTTOM,
      enableOutsideInteractive: false,
      width: this.assembly.sheetPresenter.sheetWidth(),
      height: this.assembly.sheetPresenter.sheetHeight(),
      detents: this.assembly.sheetPresenter.sheetDetents(),
      keyboardAvoidMode: this.assembly.sheetPresenter.sheetKeyboardAvoidMode(),
      dragBar: true,
      showClose: false,
      // 所有半模态统一固定底色并关闭系统沉浸材质，保证跨设备与显示方向颜色一致。
      backgroundColor: Theme.SHEET_BG,
      systemMaterial: Immersive.sheet(),
      onWillDismiss: (action: DismissSheetAction) => {
        this.assembly.sheetPresenter.handleWillDismiss(action);
      },
      // 注册 onWillDismiss 后，下拉关闭默认会先回弹到完全展开的高度再下滑消失。
      // 这里注册回调但不调用 springBack()，取消关闭前的回弹，实现松手即下滑关闭。
      onWillSpringBackWhenDismiss: (springBackAction: SpringBackAction) => {
      },
      onWillDisappear: () => {
        this.sheet.beginDismiss();
      },
      onDisappear: () => {
        this.assembly.router.onSheetDisappear();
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
        listRowsLayout: this.state.listRowsLayout,
        controller: this.settingsController,
        onBack: () => {
          this.assembly.router.closeSettingsAndRefreshLibrary();
        },
        onSelectLayout: (listRows: boolean) => {
          this.setListRowsLayout(listRows);
        }
      })
    } else {
      SheetHostView({
      vm: this.vm,
      picker: this.picker,
      songActions: this.assembly.songActions,
      session: this.sheet,
      keyboardHeight: this.keyboardHeight,
      windowHeightVp: this.layoutHeightVp(),
      languageVersion: this.appState.languageVersion,
      compactWide: this.compactWide(),
      compactScreen: this.isCompactScreen,
      safeTop: this.safeTop,
      safeBottom: this.safeBottom,
      cloudUploadAvailable: this.assembly.cloudUploadAvailable(),
      nasUploadAvailable: this.assembly.nasUploadAvailable(),
      nasUpload: this.assembly.nasUpload,
      uploadActions: this.assembly.uploadActions,
      currentSongId: this.assembly.currentSongId(),
      metaGroupSongs: this.assembly.router.metaGroupSongs(),
      onOpenMetaGroup: (mode: number, key: string): void => {
        this.assembly.router.openMetaGroup(mode, key);
      },
      sortMode: this.assembly.search.sortSheetMode(),
      sortAscending: this.assembly.search.sortSheetAscending(),
      showTrackNumber: this.assembly.search.showTrackNumberSort(),
      nasSort: this.state.viewMode === LibraryView.NAS,
      playlistSortMode: this.state.playlistSortMode,
      playlistSortAscending: this.state.playlistSortAscending,
      onToggleSortDirection: () => {
        this.assembly.search.toggleSortDirection();
      },
      onSortSelect: (mode: SongSortMode, ascending: boolean) => {
        this.assembly.search.selectSort(mode, ascending);
      },
      onPlaylistSortToggle: () => {
        this.assembly.search.togglePlaylistSortDirection();
      },
      onPlaylistSortSelect: (mode: number, ascending: boolean) => {
        this.assembly.search.selectPlaylistSort(mode, ascending);
      },
      onToast: (message: string, duration: number) => {
        this.assembly.toast(message, duration);
      }
    })
    }
  }
}
