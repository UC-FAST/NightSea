import { UNKNOWN_ARTIST, UNKNOWN_ALBUM } from '../common/Constants';
import {
  collectAlbums,
  collectArtists,
  filterUnblockedSongs,
  songsForIds
} from '../common/SongCollections';
import { common } from '@kit.AbilityKit';
import { UIContext } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { withTimeout } from '../common/AsyncTimeout';
import { showAppToast } from '../common/Toast';
import { Song, SongSortMode, sortModeFromNumber } from '../model/Song';
import { ContinuationSnapshot } from '../model/ContinuationSnapshot';
import { PlayStat } from '../model/PlayStat';
import { BlockedState } from '../model/BlockedState';
import { FAVORITE_PLAYLIST_ID, FAVORITE_PLAYLIST_NAME, Playlist } from '../model/Playlist';
import { sortSongsWith } from '../common/SongSorting';
import { modeFromNumber, nextPlayMode, PlayModeType, playModeKey } from '../model/PlayMode';
import { LyricsLine } from '../model/Lyrics';
import { AudioCallbacks, AudioService } from '../service/AudioService';
import { CacheService, LyricsSource } from '../service/CacheService';
import { CardCommandController } from './controllers/CardCommandController';
import { PlayStatsController } from './controllers/PlayStatsController';
import { ContinuationMatcher } from './controllers/ContinuationMatcher';
import { ContinuationController, ContinuationHost } from './controllers/ContinuationController';
import { LyricsController, LyricsHost } from './controllers/LyricsController';
import { LibraryMutationController, LibraryMutationHost } from './controllers/LibraryMutationController';
import { BlocklistController, BlocklistHost } from './controllers/BlocklistController';
import { CoverController, CoverHost } from './controllers/CoverController';
import { ImportController, ImportHost } from './controllers/ImportController';
import { MusicFolderRegistry, FolderRegistryHost } from './controllers/MusicFolderRegistry';
import { MusicFolderSyncController, FolderSyncHost } from './controllers/MusicFolderSyncController';
import { PlaylistController, PlaylistHost } from './controllers/PlaylistController';
import { CloudAudioController, CloudAudioHost } from './controllers/CloudAudioController';
import { CloudCoverController, CloudCoverHost } from './controllers/CloudCoverController';
import { CloudLibraryController, CloudLibraryHost } from './controllers/CloudLibraryController';
import { backgroundTaskCoordinator } from '../service/BackgroundTaskCoordinator';
import { importNotificationService } from '../service/ImportNotificationService';
import { cloudTransferNotificationService } from '../service/CloudTransferNotificationService';
import { LyricsService } from '../service/LyricsService';
import { ShareService } from '../service/ShareService';
import { SongSaveService, SongSaveStatus } from '../service/SongSaveService';
import { TOAST_DEFAULT_MS, TOAST_LONG_MS, TOAST_SHORT_MS } from '../common/Timing';
import { I18n } from '../common/I18n';
import { AccountService } from '../service/AccountService';
import { cloudSyncService } from '../service/CloudSyncService';
import { SongMetaRow } from '../model/SongMetaRow';
import { PlaybackQueue } from './PlaybackQueue';
import { LibraryShuffle } from './LibraryShuffle';
import { PlaybackNavigator, PlaybackNavigatorHost } from './controllers/PlaybackNavigator';
import { SongFileRow } from '../model/SongFileRow';
import { CoverFileRow } from '../model/CoverFileRow';

const PLAY_PROGRESS_SAVE_INTERVAL_MS: number = 5000;
/** 播放统计排序合并间隔：避免每首歌开始都全库重排并触发列表重建。 */
const STATS_SORT_DEBOUNCE_MS: number = 1200;
const PLAY_TICK_MAX_DELTA_MS: number = 1500;
/** 进度 UI 刷新间隔：timeUpdate 默认 100ms，无需每次都重建进度组件。 */
const UI_POSITION_INTERVAL_MS: number = 200;
const PLAY_COUNT_COMPLETE_RATIO: number = 0.75;
const MISSING_PRUNE_DELAY_MS: number = 800;
/** 首帧后才扫描历史封面，避免启动阶段集中读文件。 */
const COVER_INTEGRITY_SCAN_DELAY_MS: number = 1500;
const PLAY_FAILURE_RETRY_DELAY_MS: number = 800;
const SEEK_IDLE_TIMEOUT_MS: number = 2000;
const SEEK_RESUME_DEBOUNCE_MS: number = 400;
const PROGRESS_RESTORE_GUARD_MS: number = 1000;
const NOTIFICATION_PROMPT_SUPPRESSED: string = 'notificationPromptSuppressed';
/** 文件夹同步无进度心跳的最长时间（扫描大目录可能较慢）。 */
/** 文件选择器用户取消时返回的错误码，不提示失败。 */

/**
 * 渲染路径派生缓存。
 *
 * 必须是普通类（不能加 @Observed），且放在模块级而不是 @Observed PlayerViewModel 的实例属性：
 * 行渲染/滚动回调里写入缓存时不能触发 V1 状态通知，否则会与 @Watch 重入形成栈溢出。
 */
class NightSeaPlayerCacheState {
  favoriteIds: Set<string> = new Set<string>();
  playlistCacheSource: Playlist[] | undefined = undefined;
  playlistVersionAtCache: number = -1;
  accountCacheValid: boolean = false;
  cachedAccountLoggedIn: boolean = false;
  visibleSongs: Song[] = [];
  visibleSongsKey: string = '';
  queueSongs: Song[] = [];
  queueSongsKey: string = '';
  statsSortTimer: number = -1;
  statsSortPending: boolean = false;
  libraryListVisible: boolean = true;
}

/** 模块级渲染缓存：不能被 V1 观察，避免 UI 读取派生列表时触发 @Watch 重入。 */
const PLAYER_CACHE_STATE: NightSeaPlayerCacheState = new NightSeaPlayerCacheState();

/**
 * 播放状态唯一来源。
 *
 * 使用 @Observed 单例：Index 持有 @State vm，四个页面/组件用 @ObjectLink 引用同一实例，
 * 避免各页面各自维护一份状态导致不同步；属性变化由 V1 状态管理自动刷新 UI。
 */
@Observed
export class PlayerViewModel {
  private static readonly instance: PlayerViewModel = new PlayerViewModel();
  private uiContext: UIContext | undefined = undefined;

  setUIContext(ui: UIContext): void {
    this.uiContext = ui;
    this.importer.flushPendingExternalToast();
    this.continuation.flushToast();
  }

  /**
   * UI 首次挂载后重新绑定音频回调。
   * 卡片冷启动可能在无 Index 的情况下完成 init，此时 AudioService 捕获的是原始实例；
   * 通过 @State 代理调用本方法后，回调改由代理触发，播放进度/状态才能刷新界面。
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
    this.audio.setVolumeBalance(this.volumeBalance, this.currentSong());
    Logger.info('ViewModel', 'ui attached');
  }

  /** 系统语言变化：让列表缓存失效并刷新播控中心本地化元数据。 */
  onLocaleChanged(): void {
    this.bumpLibraryVersion();
    this.audio.refreshLocale();
  }

  /** 曲库整体变化：同时写入 AppStorage，确保 Index 能可靠收到刷新通知。 */
  private bumpLibraryVersion(): void {
    this.libraryVersion++;
    AppStorage.setOrCreate('libraryVersion', this.libraryVersion);
  }

  /** 统一更新当前歌曲索引并推进版本，确保迷你播放器/背景在运行时切换后可靠重算。 */
  private applyCurrentIndex(index: number): void {
    const changed: boolean = this.currentIndex !== index;
    this.currentIndex = index;
    if (!changed) {
      return;
    }
    const version: number = AppStorage.get<number>('miniPlayerVersion') ?? 0;
    AppStorage.setOrCreate('miniPlayerVersion', version + 1);
  }

  private showToast(message: string, duration: number = TOAST_DEFAULT_MS): void {
    showAppToast(this.uiContext, message, duration);
  }

  /** 通知权限未开启时，先询问用户是否去开启。 */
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

  /** 确保通知权限；未开启时弹应用内对话框并跳转系统通知设置。 */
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

  static getInstance(): PlayerViewModel {
    return PlayerViewModel.instance;
  }

  /** 曲库是否已完成启动加载；后台任务需等待它就绪，避免用空数据覆盖原有记录。 */
  isReady(): boolean {
    return this.initialized;
  }

  // ---- 播放列表 ----
  songs: Song[] = [];
  currentIndex: number = -1;
  sortMode: SongSortMode = SongSortMode.ADDED_AT;
  sortAscending: boolean = false;
  /** 设置页“平衡歌曲音量”开关；默认关闭。 */
  volumeBalance: boolean = false;
  /** 歌曲信息面板刷新用：响度增益学习完成后递增。 */
  loudnessVersion: number = 0;
  /** 用户自建歌单，持久化在 Preferences。 */
  playlists: Playlist[] = [];

  // ---- 播放状态 ----
  isPlaying: boolean = false;
  positionMs: number = 0;
  durationMs: number = 0;
  /** 上一次刷新 positionMs 的时间；用于限制进度 UI 刷新频率。 */
  private lastUiPositionAt: number = 0;
  playMode: PlayModeType = PlayModeType.LIST;
  /** 队列变更计数：queue 内部是私有数组，靠它触发队列面板刷新。 */
  queueVersion: number = 0;
  /** 曲库内容版本号：歌曲数组被整体替换（导入/删除/同步）时自增，用于列表缓存失效。 */
  libraryVersion: number = 0;
  /** 歌单结构版本号：歌单增删改名或成员变化时自增，用于歌单相关缓存失效。 */
  playlistVersion: number = 0;
  /** 歌词内容版本号：歌词行数组被替换或清空时自增，供歌词页同步 LazyForEach。 */
  lyricsContentVersion: number = 0;
  /** 播放统计版本号：最近播放排序需要感知统计变化。 */
  statsVersion: number = 0;
  /** 屏蔽名单：命中这些 id 的歌曲不在列表与播放队列中出现。 */
  blockedIds: string[] = [];
  /** 屏蔽名单变更版本：驱动列表/网格强制刷新。 */
  blockedVersion: number = 0;
  isImporting: boolean = false;
  isSeeking: boolean = false;
  /** 投播能力与当前输出设备状态。 */
  castAvailable: boolean = false;
  castDeviceName: string = '';
  castActive: boolean = false;

  // ---- 音乐文件夹 ----
  /** 参与同步的音乐文件夹 URI 列表，持久化在 Preferences。 */
  folderUris: string[] = [];
  /** 文件夹列表变更版本：驱动设置页文件夹弹层与摘要刷新。 */
  folderUrisVersion: number = 0;
  /** 文件夹同步状态版本：驱动设置页 loading、进度与行内歌曲数刷新。 */
  folderSyncVersion: number = 0;
  folderSyncing: boolean = false;
  /** 当前正在同步的文件夹与整体进度，用于设置页展示。 */
  folderSyncUri: string = '';
  folderSyncIndex: number = 0;
  folderSyncTotal: number = 0;
  /** 当前文件夹已处理/已扫描数量。 */
  folderSyncProcessed: number = 0;
  folderSyncScanned: number = 0;
  /** 当前文件夹同步前的歌曲数，以及本次已新增数量。 */
  folderSyncBaseCount: number = 0;
  folderSyncAddedCount: number = 0;

  // ---- 设置 ----
  // 歌词字号不提供设置项，全应用统一使用大字号（见 LyricsPage.lineSize）

  // ---- 封面 ----
  /** 封面异步下载完成后自增，驱动列表/背景/播放页重新读取 coverPath。 */
  coverVersion: number = 0;

  // ---- 歌词 ----
  lyricsLines: LyricsLine[] = [];
  currentLyricIndex: number = -1;
  lyricsLoading: boolean = false;
  lyricsFailed: boolean = false;
  lyricsNoTimeline: boolean = false;
  /** 用户主动清除歌词后置 true，确保空状态优先于残留加载态。 */
  lyricsCleared: boolean = false;
  /** 歌词来源变更计数：歌曲信息页据此刷新来源显示。 */
  lyricsSourceVersion: number = 0;

  private context: common.UIAbilityContext | undefined = undefined;
  private initialized: boolean = false;
  private audio: AudioService = AudioService.getInstance();
  private cache: CacheService = CacheService.getInstance();
  private lyricsService: LyricsService = LyricsService.getInstance();
  private lastSaveTime: number = 0;
  private seekTimer: number = -1;
  private libraryShuffle: LibraryShuffle = new LibraryShuffle();
  private songIndex: Map<string, number> = new Map<string, number>();
  private playStatsController: PlayStatsController = new PlayStatsController(
    this.cache,
    (id: string) => this.songById(id),
    () => this.cloudLibrary.pushSongMeta(),
    (countChanged: boolean) => {
      this.statsVersion++;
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
    (id: string) => this.toggleFavorite(id));
  private continuationMatcher: ContinuationMatcher = new ContinuationMatcher(
    () => this.songs,
    (id: string) => this.blocklist.isBlocked(id),
    (id: string) => this.songById(id));
  private readonly lyricsHost: LyricsHost = this.buildLyricsHost();
  readonly lyrics: LyricsController =
    new LyricsController(this.cache, this.lyricsService, this.audio, this.lyricsHost);
  private readonly libraryMutationHost: LibraryMutationHost = this.buildLibraryMutationHost();
  readonly libraryOps: LibraryMutationController =
    new LibraryMutationController(this.cache, this.audio, this.libraryMutationHost);
  private readonly blocklistHost: BlocklistHost = this.buildBlocklistHost();
  readonly blocklist: BlocklistController =
    new BlocklistController(this.cache, this.audio, this.blocklistHost);
  private readonly coverHost: CoverHost = this.buildCoverHost();
  readonly covers: CoverController =
    new CoverController(this.cache, this.audio, this.coverHost);
  private readonly importHost: ImportHost = this.buildImportHost();
  readonly importer: ImportController = new ImportController(this.cache, this.importHost);
  private readonly folderSyncHost: FolderSyncHost = this.buildFolderSyncHost();
  readonly folderSync: MusicFolderSyncController =
    new MusicFolderSyncController(this.cache, this.importer, this.folderSyncHost);
  private readonly folderRegistryHost: FolderRegistryHost = this.buildFolderRegistryHost();
  readonly musicFolders: MusicFolderRegistry = new MusicFolderRegistry(this.cache, this.folderRegistryHost);
  private readonly playlistHost: PlaylistHost = this.buildPlaylistHost();
  readonly playlistManager: PlaylistController = new PlaylistController(this.cache, this.playlistHost);
  private readonly cloudAudioHost: CloudAudioHost = this.buildCloudAudioHost();
  readonly cloudAudio: CloudAudioController = new CloudAudioController(this.cache, this.cloudAudioHost);
  private readonly cloudCoverHost: CloudCoverHost = this.buildCloudCoverHost();
  readonly cloudCovers: CloudCoverController =
    new CloudCoverController(this.cache, this.audio, this.covers, this.cloudCoverHost);
  private readonly cloudLibraryHost: CloudLibraryHost = this.buildCloudLibraryHost();
  readonly cloudLibrary: CloudLibraryController = new CloudLibraryController(
    this.cache, this.cloudLibraryHost, this.playStatsController, this.playlistManager,
    this.cloudAudio, this.cloudCovers, this.blocklist, this.covers, this.lyrics, this.libraryOps);
  private readonly continuationHost: ContinuationHost = this.buildContinuationHost();
  readonly continuation: ContinuationController = new ContinuationController(
    this.continuationHost, this.continuationMatcher, this.blocklist, this.cloudAudio,
    this.cloudLibrary);

  private buildContinuationHost(): ContinuationHost {
    const host: ContinuationHost = {
      isInitialized: (): boolean => this.initialized,
      currentSong: (): Song | undefined => this.currentSong(),
      getPositionMs: (): number => this.positionMs,
      isPlaying: (): boolean => this.isPlaying,
      pause: (): void => this.pause(),
      saveProgress: (): void => this.saveProgress(),
      indexOfId: (id: string): number => this.indexOfId(id),
      songAt: (index: number): Song => this.songs[index],
      restorePlayback: (index: number, song: Song, positionMs: number, playing: boolean): void => {
        this.applyCurrentIndex(index);
        this.durationMs = song.durationMs;
        this.positionMs = positionMs;
        // 先落 UI 状态：冷启动时音频回调可能早于 Index attachUI
        this.isPlaying = playing;
        this.isSeeking = false;
        this.resetPlayTracking(song.id);
        this.audio.load(song, playing, positionMs);
        this.audio.setFavoriteState(this.isFavorite(song.id));
        this.lyrics.loadLyrics(song, false);
        this.covers.ensureCover(song, true);
        this.saveProgress();
        AppStorage.setOrCreate('playerOpenVersion', Date.now());
      },
      hasUiContext: (): boolean => this.uiContext !== undefined,
      showToast: (message: string, durationMs: number): void => this.showToast(message, durationMs)
    };
    return host;
  }

  private buildPlaybackNavigatorHost(): PlaybackNavigatorHost {
    const host: PlaybackNavigatorHost = {
      getSongs: (): Song[] => this.songs,
      getCurrentIndex: (): number => this.currentIndex,
      getPlayMode: (): PlayModeType => this.playMode,
      getPositionMs: (): number => this.positionMs,
      indexOfId: (id: string): number => this.indexOfId(id),
      getQueueVersion: (): number => this.queueVersion,
      bumpQueueVersion: (): void => {
        this.queueVersion++;
      },
      playIndex: (index: number): void => this.playIndex(index),
      seekTo: (positionMs: number): void => this.seekTo(positionMs),
      isBlocked: (id: string): boolean => this.blocklist.isBlocked(id)
    };
    return host;
  }

  private buildCloudLibraryHost(): CloudLibraryHost {
    const host: CloudLibraryHost = {
      getContext: (): common.UIAbilityContext | undefined => this.context,
      cloudAccountLoggedIn: (): boolean => this.cloudAccountLoggedIn(),
      getSongs: (): Song[] => this.songs,
      setSongs: (songs: Song[]): void => {
        this.songs = songs;
      },
      getPlaylists: (): Playlist[] => this.playlists,
      setPlaylists: (playlists: Playlist[]): void => {
        this.playlists = playlists;
      },
      getCurrentIndex: (): number => this.currentIndex,
      setCurrentIndex: (index: number): void => {
        this.applyCurrentIndex(index);
      },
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
      },
      bumpQueueVersion: (): void => {
        this.queueVersion++;
      },
      getCloudSourceFilterAvailable: (): boolean => this.cloudSourceFilterAvailable,
      setCloudSourceFilterAvailable: (available: boolean): void => {
        this.cloudSourceFilterAvailable = available;
        AppStorage.setOrCreate('cloudSourceFilterAvailable', available);
      },
      getCloudSyncStatusVersion: (): number => this.cloudSyncStatusVersion,
      setCloudSyncStatusVersion: (version: number): void => {
        this.cloudSyncStatusVersion = version;
        AppStorage.setOrCreate('cloudSyncStatusVersion', version);
      },
      getCloudAudioCount: (): number => this.cloudAudioCount,
      setCloudAudioCount: (count: number): void => {
        this.cloudAudioCount = count;
        AppStorage.setOrCreate('cloudAudioCount', count);
      },
      getCloudAudioBytes: (): number => this.cloudAudioBytes,
      setCloudAudioBytes: (bytes: number): void => {
        this.cloudAudioBytes = bytes;
        AppStorage.setOrCreate('cloudAudioBytes', bytes);
      },
      bumpLibraryVersion: (): void => {
        this.bumpLibraryVersion();
      },
      selectHighlightedSongIfNeeded: (): void => this.selectHighlightedSongIfNeeded(),
      bumpPlaylistVersion: (): void => {
        this.bumpPlaylistVersion();
      },
      songById: (id: string): Song | undefined => this.songById(id),
      currentSong: (): Song | undefined => this.currentSong(),
      indexOfId: (id: string): number => this.indexOfId(id),
      isFavorite: (id: string): boolean => this.isFavorite(id),
      saveProgress: (): void => {
        this.saveProgress();
      },
      rebuildSongIndex: (): void => {
        this.rebuildSongIndex();
      },
      playIndex: (index: number): void => {
        this.playIndex(index);
      },
      mergeCloudPlayCounts: (metas: SongMetaRow[]): boolean => this.mergeCloudPlayCounts(metas),
      removeCloudOnlyEntries: (ids: string[]): Promise<void> => this.libraryOps.removeCloudOnlyEntries(ids),
      invalidateAccountCache: (): void => {
        PLAYER_CACHE_STATE.accountCacheValid = false;
      },
      showToast: (message: string, durationMs: number = TOAST_DEFAULT_MS): void => {
        this.showToast(message, durationMs);
      }
    };
    return host;
  }

  private buildCloudCoverHost(): CloudCoverHost {
    const host: CloudCoverHost = {
      getContext: (): common.UIAbilityContext | undefined => this.context,
      getSongs: (): Song[] => this.songs,
      songById: (id: string): Song | undefined => this.songById(id),
      getCurrentSong: (): Song | undefined => this.currentSong(),
      getCoverVersion: (): number => this.coverVersion,
      setCoverVersion: (version: number): void => {
        this.coverVersion = version;
      },
      cloudAccountLoggedIn: (): boolean => this.cloudAccountLoggedIn()
    };
    return host;
  }

  private buildCloudAudioHost(): CloudAudioHost {
    const host: CloudAudioHost = {
      getContext: (): common.UIAbilityContext | undefined => this.context,
      getSongs: (): Song[] => this.songs,
      setSongs: (songs: Song[]): void => {
        this.songs = songs;
      },
      indexOfId: (id: string): number => this.indexOfId(id),
      songById: (id: string): Song | undefined => this.songById(id),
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
        AppStorage.setOrCreate('cloudAudioDownloadingIds', ids.slice());
      },
      getAudioWifiOnlyEnabled: (): boolean => this.audioWifiOnlyEnabled,
      setAudioWifiOnlyEnabled: (enabled: boolean): void => {
        this.audioWifiOnlyEnabled = enabled;
      },
      getAutoUploadImportedEnabled: (): boolean => this.autoUploadImportedEnabled,
      setAutoUploadImportedEnabled: (enabled: boolean): void => {
        this.autoUploadImportedEnabled = enabled;
      },
      cloudAccountLoggedIn: (): boolean => this.cloudAccountLoggedIn(),
      bumpCloudSyncStatus: (): void => {
        this.cloudLibrary.bumpCloudSyncStatus();
      },
      refreshCloudFileStatusFromDb: (): Promise<void> => this.cloudLibrary.refreshCloudFileStatusFromDb(),
      markCloudUploading: (rows: SongFileRow[]): void => {
        this.cloudLibrary.markCloudUploading(rows);
      },
      clearCloudUploadingForSongs: (songs: Song[]): void => {
        this.cloudLibrary.clearCloudUploadingForSongs(songs);
      },
      buildSongMetaRows: (): SongMetaRow[] => this.cloudLibrary.buildSongMetaRows(),
      bumpLibraryVersion: (): void => {
        this.bumpLibraryVersion();
      },
      rebuildSongIndex: (): void => {
        this.rebuildSongIndex();
      },
      removeCloudOnlyEntries: (ids: string[]): Promise<void> => this.libraryOps.removeCloudOnlyEntries(ids),
      showToast: (message: string, durationMs: number = TOAST_DEFAULT_MS): void => {
        this.showToast(message, durationMs);
      }
    };
    return host;
  }

  private buildPlaylistHost(): PlaylistHost {
    const host: PlaylistHost = {
      getContext: (): common.UIAbilityContext | undefined => this.context,
      cloudAccountLoggedIn: (): boolean => this.cloudAccountLoggedIn(),
      getSongs: (): Song[] => this.songs,
      getCurrentIndex: (): number => this.currentIndex,
      getCurrentSong: (): Song | undefined => this.currentSong(),
      getPlaylists: (): Playlist[] => this.playlists,
      setPlaylists: (playlists: Playlist[]): void => {
        this.playlists = playlists;
      },
      getPlaylistVersion: (): number => this.playlistVersion,
      bumpPlaylistVersion: (): void => {
        this.bumpPlaylistVersion();
      },
      indexOfId: (id: string): number => this.indexOfId(id),
      songById: (id: string): Song | undefined => this.songById(id),
      pushPlaylistToCloud: (playlist: Playlist): Promise<void> => this.cloudLibrary.pushPlaylistToCloud(playlist),
      removePlaylistFromCloud: (id: string): Promise<void> => this.cloudLibrary.removePlaylistFromCloud(id),
      localCloudPlaylists: (): Playlist[] => this.cloudLibrary.localCloudPlaylists(),
      buildSongMetaRows: (): SongMetaRow[] => this.cloudLibrary.buildSongMetaRows(),
      reloadPlaylistsFromCloud: (): Promise<void> => this.cloudLibrary.reloadPlaylistsFromCloud(),
      setAudioFavoriteState: (favorite: boolean): void => {
        this.audio.setFavoriteState(favorite);
      }
    };
    return host;
  }

  private buildFolderSyncHost(): FolderSyncHost {
    const host: FolderSyncHost = {
      getContext: (): common.UIAbilityContext | undefined => this.context,
      showToast: (message: string, durationMs: number = TOAST_DEFAULT_MS): void => {
        this.showToast(message, durationMs);
      },
      ensureNotificationPermission: (): Promise<boolean> => this.ensureNotificationPermission(),
      isImporting: (): boolean => this.isImporting,
      isFolderSyncing: (): boolean => this.folderSyncing,
      setFolderSyncing: (syncing: boolean): void => {
        this.folderSyncing = syncing;
        this.bumpFolderSyncVersion();
      },
      getFolderUris: (): string[] => this.folderUris,
      getSongs: (): Song[] => this.songs,
      setSongs: (songs: Song[]): void => {
        this.songs = songs;
      },
      rebuildSongIndex: (): void => {
        this.rebuildSongIndex();
      },
      getCurrentIndex: (): number => this.currentIndex,
      setCurrentIndex: (index: number): void => {
        this.applyCurrentIndex(index);
      },
      setPlaying: (playing: boolean): void => {
        this.isPlaying = playing;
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
      },
      bumpQueueVersion: (): void => {
        this.queueVersion++;
      },
      removeIdsFromPlaylists: (ids: string[]): void => {
        this.playlistManager.removeIdsFromPlaylists(ids);
      },
      rebuildShuffleOrder: (): void => {
        this.libraryShuffle.rebuild(this.songs.length, this.currentIndex);
      },
      applySort: (persist: boolean): void => {
        this.applySort(persist);
      },
      bumpLibraryVersion: (): void => {
        this.bumpLibraryVersion();
      },
      selectHighlightedSongIfNeeded: (): void => this.selectHighlightedSongIfNeeded(),
      bumpCoverVersion: (): void => {
        this.cloudCovers.bumpCoverVersion();
      },
      indexOfId: (id: string): number => this.indexOfId(id),
      firstVisibleSongIndex: (): number => this.firstVisibleSongIndex(),
      loadLyricsFromCache: (song: Song): void => {
        this.lyrics.loadLyricsFromCache(song);
      },
      saveProgress: (): void => {
        this.saveProgress();
      },
      audioStop: (): Promise<void> => this.audio.stop(),
      isBlocked: (id: string): boolean => this.blocklist.isBlocked(id),
      applyBlockedStatesToNewSongs: (): void => {
        this.blocklist.applyBlockedStatesToNewSongs();
      },
      uploadSongCoversAfterCoverFetch: (songs: Song[]): Promise<void> =>
        this.covers.uploadSongCoversAfterCoverFetch(songs),
      autoUploadImportedSongs: (songs: Song[]): void => {
        this.cloudAudio.autoUploadImportedSongs(songs);
      },
      bumpLyricsSourceVersion: (): void => {
        this.lyrics.bumpSourceVersion();
      },
      removeSongs: (ids: string[]): Promise<void> => this.libraryOps.removeSongs(ids),
      publishImportedSong: (song: Song): void => {
        this.libraryOps.publishImportedSong(song);
      },
      getFolderSyncUri: (): string => this.folderSyncUri,
      setFolderSyncUri: (uri: string): void => {
        this.folderSyncUri = uri;
        this.bumpFolderSyncVersion();
      },
      getFolderSyncIndex: (): number => this.folderSyncIndex,
      setFolderSyncIndex: (index: number): void => {
        this.folderSyncIndex = index;
        this.bumpFolderSyncVersion();
      },
      getFolderSyncTotal: (): number => this.folderSyncTotal,
      setFolderSyncTotal: (total: number): void => {
        this.folderSyncTotal = total;
        this.bumpFolderSyncVersion();
      },
      getFolderSyncProcessed: (): number => this.folderSyncProcessed,
      setFolderSyncProcessed: (processed: number): void => {
        this.folderSyncProcessed = processed;
        this.bumpFolderSyncVersion();
      },
      getFolderSyncScanned: (): number => this.folderSyncScanned,
      setFolderSyncScanned: (scanned: number): void => {
        this.folderSyncScanned = scanned;
        this.bumpFolderSyncVersion();
      },
      getFolderSyncBaseCount: (): number => this.folderSyncBaseCount,
      setFolderSyncBaseCount: (count: number): void => {
        this.folderSyncBaseCount = count;
        this.bumpFolderSyncVersion();
      },
      getFolderSyncAddedCount: (): number => this.folderSyncAddedCount,
      setFolderSyncAddedCount: (count: number): void => {
        this.folderSyncAddedCount = count;
        this.bumpFolderSyncVersion();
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
      }
    };
    return host;
  }

  private buildFolderRegistryHost(): FolderRegistryHost {
    const host: FolderRegistryHost = {
      getContext: (): common.UIAbilityContext | undefined => this.context,
      showToast: (message: string, durationMs: number = TOAST_DEFAULT_MS): void => {
        this.showToast(message, durationMs);
      },
      isImporting: (): boolean => this.isImporting,
      isFolderSyncing: (): boolean => this.folderSyncing,
      getFolderUris: (): string[] => this.folderUris,
      setFolderUris: (uris: string[]): void => {
        this.folderUris = uris;
        this.bumpFolderUrisVersion();
      },
      getSongs: (): Song[] => this.songs,
      getLibraryVersion: (): number => this.libraryVersion,
      removeSongs: (ids: string[]): Promise<void> => this.libraryOps.removeSongs(ids),
      syncMusicFolder: (uri: string, showToast: boolean): Promise<void> =>
        this.folderSync.syncMusicFolder(uri, showToast)
    };
    return host;
  }

  private buildImportHost(): ImportHost {
    const host: ImportHost = {
      getContext: (): common.UIAbilityContext | undefined => this.context,
      getUiContext: (): UIContext | undefined => this.uiContext,
      showToast: (message: string, durationMs: number = TOAST_DEFAULT_MS): void => {
        this.showToast(message, durationMs);
      },
      ensureNotificationPermission: (): Promise<boolean> => this.ensureNotificationPermission(),
      isInitialized: (): boolean => this.initialized,
      isImporting: (): boolean => this.isImporting,
      setImporting: (importing: boolean): void => {
        this.isImporting = importing;
      },
      getSongs: (): Song[] => this.songs,
      setSongs: (songs: Song[]): void => {
        this.songs = songs;
      },
      getCurrentIndex: (): number => this.currentIndex,
      setCurrentIndex: (index: number): void => {
        this.applyCurrentIndex(index);
      },
      setDurationMs: (durationMs: number): void => {
        this.durationMs = durationMs;
      },
      applySort: (persist: boolean): void => {
        this.applySort(persist);
      },
      bumpLibraryVersion: (): void => {
        this.bumpLibraryVersion();
      },
      selectHighlightedSongIfNeeded: (): void => this.selectHighlightedSongIfNeeded(),
      indexOfId: (id: string): number => this.indexOfId(id),
      firstVisibleSongIndex: (): number => this.firstVisibleSongIndex(),
      loadLyricsFromCache: (song: Song): void => {
        this.lyrics.loadLyricsFromCache(song);
      },
      saveProgress: (): void => {
        this.saveProgress();
      },
      playIndex: (index: number): void => {
        this.playIndex(index);
      },
      isBlocked: (id: string): boolean => this.blocklist.isBlocked(id),
      uploadSongCoversAfterCoverFetch: (songs: Song[]): Promise<void> =>
        this.covers.uploadSongCoversAfterCoverFetch(songs),
      autoUploadImportedSongs: (songs: Song[]): void => {
        this.cloudAudio.autoUploadImportedSongs(songs);
      },
      rebuildPlaylistSongIds: (): void => {
        this.playlistManager.rebuildPlaylistSongIds();
      },
      applyBlockedStatesToNewSongs: (): void => {
        this.blocklist.applyBlockedStatesToNewSongs();
      },
      getFolderUris: (): string[] => this.folderUris,
      recoverStaleFolderState: (now: number): void => {
        this.recoverStaleFolderState(now);
      }
    };
    return host;
  }

  private buildCoverHost(): CoverHost {
    const host: CoverHost = {
      getSongs: (): Song[] => this.songs,
      getCurrentSong: (): Song | undefined => this.currentSong(),
      getContext: (): common.UIAbilityContext | undefined => this.context,
      isInitialized: (): boolean => this.initialized,
      bumpCoverVersion: (): void => {
        this.cloudCovers.bumpCoverVersion();
      },
      getCloudCoverForSong: (song: Song): CoverFileRow | undefined => this.cloudCovers.cloudCoverForSong(song),
      pushSongCovers: (): void => {
        this.cloudCovers.pushSongCovers();
      },
      pauseCloudCoverQueue: (paused: boolean): void => {
        this.cloudCovers.setQueuePaused(paused);
      },
      onCoverRestoreResumed: (): void => {
        this.cloudCovers.onResumed();
      }
    };
    return host;
  }

  private buildBlocklistHost(): BlocklistHost {
    const host: BlocklistHost = {
      getSongs: (): Song[] => this.songs,
      getCurrentIndex: (): number => this.currentIndex,
      setCurrentIndex: (index: number): void => {
        this.applyCurrentIndex(index);
      },
      getSongById: (id: string): Song | undefined => this.songById(id),
      getCurrentSong: (): Song | undefined => this.currentSong(),
      isPlaying: (): boolean => this.isPlaying,
      setPlaying: (playing: boolean): void => {
        this.isPlaying = playing;
      },
      setPositionMs: (positionMs: number): void => {
        this.positionMs = positionMs;
      },
      setDurationMs: (durationMs: number): void => {
        this.durationMs = durationMs;
      },
      getBlockedIds: (): string[] => this.blockedIds,
      setBlockedIds: (ids: string[]): void => {
        this.blockedIds = ids;
      },
      getBlockedVersion: (): number => this.blockedVersion,
      bumpBlockedVersion: (): void => {
        this.blockedVersion++;
        AppStorage.setOrCreate('blockedVersion', this.blockedVersion);
      },
      getLibraryVersion: (): number => this.libraryVersion,
      loadLyricsFromCache: (song: Song): void => {
        this.lyrics.loadLyricsFromCache(song);
      },
      saveProgress: (): void => {
        this.saveProgress();
      },
      next: (): void => {
        this.next();
      },
      nextPlayableIndex: (index: number, step: number): number =>
        this.playbackNavigator.nextPlayableIndex(index, step),
      getPlayQueueIds: (): string[] => this.queue.ids,
      setPlayQueueIds: (ids: string[]): void => {
        this.queue.ids = ids;
      },
      setQueueRemovedAt: (index: number): void => {
        this.queue.removedAt = index;
      },
      bumpQueueVersion: (): void => {
        this.queueVersion++;
      },
      getContext: (): common.UIAbilityContext | undefined => this.context,
      cloudAccountLoggedIn: (): boolean => this.cloudAccountLoggedIn()
    };
    return host;
  }

  private buildLibraryMutationHost(): LibraryMutationHost {
    const host: LibraryMutationHost = {
      getSongs: (): Song[] => this.songs,
      setSongs: (songs: Song[]): void => {
        this.songs = songs;
      },
      getCurrentIndex: (): number => this.currentIndex,
      setCurrentIndex: (index: number): void => {
        this.applyCurrentIndex(index);
      },
      indexOfId: (id: string): number => this.indexOfId(id),
      setSongIndexEntry: (id: string, index: number): void => {
        this.songIndex.set(id, index);
      },
      rebuildSongIndex: (): void => {
        this.rebuildSongIndex();
      },
      bumpLibraryVersion: (): void => {
        this.bumpLibraryVersion();
      },
      getPlayQueueIds: (): string[] => this.queue.ids,
      setPlayQueueIds: (ids: string[]): void => {
        this.queue.ids = ids;
      },
      bumpQueueVersion: (): void => {
        this.queueVersion++;
      },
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
      resetLyrics: (): void => {
        this.lyrics.resetState(false);
      },
      loadLyricsFromCache: (song: Song): void => {
        this.lyrics.loadLyricsFromCache(song);
      },
      isFavorite: (id: string): boolean => this.isFavorite(id),
      saveProgress: (): void => {
        this.saveProgress();
      },
      removeIdsFromPlaylists: (ids: string[]): void => {
        this.playlistManager.removeIdsFromPlaylists(ids);
      },
      clearCloudStatusForKeys: (keys: string[]): void => {
        this.cloudLibrary.clearCloudStatusForKeys(keys);
      },
      rebuildShuffleOrder: (): void => {
        this.libraryShuffle.rebuild(this.songs.length, this.currentIndex);
      },
      notifyMissingSongs: (count: number): void => this.notifyMissingSongs(count),
      getContext: (): common.UIAbilityContext | undefined => this.context
    };
    return host;
  }

  private buildLyricsHost(): LyricsHost {
    const host: LyricsHost = {
      getSongs: (): Song[] => this.songs,
      getCurrentIndex: (): number => this.currentIndex,
      getPositionMs: (): number => this.positionMs,
      getDurationMs: (): number => this.durationMs,
      getContext: (): common.UIAbilityContext | undefined => this.context,
      getLyricsLines: (): LyricsLine[] => this.lyricsLines,
      getCurrentLyricIndex: (): number => this.currentLyricIndex,
      indexOfId: (songId: string): number => this.indexOfId(songId),
      setLyricsLines: (lines: LyricsLine[]): void => {
        this.lyricsLines = lines;
        if (lines.length > 0) {
          this.lyricsCleared = false;
          this.lyricsFailed = false;
        }
        this.lyricsContentVersion++;
        AppStorage.setOrCreate('lyricsVersion', this.lyricsContentVersion);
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
      bumpLyricsSourceVersion: (): void => {
        this.lyricsSourceVersion++;
      },
      showToast: (message: string, durationMs: number = TOAST_DEFAULT_MS): void => {
        this.showToast(message, durationMs);
      }
    };
    return host;
  }

  private recoverStaleFolderState(now: number): void {
    this.musicFolders.recoverStalePicker(now);
    this.folderSync.recoverStaleSync(now);
  }
  private folderSyncStartedAt: number = 0;
  private folderSyncProgressAt: number = 0;
  private folderSyncSession: number = 0;

  /** 接续恢复任务版本：连续接续时旧任务不得再落到播放状态。 */
  audioWifiOnlyEnabled: boolean = false;
  autoUploadImportedEnabled: boolean = true;
  cloudAudioBusy: boolean = false;
  /** 云端管理上传时当前正在处理的歌曲 ID。 */
  cloudAudioUploadingSongId: string = '';
  /** 云端管理多选下载中尚未完成的歌曲 ID。 */
  cloudAudioDownloadingIds: string[] = [];
  /** 云端角标状态版本；集合变化时自增以触发列表刷新。 */
  cloudSyncStatusVersion: number = 0;
  /** 是否显示全部/本地/云端来源切换。 */
  cloudSourceFilterAvailable: boolean = false;
  /** 云端音频行统计；设置页“云端管理”直接读取。 */
  cloudAudioCount: number = 0;
  cloudAudioBytes: number = 0;
  /** 已写入云端 playlists 同步表的歌单 id，不含收藏固定歌单。 */
  /** 正在写入云端同步表的歌单 id。 */
  /** 另存为时正在联网获取歌词，用于界面加载遮罩。 */
  saveAsPreparingLyrics: boolean = false;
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
    // 云同步开关只依赖 preferences：先于曲库初始化加载，避免任一曲库步骤抛异常导致状态被跳过。
    cloudSyncService.loadCachedState(context);
    try {
      this.cache.init(context);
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
        // 读取失败时只保证内存里有收藏入口，绝不把空数据写回偏好。
        this.playlistManager.ensureFavoritesPlaylist(false);
      }
      this.playlistManager.migratePlaylistIdsIfNeeded(playlistsOk);
      this.bumpPlaylistVersion();
      this.rebuildSongIndex();
      this.playlistManager.loadPlaylistMemberships();
      this.cloudCovers.initQueue();
      cloudSyncService.setSyncListener(() => {
        this.cloudLibrary.scheduleCloudSyncChanged();
      });
      cloudSyncService.setStateListener((recovered: boolean) => {
        this.audioWifiOnlyEnabled = cloudSyncService.audioWifiOnlyEnabled;
        this.autoUploadImportedEnabled = cloudSyncService.autoUploadImportedEnabled;
        this.cloudLibrary.refreshSourceFilterAvailable();
        if (recovered) {
          // 首轮读取失败后重试成功：补跑启动云同步，避免开关恢复但本轮不拉取。
          this.cloudLibrary.pullPlaylistsFromCloud()
            .then(() => this.cloudLibrary.pullCloudAudioFromCloud())
            .catch(() => {
            });
        }
      });
      this.audioWifiOnlyEnabled = cloudSyncService.audioWifiOnlyEnabled;
      this.autoUploadImportedEnabled = cloudSyncService.autoUploadImportedEnabled;
      this.cloudLibrary.refreshSourceFilterAvailable();
      if (this.cloudAccountLoggedIn()) {
        this.cloudLibrary.refreshCloudFileStatusFromDb().catch(() => {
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
        .catch(() => {
        });
      this.cloudCovers.pushSongCovers(true);
      this.loadPlayStats();
      this.sortMode = sortModeFromNumber(this.cache.getNumber('sortMode', SongSortMode.ADDED_AT));
      this.sortAscending = this.cache.getBoolean('sortAsc', false);
      this.volumeBalance = this.cache.getBoolean('volumeBalance', false);
      if (!this.cache.getBoolean('sortNewestFirstMigrated', false)) {
        this.sortAscending = false;
        this.cache.putBoolean('sortAsc', false);
        this.cache.putBoolean('sortNewestFirstMigrated', true);
      }
      this.applySort(false);
      this.playMode = modeFromNumber(this.cache.getNumber('playMode', PlayModeType.LIST));
      this.musicFolders.initialize();
      Logger.info('LibraryStartup', `folderUris=${this.folderUris.length}`);
      this.blocklist.initialize();
      AppStorage.setOrCreate('blockedVersion', this.blockedVersion);
      AppStorage.setOrCreate('libraryVersion', this.libraryVersion);
      AppStorage.setOrCreate('coverVersion', this.coverVersion);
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
        this.lyrics.loadLyricsFromCache(this.songs[this.currentIndex]);
        if (!this.songs[this.currentIndex].cloudOnly) {
          this.covers.ensureCover(this.songs[this.currentIndex], true);
        }
      }
      this.audio.init(context, this.buildCallbacks());
      if (this.currentIndex >= 0) {
        const restoredSong: Song = this.songs[this.currentIndex];
        this.audio.setDisplaySong(restoredSong, this.isFavorite(restoredSong.id));
      }
      this.audio.setVolumeBalance(this.volumeBalance, this.currentSong());
      this.castAvailable = this.audio.isCastSupported();
      this.audio.setLoopMode(this.playMode);
      if (this.currentIndex >= 0) {
        this.audio.setFavoriteState(this.isFavorite(this.songs[this.currentIndex].id));
      }
      this.libraryShuffle.rebuild(this.songs.length, this.currentIndex);
      this.initialized = true;
      // 后台补齐从未尝试过的歌曲封面，不阻塞启动。
      this.covers.refreshMissingCovers(false);
      // 一次性清理历史截断 PNG，并自动重新补齐封面。
      setTimeout(() => {
        this.covers.repairCorruptCovers().catch((err: BusinessError) => {
          Logger.warn('Cover', `repair corrupt covers failed: ${err.message}`);
        });
      }, COVER_INTEGRITY_SCAN_DELAY_MS);
      this.continuation.flushPending();
      this.flushCardCommands();
      this.importer.drainExternalImports();
      // 首屏渲染后再异步校验缺失文件，避免逐首同步 IO 阻塞启动。
      if (songsOk) {
        this.schedulePruneMissingSongs();
      }
    }
    catch (err) {
      this.initialized = false;
      Logger.error('ViewModel',
        `init failed: ${(err as BusinessError).message} cloudStateLoaded=${cloudSyncService.isStateLoaded()}`);
    }
    finally {
      this.initializing = false;
    }
  }
  // ---------------- 桌面卡片命令 ----------------
  /** 卡片按钮入口：未初始化时排队，避免冷启动第一次点击无效。 */
  handleCardCommand(command: string): void {
    this.cardCommands.handle(command);
  }
  private flushCardCommands(): void {
    this.cardCommands.flush();
  }

  // ---------------- 音乐库索引与统计 ----------------

  /** 首屏之后异步检查缺失文件，避免启动时逐首同步 access。 */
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
    // 索引尚未建立或已过期时回退到线性查找，保证正确性
    for (let i = 0; i < this.songs.length; i++) {
      if (this.songs[i].id === id) {
        return i;
      }
    }
    return -1;
  }

  /** 歌单结构变化：推进版本号并同步 AppStorage，驱动页面刷新。 */
  private bumpPlaylistVersion(): void {
    this.playlistVersion++;
    AppStorage.setOrCreate('playlistVersion', this.playlistVersion);
  }

  /** 文件夹列表变化：推进版本并写入 AppStorage，确保打开中的弹层刷新。 */
  private bumpFolderUrisVersion(): void {
    this.folderUrisVersion++;
    AppStorage.setOrCreate('folderUrisVersion', this.folderUrisVersion);
  }

  /** 文件夹同步状态变化：推进版本并写入 AppStorage，确保打开中的设置页刷新。 */
  private bumpFolderSyncVersion(): void {
    this.folderSyncVersion++;
    AppStorage.setOrCreate('folderSyncVersion', this.folderSyncVersion);
  }

  /** 构建歌单 id 索引与收藏集合；数组引用或版本变化时重建。 */
  private ensurePlaylistCaches(): void {
    if (PLAYER_CACHE_STATE.playlistCacheSource === this.playlists &&
      PLAYER_CACHE_STATE.playlistVersionAtCache === this.playlistVersion) {
      return;
    }
    PLAYER_CACHE_STATE.playlistCacheSource = this.playlists;
    PLAYER_CACHE_STATE.playlistVersionAtCache = this.playlistVersion;
    PLAYER_CACHE_STATE.favoriteIds.clear();
    for (let i = 0; i < this.playlists.length; i++) {
      const playlist: Playlist = this.playlists[i];
      if (playlist.id === FAVORITE_PLAYLIST_ID) {
        for (let j = 0; j < playlist.songIds.length; j++) {
          PLAYER_CACHE_STATE.favoriteIds.add(playlist.songIds[j]);
        }
      }
    }
  }

  private loadPlayStats(): void {
    this.playStatsController.load();
  }

  /** 云端 playCount 与本地统计取较大值，避免跨设备次数回退。 */
  private mergeCloudPlayCounts(metas: SongMetaRow[]): boolean {
    const changed: boolean = this.playStatsController.mergeCloud(metas);
    if (changed) {
      this.statsVersion++;
      if (this.sortMode === SongSortMode.RECENT || this.sortMode === SongSortMode.PLAY_COUNT) {
        this.applySort(false);
      }
      this.bumpLibraryVersion();
    }
    return changed;
  }

  /** 本机播放统计；无记录返回 undefined。 */
  private combinedStatForSong(song: Song): PlayStat | undefined {
    return this.playStatsController.get(song);
  }

  private recordPlay(songId: string): void {
    if (this.playStatsController.recordPlay(songId)) {
      Logger.info('Stats', `counted ${songId} after ${this.listenedMs}ms`);
    }
  }

  /** 开始播放时只更新最近播放时间，不增加播放次数。 */
  private markRecentPlay(songId: string): void {
    this.playStatsController.markRecent(songId);
  }
  /** 最近播放/播放次数排序时，统计变化后合并重排，避免逐首切歌都全库排序。 */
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
    // 统计排序改变了可见顺序，需要让 Index 同步 LazyForEach 数据源。
    this.bumpLibraryVersion();
  }

  /** 列表页是否可见：播放页/设置页停留时暂缓统计排序与列表重建。 */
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

  /** 自然播放结束时兜底判定，避免最后一次 timeUpdate 未达到阈值。 */
  private finalizePlayCount(): void {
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
        this.seekTo(timeMs);
      },
      onLoopModeCommand: (mode: PlayModeType, isTarget: boolean) => {
        this.applyLoopModeCommand(mode, isTarget);
      },
      onFavoriteCommand: (assetId: string) => {
        const song: Song | undefined = this.songs[this.currentIndex];
        if (song !== undefined && song.id === assetId) {
          this.toggleFavorite(assetId);
        }
      },
      onOutputDeviceChanged: (deviceName: string, isRemote: boolean) => {
        this.castDeviceName = deviceName;
        this.castActive = isRemote;
      },
      onLoudnessLearned: (songId: string, gainDb: number) => {
        const song: Song | undefined = this.songById(songId);
        if (song === undefined) {
          return;
        }
        song.loudnessGainDb = gainDb;
        song.loudnessReady = true;
        song.loudnessSource = 'measured';
        this.loudnessVersion++;
        if (!this.cache.updateSongLoudness(song.id, gainDb, true, 'measured')) {
          this.covers.scheduleSaveSongs();
        }
      }
    };
    return callbacks;
  }

  /** 打开系统投播选择器；失败时提示，不改变当前播放。 */
  async openCastPicker(): Promise<void> {
    try {
      await this.audio.openCastPicker();
    }
    catch (err) {
      Logger.warn('ViewModel', `open cast picker failed: ${(err as BusinessError).message}`);
      this.showToast(I18n.t('cast_failed'), TOAST_DEFAULT_MS);
    }
  }

  /** 分享歌曲文件到系统分享面板；失败时提示，不影响当前播放。 */
  async shareSong(song: Song): Promise<void> {
    if (!this.initialized) {
      return;
    }
    if (!ShareService.isSupported()) {
      this.showToast(I18n.t('share_unsupported'), TOAST_DEFAULT_MS);
      return;
    }
    const context: common.UIAbilityContext | undefined = this.context;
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

  /** 另存为：把音频与缓存歌词写入用户选择的本地文件夹。 */
  async saveSongAs(song: Song): Promise<void> {
    if (!this.initialized) {
      return;
    }
    if (!SongSaveService.isSupported()) {
      this.showToast(I18n.t('save_as_unsupported'), TOAST_DEFAULT_MS);
      return;
    }
    const context: common.UIAbilityContext | undefined = this.context;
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

  /** 源端生成接续快照；无当前歌曲或尚未初始化时返回 undefined。 */
  createContinuationSnapshot(): ContinuationSnapshot | undefined {
    return this.continuation.createSnapshot();
  }

  /** 源端迁移前暂停并保存进度，避免目标设备接续后双端同时出声。 */
  pauseForContinuation(): void {
    this.continuation.pauseForContinuation();
  }

  /**
   * 目标端恢复接续：本地命中直接恢复；cloudOnly 下载后恢复；
   * 本地无条目且账号已登录时，从云端候选回退匹配。
   */
  applyContinuation(snapshot: ContinuationSnapshot): void {
    this.continuation.apply(snapshot);
  }

  // ---------------- 播放控制 ----------------

  toggle(): void {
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
        this.downloadCloudOnlySong(song, requestId).catch(() => {
        });
        return;
      }
      this.resetPlayTracking(song.id);
      this.audio.load(song, true, this.positionMs);
      this.audio.setFavoriteState(this.isFavorite(song.id));
      return;
    }
    this.audio.toggle();
  }

  resume(): void {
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
        this.downloadCloudOnlySong(song, requestId).catch(() => {
        });
        return;
      }
      this.lyrics.loadLyrics(song, false);
      this.resetPlayTracking(song.id);
      this.audio.load(song, true, this.positionMs);
      this.audio.setFavoriteState(this.isFavorite(song.id));
      return;
    }
    this.audio.play();
  }

  pause(): void {
    this.audio.pause();
  }

  /** 播放失败：跳下一首，连续失败达到曲库数量后停止，避免死循环。 */
  private handlePlayError(message: string): void {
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
        this.queueVersion++;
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
    const target: Song = this.songs[index];
    if (target.cloudOnly) {
      const requestId: number = ++this.cloudPlayRequestId;
      this.downloadCloudOnlySong(target, requestId).catch(() => {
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
    this.playbackNavigator.next();
  }

  /** 强制切到上一首；用于滑动切歌，不按播放进度回到开头。 */
  previousTrack(): void {
    this.playbackNavigator.previousTrack();
  }

  /** 预览下一首，不改变当前播放、队列或随机游标。 */
  peekNextSong(): Song | undefined {
    return this.playbackNavigator.peekNextSong();
  }

  /** 预览上一首，不改变当前播放、队列或随机游标。 */
  peekPreviousSong(): Song | undefined {
    return this.playbackNavigator.peekPreviousSong();
  }

  previous(): void {
    this.playbackNavigator.previous();
  }

  // ---------------- 播放队列 ----------------

  /**
  * 歌单播放队列（仅存歌曲 id）。
  * 为空时按音乐库顺序播放；currentIndex 始终指向音乐库，保证封面/歌词/实况窗等逻辑不变。
  */
  private queue: PlaybackQueue = new PlaybackQueue();
  private prefetchCloudNextEnabled: boolean = false;
  private readonly playbackNavigatorHost: PlaybackNavigatorHost = this.buildPlaybackNavigatorHost();
  private readonly playbackNavigator: PlaybackNavigator =
    new PlaybackNavigator(this.playbackNavigatorHost, this.queue, this.libraryShuffle);

  clearPlayQueue(): void {
    this.queue.clear();
    this.prefetchCloudNextEnabled = false;
    this.queueVersion++;
  }

  /** 用户主动清空队列：列表保持空态，直到重新点歌或重新入队。 */
  clearPlayQueueByUser(): void {
    this.queue.clearByUser();
    this.prefetchCloudNextEnabled = false;
    this.queueVersion++;
  }

  /** 全部播放一组歌曲（文件夹/歌手/专辑分组）。 */
  playSongs(songs: Song[]): boolean {
    if (songs.length === 0) {
      return false;
    }
    this.prefetchCloudNextEnabled = true;
    this.applySongQueue(songs);
    this.playIndex(this.indexOfId(songs[0].id));
    return true;
  }

  /** 从一组歌曲中的指定一首开始播放；队列按传入顺序。 */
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
    this.queueVersion++;
  }

  private nextQueueSongForPrefetch(): Song | undefined {
    if (this.queue.ids.length === 0 || this.playMode === PlayModeType.SINGLE) {
      return undefined;
    }
    const currentId: string = this.currentIndex >= 0 && this.currentIndex < this.songs.length
      ? this.songs[this.currentIndex].id : '';
    if (currentId.length === 0) {
      return undefined;
    }
    const id: string | undefined = this.queue.prefetchNextId(currentId,
      this.playMode === PlayModeType.SEQUENCE, this.playMode === PlayModeType.SHUFFLE,
      this.queueVersion, (id: string): boolean => this.indexOfId(id) >= 0 && !this.blocklist.isBlocked(id));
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

  /** 队列为空时按当前可见歌曲生成队列，供删除/排序使用。 */
  private ensureQueueMaterialized(): void {
    const visible: Song[] = this.queue.ids.length > 0 || this.queue.clearedByUser
      ? [] : this.visibleSongs();
    const ids: string[] = [];
    for (let i = 0; i < visible.length; i++) {
      ids.push(visible[i].id);
    }
    if (this.queue.ensure(ids)) {
      this.queueVersion++;
    }
  }

  removeFromQueue(songId: string): void {
    this.ensureQueueMaterialized();
    const current: Song | undefined = this.currentSong();
    const currentId: string = current !== undefined ? current.id : '';
    if (this.queue.remove(songId, currentId)) {
      this.queueVersion++;
    }
  }

  /** 按歌曲 ID 播放；用于队列面板等只持有复制对象的场景。 */
  playSongById(songId: string): boolean {
    const index: number = this.indexOfId(songId);
    if (index < 0 || this.blocklist.isBlocked(songId)) {
      return false;
    }
    this.playIndex(index);
    return true;
  }

  /** 从歌单中的指定歌曲开始播放，保留歌单队列。 */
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
    this.queueVersion++;
    this.playIndex(index);
    return true;
  }

  /** 设为本首播放：把歌曲插到当前播放之后。 */
  playNextInQueue(songId: string): boolean {
    if (songId.length === 0 || this.blocklist.isBlocked(songId) || this.indexOfId(songId) < 0) {
      return false;
    }
    this.ensureQueueMaterialized();
    const currentSong: Song | undefined = this.songs[this.currentIndex];
    const currentId: string = currentSong !== undefined ? currentSong.id : '';
    if (songId === currentId) {
      // 当前歌曲已经在播放，不把它从队列中抽出来插到队首。
      return true;
    }
    this.queue.insertNext(songId, currentId);
    this.queueVersion++;
    return true;
  }
  /** 歌曲是否已在当前播放队列中（队列为空且未被清空时，音乐库本身就是隐式队列）。 */
  isInPlayQueue(songId: string): boolean {
    if (songId.length === 0) {
      return false;
    }
    if (this.queue.ids.length > 0) {
      return this.queue.contains(songId);
    }
    if (this.queue.clearedByUser) {
      return false;
    }
    return this.indexOfId(songId) >= 0 && !this.blocklist.isBlocked(songId);
  }

  /** 追加到播放队列末尾；已在队列中时不重复添加。 */
  addToQueueEnd(songId: string): boolean {
    if (songId.length === 0 || this.blocklist.isBlocked(songId) || this.indexOfId(songId) < 0) {
      return false;
    }
    this.ensureQueueMaterialized();
    if (this.queue.contains(songId)) {
      return true;
    }
    this.queue.addEnd(songId);
    this.queueVersion++;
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

  private scheduleSeekEnd(delayMs: number): void {
    if (this.seekTimer >= 0) {
      clearTimeout(this.seekTimer);
    }
    this.seekTimer = setTimeout(() => {
      this.isSeeking = false;
      this.seekTimer = -1;
    }, delayMs);
  }

  /** 只累计真实播放推进的时间；拖动进度造成的大跳跃不计入。 */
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

  private handleCompleted(): void {
    // 让 AVPlayer 的 stateChange 回调先返回，再切换/重播，避免在回调里释放当前播放器
    setTimeout(() => {
      if (this.songs.length === 0) {
        return;
      }
      this.finalizePlayCount();
      if (this.playMode === PlayModeType.SINGLE) {
        const song: Song | undefined = this.songs[this.currentIndex];
        if (song !== undefined) {
          this.resetPlayTracking(song.id);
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
      // 顺序播放：最后一首自然结束后停在末尾，不自动回到第一首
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

  /**
  * 播控中心循环模式按钮：
  * setTargetLoopMode 给出系统指定模式，直接应用；
  * setLoopMode 给出当前模式，由应用切到下一个。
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

  artists(): string[] {
    return collectArtists(this.songs, UNKNOWN_ARTIST);
  }

  albums(): string[] {
    return collectAlbums(this.songs, UNKNOWN_ALBUM);
  }

  // ---------------- 设置 ----------------

  clearCache(): number {
    // 先中止在途歌词请求，避免清空后又被写回。
    this.lyrics.resetForCacheClear();
    this.covers.cancelBatch();

    const freed: number = this.cache.clearAll();
    for (let i = 0; i < this.songs.length; i++) {
      // 只清理网络封面缓存；本地内嵌封面（.png）保留
      this.songs[i].coverPath = this.cache.resolveCoverPath(this.songs[i]);
    }
    this.cache.saveSongs(this.songs);
    this.cloudCovers.bumpCoverVersion();
    // 歌词懒加载：清缓存后不立即重新请求，等再次播放/重新搜索时再拉取。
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
    const success: boolean = await this.cloudAudio.ensureCloudSongDownloaded(song.id);
    if (!success || requestId !== this.cloudPlayRequestId) {
      return;
    }
    const index: number = this.indexOfId(song.id);
    if (index >= 0) {
      this.playIndex(index);
    }
  }

  isFavorite(songId: string): boolean {
    this.ensurePlaylistCaches();
    return PLAYER_CACHE_STATE.favoriteIds.has(songId);
  }

  /** 切换收藏状态，返回切换后是否已收藏。 */
  toggleFavorite(songId: string): boolean {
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
    return index >= 0 ? this.songs[index] : undefined;
  }

  /** 当前播放歌曲；无歌曲或索引越界时返回 undefined。 */
  currentSong(): Song | undefined {
    if (this.currentIndex < 0 || this.currentIndex >= this.songs.length) {
      return undefined;
    }
    return this.songs[this.currentIndex];
  }

  /** 歌曲累计完整播放次数（本机 + 其他设备）。 */
  playCount(songId: string): number {
    const song: Song | undefined = this.songById(songId);
    if (song === undefined) {
      const stat: PlayStat | undefined = this.playStatsController.statForKey(songId);
      return stat !== undefined ? stat.count : 0;
    }
    const stat: PlayStat | undefined = this.combinedStatForSong(song);
    return stat !== undefined ? stat.count : 0;
  }

  /** 音乐库中未被屏蔽的歌曲；云同步关闭/未登录时同时排除 cloudOnly。返回的数组只读。 */
  visibleSongs(): Song[] {
    const cloudHidden: boolean = this.isCloudSongsHidden();
    const key: string = `${this.libraryVersion}|${this.blockedVersion}|${this.songs.length}|` +
      `${cloudHidden ? 1 : 0}`;
    if (key === PLAYER_CACHE_STATE.visibleSongsKey) {
      return PLAYER_CACHE_STATE.visibleSongs;
    }
    let result: Song[] = filterUnblockedSongs(this.songs,
      (id: string): boolean => this.blocklist.isBlocked(id));
    if (cloudHidden) {
      result = result.filter((song: Song): boolean => !song.cloudOnly);
    }
    PLAYER_CACHE_STATE.visibleSongs = result;
    PLAYER_CACHE_STATE.visibleSongsKey = key;
    return result;
  }

  /** 云同步关闭/未登录时，cloudOnly 歌曲只保留数据，不参与展示、队列与点播。 */
  isCloudSongsHidden(): boolean {
    return !this.cloudAccountLoggedIn();
  }

  /** 关闭云同步时清理不可用的当前云歌曲；仅手动关闭路径调用，退出登录仍走 purge。 */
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

  /** 当前歌曲列表（排序后）首个可见歌曲下标；空库或全部屏蔽时返回 -1。 */
  private firstVisibleSongIndex(): number {
    for (let i = 0; i < this.songs.length; i++) {
      if (!this.blocklist.isBlocked(this.songs[i].id)) {
        return i;
      }
    }
    return -1;
  }

  /** 首次有歌且没有当前歌曲时，选中当前高亮（列表首行可见）歌曲；只设为当前，不自动播放。 */
  private selectHighlightedSongIfNeeded(): void {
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

  /** 当前播放队列：有歌单队列时按队列顺序，否则为音乐库顺序。返回的数组只读。 */
  currentQueueSongs(): Song[] {
    // 读取 queueVersion 以建立 UI 依赖：私有队列数组变化时队列面板需要刷新
    const version: number = this.queueVersion;
    if (version < 0) {
      return [];
    }
    const cloudHidden: boolean = this.isCloudSongsHidden();
    const key: string = `${version}|${this.queue.clearedByUser ? 1 : 0}|${this.queue.ids.length}|` +
      `${this.libraryVersion}|${this.blockedVersion}|${cloudHidden ? 1 : 0}`;
    if (key === PLAYER_CACHE_STATE.queueSongsKey) {
      return PLAYER_CACHE_STATE.queueSongs;
    }
    let result: Song[] = [];
    if (this.queue.clearedByUser) {
      result = [];
    } else if (this.queue.ids.length === 0) {
      result = this.visibleSongs();
    } else {
      result = songsForIds(this.queue.ids,
        (id: string): Song | undefined => this.songById(id),
        (id: string): boolean => this.blocklist.isBlocked(id));
      if (cloudHidden) {
        result = result.filter((song: Song): boolean => !song.cloudOnly);
      }
    }
    PLAYER_CACHE_STATE.queueSongs = result;
    PLAYER_CACHE_STATE.queueSongsKey = key;
    return result;
  }

  playlistSongs(id: string): Song[] {
    const playlist: Playlist | undefined = this.playlistManager.getPlaylist(id);
    if (playlist === undefined) {
      return [];
    }
    const cloudHidden: boolean = this.isCloudSongsHidden();
    return songsForIds(playlist.songIds,
      (songId: string): Song | undefined => this.songById(songId),
      (songId: string): boolean => {
        if (this.blocklist.isBlocked(songId)) {
          return true;
        }
        if (!cloudHidden) {
          return false;
        }
        const song: Song | undefined = this.songById(songId);
        return song !== undefined && song.cloudOnly;
      });
  }

  // ---------------- 歌单管理 ----------------

  /** 改变排序方式并持久化；当前播放歌曲通过 id 重新定位。 */
  sortSongs(mode: SongSortMode, ascending: boolean): void {
    // 用户主动排序优先：取消待执行的统计重排，避免 1.2s 后又被旧统计顺序覆盖。
    if (PLAYER_CACHE_STATE.statsSortTimer >= 0) {
      clearTimeout(PLAYER_CACHE_STATE.statsSortTimer);
      PLAYER_CACHE_STATE.statsSortTimer = -1;
    }
    PLAYER_CACHE_STATE.statsSortPending = false;
    this.sortMode = mode;
    this.sortAscending = ascending;
    this.applySort(true);
    // 排序即改变可见顺序，通知 Index 同步数据源，避免 LazyForEach 保持旧顺序。
    this.bumpLibraryVersion();
  }

  /** 设置页“平衡歌曲音量”开关：持久化并立即作用于当前歌曲。 */
  setVolumeBalance(enabled: boolean): void {
    if (this.volumeBalance === enabled) {
      return;
    }
    this.volumeBalance = enabled;
    this.cache.putBoolean('volumeBalance', enabled);
    this.audio.setVolumeBalance(enabled, this.currentSong());
  }

  private applySort(persist: boolean): void {
    const currentId: string = this.currentIndex >= 0 && this.currentIndex < this.songs.length
      ? this.songs[this.currentIndex].id : '';
    const sorted: Song[] = sortSongsWith(this.songs, this.sortMode, this.sortAscending,
      (song: Song): PlayStat | undefined => this.combinedStatForSong(song));
    this.songs = sorted;
    this.rebuildSongIndex();
    if (currentId.length > 0) {
      this.applyCurrentIndex(this.indexOfId(currentId));
    }
    // 随机播放顺序依赖歌曲下标：排序后按需重建，避免每次排序都做 O(n) 洗牌。
    this.libraryShuffle.invalidate();
    if (persist) {
      this.cache.saveSongs(this.songs);
      this.cache.putNumber('sortMode', this.sortMode);
      this.cache.putBoolean('sortAsc', this.sortAscending);
    }
  }

  /** 按指定方式排序一组歌曲并返回新数组，不修改曲库顺序（二级页局部排序）。 */
  sortSongList(songs: Song[], mode: SongSortMode, ascending: boolean): Song[] {
    return sortSongsWith(songs, mode, ascending,
      (song: Song): PlayStat | undefined => this.combinedStatForSong(song));
  }

  // ---------------- 进度 ----------------

  private saveProgress(): void {
    const song: Song | undefined = this.songs[this.currentIndex];
    if (song === undefined) {
      return;
    }
    this.cache.putString('lastSongId', song.id);
    this.cache.putNumber('lastPosition', this.positionMs);
  }

  /** 自然播完：界面停留在末尾，但记住下次从头开始。 */
  private saveProgressAtStart(): void {
    const song: Song | undefined = this.songs[this.currentIndex];
    if (song === undefined) {
      return;
    }
    this.cache.putString('lastSongId', song.id);
    this.cache.putNumber('lastPosition', 0);
  }

  onBackground(): void {
    if (!this.initialized) {
      return;
    }
    this.saveProgress();
  }

  onForeground(): void {
    // 长锁屏后上一轮云同步可能卡死：先放弃无进展的旧同步，恢复 UI 与可重试状态。
    cloudSyncService.recoverIfStalled();
    if (!this.initialized) {
      return;
    }
    this.audio.syncState();
  }

  async release(): Promise<void> {
    if (this.releasePromise !== undefined) {
      return this.releasePromise;
    }
    const wasInitialized: boolean = this.initialized;
    this.initialized = false;
    importNotificationService.cancel();
    void cloudTransferNotificationService.cancel();
    await backgroundTaskCoordinator.setImportActive(false);
    await backgroundTaskCoordinator.setSyncActive(false);
    await backgroundTaskCoordinator.setCloudTransferActive(false);
    this.releasePromise = this.doRelease(wasInitialized);
    try {
      await this.releasePromise;
    }
    finally {
      this.releasePromise = undefined;
    }
  }
  private async doRelease(wasInitialized: boolean): Promise<void> {
    if (wasInitialized) {
      this.saveProgress();
    }
    this.covers.flushPendingSave();
    this.cloudCovers.dispose();
    this.cloudLibrary.dispose();
    this.lyricsService.release();
    await this.audio.release();
    await this.cache.flush();
  }
}
