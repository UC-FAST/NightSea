import { appUiState } from './AppUiState';
import { gripState } from './GripState';
import { RevisionDomain } from './state/RevisionDomain';
import { common } from '@kit.AbilityKit';
import { UIContext } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { noteFailure } from '../common/SafeTask';
import { showAppToast } from '../common/Toast';
import { Song, SongSortMode, sortModeFromNumber } from '../model/Song';
import {
  clampLoudnessTarget, LOUDNESS_TARGET_STANDARD, loudnessModeTarget
} from '../model/LoudnessTarget';
import { ContinuationSnapshot, normalizeContinuationPlaybackSpeed } from '../model/ContinuationSnapshot';
import { PlayStat } from '../model/PlayStat';
import { FAVORITE_PLAYLIST_ID, Playlist } from '../model/Playlist';
import { sortSongsWith } from '../common/SongSorting';
import { modeFromNumber, nextPlayMode, PlayModeType, playModeKey } from '../model/PlayMode';
import { DEFAULT_PLAYBACK_SPEED, isPlaybackSpeedSupported } from '../model/PlaybackSpeed';
import { LyricsLine } from '../model/Lyrics';
import { AudioCallbacks, AudioService } from '../service/AudioService';
import { CacheService, LyricsSource } from '../service/CacheService';
import { CardCommandController } from './controllers/CardCommandController';
import { PlayStatsController } from './controllers/PlayStatsController';
import { ContinuationMatcher } from './controllers/ContinuationMatcher';
import { ContinuationController } from './controllers/ContinuationController';
import { LyricsController } from './controllers/LyricsController';
import { LibraryMutationController } from './controllers/LibraryMutationController';
import { BlocklistController } from './controllers/BlocklistController';
import { CoverController } from './controllers/CoverController';
import { ImportController } from './controllers/ImportController';
import { WebDavImportController } from '../service/webdav/WebDavImportController';
import { WebDavStreamSource } from '../service/webdav/WebDavStreamSource';
import { OnlinePlaybackQueue } from './OnlinePlaybackQueue';
import { MusicFolderRegistry } from './controllers/MusicFolderRegistry';
import { MusicFolderSyncController } from './controllers/MusicFolderSyncController';
import { PlaylistController } from './controllers/PlaylistController';
import { CloudAudioController } from './controllers/CloudAudioController';
import { CloudCoverController } from './controllers/CloudCoverController';
import { CloudLibraryController } from './controllers/CloudLibraryController';
import { TrackNumberController } from './controllers/TrackNumberController';
import { backgroundTaskCoordinator } from '../service/BackgroundTaskCoordinator';
import { importNotificationService } from '../service/ImportNotificationService';
import { cloudTransferNotificationService } from '../service/CloudTransferNotificationService';
import { LyricsService } from '../service/LyricsService';
import { ShareService } from '../service/ShareService';
import { SongSaveService, SongSaveStatus } from '../service/SongSaveService';
import { SongInfoService } from '../service/SongInfoService';
import { SongSourceService } from '../service/SongSourceService';
import { MusicFolderService } from '../service/MusicFolderService';
import {
  AUTO_FOLDER_SYNC_MIN_INTERVAL_MS, AUTO_FOLDER_SYNC_START_DELAY_MS, PROGRESS_RESTORE_GUARD_MS,
  TOAST_DEFAULT_MS, TOAST_LONG_MS, TOAST_SHORT_MS
} from '../common/Timing';
import { I18n } from '../common/I18n';
import { AccountService } from '../service/AccountService';
import { cloudSyncService } from '../service/CloudSyncService';
import { SongMetaRow } from '../model/SongMetaRow';
import { WebDavConnection } from '../model/WebDavConnection';
import { PlaybackQueue } from './PlaybackQueue';
import { LibraryShuffle } from './LibraryShuffle';
import {
  derivePlaylistSongs, deriveQueueSongs, deriveSortedSongs, deriveVisibleSongs, nearestVisibleIndex
} from './PlayerQueries';
import {
  PlaybackNavigator,
  PREVIOUS_RESTART_THRESHOLD_MS
} from './controllers/PlaybackNavigator';
import { buildPlayerHosts, PlayerHosts } from './hosts/PlayerHosts';
import { PlayerHostContext } from './hosts/PlayerHostContext';
import { SongFileRow } from '../model/SongFileRow';
import { CoverFileRow } from '../model/CoverFileRow';
import { CloudBadgeUiState } from '../model/CloudBadgeUiState';

const PLAY_PROGRESS_SAVE_INTERVAL_MS: number = 5000;
/** 播放统计排序合并间隔：避免每首歌开始都全库重排并触发列表重建�?*/
const STATS_SORT_DEBOUNCE_MS: number = 1200;
const PLAY_TICK_MAX_DELTA_MS: number = 1500;
/** 进度 UI 刷新间隔：timeUpdate 默认 100ms，无需每次都重建进度组件�?*/
const UI_POSITION_INTERVAL_MS: number = 200;
const PLAY_COUNT_COMPLETE_RATIO: number = 0.75;
const MISSING_PRUNE_DELAY_MS: number = 800;
/** 首帧后才扫描历史封面，避免启动阶段集中读文件�?*/
const COVER_INTEGRITY_SCAN_DELAY_MS: number = 1500;
const PLAY_FAILURE_RETRY_DELAY_MS: number = 800;
/** 回前台后补发歌词页刷新/居中：视图挂载可能晚于生命周期回调。 */
const LYRIC_RECENTER_RETRY_DELAY_MS: number = 300;
const LYRIC_RECENTER_RETRY_LONG_MS: number = 1200;
const SEEK_IDLE_TIMEOUT_MS: number = 2000;
const SEEK_RESUME_DEBOUNCE_MS: number = 400;
const NOTIFICATION_PROMPT_SUPPRESSED: string = 'notificationPromptSuppressed';
const DESKTOP_LYRIC_ENABLED_KEY: string = 'desktopLyricEnabled';
const PLAY_WITH_OTHER_APPS_KEY: string = 'playWithOtherApps';
const PLAYBACK_SPEED_KEY: string = 'playbackSpeed';
const VOLUME_BALANCE_TARGET_KEY: string = 'volumeBalanceTarget';
const AUTO_SYNC_FOLDER_KEYS_KEY: string = 'autoSyncFolderKeys';
/** 文件夹同步无进度心跳的最长时间（扫描大目录可能较慢）�?*/
/** 文件选择器用户取消时返回的错误码，不提示失败�?*/

/**
 * 渲染路径运行时状态（非派生数据）�?
 *
 * 必须是普通类（不能加 @ObservedV2）：行渲�?滚动回调里写入时不能触发状态通知�?
 * 否则会与 @Monitor 重入形成栈溢出。派生列表一律改�?@Computed / 即时计算，不在此缓存�?
 */
class NightSeaPlayerRuntimeState {
  accountCacheValid: boolean = false;
  cachedAccountLoggedIn: boolean = false;
  statsSortTimer: number = -1;
  statsSortPending: boolean = false;
  libraryListVisible: boolean = true;
}

/** 模块级运行时状态：不能�?V2 观察，避�?UI 读取时触�?@Monitor 重入�?*/
const PLAYER_CACHE_STATE: NightSeaPlayerRuntimeState = new NightSeaPlayerRuntimeState();

/**
 * 播放状态唯一来源�?
 *
 * 使用 @ObservedV2 模块单例：接收它�?V2 组件通过 @Param 共享同一实例�?
 * @Trace 字段提供深度观测，@Computed 负责派生数据缓存与失效�?
 * 非组件服务（EntryAbility / CloudSyncService 等）可直接写 @Trace 字段�?
 */
@ObservedV2
export class PlayerViewModel {
  /** 延迟创建：确�?@ObservedV2 装饰器已生效后再实例化单例�?*/
  private static instance: PlayerViewModel | undefined = undefined;
  private uiContext: UIContext | undefined = undefined;

  setUIContext(ui: UIContext): void {
    this.uiContext = ui;
    this.importer.flushPendingExternalToast();
    this.continuation.flushToast();
  }

  /**
   * UI 首次挂载后重新绑定音频回调�?
   * 卡片冷启动可能在�?Index 的情况下完成 init，此�?AudioService 捕获的是原始实例�?
   * 通过 @State 代理调用本方法后，回调改由代理触发，播放进度/状态才能刷新界面�?
   */
  attachUI(ui: UIContext): void {
    this.uiContext = ui;
    this.importer.flushPendingExternalToast();
    this.continuation.flushToast();
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined) {
      return;
    }
    this.audio.init(context, this.buildCallbacks());
    this.audio.setVolumeBalance(this.volumeBalance, this.currentSong(), this.volumeBalanceTarget);
    Logger.info('ViewModel', 'ui attached');
  }

  /** 系统语言变化：让列表缓存失效并刷新播控中心本地化元数据�?*/
  onLocaleChanged(): void {
    this.bumpLibraryVersion();
    this.audio.refreshLocale();
  }

  /** 登记外部打开的 .lrc；不直接操作 UI，交由 Index 在页面就绪后弹层。 */
  queueExternalLyrics(uri: string, fileName: string): void {
    if (uri.length === 0) {
      return;
    }
    this.externalLyricsUri = uri;
    this.externalLyricsFileName = fileName;
    this.externalLyricsSeq++;
  }

  /** 选择面板接管请求后清空，避免重复弹出。 */
  clearExternalLyrics(): void {
    this.externalLyricsUri = '';
    this.externalLyricsFileName = '';
  }

  /** 曲库整体变化：推�?@Trace 版本，Index �?@Monitor 据此重建数据源�?*/
  private bumpLibraryVersion(): void {
    this.bumpRevision(RevisionDomain.LIBRARY);
  }

  /**
   * 唯一失效入口：所有领域版本号只能在这里自增�?
   * 直接�?xxxVersion++ 会被 scripts/check-invalidation.mjs 拦截�?
   */
  bumpRevision(domain: RevisionDomain): void {
    switch (domain) {
      case RevisionDomain.LIBRARY: this.libraryVersion++; break;
      case RevisionDomain.PLAYLIST: this.playlistVersion++; break;
      case RevisionDomain.COVER: this.coverVersion++; break;
      default: break;
    }
  }

  /** 统一更新当前歌曲索引；@Trace 字段变化会通知全部读取方�?*/
  private applyCurrentIndex(index: number, preserveBackground: boolean = false): void {
    const previousId: string = this.songIdAtIndex(this.currentIndex);
    this.currentIndex = index;
    const nextId: string = this.songIdAtIndex(index);
    if (!preserveBackground && previousId !== nextId) {
      this.backgroundSongVersion++;
    }
  }

  private songIdAtIndex(index: number): string {
    return index >= 0 && index < this.songs.length ? this.songs[index].id : '';
  }

  private showToast(message: string, duration: number = TOAST_DEFAULT_MS): void {
    showAppToast(this.uiContext, message, duration);
  }

  /** 通知权限未开启时，先询问用户是否去开启�?*/
  private async confirmNotificationPermission(): Promise<boolean> {
    const ui: UIContext | undefined = this.uiContext;
    if (ui === undefined) {
      return false;
    }
    try {
      const result = await ui.getPromptAction().showDialog({
        title: I18n.t('notification_permission_title'),
        message: I18n.t('notification_permission_message'),
        buttons: [
          {
            text: I18n.t('notification_permission_later'),
            color: '#8C8C8C'
          },
          {
            text: I18n.t('notification_permission_enable'),
            color: '#2E7D5B'
          }
        ]
      });
      if (result.index !== 1) {
        this.cache.putBoolean(NOTIFICATION_PROMPT_SUPPRESSED, true);
        return false;
      }
      return true;
    } catch (err) {
      Logger.warn('Notification', `permission dialog failed: ${(err as BusinessError).message}`);
      return false;
    }
  }

  /** 确保通知权限；未开启时弹应用内对话框并跳转系统通知设置�?*/
  private async ensureNotificationPermission(): Promise<boolean> {
    if (await importNotificationService.prepare()) {
      return true;
    }
    if (this.cache.getBoolean(NOTIFICATION_PROMPT_SUPPRESSED, false)) {
      return false;
    }
    if (!await this.confirmNotificationPermission()) {
      return false;
    }
    const opened: boolean = await importNotificationService.openSettings();
    if (opened) {
      return await importNotificationService.prepare();
    }
    return await importNotificationService.requestEnable();
  }

  /** 打开本应用的系统通知管理页；失败时提示。 */
  openNotificationSettings(): void {
    importNotificationService.openSettings().then((opened: boolean) => {
      if (!opened) {
        this.showToast(I18n.t('notification_management_failed'));
      }
    }).catch((err: BusinessError) => {
      noteFailure('PlayerVM', 'openNotificationSettings', err);
    });
  }

  static getInstance(): PlayerViewModel {
    if (PlayerViewModel.instance === undefined) {
      PlayerViewModel.instance = new PlayerViewModel();
    }
    return PlayerViewModel.instance;
  }

  // ---- 播放列表 ----
  @Trace songs: Song[] = [];
  @Trace currentIndex: number = -1;
  /** 仅内存：NAS 在线播放当前歌曲与队列；不进入本地曲库。 */
  @Trace onlineSong: Song | undefined = undefined;
  @Trace onlineQueueVersion: number = 0;
  private onlineQueue: OnlinePlaybackQueue = new OnlinePlaybackQueue();
  private onlineSessionToken: number = 0;
  /** 当前歌曲身份版本：只有当前歌曲 ID 变化时才递增，排序索引重映射不递增。 */
  @Trace backgroundSongVersion: number = 0;
  @Trace sortMode: SongSortMode = SongSortMode.ADDED_AT;
  @Trace sortAscending: boolean = false;
  /** 设置页“平衡歌曲音量”开关；默认关闭�?*/
  @Trace volumeBalance: boolean = false;
  /** 响度归一化目标档位（LUFS）。 */
  @Trace volumeBalanceTarget: number = LOUDNESS_TARGET_STANDARD;
  @Trace desktopLyricEnabled: boolean = false;
  @Trace desktopLyricSupported: boolean = false;
  /** 允许和其他应用同时播放：开启后通过应用音频会话混音，默认关闭。 */
  @Trace playWithOtherApps: boolean = false;
  /** 当前歌曲响度增益的响应式状态，供歌曲信息面板直接刷新�?*/
  @Trace currentLoudnessSongId: string = '';
  @Trace currentLoudnessGainDb: number = 0;
  @Trace currentLoudnessPeak: number = 0;
  @Trace currentLoudnessReady: boolean = false;
  @Trace currentLoudnessSource: string = '';
  /** 用户自建歌单，持久化�?Preferences�?*/
  @Trace playlists: Playlist[] = [];

  // ---- 播放状�?----
  @Trace isPlaying: boolean = false;
  @Trace positionMs: number = 0;
  @Trace durationMs: number = 0;
  /** 上一次刷�?positionMs 的时间；用于限制进度 UI 刷新频率�?*/
  private lastUiPositionAt: number = 0;
  @Trace playMode: PlayModeType = PlayModeType.LIST;
  /** 预埋倍速（0.5–2.0 七档）：全局记忆，暂无 UI 入口。 */
  @Trace playbackSpeed: number = DEFAULT_PLAYBACK_SPEED;
  /** 可观察队�?id 快照，替�?queueVersion�?*/
  @Trace queueIds: string[] = [];
  /** 接续成功后请求打开播放页的序号�?*/
  @Trace playerOpenSeq: number = 0;
  /** 曲库内容版本号：歌曲数组被整体替换（导入/删除/同步）时自增，用于列表缓存失效�?*/
  @Trace libraryVersion: number = 0;
  /** 歌单结构版本号：歌单增删改名或成员变化时自增，用于歌单相关缓存失效�?*/
  @Trace playlistVersion: number = 0;
  /** NAS 连接数量变化序号：云同步刷新连接后驱动 Index 重算标签可见性。 */
  @Trace nasConnectionsSeq: number = 0;
  /** 屏蔽名单：命中这些 id 的歌曲不在列表与播放队列中出现。 */
  @Trace blockedIds: string[] = [];
  @Trace isImporting: boolean = false;
  @Trace isSeeking: boolean = false;

  // ---- 音乐文件�?----
  /** 参与同步的音乐文件夹 URI 列表，持久化�?Preferences�?*/
  @Trace folderUris: string[] = [];
  @Trace folderSyncing: boolean = false;
  /** 回前台/冷启动自动触发的文件夹同步；仅此时导入图标不显示 loading。 */
  @Trace folderAutoSyncing: boolean = false;
  /** 当前正在同步的文件夹与整体进度，用于设置页展示�?*/
  @Trace folderSyncUri: string = '';
  @Trace folderSyncIndex: number = 0;
  @Trace folderSyncTotal: number = 0;
  /** 当前文件夹已处理/已扫描数量�?*/
  @Trace folderSyncProcessed: number = 0;
  @Trace folderSyncScanned: number = 0;
  /** 当前文件夹同步前的歌曲数，以及本次已新增数量�?*/
  @Trace folderSyncBaseCount: number = 0;
  @Trace folderSyncAddedCount: number = 0;
  /** 已开启自动同步的文件夹身份键（MusicFolderService.dedupKey）；默认关闭，回前台/冷启动时自动同步。 */
  @Trace autoSyncFolderKeys: string[] = [];
  /** 冷启动时 onForeground 早于 init 完成：先记下，init 收尾补触发。 */
  private pendingForegroundAutoSync: boolean = false;
  private autoSyncTimer: number = -1;
  /** 上次实际启动自动同步的时间，用于 15 秒节流。 */
  private lastAutoFolderSyncAttemptAt: number = 0;

  // ---- 设置 ----
  // 歌词字号不提供设置项，全应用统一使用大字号（�?LyricsPage.lineSize�?

  // ---- 封面 ----
  /** 封面异步下载完成后自增，驱动列表/背景/播放页重新读�?coverPath�?*/
  @Trace coverVersion: number = 0;

  // ---- 歌词 ----
  @Trace lyricsLines: LyricsLine[] = [];
  @Trace currentLyricIndex: number = -1;
  /**
   * 页面重新可见/回到前台序号。
   * 锁屏或后台自动切歌时，歌词页的 List 可能停留在旧歌曲的渲染行；触发该序号会让
   * LyricsPage 在 UI 恢复后用最新歌词刷新本地镜像并重新居中当前行。
   */
  @Trace lyricsRecenterSeq: number = 0;
  /** 后台期间歌词确实变化时递增：通知歌词页卸载/重挂 List，普通回前台不会触发。 */
  @Trace lyricsRebuildSeq: number = 0;
  @Trace lyricsLoading: boolean = false;
  @Trace lyricsFailed: boolean = false;
  @Trace lyricsNoTimeline: boolean = false;
  /** 用户主动清除歌词后置 true，确保空状态优先于残留加载态�?*/
  @Trace lyricsCleared: boolean = false;
  /** 歌词来源变更计数：歌曲信息页据此刷新来源显示�?*/
  /** 歌词来源快照签名：变化时信息页/操作面板重新读取来源。 */
  @Trace lyricsSourceSignature: string = '';
  /** 最近一次应用歌词来自云同步的歌曲 id；用于“云同步”来源高亮。 */
  @Trace cloudLyricsAppliedSongId: string = '';
  /** 外部打开的 .lrc：待应用文件与请求序号；Index 在页面就绪后弹出歌曲选择面板。 */
  @Trace externalLyricsUri: string = '';
  @Trace externalLyricsFileName: string = '';
  @Trace externalLyricsSeq: number = 0;

  private context: common.UIAbilityContext | undefined = undefined;
  private initialized: boolean = false;
  private audio: AudioService = AudioService.getInstance();
  private cache: CacheService = CacheService.getInstance();
  private lyricsService: LyricsService = LyricsService.getInstance();
  private lastSaveTime: number = 0;
  /** App 是否在前台：后台期间歌词内容变化时置脏，回前台补一次列表重建。 */
  private appForeground: boolean = true;
  private lyricsDirtyWhileBackground: boolean = false;
  private desktopLyricSupportChecked: boolean = false;
  private desktopLyricUiListener: (() => void) | undefined = undefined;
  private seekTimer: number = -1;
  private libraryShuffle: LibraryShuffle = new LibraryShuffle();
  private songIndex: Map<string, number> = new Map<string, number>();
  private playStatsController: PlayStatsController = new PlayStatsController(
    this.cache,
    (id: string) => this.songById(id),
    () => this.cloudLibrary.pushSongMeta(),
    (countChanged: boolean) => {
      this.applyStatsSortIfNeeded(countChanged);
    });
  private consecutivePlayFailures: number = 0;
  private listenedMs: number = 0;
  private lastTickMs: number = -1;
  private initializing: boolean = false;
  private releasePromise: Promise<void> | undefined = undefined;
  private cardCommands: CardCommandController = new CardCommandController(
    () => this.initialized,
    () => this.previous(),
    () => this.next(),
    () => {
      this.toggle();
    },
    () => this.currentSong(),
    (id: string) => this.toggleFavorite(id),
    () => this.desktopLyricEnabled,
    (enabled: boolean) => this.setDesktopLyricEnabled(enabled),
    () => this.cyclePlayMode());
  private continuationMatcher: ContinuationMatcher = new ContinuationMatcher(
    () => this.songs,
    (id: string) => this.blocklist.isBlocked(id),
    (id: string) => this.songById(id));
  private readonly hostContext: PlayerHostContext = this.buildHostContext();
  private readonly hosts: PlayerHosts = buildPlayerHosts(this.hostContext);

  readonly lyrics: LyricsController =
    new LyricsController(this.cache, this.lyricsService, this.audio, this.hosts.lyrics);
  readonly libraryOps: LibraryMutationController =
    new LibraryMutationController(this.cache, this.audio, this.hosts.libraryMutation);
  readonly blocklist: BlocklistController =
    new BlocklistController(this.cache, this.audio, this.hosts.blocklist);
  readonly covers: CoverController =
    new CoverController(this.cache, this.audio, this.hosts.cover);
  readonly importer: ImportController = new ImportController(this.cache, this.hosts.importHost);
  readonly webdavImporter: WebDavImportController =
    new WebDavImportController(this.importer, this.hosts.webdavImport);
  @Trace readonly nasImporter: WebDavImportController =
    new WebDavImportController(this.importer, this.hosts.webdavImport, 'webdav-tab', true);
  readonly folderSync: MusicFolderSyncController =
    new MusicFolderSyncController(this.cache, this.importer, this.hosts.folderSync);
  readonly musicFolders: MusicFolderRegistry = new MusicFolderRegistry(this.cache, this.hosts.folderRegistry);
  readonly playlistManager: PlaylistController = new PlaylistController(this.cache, this.hosts.playlist);
  readonly cloudAudio: CloudAudioController = new CloudAudioController(this.cache, this.hosts.cloudAudio);
  readonly cloudCovers: CloudCoverController =
    new CloudCoverController(this.cache, this.audio, this.covers, this.hosts.cloudCover);
  readonly cloudLibrary: CloudLibraryController = new CloudLibraryController(
    this.cache, this.hosts.cloudLibrary, this.playStatsController, this.playlistManager,
    this.cloudAudio, this.cloudCovers, this.blocklist, this.covers, this.lyrics, this.libraryOps);
  readonly continuation: ContinuationController = new ContinuationController(
    this.hosts.continuation, this.continuationMatcher, this.blocklist, this.cloudAudio,
    this.cloudLibrary);
  readonly trackNumbers: TrackNumberController = new TrackNumberController(
    this.cache, () => this.songs, () => this.bumpLibraryVersion());

  /** 过渡性上下文：只�?VM 的私有状态委托给 host 工厂，不改变任何语义�?*/
  private buildHostContext(): PlayerHostContext {
    const ctx: PlayerHostContext = {
      getContext: (): common.UIAbilityContext | undefined => this.context,
      getUiContext: (): UIContext | undefined => this.uiContext,
      hasUiContext: (): boolean => this.uiContext !== undefined,
      isInitialized: (): boolean => this.initialized,
      isImporting: (): boolean => this.isImporting,
      isFolderSyncing: (): boolean => this.folderSyncing,
      isPlaying: (): boolean => this.isPlaying,
      isFavorite: (id: string): boolean => this.isFavorite(id),
      cloudAccountLoggedIn: (): boolean => this.cloudAccountLoggedIn(),
      showToast: (message: string, durationMs: number = TOAST_DEFAULT_MS): void => {
        this.showToast(message, durationMs);
      },

      getSongs: (): Song[] => this.songs,
      setSongs: (songs: Song[]): void => {
        this.songs = songs;
      },
      getPlaylists: (): Playlist[] => this.playlists,
      setPlaylists: (playlists: Playlist[]): void => {
        this.playlists = playlists;
      },
      songById: (id: string): Song | undefined => this.songById(id),
      getSongById: (id: string): Song | undefined => this.songById(id),
      currentSong: (): Song | undefined => this.currentSong(),
      getCurrentSong: (): Song | undefined => this.currentSong(),
      songAt: (index: number): Song => this.songs[index],
      indexOfId: (id: string): number => this.indexOfId(id),
      firstVisibleSongIndex: (): number => this.firstVisibleSongIndex(),
      selectHighlightedSongIfNeeded: (): void => this.selectHighlightedSongIfNeeded(),
      rebuildSongIndex: (): void => {
        this.rebuildSongIndex();
      },
      setSongIndexEntry: (id: string, index: number): void => {
        this.songIndex.set(id, index);
      },
      notifyMissingSongs: (count: number): void => this.notifyMissingSongs(count),
      rebuildPlaylistSongIds: (): void => {
        this.playlistManager.rebuildPlaylistSongIds();
      },
      removeIdsFromPlaylists: (ids: string[]): void => {
        this.playlistManager.removeIdsFromPlaylists(ids);
      },
      removeSongs: (ids: string[]): Promise<void> => this.libraryOps.removeSongs(ids),
      nextVisibleIndexIn: (songs: Song[], startIndex: number): number =>
        nearestVisibleIndex(songs, this.blockedIds, this.isCloudSongsHidden(), startIndex),
      isCloudSyncEnabled: (): boolean => cloudSyncService.isEnabled(),
      removeSongsForFolderSync: (ids: string[]): Promise<void> =>
        this.libraryOps.removeSongsForFolderSync(ids),
      removeCloudOnlyEntries: (ids: string[]): Promise<void> => this.libraryOps.removeCloudOnlyEntries(ids),
      publishImportedSong: (song: Song): void => {
        this.libraryOps.publishImportedSong(song);
      },
      applySort: (persist: boolean): void => {
        this.applySort(persist);
      },
      bumpLibraryVersion: (): void => {
        this.bumpLibraryVersion();
      },
      getLibraryVersion: (): number => this.libraryVersion,

      getCurrentIndex: (): number => this.currentIndex,
      setCurrentIndex: (index: number): void => {
        this.applyCurrentIndex(index);
      },
      getPlayMode: (): PlayModeType => this.playMode,
      getPlaybackSpeed: (): number => this.playbackSpeed,
      getPositionMs: (): number => this.positionMs,
      getDurationMs: (): number => this.durationMs,
      setPlaying: (playing: boolean): void => {
        this.isPlaying = playing;
      },
      setSeeking: (seeking: boolean): void => {
        this.isSeeking = seeking;
      },
      setPositionMs: (positionMs: number): void => {
        this.positionMs = positionMs;
      },
      setDurationMs: (durationMs: number): void => {
        this.durationMs = durationMs;
      },
      getPlayQueueIds: (): string[] => this.queue.ids,
      setPlayQueueIds: (ids: string[]): void => {
        this.queue.ids = ids;
        this.queueIds = ids.slice();
      },
      getQueueSignature: (): string => this.queue.ids.join('\u0001'),
      bumpQueueVersion: (): void => {
        this.queueIds = this.queue.ids.slice();
      },
      setQueueRemovedAt: (index: number): void => {
        this.queue.removedAt = index;
      },
      rebuildShuffleOrder: (): void => {
        this.libraryShuffle.rebuild(this.songs.length, this.currentIndex);
      },
      playIndex: (index: number): void => this.playIndex(index),
      pause: (): void => this.pause(),
      seekTo: (positionMs: number): void => this.seekTo(positionMs),
      next: (): void => this.next(),
      nextPlayableIndex: (index: number, step: number): number =>
        this.playbackNavigator.nextPlayableIndex(index, step),
      audioStop: (): Promise<void> => this.audio.stop(),
      isBlocked: (id: string): boolean => this.blocklist.isBlocked(id),
      saveProgress: (): void => {
        this.saveProgress();
      },
      restorePlayback: (index: number, song: Song, positionMs: number, playing: boolean,
        speed: number): void => {
        this.applyCurrentIndex(index);
        this.durationMs = song.durationMs;
        this.positionMs = positionMs;
        this.isPlaying = playing;
        this.isSeeking = false;
        this.resetPlayTracking(song.id);
        this.applyContinuationPlaybackSpeed(speed);
        this.audio.load(song, playing, positionMs);
        this.audio.setFavoriteState(this.isFavorite(song.id));
        this.lyrics.loadLyrics(song, false);
        this.covers.ensureCover(song, true);
        this.saveProgress();
        this.playerOpenSeq = Date.now();
      },

      getBlockedIds: (): string[] => this.blockedIds,
      setBlockedIds: (ids: string[]): void => {
        this.blockedIds = ids;
      },
      getPlaylistVersion: (): number => this.playlistVersion,
      bumpPlaylistVersion: (): void => {
        this.bumpPlaylistVersion();
      },
      applyBlockedStatesToNewSongs: (): void => {
        this.blocklist.applyBlockedStatesToNewSongs();
      },
      setAudioFavoriteState: (favorite: boolean): void => {
        this.audio.setFavoriteState(favorite);
      },

      getLyricsLines: (): LyricsLine[] => this.lyricsLines,
      getCurrentLyricIndex: (): number => this.currentLyricIndex,
      setLyricsLines: (lines: LyricsLine[]): void => {
        this.lyricsLines = lines;
        this.markLyricsDirtyIfBackgrounded();
        if (lines.length > 0) {
          this.lyricsCleared = false;
          this.lyricsFailed = false;
        }
      },
      setCurrentLyricIndex: (index: number): void => {
        this.currentLyricIndex = index;
      },
      setLyricsLoading: (loading: boolean): void => {
        this.lyricsLoading = loading;
      },
      setLyricsFailed: (failed: boolean): void => {
        this.lyricsFailed = failed;
      },
      setLyricsNoTimeline: (noTimeline: boolean): void => {
        this.lyricsNoTimeline = noTimeline;
      },
      setLyricsCleared: (cleared: boolean): void => {
        this.lyricsCleared = cleared;
      },
      setSaveAsPreparingLyrics: (value: boolean): void => {
        this.saveAsPreparingLyrics = value;
      },
      resetLyrics: (): void => {
        this.lyrics.resetState(false);
      },
      loadLyricsFromCache: (song: Song): void => {
        this.lyrics.loadLyricsFromCache(song);
      },
      bumpLyricsSourceVersion: (): void => {
        const song: Song | undefined = this.currentSong();
        if (song === undefined) {
          this.lyricsSourceSignature = '';
          return;
        }
        const source: LyricsSource = song.onlineOnly
          ? new LyricsSource('api', this.lyrics.onlineLyricsSource(song.id))
          : this.cache.getLyricsSource(song.id);
        this.lyricsSourceSignature = `${song.id}:${source.type}:${source.detail}`;
      },
      markCloudLyricsApplied: (songId: string): void => {
        this.cloudLyricsAppliedSongId = songId;
      },
      clearCloudLyricsApplied: (songId: string): void => {
        if (this.cloudLyricsAppliedSongId === songId) {
          this.cloudLyricsAppliedSongId = '';
        }
      },
      isCloudLyricsApplied: (songId: string): boolean =>
        this.cloudLyricsAppliedSongId === songId,

      bumpCoverVersion: (): void => {
        this.cloudCovers.bumpCoverVersion();
      },
      bumpCoverVersionNow: (): void => {
        this.bumpRevision(RevisionDomain.COVER);
      },
      getCloudCoverForSong: (song: Song): CoverFileRow | undefined => this.cloudCovers.cloudCoverForSong(song),
      prepareCoversForPublish: (songs: Song[]): Promise<CoverFileRow[]> =>
        this.cloudCovers.prepareCoversForPublish(songs),
      commitCoversForPublish: (rows: CoverFileRow[]): Promise<boolean> =>
        this.cloudCovers.commitCoversForPublish(rows),
      pushSongCovers: (force: boolean = false): void => {
        this.cloudCovers.pushSongCovers(force);
      },
      pauseCloudCoverQueue: (paused: boolean): void => {
        this.cloudCovers.setQueuePaused(paused);
      },
      onCoverRestoreResumed: (): void => {
        this.cloudCovers.onResumed();
      },
      uploadSongCoversAfterCoverFetch: (songs: Song[]): Promise<void> =>
        this.covers.uploadSongCoversAfterCoverFetch(songs),

      getCloudSourceFilterAvailable: (): boolean => this.cloudSourceFilterAvailable,
      setCloudSourceFilterAvailable: (available: boolean): void => {
        this.cloudSourceFilterAvailable = available;
        appUiState.cloudSourceFilterAvailable = available;
      },
      getCloudBadge: (): CloudBadgeUiState => this.cloudBadge,
      setCloudBadge: (state: CloudBadgeUiState): void => {
        this.cloudBadge = state;
      },
      getCloudAudioCount: (): number => this.cloudAudioCount,
      setCloudAudioCount: (count: number): void => {
        this.cloudAudioCount = count;
        appUiState.cloudAudioCount = count;
      },
      getCloudAudioBytes: (): number => this.cloudAudioBytes,
      setCloudAudioBytes: (bytes: number): void => {
        this.cloudAudioBytes = bytes;
        appUiState.cloudAudioBytes = bytes;
      },
      getCloudAudioBusy: (): boolean => this.cloudAudioBusy,
      setCloudAudioBusy: (busy: boolean): void => {
        this.cloudAudioBusy = busy;
      },
      getCloudAudioUploadingSongId: (): string => this.cloudAudioUploadingSongId,
      setCloudAudioUploadingSongId: (id: string): void => {
        this.cloudAudioUploadingSongId = id;
      },
      getCloudAudioDownloadingIds: (): string[] => this.cloudAudioDownloadingIds,
      setCloudAudioDownloadingIds: (ids: string[]): void => {
        this.cloudAudioDownloadingIds = ids;
        appUiState.cloudAudioDownloadingIds = ids.slice();
      },
      getAudioWifiOnlyEnabled: (): boolean => this.audioWifiOnlyEnabled,
      setAudioWifiOnlyEnabled: (enabled: boolean): void => {
        this.audioWifiOnlyEnabled = enabled;
      },
      getAutoUploadImportedEnabled: (): boolean => this.autoUploadImportedEnabled,
      setAutoUploadImportedEnabled: (enabled: boolean): void => {
        this.autoUploadImportedEnabled = enabled;
      },
      refreshCloudFileStatusFromDb: (): Promise<void> => this.cloudLibrary.refreshCloudFileStatusFromDb(),
      markCloudUploading: (rows: SongFileRow[]): void => {
        this.cloudLibrary.markCloudUploading(rows);
      },
      clearCloudUploadingForSongs: (songs: Song[]): void => {
        this.cloudLibrary.clearCloudUploadingForSongs(songs);
      },
      buildSongMetaRows: (): SongMetaRow[] => this.cloudLibrary.buildSongMetaRows(),
      buildSongMetaRowsForSongs: (songs: Song[]): SongMetaRow[] =>
        this.cloudLibrary.buildSongMetaRows(songs),
      mergeCloudPlayCounts: (metas: SongMetaRow[]): boolean => this.mergeCloudPlayCounts(metas),
      invalidateAccountCache: (): void => {
        PLAYER_CACHE_STATE.accountCacheValid = false;
      },
      pushPlaylistToCloud: (playlist: Playlist): Promise<void> => this.cloudLibrary.pushPlaylistToCloud(playlist),
      markPlaylistMembershipPending: (playlistId: string): void =>
        this.cloudLibrary.markPlaylistMembershipPending(playlistId),
      removePlaylistFromCloud: (id: string): Promise<void> => this.cloudLibrary.removePlaylistFromCloud(id),
      getNasConnectionIds: (): string[] => this.nasImporter.connections.map(
        (connection: WebDavConnection): string => connection.id),
      markNasConnectionsPending: (ids: string[]): void => {
        this.cloudLibrary.markNasConnectionsPending(ids);
      },
      removeNasConnectionState: (id: string): void => {
        this.cloudLibrary.onNasConnectionRemoved(id);
      },
      localCloudPlaylists: (): Playlist[] => this.cloudLibrary.localCloudPlaylists(),
      reloadPlaylistsFromCloud: (): Promise<void> => this.cloudLibrary.reloadPlaylistsFromCloud(),
      forceUploadNasConnections: (): Promise<number> =>
        this.webdavImporter.forceUploadConnections(),
      clearCloudStatusForKeys: (keys: string[]): void => {
        this.cloudLibrary.clearCloudStatusForKeys(keys);
      },
      autoUploadImportedSongs: (songs: Song[]): void => {
        this.cloudAudio.autoUploadImportedSongs(songs);
      },

      ensureNotificationPermission: (): Promise<boolean> => this.ensureNotificationPermission(),
      setFolderSyncing: (syncing: boolean): void => {
        this.folderSyncing = syncing;
      },
      getFolderUris: (): string[] => this.folderUris,
      setFolderUris: (uris: string[]): void => {
        this.folderUris = uris;
      },
      getFolderSyncUri: (): string => this.folderSyncUri,
      setFolderSyncUri: (uri: string): void => {
        this.folderSyncUri = uri;
      },
      getFolderSyncIndex: (): number => this.folderSyncIndex,
      setFolderSyncIndex: (index: number): void => {
        this.folderSyncIndex = index;
      },
      getFolderSyncTotal: (): number => this.folderSyncTotal,
      setFolderSyncTotal: (total: number): void => {
        this.folderSyncTotal = total;
      },
      getFolderSyncProcessed: (): number => this.folderSyncProcessed,
      setFolderSyncProcessed: (processed: number): void => {
        this.folderSyncProcessed = processed;
      },
      getFolderSyncScanned: (): number => this.folderSyncScanned,
      setFolderSyncScanned: (scanned: number): void => {
        this.folderSyncScanned = scanned;
      },
      getFolderSyncBaseCount: (): number => this.folderSyncBaseCount,
      setFolderSyncBaseCount: (count: number): void => {
        this.folderSyncBaseCount = count;
      },
      getFolderSyncAddedCount: (): number => this.folderSyncAddedCount,
      setFolderSyncAddedCount: (count: number): void => {
        this.folderSyncAddedCount = count;
      },
      getFolderSyncStartedAt: (): number => this.folderSyncStartedAt,
      setFolderSyncStartedAt: (value: number): void => {
        this.folderSyncStartedAt = value;
      },
      getFolderSyncProgressAt: (): number => this.folderSyncProgressAt,
      setFolderSyncProgressAt: (value: number): void => {
        this.folderSyncProgressAt = value;
      },
      getFolderSyncSession: (): number => this.folderSyncSession,
      setFolderSyncSession: (session: number): void => {
        this.folderSyncSession = session;
      },
      syncMusicFolder: (uri: string, showToast: boolean): Promise<void> =>
        this.folderSync.syncMusicFolder(uri, showToast),
      recoverStaleFolderState: (now: number): void => {
        this.recoverStaleFolderState(now);
      },

      setImporting: (importing: boolean): void => {
        this.isImporting = importing;
      }
    };
    return ctx;
  }

  private recoverStaleFolderState(now: number): void {
    this.musicFolders.recoverStalePicker(now);
    this.folderSync.recoverStaleSync(now);
  }
  private folderSyncStartedAt: number = 0;
  private folderSyncProgressAt: number = 0;
  private folderSyncSession: number = 0;

  /** 接续恢复任务版本：连续接续时旧任务不得再落到播放状态�?*/
  @Trace audioWifiOnlyEnabled: boolean = true;
  @Trace autoUploadImportedEnabled: boolean = true;
  @Trace cloudAudioBusy: boolean = false;
  /** 云端管理上传时当前正在处理的歌曲 ID�?*/
  @Trace cloudAudioUploadingSongId: string = '';
  /** 云端管理多选下载中尚未完成的歌�?ID�?*/
  @Trace cloudAudioDownloadingIds: string[] = [];
  /** 云角标整体快照；歌曲/歌单角标都从这里读取�?*/
  @Trace cloudBadge: CloudBadgeUiState = new CloudBadgeUiState();
  /** 是否显示全部/本地/云端来源切换�?*/
  @Trace cloudSourceFilterAvailable: boolean = false;
  /** 云端音频行统计；设置页“云端管理”直接读取�?*/
  @Trace cloudAudioCount: number = 0;
  @Trace cloudAudioBytes: number = 0;
  /** 已写入云�?playlists 同步表的歌单 id，不含收藏固定歌单�?*/
  /** 正在写入云端同步表的歌单 id�?*/
  /** 另存为时正在联网获取歌词，用于界面加载遮罩�?*/
  @Trace saveAsPreparingLyrics: boolean = false;
  private cloudPlayRequestId: number = 0;

  init(context: common.UIAbilityContext): void {
    if (this.releasePromise !== undefined) {
      const pending: Promise<void> = this.releasePromise;
      pending.then(() => {
        this.releasePromise = undefined;
        this.init(context);
      }).catch(() => {
        this.releasePromise = undefined;
        this.init(context);
      });
      return;
    }
    if (this.initialized || this.initializing) {
      return;
    }
    this.initializing = true;
    this.context = context;
    importNotificationService.init(context);
    cloudTransferNotificationService.init(context);
    backgroundTaskCoordinator.init(context);
    AccountService.init(context);
    // 云同步开关只依赖 preferences：先于曲库初始化加载，避免任一曲库步骤抛异常导致状态被跳过�?
    cloudSyncService.loadCachedState(context);
    try {
      this.cache.init(context);
      gripState.start();
      ShareService.cleanup(context);
      this.songs = this.cache.loadSongs();
      const songsOk: boolean = !this.cache.didSongsLoadFail();
      Logger.info('LibraryStartup',
        `loaded songs=${this.songs.length} loadFailed=${!songsOk}`);
      if (songsOk) {
        this.covers.normalizeCoverPaths();
      }
      this.rebuildSongIndex();
      this.playlists = this.cache.loadPlaylists();
      const playlistsOk: boolean = !this.cache.didPlaylistsLoadFail();
      if (songsOk && playlistsOk) {
        this.playlistManager.prunePlaylists();
        this.playlistManager.ensureFavoritesPlaylist(true);
      }
      else {
        // 读取失败时只保证内存里有收藏入口，绝不把空数据写回偏好�?
        this.playlistManager.ensureFavoritesPlaylist(false);
      }
      this.playlistManager.migratePlaylistIdsIfNeeded(playlistsOk);
      this.bumpPlaylistVersion();
      this.rebuildSongIndex();
      this.playlistManager.loadPlaylistMemberships();
      this.cloudCovers.initQueue();
      cloudSyncService.setSyncListener((syncedTables: string[]): void => {
        this.cloudLibrary.scheduleCloudSyncChanged();
        this.lyrics.onCloudSyncCompleted();
        this.webdavImporter.refreshConnections();
        const previousNasCount: number = this.nasImporter.connections.length;
        this.nasImporter.refreshConnections();
        if (this.nasImporter.connections.length !== previousNasCount) {
          this.nasConnectionsSeq++;
        }
        // 在同步完成回调内按本轮表快照立即判定，避免防抖后被后续单表同步覆盖全局状态。
        this.cloudLibrary.onCloudSyncSucceeded(syncedTables);
      });
      cloudSyncService.setSyncStatusListener(() => {
        this.cloudLibrary.updateSyncBadge();
      });
      cloudSyncService.setStateListener((recovered: boolean) => {
        this.audioWifiOnlyEnabled = cloudSyncService.audioWifiOnlyEnabled;
        this.autoUploadImportedEnabled = cloudSyncService.autoUploadImportedEnabled;
        this.cloudLibrary.refreshSourceFilterAvailable();
        if (recovered) {
          // 首轮读取失败后重试成功：补跑启动云同步，避免开关恢复但本轮不拉取�?
          this.cloudLibrary.pullPlaylistsFromCloud()
            .then(() => this.cloudLibrary.pullCloudAudioFromCloud())
            .catch((err: BusinessError) => {
              noteFailure('PlayerVM', 'restore cloud library after state reload', err);
            });
        }
      });
      this.audioWifiOnlyEnabled = cloudSyncService.audioWifiOnlyEnabled;
      this.autoUploadImportedEnabled = cloudSyncService.autoUploadImportedEnabled;
      this.cloudLibrary.refreshSourceFilterAvailable();
      if (this.cloudAccountLoggedIn()) {
        this.cloudLibrary.refreshCloudFileStatusFromDb().catch((err: BusinessError) => {
          noteFailure('PlayerVM', 'refreshCloudFileStatusFromDb', err);
        });
      }
      this.cache.setSongsChangedListener(() => {
        if (this.cloudLibrary.isRestoringLibrary()) {
          return;
        }
        this.cloudLibrary.pushSongMeta();
        this.cloudCovers.pushSongCovers();
      });
      this.cloudLibrary.pullPlaylistsFromCloud()
        .then(() => this.cloudLibrary.pullCloudAudioFromCloud())
        .catch((err: BusinessError) => {
          noteFailure('PlayerVM', 'initial cloud library pull', err);
        });
      this.cloudCovers.pushSongCovers(true);
      this.loadPlayStats();
      this.sortMode = sortModeFromNumber(this.cache.getNumber('sortMode', SongSortMode.ADDED_AT));
      this.sortAscending = this.cache.getBoolean('sortAsc', false);
      this.volumeBalance = this.cache.getBoolean('volumeBalance', false);
      this.volumeBalanceTarget = clampLoudnessTarget(
        this.cache.getNumber(VOLUME_BALANCE_TARGET_KEY, LOUDNESS_TARGET_STANDARD));
      this.desktopLyricEnabled = this.cache.getBoolean(DESKTOP_LYRIC_ENABLED_KEY, false);
      this.playWithOtherApps = this.cache.getBoolean(PLAY_WITH_OTHER_APPS_KEY, false);
      if (!this.cache.getBoolean('sortNewestFirstMigrated', false)) {
        this.sortAscending = false;
        this.cache.putBoolean('sortAsc', false);
        this.cache.putBoolean('sortNewestFirstMigrated', true);
      }
      this.applySort(false);
      this.playMode = modeFromNumber(this.cache.getNumber('playMode', PlayModeType.LIST));
      const savedPlaybackSpeed: number = this.cache.getNumber(PLAYBACK_SPEED_KEY, DEFAULT_PLAYBACK_SPEED);
      this.playbackSpeed = isPlaybackSpeedSupported(savedPlaybackSpeed)
        ? savedPlaybackSpeed : DEFAULT_PLAYBACK_SPEED;
      this.musicFolders.initialize();
      if (this.context !== undefined) {
        this.nasImporter.ensureOpen();
      }
      this.autoSyncFolderKeys = this.loadAutoSyncFolderKeys();
      const directSongs: Song[] = this.songs.filter((song: Song): boolean =>
        !song.cloudOnly && !this.cache.isOwnedAudioPath(song.filePath));
      if (directSongs.length > 0) {
        void SongSourceService.activateSongs(directSongs);
      }
      Logger.info('LibraryStartup', `folderUris=${this.folderUris.length}`);
      this.blocklist.initialize();
      const lastSongId: string = this.cache.getString('lastSongId', '');
      if (lastSongId.length > 0) {
        for (let i = 0; i < this.songs.length; i++) {
          if (this.songs[i].id === lastSongId) {
            if (!this.blocklist.isBlocked(lastSongId) &&
              (!this.songs[i].cloudOnly || !this.isCloudSongsHidden())) {
              this.applyCurrentIndex(i);
            }
            break;
          }
        }
      }
      if (this.currentIndex >= 0) {
        this.durationMs = this.songs[this.currentIndex].durationMs;
        const saved: number = this.cache.getNumber('lastPosition', 0);
        const restored: number = Math.max(0, Math.min(saved, this.durationMs));
        this.positionMs =
          this.durationMs > 0 && restored >= this.durationMs - PROGRESS_RESTORE_GUARD_MS ? 0 : restored;
        if (!this.songs[this.currentIndex].cloudOnly) {
          this.covers.ensureCover(this.songs[this.currentIndex], true);
        }
      }
      this.audio.init(context, this.buildCallbacks());
      this.audio.setPlayWithOtherApps(this.playWithOtherApps);
      this.audio.setDesktopLyricEnabled(this.desktopLyricEnabled);
      this.ensureDesktopLyricSupport();
      if (this.currentIndex >= 0) {
        const restoredSong: Song = this.songs[this.currentIndex];
        this.audio.setDisplaySong(restoredSong, this.isFavorite(restoredSong.id), true);
        this.lyrics.loadLyricsFromCache(restoredSong);
      }
      this.audio.setVolumeBalance(this.volumeBalance, this.currentSong(), this.volumeBalanceTarget);
      this.audio.setLoopMode(this.playMode);
      this.audio.setSpeed(this.playbackSpeed);
      if (this.currentIndex >= 0) {
        this.audio.setFavoriteState(this.isFavorite(this.songs[this.currentIndex].id));
      }
      this.libraryShuffle.rebuild(this.songs.length, this.currentIndex);
      this.initialized = true;
      // 后台补齐从未尝试过的歌曲封面，不阻塞启动�?
      this.covers.refreshMissingCovers(false);
      // 一次性清理历史截�?PNG，并自动重新补齐封面�?
      setTimeout(() => {
        this.covers.repairCorruptCovers().catch((err: BusinessError) => {
          Logger.warn('Cover', `repair corrupt covers failed: ${err.message}`);
        });
      }, COVER_INTEGRITY_SCAN_DELAY_MS);
      this.continuation.flushPending();
      this.flushCardCommands();
      this.importer.drainExternalImports();
      if (this.pendingForegroundAutoSync) {
        this.pendingForegroundAutoSync = false;
        this.scheduleAutoFolderSync();
      }
      // 首屏渲染后再异步校验缺失文件，避免逐首同步 IO 阻塞启动�?
      if (songsOk) {
        this.schedulePruneMissingSongs();
      }
    }
    catch (err) {
      this.initialized = false;
      this.pendingForegroundAutoSync = false;
      Logger.error('ViewModel',
        `init failed: ${(err as BusinessError).message} cloudStateLoaded=${cloudSyncService.isStateLoaded()}`);
    }
    finally {
      this.initializing = false;
    }
  }
  // ---------------- 桌面卡片命令 ----------------
  /** 卡片按钮入口：未初始化时排队，避免冷启动第一次点击无效�?*/
  handleCardCommand(command: string): void {
    this.cardCommands.handle(command);
  }
  private flushCardCommands(): void {
    this.cardCommands.flush();
  }

  // ---------------- 音乐库索引与统计 ----------------

  /** 首屏之后异步检查缺失文件，避免启动时逐首同步 access�?*/
  private schedulePruneMissingSongs(): void {
    setTimeout(() => {
      this.libraryOps.pruneMissingSongs().catch((err: BusinessError) => {
        Logger.warn('LibraryStartup', `async prune failed: ${err.message}`);
      });
    }, MISSING_PRUNE_DELAY_MS);
  }

  private notifyMissingSongs(count: number): void {
    if (count <= 0 || this.uiContext === undefined) {
      return;
    }
    try {
      this.showToast(I18n.plural('missing_song_count', count), TOAST_LONG_MS);
    } catch (err) {
      Logger.warn('Library', `missing toast failed: ${(err as BusinessError).message}`);
    }
  }

  private rebuildSongIndex(): void {
    this.songIndex.clear();
    for (let i = 0; i < this.songs.length; i++) {
      this.songIndex.set(this.songs[i].id, i);
    }
  }

  private indexOfId(id: string): number {
    const index: number | undefined = this.songIndex.get(id);
    if (index !== undefined && index >= 0 && index < this.songs.length && this.songs[index].id === id) {
      return index;
    }
    // 索引尚未建立或已过期时回退到线性查找，保证正确�?
    for (let i = 0; i < this.songs.length; i++) {
      if (this.songs[i].id === id) {
        return i;
      }
    }
    return -1;
  }

  /** 歌单结构变化：推�?@Trace 版本，歌单列�?详情据此重算�?*/
  private bumpPlaylistVersion(): void {
    this.bumpRevision(RevisionDomain.PLAYLIST);
  }

  private loadPlayStats(): void {
    this.playStatsController.load();
  }

  /** 云端 playCount 与本地统计取较大值，避免跨设备次数回退�?*/
  private mergeCloudPlayCounts(metas: SongMetaRow[]): boolean {
    const changed: boolean = this.playStatsController.mergeCloud(metas);
    if (changed) {
      if (this.sortMode === SongSortMode.RECENT || this.sortMode === SongSortMode.PLAY_COUNT) {
        this.applySort(false);
      }
      this.bumpLibraryVersion();
    }
    return changed;
  }

  /** 本机播放统计；无记录返回 undefined�?*/
  private combinedStatForSong(song: Song): PlayStat | undefined {
    return this.playStatsController.get(song);
  }

  private recordPlay(songId: string): void {
    if (this.playStatsController.recordPlay(songId)) {
      Logger.info('Stats', `counted ${songId} after ${this.listenedMs}ms`);
    }
  }

  /** 开始播放时只更新最近播放时间，不增加播放次数�?*/
  private markRecentPlay(songId: string): void {
    this.playStatsController.markRecent(songId);
  }
  /** 最近播�?播放次数排序时，统计变化后合并重排，避免逐首切歌都全库排序�?*/
  private applyStatsSortIfNeeded(countChanged: boolean): void {
    if (this.sortMode === SongSortMode.PLAY_COUNT) {
      if (!countChanged) {
        return;
      }
    } else if (this.sortMode !== SongSortMode.RECENT) {
      return;
    }
    PLAYER_CACHE_STATE.statsSortPending = true;
    if (!PLAYER_CACHE_STATE.libraryListVisible || PLAYER_CACHE_STATE.statsSortTimer >= 0) {
      return;
    }
    PLAYER_CACHE_STATE.statsSortTimer = setTimeout(() => {
      PLAYER_CACHE_STATE.statsSortTimer = -1;
      this.flushStatsSort();
    }, STATS_SORT_DEBOUNCE_MS);
  }

  private flushStatsSort(): void {
    if (!PLAYER_CACHE_STATE.statsSortPending || !PLAYER_CACHE_STATE.libraryListVisible) {
      return;
    }
    PLAYER_CACHE_STATE.statsSortPending = false;
    this.applySort(false);
    // 统计排序改变了可见顺序，需要让 Index 同步 LazyForEach 数据源�?
    this.bumpLibraryVersion();
  }

  /** 列表页是否可见：播放�?设置页停留时暂缓统计排序与列表重建�?*/
  setLibraryListVisible(visible: boolean): void {
    if (PLAYER_CACHE_STATE.libraryListVisible === visible) {
      return;
    }
    PLAYER_CACHE_STATE.libraryListVisible = visible;
    if (visible && PLAYER_CACHE_STATE.statsSortPending) {
      this.flushStatsSort();
    }
  }

  private resetPlayTracking(songId: string): void {
    this.listenedMs = 0;
    this.playStatsController.resetCounted();
    this.lastTickMs = -1;
    this.markRecentPlay(songId);
  }

  /** 自然播放结束时兜底判定，避免最后一�?timeUpdate 未达到阈值�?*/
  private finalizePlayCount(): void {
    if (this.onlineSong !== undefined) {
      return;
    }
    const song: Song | undefined = this.songs[this.currentIndex];
    if (song === undefined || this.playStatsController.isCounted()) {
      return;
    }
    const total: number = this.durationMs > 0 ? this.durationMs : song.durationMs;
    if (total > 0 && this.listenedMs >= total * PLAY_COUNT_COMPLETE_RATIO) {
      this.recordPlay(song.id);
    }
  }

  private buildCallbacks(): AudioCallbacks {
    const callbacks: AudioCallbacks = {
      onPlayingChange: (playing: boolean) => {
        this.isPlaying = playing;
        if (playing) {
          this.consecutivePlayFailures = 0;
        }
        else {
          this.lastTickMs = -1;
          this.saveProgress();
        }
      },
      onTime: (timeMs: number) => this.handleTime(timeMs),
      onDuration: (durationMs: number) => this.handleDuration(durationMs),
      onCompleted: () => this.handleCompleted(),
      onError: (message: string) => this.handlePlayError(message),
      onPlayCommand: () => {
        this.resume();
      },
      onPauseCommand: () => {
        this.pause();
      },
      onNextCommand: () => {
        this.next();
      },
      onPreviousCommand: () => {
        this.previous();
      },
      onSeekCommand: (timeMs: number) => {
        Logger.info('Seek', `system seek command=${timeMs}`);
        this.seekTo(timeMs);
      },
      onLoopModeCommand: (mode: PlayModeType, isTarget: boolean) => {
        this.applyLoopModeCommand(mode, isTarget);
      },
      onFavoriteCommand: (assetId: string) => {
        const song: Song | undefined = this.currentSong();
        if (song !== undefined && !song.onlineOnly && song.id === assetId) {
          this.toggleFavorite(assetId);
        }
      },
      onOutputDeviceChanged: (deviceName: string, isRemote: boolean): void => {
        Logger.info('Cast', `background output device=${deviceName} remote=${isRemote}`);
      },
      onCastError: (message: string): void => {
        Logger.warn('Cast', `background cast error: ${message}`);
      },
      onLoudnessLearned: (songId: string, gainDb: number, peak: number) => {
        const song: Song | undefined = this.songById(songId);
        if (song === undefined || song.onlineOnly) {
          return;
        }
        song.loudnessGainDb = gainDb;
        song.loudnessPeak = peak;
        song.loudnessReady = true;
        song.loudnessSource = 'measured-v2';
        this.currentLoudnessSongId = songId;
        this.currentLoudnessGainDb = gainDb;
        this.currentLoudnessPeak = peak;
        this.currentLoudnessReady = true;
        this.currentLoudnessSource = 'measured-v2';
        if (!this.cache.updateSongLoudness(song.id, gainDb, peak, true, 'measured-v2')) {
          this.covers.scheduleSaveSongs();
        }
      },
      onDesktopLyricEnabledChanged: (enabled: boolean): void => {
        this.syncDesktopLyricEnabledFromSystem(enabled);
      },
      onDesktopLyricApplyFailed: (targetEnabled: boolean): void => {
        this.handleDesktopLyricApplyFailed(targetEnabled);
      }
    };
    return callbacks;
  }

  /** 分享歌曲文件到系统分享面板；失败时提示，不影响当前播放�?*/
  async shareSong(song: Song): Promise<void> {
    if (!this.initialized || song.onlineOnly) {
      return;
    }
    if (!ShareService.isSupported()) {
      this.showToast(I18n.t('share_unsupported'), TOAST_DEFAULT_MS);
      return;
    }
    const context: common.UIAbilityContext | undefined = this.context;
    await SongSourceService.ensureAccess(song);
    if (context === undefined || !this.cache.hasFile(song.filePath)) {
      this.showToast(I18n.t('share_failed'), TOAST_DEFAULT_MS);
      return;
    }
    try {
      await ShareService.shareSong(context, song);
    } catch (err) {
      Logger.warn('Share', `share failed: ${(err as BusinessError).message}`);
      this.showToast(I18n.t('share_failed'), TOAST_DEFAULT_MS);
    }
  }

  /** 另存为：把音频与缓存歌词写入用户选择的本地文件夹�?*/
  async saveSongAs(song: Song): Promise<void> {
    if (!this.initialized || song.onlineOnly) {
      return;
    }
    if (!SongSaveService.isSupported()) {
      this.showToast(I18n.t('save_as_unsupported'), TOAST_DEFAULT_MS);
      return;
    }
    const context: common.UIAbilityContext | undefined = this.context;
    await SongSourceService.ensureAccess(song);
    if (context === undefined || !this.cache.hasFile(song.filePath)) {
      this.showToast(I18n.t('save_as_failed'), TOAST_DEFAULT_MS);
      return;
    }
    try {
      const lyrics: string = await this.lyrics.ensureLyricsForSave(song);
      const status: SongSaveStatus = await SongSaveService.saveAs(context, song, lyrics);
      if (status === SongSaveStatus.SAVED) {
        this.showToast(I18n.t('save_as_done'), TOAST_DEFAULT_MS);
      } else if (status === SongSaveStatus.SAVED_AUDIO_ONLY) {
        this.showToast(I18n.t('save_as_audio_only'), TOAST_DEFAULT_MS);
      }
    } catch (err) {
      Logger.warn('Save', `save as failed: ${(err as BusinessError).message}`);
      this.showToast(I18n.t('save_as_failed'), TOAST_DEFAULT_MS);
    }
  }

  // ---------------- 应用接续 ----------------

  /** 源端生成接续快照；无当前歌曲或尚未初始化时返�?undefined�?*/
  createContinuationSnapshot(): ContinuationSnapshot | undefined {
    if (this.onlineSong !== undefined) {
      return undefined;
    }
    return this.continuation.createSnapshot();
  }

  /** 源端迁移前暂停并保存进度，避免目标设备接续后双端同时出声�?*/
  pauseForContinuation(): void {
    this.continuation.pauseForContinuation();
  }

  /**
   * 目标端恢复接续：本地命中直接恢复；cloudOnly 下载后恢复；
   * 本地无条目且账号已登录时，从云端候选回退匹配�?
   */
  applyContinuation(snapshot: ContinuationSnapshot): void {
    this.continuation.apply(snapshot);
  }

  // ---------------- 播放控制 ----------------

  toggle(): void {
    if (this.onlineSong !== undefined) {
      if (!this.audio.hasPlayer()) {
        void this.startOnlineTarget(this.onlineSong, this.positionMs > 0 ? this.positionMs : 0);
        return;
      }
      this.audio.toggle();
      return;
    }
    if (this.songs.length === 0) {
      this.showToast(I18n.t('no_songs_imported'), TOAST_DEFAULT_MS);
      return;
    }
    if (this.currentIndex < 0) {
      this.playIndex(0);
      return;
    }
    if (!this.audio.hasPlayer()) {
      const song: Song = this.songs[this.currentIndex];
      if (song.cloudOnly) {
        const requestId: number = ++this.cloudPlayRequestId;
        this.downloadCloudOnlySong(song, requestId).catch((err: BusinessError) => {
          noteFailure('PlayerVM', 'downloadCloudOnlySong on play', err);
        });
        return;
      }
      this.resetPlayTracking(song.id);
      // 先 load：AudioService.load 会同步 resetForLoad 清空旧歌词，再写新歌词。
      this.audio.load(song, true, this.positionMs);
      this.audio.setFavoriteState(this.isFavorite(song.id));
      this.lyrics.loadLyrics(song, false);
      return;
    }
    this.audio.toggle();
  }

  resume(): void {
    if (this.onlineSong !== undefined) {
      if (!this.audio.hasPlayer()) {
        void this.startOnlineTarget(this.onlineSong, this.positionMs > 0 ? this.positionMs : 0);
        return;
      }
      this.audio.play();
      return;
    }
    if (this.currentIndex < 0) {
      if (this.songs.length > 0) {
        this.playIndex(0);
      }
      return;
    }
    if (!this.audio.hasPlayer()) {
      const song: Song = this.songs[this.currentIndex];
      if (song.cloudOnly) {
        const requestId: number = ++this.cloudPlayRequestId;
        this.downloadCloudOnlySong(song, requestId).catch((err: BusinessError) => {
          noteFailure('PlayerVM', 'downloadCloudOnlySong on resume', err);
        });
        return;
      }
      this.resetPlayTracking(song.id);
      this.audio.load(song, true, this.positionMs);
      this.audio.setFavoriteState(this.isFavorite(song.id));
      this.lyrics.loadLyrics(song, false);
      return;
    }
    this.audio.play();
  }

  pause(): void {
    this.audio.pause();
  }

  /** 播放失败：跳下一首，连续失败达到曲库数量后停止，避免死循环�?*/
  private handlePlayError(message: string): void {
    if (this.onlineSong !== undefined) {
      this.consecutivePlayFailures++;
      const failedSong: Song = this.onlineSong;
      this.showToast(message, TOAST_DEFAULT_MS);
      setTimeout(() => {
        if (this.onlineSong === undefined || this.onlineSong.id !== failedSong.id) {
          return;
        }
        if (this.consecutivePlayFailures <= 2 && this.onlineQueue.count() > 1) {
          if (!this.nextOnline()) {
            this.isPlaying = false;
          }
        } else {
          this.isPlaying = false;
        }
      }, PLAY_FAILURE_RETRY_DELAY_MS);
      return;
    }
    this.consecutivePlayFailures++;
    const canSkip: boolean = this.songs.length > 1 && this.consecutivePlayFailures < this.songs.length;
    try {
      this.showToast(canSkip ? I18n.t('playback_failed_skip') : message, TOAST_DEFAULT_MS);
    }
    catch (err) {
      Logger.warn('Player', `error toast failed: ${(err as BusinessError).message}`);
    }
    if (!canSkip) {
      this.isPlaying = false;
      return;
    }
    const failedIndex: number = this.currentIndex;
    const failedId: string = failedIndex >= 0 && failedIndex < this.songs.length
      ? this.songs[failedIndex].id : '';
    if (failedId.length > 0 && this.queue.ids.length > 0) {
      const queueIndex: number = this.queue.ids.indexOf(failedId);
      if (queueIndex >= 0) {
        this.queue.removedAt = queueIndex;
        this.queue.ids = this.queue.ids.filter((id: string) => id !== failedId);
        this.queueIds = this.queue.ids.slice();
      }
    }
    setTimeout(() => {
      if (this.consecutivePlayFailures >= this.songs.length || this.songs.length === 0) {
        return;
      }
      if (this.currentIndex !== failedIndex) {
        return;
      }
      if (this.queue.ids.length > 0) {
        this.next();
        return;
      }
      if (this.currentIndex < 0) {
        return;
      }
      const nextIndex: number = failedIndex >= 0 ? (failedIndex + 1) % this.songs.length : 0;
      this.playIndex(this.playbackNavigator.nextPlayableIndex(nextIndex, 1));
    }, PLAY_FAILURE_RETRY_DELAY_MS);
  }

  playIndex(index: number): void {
    if (index < 0 || index >= this.songs.length) {
      return;
    }
    this.leaveOnlineMode();
    const target: Song = this.songs[index];
    if (target.cloudOnly) {
      const requestId: number = ++this.cloudPlayRequestId;
      this.downloadCloudOnlySong(target, requestId).catch((err: BusinessError) => {
        noteFailure('PlayerVM', 'downloadCloudOnlySong on playIndex', err);
      });
      return;
    }
    this.cloudPlayRequestId++;
    this.queue.removedAt = -1;
    // 新曲目进入加载即视为播放态，避免暂停时切歌徽标先显示播放再切换为暂停
    this.isPlaying = true;
    this.applyCurrentIndex(index);
    if (this.playMode === PlayModeType.SHUFFLE) {
      this.libraryShuffle.ensure(this.songs.length, this.currentIndex);
      this.libraryShuffle.updateCursorFromIndex(index);
    }
    const song: Song = this.songs[index];
    this.positionMs = 0;
    this.durationMs = song.durationMs;
    this.isSeeking = false;
    this.resetPlayTracking(song.id);
    this.saveProgress();
    // 提前预热播控中心与根层背景共用的大图解码，缩短切歌后封面就绪时间
    if (song.coverPath.length > 0) {
      this.cache.loadCover(song.coverPath).catch((err: BusinessError) => {
        Logger.warn('Cover', `warm cover failed: ${err.message}`);
      });
    }
    this.audio.load(song, true, 0);
    this.audio.setFavoriteState(this.isFavorite(song.id));
    this.lyrics.loadLyrics(song, false);
    this.covers.ensureCover(song);
    if (this.prefetchCloudNextEnabled) {
      this.prefetchNextCloudSong();
    }
  }

  next(): void {
    if (this.onlineSong !== undefined) {
      if (!this.nextOnline()) {
        this.showToast(this.onlineQueue.count() === 0
          ? I18n.t('queue_empty') : I18n.t('queue_last_song'), TOAST_SHORT_MS);
      }
      return;
    }
    this.playbackNavigator.next();
  }

  /** 强制切到上一首；用于滑动切歌，不按播放进度回到开头�?*/
  previousTrack(): void {
    if (this.onlineSong !== undefined) {
      this.previousOnline();
      return;
    }
    this.playbackNavigator.previousTrack();
  }

  /** 预览下一首，不改变当前播放、队列或随机游标�?*/
  peekNextSong(): Song | undefined {
    if (this.onlineSong !== undefined) {
      return this.onlineQueue.peek(1, this.playMode);
    }
    return this.playbackNavigator.peekNextSong();
  }

  /** 预览上一首，不改变当前播放、队列或随机游标�?*/
  peekPreviousSong(): Song | undefined {
    if (this.onlineSong !== undefined) {
      return this.onlineQueue.peek(-1, this.playMode);
    }
    return this.playbackNavigator.peekPreviousSong();
  }

  previous(): void {
    if (this.onlineSong !== undefined) {
      if (this.positionMs > PREVIOUS_RESTART_THRESHOLD_MS) {
        this.seekTo(0);
        return;
      }
      if (!this.previousOnline()) {
        this.showToast(this.onlineQueue.count() === 0
          ? I18n.t('queue_empty') : I18n.t('queue_first_song'), TOAST_SHORT_MS);
      }
      return;
    }
    this.playbackNavigator.previous();
  }

  // ---------------- 播放队列 ----------------

  /**
  * 歌单播放队列（仅存歌�?id）�?
  * 为空时按音乐库顺序播放；currentIndex 始终指向音乐库，保证封面/歌词/实况窗等逻辑不变�?
  */
  private queue: PlaybackQueue = new PlaybackQueue();
  private prefetchCloudNextEnabled: boolean = false;
  private readonly playbackNavigator: PlaybackNavigator =
    new PlaybackNavigator(this.hosts.playbackNavigator, this.queue, this.libraryShuffle);

  clearPlayQueue(): void {
    this.queue.clear();
    this.prefetchCloudNextEnabled = false;
    this.queueIds = this.queue.ids.slice();
  }

  /** 用户主动清空队列：列表保持空态，直到重新点歌或重新入队�?*/
  clearPlayQueueByUser(): void {
    this.queue.clearByUser();
    this.prefetchCloudNextEnabled = false;
    this.queueIds = this.queue.ids.slice();
  }

  /** 用户主动清空 NAS 在线队列：当前歌曲继续播放，之后下一首只提示不再切歌。 */
  clearOnlineQueueByUser(): void {
    if (this.onlineSong === undefined) {
      return;
    }
    this.onlineQueue.clear();
    this.onlineQueueVersion++;
  }

  /** 全部播放一组歌曲（文件�?歌手/专辑分组）�?*/
  playSongs(songs: Song[]): boolean {
    if (songs.length === 0) {
      return false;
    }
    this.prefetchCloudNextEnabled = true;
    this.applySongQueue(songs);
    this.playIndex(this.indexOfId(songs[0].id));
    return true;
  }

  /** 从一组歌曲中的指定一首开始播放；队列按传入顺序�?*/
  playSongsFrom(songs: Song[], songId: string): boolean {
    if (songs.length === 0) {
      return false;
    }
    const index: number = this.indexOfId(songId);
    if (index < 0) {
      return false;
    }
    this.prefetchCloudNextEnabled = false;
    this.applySongQueue(songs);
    this.playIndex(index);
    return true;
  }

  private applySongQueue(songs: Song[]): void {
    const ids: string[] = [];
    for (let i = 0; i < songs.length; i++) {
      ids.push(songs[i].id);
    }
    this.queue.setIds(ids);
    this.queueIds = this.queue.ids.slice();
  }

  /** NAS 远端在线播放：队列来自当前可见目录，只保留音频。 */
  playNasOnline(songs: Song[], startId: string): boolean {
    let target: Song | undefined = undefined;
    for (let i = 0; i < songs.length; i++) {
      if (songs[i].id === startId) {
        target = songs[i];
        break;
      }
    }
    if (target === undefined) {
      this.showToast(I18n.t('online_playback_unavailable'), TOAST_DEFAULT_MS);
      return false;
    }
    if (this.nasImporter.isSelfSignedTls(target.remoteConnectionId)) {
      this.showToast(I18n.t('webdav_stream_self_signed_unsupported'), TOAST_DEFAULT_MS);
      return false;
    }
    if (!this.onlineQueue.setSongs(songs, startId)) {
      this.showToast(I18n.t('online_playback_unavailable'), TOAST_DEFAULT_MS);
      return false;
    }
    const current: Song | undefined = this.onlineQueue.current();
    if (current === undefined) {
      this.showToast(I18n.t('online_playback_unavailable'), TOAST_DEFAULT_MS);
      return false;
    }
    this.cloudPlayRequestId++;
    this.queue.removedAt = -1;
    this.consecutivePlayFailures = 0;
    this.applyCurrentIndex(-1);
    this.setOnlineSong(current);
    this.isPlaying = true;
    this.positionMs = 0;
    this.durationMs = 0;
    this.isSeeking = false;
    this.lyrics.resetState(false);
    this.audio.setFavoriteState(false);
    void this.startOnlineTarget(current, 0);
    return true;
  }

  isOnlinePlayback(): boolean {
    return this.onlineSong !== undefined;
  }

  /** 保存 NAS 在线条目封面；仅落缓存文件，不写入本地封面索引。 */
  async saveOnlineCover(songId: string, pixelMap: image.PixelMap): Promise<string> {
    return await this.cache.saveOnlineCover(songId, pixelMap);
  }

  /** 在线元数据补全封面后刷新使用封面的可见组件。 */
  notifyOnlineCoverChanged(): void {
    this.bumpRevision(RevisionDomain.COVER);
  }

  private setOnlineSong(song: Song): void {
    this.onlineSong = song;
    this.onlineQueueVersion++;
    this.backgroundSongVersion++;
  }

  private async startOnlineTarget(song: Song, startPosition: number): Promise<void> {
    const token: number = ++this.onlineSessionToken;
    const source: WebDavStreamSource | undefined =
      await this.nasImporter.resolveStreamSource(song.remoteConnectionId, song.sourcePath);
    if (token !== this.onlineSessionToken || this.onlineSong === undefined ||
      this.onlineSong.id !== song.id) {
      return;
    }
    if (source === undefined || source.url.length === 0) {
      this.isPlaying = false;
      this.showToast(I18n.t('online_playback_unavailable'), TOAST_DEFAULT_MS);
      return;
    }
    if (source.allowSelfSigned && source.url.startsWith('https://')) {
      this.isPlaying = false;
      this.showToast(I18n.t('webdav_stream_self_signed_unsupported'), TOAST_DEFAULT_MS);
      return;
    }
    this.audio.setFavoriteState(false);
    await this.audio.loadOnline(song, source, true, startPosition);
  }

  private playOnlineIndex(index: number): void {
    const song: Song | undefined = this.onlineQueue.setIndex(index);
    if (song === undefined) {
      return;
    }
    this.setOnlineSong(song);
    this.isPlaying = true;
    this.positionMs = 0;
    this.durationMs = 0;
    this.isSeeking = false;
    void this.lyrics.loadLyrics(song, false);
    this.audio.setFavoriteState(false);
    void this.startOnlineTarget(song, 0);
  }

  private nextOnline(): boolean {
    const next: Song | undefined = this.onlineQueue.next(this.playMode);
    if (next === undefined) {
      return false;
    }
    this.setOnlineSong(next);
    this.isPlaying = true;
    this.positionMs = 0;
    this.durationMs = 0;
    this.isSeeking = false;
    void this.lyrics.loadLyrics(next, false);
    this.audio.setFavoriteState(false);
    void this.startOnlineTarget(next, 0);
    return true;
  }

  private previousOnline(): boolean {
    const previous: Song | undefined = this.onlineQueue.previous(this.playMode);
    if (previous === undefined) {
      return false;
    }
    this.setOnlineSong(previous);
    this.isPlaying = true;
    this.positionMs = 0;
    this.durationMs = 0;
    this.isSeeking = false;
    void this.lyrics.loadLyrics(previous, false);
    this.audio.setFavoriteState(false);
    void this.startOnlineTarget(previous, 0);
    return true;
  }

  private leaveOnlineMode(): void {
    this.onlineSessionToken++;
    this.onlineSong = undefined;
    this.onlineQueue.clear();
    this.onlineQueueVersion++;
  }

  private nextQueueSongForPrefetch(): Song | undefined {
    if (this.queue.ids.length === 0) {
      return undefined;
    }
    const currentId: string = this.currentIndex >= 0 && this.currentIndex < this.songs.length
      ? this.songs[this.currentIndex].id : '';
    if (currentId.length === 0) {
      return undefined;
    }
    const id: string | undefined = this.queue.prefetchNextId(currentId,
      this.playMode === PlayModeType.SEQUENCE, this.playMode === PlayModeType.SHUFFLE,
      this.queue.ids.join('\u0001'), (id: string): boolean => this.indexOfId(id) >= 0 && !this.blocklist.isBlocked(id));
    if (id === undefined) {
      return undefined;
    }
    const target: number = this.indexOfId(id);
    return target >= 0 ? this.songs[target] : undefined;
  }

  private prefetchNextCloudSong(): void {
    if (!this.prefetchCloudNextEnabled) {
      return;
    }
    const next: Song | undefined = this.nextQueueSongForPrefetch();
    if (next === undefined || next.cloudOnly === false || next.cloudPath.length === 0) {
      return;
    }
    if (!this.cloudAccountLoggedIn()) {
      return;
    }
    this.cloudAudio.ensureCloudSongDownloaded(next.id, true).catch((err: BusinessError) => {
      Logger.warn('Player', `prefetch cloud song failed: ${err.message}`);
    });
  }

  /** 队列为空时按当前可见歌曲生成队列，供删除/排序使用�?*/
  private ensureQueueMaterialized(): void {
    const visible: Song[] = this.queue.ids.length > 0 || this.queue.clearedByUser
      ? [] : this.visibleSongs();
    const ids: string[] = [];
    for (let i = 0; i < visible.length; i++) {
      ids.push(visible[i].id);
    }
    if (this.queue.ensure(ids)) {
      this.queueIds = this.queue.ids.slice();
    }
  }

  removeFromQueue(songId: string): void {
    if (this.onlineSong !== undefined) {
      if (this.onlineQueue.remove(songId)) {
        this.onlineQueueVersion++;
      }
      return;
    }
    this.ensureQueueMaterialized();
    const current: Song | undefined = this.currentSong();
    const currentId: string = current !== undefined ? current.id : '';
    if (this.queue.remove(songId, currentId)) {
      this.queueIds = this.queue.ids.slice();
    }
  }

  /** 按歌�?ID 播放；用于队列面板等只持有复制对象的场景�?*/
  playSongById(songId: string): boolean {
    if (this.onlineSong !== undefined) {
      const onlineIndex: number = this.onlineQueue.indexOf(songId);
      if (onlineIndex >= 0) {
        this.playOnlineIndex(onlineIndex);
        return true;
      }
    }
    const index: number = this.indexOfId(songId);
    if (index < 0 || this.blocklist.isBlocked(songId)) {
      return false;
    }
    this.playIndex(index);
    return true;
  }

  /** 从歌单中的指定歌曲开始播放，保留歌单队列�?*/
  playPlaylistSong(playlistId: string, songId: string): boolean {
    const songs: Song[] = this.playlistSongs(playlistId);
    if (songs.length === 0) {
      return false;
    }
    const index: number = this.indexOfId(songId);
    if (index < 0) {
      return false;
    }
    const ids: string[] = [];
    for (let i = 0; i < songs.length; i++) {
      ids.push(songs[i].id);
    }
    this.prefetchCloudNextEnabled = false;
    this.queue.setIds(ids);
    this.queueIds = this.queue.ids.slice();
    this.playIndex(index);
    return true;
  }

  /** 设为本首播放：把歌曲插到当前播放之后�?*/
  playNextInQueue(songId: string): boolean {
    if (this.onlineSong !== undefined) {
      return false;
    }
    if (songId.length === 0 || this.blocklist.isBlocked(songId) || this.indexOfId(songId) < 0) {
      return false;
    }
    this.ensureQueueMaterialized();
    const currentSong: Song | undefined = this.songs[this.currentIndex];
    const currentId: string = currentSong !== undefined ? currentSong.id : '';
    if (songId === currentId) {
      // 当前歌曲已经在播放，不把它从队列中抽出来插到队首�?
      return true;
    }
    this.queue.insertNext(songId, currentId);
    this.queueIds = this.queue.ids.slice();
    return true;
  }
  /** 歌曲是否已在当前播放队列中（队列为空且未被清空时，音乐库本身就是隐式队列）�?*/
  isInPlayQueue(songId: string): boolean {
    if (songId.length === 0) {
      return false;
    }
    if (this.onlineSong !== undefined) {
      return this.onlineQueue.indexOf(songId) >= 0;
    }
    if (this.queue.ids.length > 0) {
      return this.queue.contains(songId);
    }
    if (this.queue.clearedByUser) {
      return false;
    }
    return this.indexOfId(songId) >= 0 && !this.blocklist.isBlocked(songId);
  }

  /** 追加到播放队列末尾；已在队列中时不重复添加�?*/
  addToQueueEnd(songId: string): boolean {
    if (this.onlineSong !== undefined) {
      return false;
    }
    if (songId.length === 0 || this.blocklist.isBlocked(songId) || this.indexOfId(songId) < 0) {
      return false;
    }
    this.ensureQueueMaterialized();
    if (this.queue.contains(songId)) {
      return true;
    }
    this.queue.addEnd(songId);
    this.queueIds = this.queue.ids.slice();
    return true;
  }

  beginSeek(): void {
    this.isSeeking = true;
    this.scheduleSeekEnd(SEEK_IDLE_TIMEOUT_MS);
  }

  seekTo(timeMs: number): void {
    const target: number = Math.max(0, Math.min(timeMs, this.durationMs));
    this.positionMs = target;
    this.isSeeking = true;
    if (this.audio.hasPlayer()) {
      this.audio.seek(target);
    }
    this.lyrics.syncLineIndex(target);
    this.saveProgress();
    // 防抖：拖动结束后短时间内忽略 timeUpdate，避免进度条回跳
    this.scheduleSeekEnd(SEEK_RESUME_DEBOUNCE_MS);
  }

  /** 点击歌词行：定位到该行时间，并把高亮锁定到该行�?*/
  seekToLyricLine(lineIndex: number, startTime: number): void {
    this.seekTo(startTime);
    this.lyrics.selectLine(lineIndex);
  }

  private scheduleSeekEnd(delayMs: number): void {
    if (this.seekTimer >= 0) {
      clearTimeout(this.seekTimer);
    }
    this.seekTimer = setTimeout(() => {
      this.isSeeking = false;
      this.seekTimer = -1;
    }, delayMs);
  }

  /** 只累计真实播放推进的时间；拖动进度造成的大跳跃不计入�?*/
  private accumulatePlayTime(timeMs: number): void {
    if (!this.isPlaying || this.playStatsController.isCounted()) {
      this.lastTickMs = timeMs;
      return;
    }
    const delta: number = timeMs - this.lastTickMs;
    if (this.lastTickMs >= 0 && delta > 0 && delta <= PLAY_TICK_MAX_DELTA_MS) {
      this.listenedMs += delta;
    }
    this.lastTickMs = timeMs;
    const song: Song | undefined = this.songs[this.currentIndex];
    if (song === undefined) {
      return;
    }
    const total: number = this.durationMs > 0 ? this.durationMs : song.durationMs;
    if (total > 0 && this.listenedMs >= total * PLAY_COUNT_COMPLETE_RATIO) {
      this.recordPlay(song.id);
    }
  }

  private handleTime(timeMs: number): void {
    if (this.isSeeking) {
      return;
    }
    const now: number = Date.now();
    if (!this.isPlaying || now - this.lastUiPositionAt >= UI_POSITION_INTERVAL_MS) {
      this.lastUiPositionAt = now;
      this.positionMs = timeMs;
    }
    this.accumulatePlayTime(timeMs);
    this.lyrics.syncLineIndex(timeMs);
    const saveNow: number = Date.now();
    if (saveNow - this.lastSaveTime > PLAY_PROGRESS_SAVE_INTERVAL_MS) {
      this.lastSaveTime = saveNow;
      this.saveProgress();
    }
  }

  private handleDuration(durationMs: number): void {
    if (durationMs <= 0) {
      return;
    }
    this.durationMs = durationMs;
    if (this.lyricsNoTimeline && this.lyricsLines.length > 0) {
      this.lyrics.retimeForDuration(durationMs);
    }
  }

  private isOggFamily(song: Song): boolean {
    const candidates: string[] = [song.sourcePath, song.filePath, song.cloudPath];
    for (let i = 0; i < candidates.length; i++) {
      const extension: string = SongInfoService.extension(candidates[i]);
      if (extension === 'OGG' || extension === 'OPUS' || extension === 'OGA') {
        return true;
      }
    }
    return false;
  }

  private handleCompleted(): void {
    // 等 AVPlayer 的 stateChange 回调先返回，再切歌/重播，避免在回调里释放当前播放器
    setTimeout(() => {
      if (this.onlineSong !== undefined) {
        if (!this.nextOnline()) {
          this.isPlaying = false;
          this.positionMs = this.durationMs;
        }
        return;
      }
      if (this.songs.length === 0) {
        return;
      }
      this.finalizePlayCount();
      if (this.playMode === PlayModeType.SINGLE) {
        const song: Song | undefined = this.songs[this.currentIndex];
        if (song !== undefined) {
          this.resetPlayTracking(song.id);
          if (this.isOggFamily(song)) {
            this.positionMs = 0;
            this.isSeeking = false;
            void this.audio.load(song, true, 0);
            return;
          }
        }
        this.audio.play();
        return;
      }
      if (this.playMode === PlayModeType.SHUFFLE) {
        this.next();
        return;
      }
      if (this.playMode === PlayModeType.LIST) {
        this.next();
        return;
      }
      if (this.queue.ids.length > 0) {
        const currentId: string = this.currentIndex >= 0 && this.currentIndex < this.songs.length
          ? this.songs[this.currentIndex].id : '';
        const pos: number = this.queue.ids.indexOf(currentId);
        if (pos < 0 || pos < this.queue.ids.length - 1) {
          this.playbackNavigator.playQueueStep(1);
        }
        else {
          // 顺序播放：队列最后一首自然结束后停在末尾
          this.isPlaying = false;
          this.positionMs = this.durationMs;
          this.saveProgressAtStart();
        }
        return;
      }
      if (this.currentIndex < this.songs.length - 1) {
        const nextIndex: number = this.playbackNavigator.nextPlayableIndex(this.currentIndex + 1, 1);
        if (nextIndex >= 0) {
          this.playIndex(nextIndex);
          return;
        }
      }
      // 顺序播放：最后一首自然结束后停在末尾，不自动回到第一�?
      this.isPlaying = false;
      this.positionMs = this.durationMs;
      this.saveProgressAtStart();
    }, 0);
  }

  // ---------------- 播放模式 ----------------

  setPlayMode(mode: PlayModeType): void {
    this.playMode = mode;
    if (mode === PlayModeType.SHUFFLE) {
      this.libraryShuffle.rebuild(this.songs.length, this.currentIndex);
    }
    this.cache.putNumber('playMode', mode);
    this.audio.setLoopMode(mode);
    try {
      this.showToast(I18n.t(playModeKey(mode)), TOAST_SHORT_MS);
    }
    catch (err) {
      Logger.warn('Player', `mode toast failed: ${(err as BusinessError).message}`);
    }
  }

  cyclePlayMode(): void {
    this.setPlayMode(nextPlayMode(this.playMode));
  }

  /** 预埋倍速：仅接受七档固定值；全局持久化，后续 UI 直接调用。 */
  setPlaybackSpeed(speed: number): void {
    if (!isPlaybackSpeedSupported(speed)) {
      Logger.warn('Player', `unsupported playback speed=${speed}`);
      return;
    }
    if (this.playbackSpeed === speed) {
      return;
    }
    this.playbackSpeed = speed;
    this.cache.putNumber(PLAYBACK_SPEED_KEY, speed);
    this.audio.setSpeed(speed);
  }

  /** 接续恢复倍速：非法值回落默认档；同步 UI、持久化与音频服务（prepared 后生效）。 */
  private applyContinuationPlaybackSpeed(speed: number): void {
    const restored: number = normalizeContinuationPlaybackSpeed(speed);
    this.playbackSpeed = restored;
    this.cache.putNumber(PLAYBACK_SPEED_KEY, restored);
    this.audio.setSpeed(restored);
  }

  /**
  * 播控中心循环模式按钮�?
  * setTargetLoopMode 给出系统指定模式，直接应用；
  * setLoopMode 给出当前模式，由应用切到下一个�?
  */
  private applyLoopModeCommand(mode: PlayModeType, isTarget: boolean): void {
    if (isTarget) {
      if (mode !== this.playMode) {
        this.setPlayMode(mode);
      }
      return;
    }
    if (mode === this.playMode) {
      this.cyclePlayMode();
    }
    else {
      this.setPlayMode(mode);
    }
  }

  // ---------------- 设置 ----------------

  clearCache(): number {
    // 先中止在途歌词请求，避免清空后又被写回�?
    this.lyrics.resetForCacheClear();
    this.covers.resetForCacheClear();

    const freed: number = this.cache.clearAll();
    for (let i = 0; i < this.songs.length; i++) {
      // 重新解析封面路径；内嵌封面源仍在音频文件内，稍后会自动重新提取。
      this.songs[i].coverPath = this.cache.resolveCoverPath(this.songs[i]);
    }
    this.cache.saveSongs(this.songs);
    this.cloudCovers.bumpCoverVersion();
    // 清理后立即重建缓存：全库封面后台补齐，当前歌曲歌词重新加载。
    this.covers.refreshMissingCovers();
    this.lyrics.ensureLyricsForCurrent();
    return freed;
  }

  getCacheSize(): number {
    return this.cache.getLyricsCacheSize() + this.cache.getCoverCacheSize();
  }


  /**
  */
  private cloudAccountLoggedIn(): boolean {
    if (!PLAYER_CACHE_STATE.accountCacheValid) {
      PLAYER_CACHE_STATE.cachedAccountLoggedIn = AccountService.load().isLoggedIn() &&
        cloudSyncService.isStateLoaded() && cloudSyncService.isEnabled();
      PLAYER_CACHE_STATE.accountCacheValid = true;
    }
    return PLAYER_CACHE_STATE.cachedAccountLoggedIn;
  }

  private async downloadCloudOnlySong(song: Song, requestId: number): Promise<void> {
    await backgroundTaskCoordinator.retainOnDemandTransfer();
    try {
      const success: boolean = await this.cloudAudio.ensureCloudSongDownloaded(song.id);
      if (!success || requestId !== this.cloudPlayRequestId) {
        return;
      }
      const index: number = this.indexOfId(song.id);
      if (index >= 0) {
        this.playIndex(index);
      }
    } finally {
      void backgroundTaskCoordinator.releaseOnDemandTransfer();
    }
  }

  /** �?UI/即时判定：直接读取收藏歌单，避免 @Computed 在同批次写入后读到旧值�?*/
  isFavorite(songId: string): boolean {
    const playlist: Playlist | undefined = this.playlistManager.getPlaylist(FAVORITE_PLAYLIST_ID);
    return playlist !== undefined && playlist.songIds.indexOf(songId) >= 0;
  }

  /** UI 收藏判定：读�?@Trace playlistVersion 建立渲染依赖，再直接查收藏歌单�?*/
  isFavoriteForUi(songId: string): boolean {
    this.playlistVersion;
    return this.isFavorite(songId);
  }

  /** 切换收藏状态，返回切换后是否已收藏�?*/
  toggleFavorite(songId: string): boolean {
    const target: Song | undefined = this.songById(songId);
    if (target !== undefined && target.onlineOnly) {
      return false;
    }
    const playlist: Playlist | undefined = this.playlistManager.getPlaylist(FAVORITE_PLAYLIST_ID);
    if (playlist === undefined) {
      return false;
    }
    const wasFavorite: boolean = playlist.songIds.indexOf(songId) >= 0;
    if (wasFavorite) {
      this.playlistManager.removeSongsFromPlaylist(FAVORITE_PLAYLIST_ID, [songId]);
    } else {
      this.playlistManager.addSongsToPlaylist(FAVORITE_PLAYLIST_ID, [songId]);
    }
    if (this.currentIndex >= 0 && this.currentIndex < this.songs.length &&
      this.songs[this.currentIndex].id === songId) {
      this.audio.setFavoriteState(!wasFavorite);
    }
    return !wasFavorite;
  }

  songById(id: string): Song | undefined {
    const index: number = this.indexOfId(id);
    if (index >= 0) {
      return this.songs[index];
    }
    const current: Song | undefined = this.onlineSong;
    if (current !== undefined && current.id === id) {
      return current;
    }
    const onlineSongs: Song[] = this.onlineQueue.all();
    for (let i = 0; i < onlineSongs.length; i++) {
      if (onlineSongs[i].id === id) {
        return onlineSongs[i];
      }
    }
    return undefined;
  }

  /** 当前播放歌曲；在线模式返回远端 Song，否则返回本地曲库当前项。 */
  currentSong(): Song | undefined {
    if (this.onlineSong !== undefined) {
      return this.onlineSong;
    }
    if (this.currentIndex < 0 || this.currentIndex >= this.songs.length) {
      return undefined;
    }
    return this.songs[this.currentIndex];
  }

  /** 歌曲累计完整播放次数（本�?+ 其他设备）�?*/
  playCount(songId: string): number {
    const song: Song | undefined = this.songById(songId);
    if (song !== undefined && song.onlineOnly) {
      return 0;
    }
    if (song === undefined) {
      const stat: PlayStat | undefined = this.playStatsController.statForKey(songId);
      return stat !== undefined ? stat.count : 0;
    }
    const stat: PlayStat | undefined = this.combinedStatForSong(song);
    return stat !== undefined ? stat.count : 0;
  }

  /** 音乐库中未被屏蔽的歌曲；云同步关�?未登录时同时排除 cloudOnly。每次按当前状态计算�?*/
  visibleSongs(): Song[] {
    return this.computeVisibleSongs();
  }

  private computeVisibleSongs(): Song[] {
    // 直接读取 @Trace blockedIds / 云端状态：屏蔽名单或登录状态变化时派生列表必须失效�?
    return deriveVisibleSongs(this.songs, this.blockedIds, this.isCloudSongsHidden());
  }

  /** 云同步关�?未登录时，cloudOnly 歌曲只保留数据，不参与展示、队列与点播�?*/
  isCloudSongsHidden(): boolean {
    // 读取 @Trace 云端状态建�?UI 依赖：登�?开关变化后可见歌曲列表自动重算�?
    const stateLoaded: boolean = appUiState.cloudSyncStateLoaded;
    const syncEnabled: boolean = appUiState.cloudSyncEnabled;
    if (!stateLoaded || !syncEnabled) {
      return true;
    }
    return !this.cloudAccountLoggedIn();
  }

  /** 关闭云同步时清理不可用的当前云歌曲；仅手动关闭路径调用，退出登录仍�?purge�?*/
  handleCloudSyncDisabled(): void {
    const song: Song | undefined = this.currentSong();
    if (song === undefined || !song.cloudOnly) {
      return;
    }
    this.audio.stop().catch((err: BusinessError) => {
      Logger.warn('Player', `stop hidden cloud song failed: ${err.message}`);
    });
    this.isPlaying = false;
    this.isSeeking = false;
    this.positionMs = 0;
    this.durationMs = 0;
    this.lyrics.resetState(false);
    this.cache.putString('lastSongId', '');
    this.cache.putNumber('lastPosition', 0);
    this.applyCurrentIndex(-1);
    Logger.info('Player', 'cleared hidden cloud-only current song after cloud sync disabled');
  }

  /** 当前歌曲列表（排序后）首个可见歌曲下标；空库或全部屏蔽时返回 -1�?*/
  private firstVisibleSongIndex(): number {
    for (let i = 0; i < this.songs.length; i++) {
      if (!this.blocklist.isBlocked(this.songs[i].id)) {
        return i;
      }
    }
    return -1;
  }

  /** 首次有歌且没有当前歌曲时，选中当前高亮（列表首行可见）歌曲；只设为当前，不自动播放�?*/
  private selectHighlightedSongIfNeeded(): void {
    if (this.onlineSong !== undefined) {
      return;
    }
    Logger.info('MINI_DEBUG', `select begin index=${this.currentIndex} songs=${this.songs.length}`);
    if (this.currentIndex >= 0 && this.currentIndex < this.songs.length) {
      Logger.info('MINI_DEBUG', 'select skipped: current song already valid');
      return;
    }
    const visible: Song[] = this.visibleSongs();
    if (visible.length === 0) {
      Logger.info('MINI_DEBUG', 'select skipped: no visible songs');
      return;
    }
    const index: number = this.indexOfId(visible[0].id);
    if (index < 0) {
      Logger.info('MINI_DEBUG', `select skipped: index missing for ${visible[0].id}`);
      return;
    }
    this.applyCurrentIndex(index);
    this.positionMs = 0;
    this.durationMs = this.songs[index].durationMs;
    this.isSeeking = false;
    this.isPlaying = false;
    this.lyrics.loadLyricsFromCache(this.songs[index]);
    this.saveProgress();
    Logger.info('MINI_DEBUG',
      `select result index=${index} song=${this.songs[index].id} title=${this.songs[index].title}`);
    Logger.info('ViewModel',
      `selected first visible song after library filled: ${this.songs[index].id}`);
  }

  /** 当前播放队列：有歌单队列时按队列顺序，否则为音乐库顺序。每次按当前状态计算�?*/
  currentQueueSongs(): Song[] {
    if (this.onlineSong !== undefined) {
      return this.onlineQueue.all();
    }
    return this.computeQueueSongs();
  }

  private computeQueueSongs(): Song[] {
    return deriveQueueSongs(this.queue.ids, this.queue.clearedByUser, this.computeVisibleSongs(),
      (id: string): Song | undefined => this.songById(id),
      new Set<string>(this.blockedIds), this.isCloudSongsHidden());
  }

  playlistSongs(id: string): Song[] {
    const playlist: Playlist | undefined = this.playlistManager.getPlaylist(id);
    if (playlist === undefined) {
      return [];
    }
    return derivePlaylistSongs(playlist.songIds,
      (songId: string): Song | undefined => this.songById(songId),
      (songId: string): boolean => this.blocklist.isBlocked(songId),
      this.isCloudSongsHidden());
  }

  // ---------------- 歌单管理 ----------------

  /** 改变排序方式并持久化；当前播放歌曲通过 id 重新定位�?*/
  sortSongs(mode: SongSortMode, ascending: boolean): void {
    // 用户主动排序优先：取消待执行的统计重排，避免 1.2s 后又被旧统计顺序覆盖�?
    if (PLAYER_CACHE_STATE.statsSortTimer >= 0) {
      clearTimeout(PLAYER_CACHE_STATE.statsSortTimer);
      PLAYER_CACHE_STATE.statsSortTimer = -1;
    }
    PLAYER_CACHE_STATE.statsSortPending = false;
    this.sortMode = mode;
    this.sortAscending = ascending;
    this.applySort(true);
    // 排序即改变可见顺序，通知 Index 同步数据源，避免 LazyForEach 保持旧顺序�?
    this.bumpLibraryVersion();
  }

  /** 设置页“平衡歌曲音量”开关：持久化并立即作用于当前歌曲�?*/
  setVolumeBalance(enabled: boolean): void {
    if (this.volumeBalance === enabled) {
      return;
    }
    this.volumeBalance = enabled;
    this.cache.putBoolean('volumeBalance', enabled);
    this.audio.setVolumeBalance(enabled, this.currentSong(), this.volumeBalanceTarget);
  }

  /** 响度目标档位：持久化；开启时立即按新目标重算当前歌曲。 */
  setVolumeBalanceTarget(targetLufs: number): void {
    const target: number = clampLoudnessTarget(targetLufs);
    if (this.volumeBalanceTarget === target) {
      return;
    }
    this.volumeBalanceTarget = target;
    this.cache.putNumber(VOLUME_BALANCE_TARGET_KEY, target);
    if (this.volumeBalance) {
      this.audio.setVolumeBalanceTarget(target, this.currentSong());
    }
  }

  /** 下拉菜单：0=关闭；1/2/3=弱/标准/强。 */
  setVolumeBalanceMode(modeIndex: number): void {
    if (modeIndex <= 0) {
      this.setVolumeBalance(false);
      return;
    }
    const target: number | undefined = loudnessModeTarget(modeIndex);
    if (target === undefined) {
      return;
    }
    this.setVolumeBalanceTarget(target);
    this.setVolumeBalance(true);
  }

  /** 查询系统桌面歌词支持；不支持时关闭并隐藏设置项；失败下次设置页重试。 */
  ensureDesktopLyricSupport(): void {
    if (this.desktopLyricSupportChecked) {
      return;
    }
    this.audio.isDesktopLyricSupported().then((supported: boolean | undefined) => {
      if (supported === undefined) {
        return;
      }
      this.desktopLyricSupported = supported;
      this.desktopLyricSupportChecked = true;
      if (!supported && this.desktopLyricEnabled) {
        this.setDesktopLyricEnabled(false);
      }
    }).catch((err: BusinessError) => {
      noteFailure('PlayerVM', 'desktop lyric support', err);
    });
  }

  setDesktopLyricEnabled(enabled: boolean): void {
    if (this.desktopLyricEnabled !== enabled) {
      this.desktopLyricEnabled = enabled;
      this.cache.putBoolean(DESKTOP_LYRIC_ENABLED_KEY, enabled);
      this.audio.setDesktopLyricEnabled(enabled);
    }
    this.notifyDesktopLyricUi();
  }

  /** 允许和其他应用同时播放：持久化并立即更新应用音频会话并发模式。 */
  setPlayWithOtherApps(enabled: boolean): void {
    if (this.playWithOtherApps === enabled) {
      return;
    }
    this.playWithOtherApps = enabled;
    this.cache.putBoolean(PLAY_WITH_OTHER_APPS_KEY, enabled);
    this.audio.setPlayWithOtherApps(enabled);
  }

  isFolderAutoSyncEnabled(uri: string): boolean {
    return this.autoSyncFolderKeys.indexOf(MusicFolderService.dedupKey(uri)) >= 0;
  }

  /** 逐文件夹自动同步开关：当前仅持久化设置，自动同步逻辑后续接入。 */
  setFolderAutoSyncEnabled(uri: string, enabled: boolean): void {
    const key: string = MusicFolderService.dedupKey(uri);
    const index: number = this.autoSyncFolderKeys.indexOf(key);
    if (enabled === (index >= 0)) {
      return;
    }
    const next: string[] = this.autoSyncFolderKeys.slice();
    if (enabled) {
      next.push(key);
    } else {
      next.splice(index, 1);
    }
    this.autoSyncFolderKeys = next;
    this.cache.putString(AUTO_SYNC_FOLDER_KEYS_KEY, JSON.stringify(next));
  }

  /** 文件夹确认已从列表移除后清理其自动同步状态；仍在列表时不动。 */
  pruneFolderAutoSyncKey(uri: string): void {
    const key: string = MusicFolderService.dedupKey(uri);
    for (let i = 0; i < this.folderUris.length; i++) {
      if (MusicFolderService.dedupKey(this.folderUris[i]) === key) {
        return;
      }
    }
    this.setFolderAutoSyncEnabled(uri, false);
  }

  private loadAutoSyncFolderKeys(): string[] {
    const raw: string = this.cache.getString(AUTO_SYNC_FOLDER_KEYS_KEY, '');
    if (raw.length === 0) {
      return [];
    }
    try {
      const parsed: string[] = JSON.parse(raw) as string[];
      if (!Array.isArray(parsed)) {
        return [];
      }
      const list: string[] = [];
      for (let i = 0; i < parsed.length; i++) {
        const key: string = parsed[i];
        if (key.length > 0 && list.indexOf(key) < 0) {
          list.push(key);
        }
      }
      return list;
    } catch (err) {
      Logger.warn('ViewModel', `read autoSyncFolderKeys failed: ${(err as BusinessError).message}`);
      return [];
    }
  }

  /** 歌词菜单注册开关镜像回调；菜单关闭时传 undefined 注销。 */
  setDesktopLyricUiListener(listener: (() => void) | undefined): void {
    this.desktopLyricUiListener = listener;
  }

  private notifyDesktopLyricUi(): void {
    if (this.desktopLyricUiListener !== undefined) {
      this.desktopLyricUiListener();
    }
  }

  /** 系统侧 enabled 变化：同步开关并持久化；AudioService 已更新自身状态。 */
  private syncDesktopLyricEnabledFromSystem(enabled: boolean): void {
    if (this.desktopLyricEnabled === enabled) {
      return;
    }
    this.desktopLyricEnabled = enabled;
    this.cache.putBoolean(DESKTOP_LYRIC_ENABLED_KEY, enabled);
    if (enabled) {
      this.desktopLyricSupported = true;
      this.desktopLyricSupportChecked = true;
    }
    this.notifyDesktopLyricUi();
  }

  /** AudioService 应用开关失败：回滚 UI/持久化，并提示用户重试。 */
  private handleDesktopLyricApplyFailed(targetEnabled: boolean): void {
    if (this.desktopLyricEnabled !== targetEnabled) {
      return;
    }
    this.desktopLyricEnabled = !targetEnabled;
    this.cache.putBoolean(DESKTOP_LYRIC_ENABLED_KEY, !targetEnabled);
    this.showToast(I18n.t('desktop_lyrics_toggle_failed'), TOAST_DEFAULT_MS);
    this.notifyDesktopLyricUi();
  }

  private applySort(persist: boolean): void {
    const currentId: string = this.currentIndex >= 0 && this.currentIndex < this.songs.length
      ? this.songs[this.currentIndex].id : '';
    const sorted: Song[] = sortSongsWith(this.songs, this.sortMode, this.sortAscending,
      (song: Song): PlayStat | undefined => this.combinedStatForSong(song));
    this.songs = sorted;
    this.rebuildSongIndex();
    if (currentId.length > 0) {
      this.applyCurrentIndex(this.indexOfId(currentId), true);
    }
    // 随机播放顺序依赖歌曲下标：排序后按需重建，避免每次排序都�?O(n) 洗牌�?
    this.libraryShuffle.invalidate();
    if (persist) {
      this.cache.saveSongs(this.songs);
      this.cache.putNumber('sortMode', this.sortMode);
      this.cache.putBoolean('sortAsc', this.sortAscending);
    }
  }

  /** 按指定方式排序一组歌曲并返回新数组，不修改曲库顺序（二级页局部排序）�?*/
  sortSongList(songs: Song[], mode: SongSortMode, ascending: boolean): Song[] {
    return deriveSortedSongs(songs, mode, ascending,
      (song: Song): PlayStat | undefined => this.combinedStatForSong(song));
  }

  // ---------------- 进度 ----------------

  private saveProgress(): void {
    if (this.onlineSong !== undefined) {
      return;
    }
    const song: Song | undefined = this.songs[this.currentIndex];
    if (song === undefined) {
      return;
    }
    this.cache.putString('lastSongId', song.id);
    this.cache.putNumber('lastPosition', this.positionMs);
  }

  /** 自然播完：界面停留在末尾，但记住下次从头开始�?*/
  private saveProgressAtStart(): void {
    if (this.onlineSong !== undefined) {
      return;
    }
    const song: Song | undefined = this.songs[this.currentIndex];
    if (song === undefined) {
      return;
    }
    this.cache.putString('lastSongId', song.id);
    this.cache.putNumber('lastPosition', 0);
  }

  private scheduleAutoFolderSync(): void {
    if (this.autoSyncTimer >= 0) {
      return;
    }
    this.autoSyncTimer = setTimeout(() => {
      this.autoSyncTimer = -1;
      this.runAutoFolderSync();
    }, AUTO_FOLDER_SYNC_START_DELAY_MS);
  }

  private cancelScheduledAutoFolderSync(): void {
    if (this.autoSyncTimer >= 0) {
      clearTimeout(this.autoSyncTimer);
      this.autoSyncTimer = -1;
    }
  }

  private runAutoFolderSync(): void {
    if (!this.initialized || this.folderSyncing || this.isImporting) {
      return;
    }
    const now: number = Date.now();
    if (now - this.lastAutoFolderSyncAttemptAt < AUTO_FOLDER_SYNC_MIN_INTERVAL_MS) {
      return;
    }
    const uris: string[] = [];
    for (let i = 0; i < this.folderUris.length; i++) {
      if (this.isFolderAutoSyncEnabled(this.folderUris[i])) {
        uris.push(this.folderUris[i]);
      }
    }
    if (uris.length === 0) {
      return;
    }
    this.lastAutoFolderSyncAttemptAt = now;
    this.folderAutoSyncing = true;
    Logger.info('ViewModel', `auto sync folders=${uris.length}`);
    void this.folderSync.syncMusicFoldersAuto(uris)
      .catch((err: BusinessError) => {
        noteFailure('ViewModel', 'auto sync folders', err);
      })
      .finally(() => {
        this.folderAutoSyncing = false;
      });
  }

  onBackground(): void {
    this.appForeground = false;
    this.pendingForegroundAutoSync = false;
    this.cancelScheduledAutoFolderSync();
    this.audio.setAppForeground(false);
    gripState.stop();
    if (!this.initialized) {
      return;
    }
    this.saveProgress();
  }

  onForeground(): void {
    // 先取走后台期间的歌词脏标记，再恢复前台状态：只有歌词真的变化过才重建列表。
    const rebuildNeeded: boolean = this.lyricsDirtyWhileBackground;
    this.lyricsDirtyWhileBackground = false;
    this.appForeground = true;
    // 长锁屏后上一轮云同步可能卡死：先放弃无进展的旧同步，恢复 UI 与可重试状态�?
    cloudSyncService.recoverIfStalled();
    this.audio.setAppForeground(true);
    this.notifyDesktopLyricUi();
    // 锁屏/后台自动切歌时，视图暂停期间收到的 lyricsLines 通知不会被消费，
    // 歌词页 List 会停留在旧歌曲的渲染行。普通回前台只重新居中；
    // 只有后台歌词脏标记为真时才请求歌词页卸载/重挂列表，避免每次回前台都闪烁。
    this.requestLyricsRecenter();
    if (rebuildNeeded) {
      this.requestLyricsRebuild();
    }
    setTimeout(() => {
      this.requestLyricsRecenter();
    }, LYRIC_RECENTER_RETRY_DELAY_MS);
    setTimeout(() => {
      this.requestLyricsRecenter();
    }, LYRIC_RECENTER_RETRY_LONG_MS);
    if (!this.initialized) {
      this.pendingForegroundAutoSync = true;
      return;
    }
    gripState.start();
    this.audio.syncState();
    // 后台期间可能错过云端变更通知：回到前台按节流静默补拉。
    this.cloudLibrary.refreshLibraryFromCloudOnForeground();
    this.scheduleAutoFolderSync();
  }

  /**
   * 请求歌词页刷新本地歌词镜像并重新居中当前行。
   * LyricsPage 监听 lyricsRecenterSeq，收到后用最新 lyricsLines 就地更新歌词行。
   */
  requestLyricsRecenter(): void {
    this.lyricsRecenterSeq++;
  }

  /** 后台期间歌词内容变化时置脏：回前台只需补一次列表重建。 */
  private markLyricsDirtyIfBackgrounded(): void {
    if (!this.appForeground) {
      this.lyricsDirtyWhileBackground = true;
    }
  }

  /** 后台期间歌词发生变化时请求重建列表；普通回前台与页面切换不会触发。 */
  requestLyricsRebuild(): void {
    this.lyricsRebuildSeq++;
  }

  /** 页面重新可见：通知已打开的歌词菜单重读系统桌面歌词开关，并请求歌词页刷新/居中。 */
  onPageShown(): void {
    this.notifyDesktopLyricUi();
    this.requestLyricsRecenter();
  }

  async release(): Promise<void> {
    if (this.releasePromise !== undefined) {
      return this.releasePromise;
    }
    const wasInitialized: boolean = this.initialized;
    this.initialized = false;
    this.pendingForegroundAutoSync = false;
    this.folderAutoSyncing = false;
    this.cancelScheduledAutoFolderSync();
    this.lastAutoFolderSyncAttemptAt = 0;
    importNotificationService.cancel();
    void cloudTransferNotificationService.cancel();
    await backgroundTaskCoordinator.setImportActive(false);
    await backgroundTaskCoordinator.setSyncActive(false);
    await backgroundTaskCoordinator.setCloudTransferActive(false);
    await backgroundTaskCoordinator.resetOnDemandTransfers();
    const release: Promise<void> = this.doRelease(wasInitialized);
    this.releasePromise = release;
    try {
      await release;
    }
    finally {
      this.releasePromise = undefined;
    }
  }
  private async doRelease(wasInitialized: boolean): Promise<void> {
    if (wasInitialized) {
      this.saveProgress();
    }
    cloudSyncService.setSyncStatusListener(undefined);
    gripState.stop();
    this.covers.flushPendingSave();
    this.cloudCovers.dispose();
    this.cloudLibrary.dispose();
    this.lyricsService.release();
    await this.audio.release();
    await this.cache.flush();
  }
}
