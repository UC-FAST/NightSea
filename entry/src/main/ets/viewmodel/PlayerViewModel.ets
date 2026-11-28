import { UNKNOWN_ARTIST, UNKNOWN_ALBUM, ROOT_FOLDER_NAME } from '../common/Constants';
import { common } from '@kit.AbilityKit';
import { UIContext } from '@kit.ArkUI';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { withTimeout } from '../common/AsyncTimeout';
import { showAppToast } from '../common/Toast';
import { Song, SongSortMode, sortModeFromNumber } from '../model/Song';
import { ContinuationSnapshot } from '../model/ContinuationSnapshot';
import { PlayStat } from '../model/PlayStat';
import { BlockedState } from '../model/BlockedState';
import { FAVORITE_PLAYLIST_ID, FAVORITE_PLAYLIST_NAME, Playlist } from '../model/Playlist';
import { SongKey } from '../common/SongKey';
import { modeFromNumber, nextPlayMode, PlayModeType, playModeKey } from '../model/PlayMode';
import { LyricsLine } from '../model/Lyrics';
import { AudioCallbacks, AudioService } from '../service/AudioService';
import { CacheService, LyricsSource } from '../service/CacheService';
import { CardCommandController } from './controllers/CardCommandController';
import { PlayStatsController } from './controllers/PlayStatsController';
import { ContinuationMatcher } from './controllers/ContinuationMatcher';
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
import { SongInfoService } from '../service/SongInfoService';
import { ShareService } from '../service/ShareService';
import { SongSaveService, SongSaveStatus } from '../service/SongSaveService';
import { TOAST_DEFAULT_MS, TOAST_LONG_MS, TOAST_SHORT_MS } from '../common/Timing';
import { I18n } from '../common/I18n';
import { AccountService } from '../service/AccountService';
import { cloudSyncService } from '../service/CloudSyncService';
import { SongMetaRow } from '../model/SongMetaRow';
import { SongFileRow } from '../model/SongFileRow';
import { CoverFileRow } from '../model/CoverFileRow';

/** 封面版本号合并通知间隔：云端封面分批恢复时避免每次恢复都整列表刷新。 */
const COVER_VERSION_BUMP_DEBOUNCE_MS: number = 200;
/** 云端封面路径按行持久化的合并间隔。 */
const CLOUD_COVER_PERSIST_DEBOUNCE_MS: number = 300;
/** 云同步通知合并间隔：首轮同步多条通知只触发一次曲库重载。 */
const CLOUD_SYNC_RELOAD_DEBOUNCE_MS: number = 250;
const PREVIOUS_RESTART_THRESHOLD_MS: number = 10000;
const PLAY_PROGRESS_SAVE_INTERVAL_MS: number = 5000;
/** 播放统计排序合并间隔：避免每首歌开始都全库重排并触发列表重建。 */
const STATS_SORT_DEBOUNCE_MS: number = 1200;
const PLAY_TICK_MAX_DELTA_MS: number = 1500;
/** 进度 UI 刷新间隔：timeUpdate 默认 100ms，无需每次都重建进度组件。 */
const UI_POSITION_INTERVAL_MS: number = 200;
const PLAY_COUNT_COMPLETE_RATIO: number = 0.75;
const MISSING_PRUNE_DELAY_MS: number = 800;
const MASS_MISSING_MIN_COUNT: number = 5;
const MASS_MISSING_RATIO: number = 0.9;
const PLAY_FAILURE_RETRY_DELAY_MS: number = 800;
const SEEK_IDLE_TIMEOUT_MS: number = 2000;
const SEEK_RESUME_DEBOUNCE_MS: number = 400;
const SONG_META_PUSH_DEBOUNCE_MS: number = 500;
const PROGRESS_RESTORE_GUARD_MS: number = 1000;
/** 接续跨设备匹配歌曲时允许的时长误差（毫秒）。 */

/** 文件夹同步进度的最小 UI 刷新间隔，避免大量跳过项导致频繁重绘。 */
/** 导入前置步骤（后台任务/通知）的最长等待，超时后继续导入。 */
/** 单文件复制与解析的最长等待。 */
/** 导入无进度心跳的最长时间，超过后强制复位门闩。 */
/** 单批导入的硬超时，避免长时间占用导入门闩。 */
/** 导入看门狗检查间隔。 */
/** 外部分享导入最大重试次数（约 3 分钟），避免门闩异常时无限排队。 */
const NOTIFICATION_PROMPT_SUPPRESSED: string = 'notificationPromptSuppressed';
/** 文件夹同步无进度心跳的最长时间（扫描大目录可能较慢）。 */
/** 文件选择器用户取消时返回的错误码，不提示失败。 */

/** 单个音乐文件夹的同步统计，供设置页汇总提示。 */
class FolderSyncResult {
  ok: boolean = true;
  /** 扫描为空，已保留原有歌曲。 */
  keptEmpty: boolean = false;
  /** 扫描结果异常，已保留原有歌曲。 */
  keptPartial: boolean = false;
  error: string = '';
  added: number = 0;
  removed: number = 0;
  /** 同路径刷新 + 改名/移动。 */
  updated: number = 0;
  skipped: number = 0;
  failed: number = 0;
  lyricsImported: number = 0;
  /** 本次扫描命中的已屏蔽歌曲数（按 id 去重）。 */
  blocked: number = 0;

  merge(other: FolderSyncResult): void {
    this.ok = this.ok && other.ok;
    this.keptEmpty = this.keptEmpty || other.keptEmpty;
    this.keptPartial = this.keptPartial || other.keptPartial;
    if (this.error.length === 0) {
      this.error = other.error;
    }
    this.added += other.added;
    this.removed += other.removed;
    this.updated += other.updated;
    this.skipped += other.skipped;
    this.failed += other.failed;
    this.lyricsImported += other.lyricsImported;
    this.blocked += other.blocked;
  }
}

/** 单文件夹同步的扫描快照：供"同步全部"在所有文件夹处理完后统一删除缺失歌曲。 */
class FolderSyncSnapshot {
  uri: string = '';
  /** 本次扫描到的路径键（含处理过程中新增/移动写入的路径）。 */
  scannedKeys: Set<string> = new Set<string>();
  /** 扫描成功且未被空结果/部分结果保护拦截，可用于删除。 */
  deletable: boolean = false;
}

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
  songKeys: Map<string, string> = new Map<string, string>();
  shuffleOrderDirty: boolean = true;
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
    this.flushContinueToast();
  }

  /**
   * UI 首次挂载后重新绑定音频回调。
   * 卡片冷启动可能在无 Index 的情况下完成 init，此时 AudioService 捕获的是原始实例；
   * 通过 @State 代理调用本方法后，回调改由代理触发，播放进度/状态才能刷新界面。
   */
  attachUI(ui: UIContext): void {
    this.uiContext = ui;
    this.importer.flushPendingExternalToast();
    this.flushContinueToast();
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
  private shuffleOrder: number[] = [];
  private shuffleCursor: number = -1;
  private queueShuffleOrder: string[] = [];
  private queueShuffleVersion: number = -1;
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
        this.currentIndex = index;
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
      getPlayQueueIds: (): string[] => this.playQueueIds,
      setPlayQueueIds: (ids: string[]): void => {
        this.playQueueIds = ids;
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
      removeCloudOnlyEntries: (ids: string[]): Promise<void> => this.removeCloudOnlyEntries(ids),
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
      removeCloudOnlyEntries: (ids: string[]): Promise<void> => this.removeCloudOnlyEntries(ids),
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
        this.currentIndex = index;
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
      getPlayQueueIds: (): string[] => this.playQueueIds,
      setPlayQueueIds: (ids: string[]): void => {
        this.playQueueIds = ids;
      },
      bumpQueueVersion: (): void => {
        this.queueVersion++;
      },
      removeIdsFromPlaylists: (ids: string[]): void => {
        this.playlistManager.removeIdsFromPlaylists(ids);
      },
      rebuildShuffleOrder: (): void => {
        this.rebuildShuffleOrder();
      },
      applySort: (persist: boolean): void => {
        this.applySort(persist);
      },
      bumpLibraryVersion: (): void => {
        this.bumpLibraryVersion();
      },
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
        this.currentIndex = index;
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
        this.currentIndex = index;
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
      nextPlayableIndex: (index: number, step: number): number => this.nextPlayableIndex(index, step),
      getPlayQueueIds: (): string[] => this.playQueueIds,
      setPlayQueueIds: (ids: string[]): void => {
        this.playQueueIds = ids;
      },
      setQueueRemovedAt: (index: number): void => {
        this.queueRemovedAt = index;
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
        this.currentIndex = index;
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
      getPlayQueueIds: (): string[] => this.playQueueIds,
      setPlayQueueIds: (ids: string[]): void => {
        this.playQueueIds = ids;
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
        this.rebuildShuffleOrder();
      },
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
  private pendingContinuation: ContinuationSnapshot | undefined = undefined;
  private pendingContinueToast: string = '';
  /** 接续恢复任务版本：连续接续时旧任务不得再落到播放状态。 */
  private continuationRestoreToken: number = 0;
  audioWifiOnlyEnabled: boolean = false;
  autoUploadImportedEnabled: boolean = true;
  cloudAudioBusy: boolean = false;
  private cloudDownloadingIds: Set<string> = new Set<string>();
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
    try {
      this.cache.init(context);
      AccountService.init(context);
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
      cloudSyncService.loadCachedState(context);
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
            if (!this.blocklist.isBlocked(lastSongId)) {
              this.currentIndex = i;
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
      this.rebuildShuffleOrder();
      this.initialized = true;
      // 后台补齐从未尝试过的歌曲封面，不阻塞启动。
      this.covers.refreshMissingCovers(false);
      this.flushPendingContinuation();
      this.flushCardCommands();
      this.importer.drainExternalImports();
      // 首屏渲染后再异步校验缺失文件，避免逐首同步 IO 阻塞启动。
      if (songsOk) {
        this.schedulePruneMissingSongs();
      }
    }
    catch (err) {
      this.initialized = false;
      Logger.error('ViewModel', `init failed: ${(err as BusinessError).message}`);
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
      this.pruneMissingSongsAsync().catch((err: BusinessError) => {
        Logger.warn('LibraryStartup', `async prune failed: ${err.message}`);
      });
    }, MISSING_PRUNE_DELAY_MS);
  }

  /** 异步移除沙箱文件已不存在的歌曲；按 id 应用，兼容期间发生的排序/导入。 */
  private async pruneMissingSongsAsync(): Promise<void> {
    if (this.songs.length === 0) {
      return;
    }
    const snapshot: Song[] = this.songs.slice();
    const paths: string[] = [];
    for (let i = 0; i < snapshot.length; i++) {
      const song: Song = snapshot[i];
      if (song.cloudOnly) {
        continue;
      }
      paths.push(song.filePath);
    }
    const flags: boolean[] = [];
    for (let i = 0; i < paths.length; i += 32) {
      const end: number = Math.min(i + 32, paths.length);
      const tasks: Promise<boolean>[] = [];
      for (let j = i; j < end; j++) {
        const path: string = paths[j];
        if (path.length === 0) {
          tasks.push(Promise.resolve<boolean>(false));
        } else {
          tasks.push(this.fileExistsAsync(path));
        }
      }
      const results: boolean[] = await Promise.all(tasks);
      for (let k = 0; k < results.length; k++) {
        flags.push(results[k]);
      }
    }
    const missingIds: Set<string> = new Set<string>();
    let cursor: number = 0;
    for (let i = 0; i < snapshot.length; i++) {
      const song: Song = snapshot[i];
      if (song.cloudOnly) {
        continue;
      }
      const exists: boolean = flags[cursor];
      cursor++;
      if (!exists) {
        missingIds.add(song.id);
      }
    }
    const removed: number = missingIds.size;
    if (removed === 0) {
      return;
    }
    const total: number = snapshot.length;
    const allMissing: boolean = removed === total;
    const massMissing: boolean = allMissing ||
      (removed >= MASS_MISSING_MIN_COUNT && removed / total >= MASS_MISSING_RATIO);
    if (massMissing) {
      Logger.warn('LibraryStartup',
        `mass missing blocked removed=${removed}/${total}, database kept unchanged`);
      this.notifyMissingSongs(removed);
      return;
    }
    Logger.info('LibraryStartup',
      `async prune removed=${removed} remaining=${total - removed} total=${total}`);
    const removedSongs: Song[] = [];
    const alive: Song[] = [];
    for (let i = 0; i < snapshot.length; i++) {
      const song: Song = snapshot[i];
      if (missingIds.has(song.id)) {
        removedSongs.push(song);
      }
    }
    for (let i = 0; i < this.songs.length; i++) {
      const song: Song = this.songs[i];
      if (!missingIds.has(song.id)) {
        alive.push(song);
      }
    }
    const currentId: string = this.currentIndex >= 0 && this.currentIndex < this.songs.length
      ? this.songs[this.currentIndex].id : '';
    this.songs = alive;
    this.bumpLibraryVersion();
    this.cache.saveSongs(this.songs);
    this.rebuildSongIndex();
    const context: common.UIAbilityContext | undefined = this.context;
    const removedKeys: string[] = [];
    for (let i = 0; i < removedSongs.length; i++) {
      removedKeys.push(SongKey.of(removedSongs[i]));
    }
    if (context !== undefined) {
      cloudSyncService.deleteCoverFiles(context, removedKeys).catch(() => {
      });
      cloudSyncService.deleteSongFiles(context, removedKeys).catch(() => {
      });
    }
    for (let i = 0; i < removedSongs.length; i++) {
      SongInfoService.invalidate(removedSongs[i].filePath);
      this.cache.deleteSong(removedSongs[i], this.songs);
      this.cache.removeCloudAudioCopy(removedSongs[i]);
    }
    let removedCurrent: boolean = false;
    for (let i = 0; i < removedSongs.length; i++) {
      if (currentId.length > 0 && removedSongs[i].id === currentId) {
        removedCurrent = true;
        break;
      }
    }
    if (removedCurrent) {
      try {
        await this.audio.stop();
      } catch (err) {
      }
      this.isPlaying = false;
      this.isSeeking = false;
      this.positionMs = 0;
      this.durationMs = 0;
      this.currentIndex = -1;
      this.lyrics.resetState(false);
      this.cache.putString('lastSongId', '');
      this.cache.putNumber('lastPosition', 0);
    } else if (currentId.length > 0) {
      this.currentIndex = this.indexOfId(currentId);
    }
    this.notifyMissingSongs(removed);
    Logger.warn('Library', `removed ${removed} missing file(s)`);
  }

  /** 文件存在性检查走异步 IO，避免主线程同步 access。 */
  private async fileExistsAsync(path: string): Promise<boolean> {
    try {
      return await fileIo.access(path);
    } catch (err) {
      return false;
    }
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

  /** 歌曲稳定键缓存：渲染路径避免重复 trim/lower/concat。 */
  private songKeyOf(song: Song): string {
    const cacheKey: string = `${song.id}\u001F${song.contentHash}`;
    const cached: string | undefined = PLAYER_CACHE_STATE.songKeys.get(cacheKey);
    if (cached !== undefined) {
      return cached;
    }
    const value: string = SongKey.of(song);
    PLAYER_CACHE_STATE.songKeys.set(cacheKey, value);
    return value;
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
    const song: Song | undefined = this.currentSong();
    if (!this.initialized || song === undefined) {
      return undefined;
    }
    const snapshot: ContinuationSnapshot = new ContinuationSnapshot();
    snapshot.songId = song.id;
    snapshot.contentHash = song.contentHash;
    snapshot.sourcePath = song.sourcePath;
    snapshot.title = song.title;
    snapshot.artist = song.artist;
    snapshot.durationMs = song.durationMs;
    snapshot.size = song.size;
    let position: number = Math.max(0, this.positionMs);
    if (snapshot.durationMs > 0) {
      position = Math.min(position, snapshot.durationMs);
      // 接近结尾时从头开始，与启动恢复逻辑保持一致，避免目标端立刻播完
      if (position >= snapshot.durationMs - PROGRESS_RESTORE_GUARD_MS) {
        position = 0;
      }
    }
    snapshot.positionMs = position;
    snapshot.playing = this.isPlaying;
    return snapshot;
  }

  /** 源端迁移前暂停并保存进度，避免目标设备接续后双端同时出声。 */
  pauseForContinuation(): void {
    if (!this.initialized) {
      return;
    }
    this.pause();
    this.saveProgress();
  }

  /**
   * 目标端恢复接续：本地命中直接恢复；cloudOnly 下载后恢复；
   * 本地无条目且账号已登录时，从云端候选回退匹配。
   */
  applyContinuation(snapshot: ContinuationSnapshot): void {
    if (!this.initialized) {
      this.pendingContinuation = snapshot;
      return;
    }
    this.startContinuationRestore(snapshot).catch((err: BusinessError) => {
      Logger.warn('Continue', `restore failed: ${err.message}`);
    });
  }

  private async startContinuationRestore(snapshot: ContinuationSnapshot): Promise<void> {
    const token: number = ++this.continuationRestoreToken;
    const song: Song | undefined = await this.resolveContinuationSong(snapshot);
    if (token !== this.continuationRestoreToken || !this.initialized) {
      return;
    }
    if (song === undefined) {
      this.notifyContinuationMissing(snapshot);
      return;
    }
    if (this.blocklist.isBlocked(song.id)) {
      Logger.info('Continue', `skip blocked song: ${song.id}`);
      this.notifyContinuationMissing(snapshot);
      return;
    }
    if (song.cloudOnly) {
      if (!AccountService.load().isLoggedIn()) {
        Logger.info('Continue', `skip cloud-only song without account: ${song.id}`);
        return;
      }
      Logger.info('Continue', `download cloud-only song for continuation: ${song.id}`);
      // 严格复用现有下载入口：仅 Wi-Fi 偏好开启且非 Wi-Fi 时会在此返回 false 并提示。
      const downloaded: boolean = await this.cloudAudio.ensureCloudSongDownloaded(song.id, true);
      if (token !== this.continuationRestoreToken || !this.initialized) {
        return;
      }
      if (!downloaded) {
        return;
      }
      const index: number = this.indexOfId(song.id);
      if (index < 0) {
        this.notifyContinuationMissing(snapshot);
        return;
      }
      this.restoreContinuationPlayback(this.songs[index], snapshot);
      return;
    }
    this.restoreContinuationPlayback(song, snapshot);
  }

  /** 本地优先；未命中时在账号已登录的前提下回退到云端候选。 */
  private async resolveContinuationSong(snapshot: ContinuationSnapshot): Promise<Song | undefined> {
    const local: Song | undefined = this.continuationMatcher.resolve(snapshot);
    if (local !== undefined) {
      return local;
    }
    if (!AccountService.load().isLoggedIn()) {
      return undefined;
    }
    const candidates: Song[] = await this.cloudLibrary.loadContinuationCandidates();
    const cloudSong: Song | undefined = this.continuationMatcher.resolveIn(snapshot, candidates);
    if (cloudSong === undefined) {
      return undefined;
    }
    Logger.info('Continue', `resolved cloud candidate: ${cloudSong.title}`);
    return this.cloudLibrary.ensureContinuationSongEntry(cloudSong);
  }

  private restoreContinuationPlayback(song: Song, snapshot: ContinuationSnapshot): void {
    if (song.cloudOnly) {
      Logger.warn('Continue', `skip cloud-only song without download: ${song.id}`);
      return;
    }
    const index: number = this.indexOfId(song.id);
    if (index < 0) {
      this.notifyContinuationMissing(snapshot);
      return;
    }
    let position: number = Math.max(0, snapshot.positionMs);
    if (song.durationMs > 0) {
      position = Math.min(position, song.durationMs);
      if (position >= song.durationMs - PROGRESS_RESTORE_GUARD_MS) {
        position = 0;
      }
    }
    this.currentIndex = index;
    this.durationMs = song.durationMs;
    this.positionMs = position;
    // 先落 UI 状态：冷启动时音频回调可能早于 Index attachUI
    this.isPlaying = snapshot.playing;
    this.isSeeking = false;
    this.resetPlayTracking(song.id);
    this.audio.load(song, snapshot.playing, position);
    this.audio.setFavoriteState(this.isFavorite(song.id));
    this.lyrics.loadLyrics(song, false);
    this.covers.ensureCover(song, true);
    this.saveProgress();
    AppStorage.setOrCreate('playerOpenVersion', Date.now());
    Logger.info('Continue', `restored ${song.id} at ${position}ms playing=${snapshot.playing}`);
  }

  private notifyContinuationMissing(snapshot: ContinuationSnapshot): void {
    Logger.warn('Continue', `song not found: id=${snapshot.songId} size=${snapshot.size} ` +
      `duration=${snapshot.durationMs} title=${snapshot.title}`);
    this.pendingContinueToast =
      I18n.t('continue_song_missing', I18n.displaySongTitle(snapshot.title));
    this.flushContinueToast();
  }

  private flushPendingContinuation(): void {
    const pending: ContinuationSnapshot | undefined = this.pendingContinuation;
    if (pending === undefined) {
      return;
    }
    this.pendingContinuation = undefined;
    this.applyContinuation(pending);
  }

  private flushContinueToast(): void {
    if (this.pendingContinueToast.length === 0 || this.uiContext === undefined) {
      return;
    }
    const message: string = this.pendingContinueToast;
    this.pendingContinueToast = '';
    this.showToast(message, TOAST_LONG_MS);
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
    if (failedId.length > 0 && this.playQueueIds.length > 0) {
      const queueIndex: number = this.playQueueIds.indexOf(failedId);
      if (queueIndex >= 0) {
        this.queueRemovedAt = queueIndex;
        this.playQueueIds = this.playQueueIds.filter((id: string) => id !== failedId);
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
      if (this.playQueueIds.length > 0) {
        this.next();
        return;
      }
      if (this.currentIndex < 0) {
        return;
      }
      const nextIndex: number = failedIndex >= 0 ? (failedIndex + 1) % this.songs.length : 0;
      this.playIndex(this.nextPlayableIndex(nextIndex, 1));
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
    this.queueRemovedAt = -1;
    // 新曲目进入加载即视为播放态，避免暂停时切歌徽标先显示播放再切换为暂停
    this.isPlaying = true;
    this.currentIndex = index;
    if (this.playMode === PlayModeType.SHUFFLE) {
      if (PLAYER_CACHE_STATE.shuffleOrderDirty || this.shuffleOrder.length !== this.songs.length) {
        this.rebuildShuffleOrder();
      }
      const pos: number = this.shuffleOrder.indexOf(index);
      if (pos >= 0) {
        this.shuffleCursor = pos;
      }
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
    if (this.songs.length === 0) {
      return;
    }
    if (this.playQueueIds.length === 0) {
      this.releaseClearedQueueFlag();
    }
    if (this.playQueueIds.length > 0) {
      this.playQueueStep(1);
      return;
    }
    if (this.playMode === PlayModeType.SHUFFLE) {
      this.playShuffle(1);
      return;
    }
    let index: number = this.currentIndex + 1;
    if (index >= this.songs.length) {
      index = 0;
    }
    this.playIndex(this.nextPlayableIndex(index, 1));
  }

  /** 强制切到上一首；用于滑动切歌，不按播放进度回到开头。 */
  previousTrack(): void {
    if (this.songs.length === 0) {
      return;
    }
    if (this.playQueueIds.length === 0) {
      this.releaseClearedQueueFlag();
    }
    if (this.playQueueIds.length > 0) {
      this.playQueueStep(-1);
      return;
    }
    if (this.playMode === PlayModeType.SHUFFLE) {
      this.playShuffle(-1);
      return;
    }
    let index: number = this.currentIndex - 1;
    if (index < 0) {
      index = this.playMode === PlayModeType.SEQUENCE ? 0 : this.songs.length - 1;
    }
    this.playIndex(this.nextPlayableIndex(index, -1));
  }
  /** 预览下一首，不改变当前播放、队列或随机游标。 */
  peekNextSong(): Song | undefined {
    return this.peekRelativeSong(1);
  }

  /** 预览上一首，不改变当前播放、队列或随机游标。 */
  peekPreviousSong(): Song | undefined {
    return this.peekRelativeSong(-1);
  }

  private peekRelativeSong(step: number): Song | undefined {
    if (this.songs.length === 0) {
      return undefined;
    }
    if (this.playQueueIds.length > 0) {
      if (this.playMode === PlayModeType.SHUFFLE) {
        if (this.queueShuffleVersion !== this.queueVersion ||
          this.queueShuffleOrder.length !== this.playQueueIds.length) {
          this.rebuildQueueShuffleOrder(this.playQueueIds);
        }
        return this.peekQueueShuffleSong(step);
      }
      return this.peekQueueSong(step);
    }
    if (this.playMode === PlayModeType.SHUFFLE) {
      if (PLAYER_CACHE_STATE.shuffleOrderDirty || this.shuffleOrder.length !== this.songs.length) {
        this.rebuildShuffleOrder();
      }
      return this.peekShuffleSong(step);
    }
    let start: number = this.currentIndex + step;
    if (start >= this.songs.length) {
      start = 0;
    }
    if (start < 0) {
      start = this.playMode === PlayModeType.SEQUENCE ? 0 : this.songs.length - 1;
    }
    const index: number = this.nextPlayableIndex(start, step);
    return index >= 0 ? this.songs[index] : undefined;
  }

  private peekQueueSong(step: number): Song | undefined {
    const ids: string[] = this.playQueueIds;
    if (ids.length === 0) {
      return undefined;
    }
    const currentId: string = this.currentIndex >= 0 && this.currentIndex < this.songs.length
      ? this.songs[this.currentIndex].id : '';
    let pos: number = ids.indexOf(currentId);
    if (pos < 0) {
      if (this.queueRemovedAt >= 0) {
        pos = this.queueRemovedAt - step;
      } else {
        pos = step > 0 ? -1 : 0;
      }
    }
    if (step < 0 && pos === 0 && this.playMode === PlayModeType.SEQUENCE) {
      const first: number = this.indexOfId(ids[0]);
      if (first >= 0 && !this.songs[first].cloudOnly) {
        return this.songs[first];
      }
      return undefined;
    }
    for (let i = 1; i <= ids.length; i++) {
      let nextPos: number = pos + step * i;
      while (nextPos < 0) {
        nextPos += ids.length;
      }
      nextPos = nextPos % ids.length;
      const target: number = this.indexOfId(ids[nextPos]);
      if (target >= 0 && !this.songs[target].cloudOnly) {
        return this.songs[target];
      }
    }
    return undefined;
  }

  private peekQueueShuffleSong(step: number): Song | undefined {
    const ids: string[] = this.playQueueIds;
    const order: string[] = this.queueShuffleOrder;
    if (ids.length === 0 || order.length === 0) {
      return undefined;
    }
    const currentId: string = this.currentIndex >= 0 && this.currentIndex < this.songs.length
      ? this.songs[this.currentIndex].id : '';
    let cursor: number = order.indexOf(currentId);
    if (cursor < 0) {
      cursor = step > 0 ? -1 : 0;
    }
    const size: number = order.length;
    for (let i = 0; i < size; i++) {
      cursor = (cursor + step + size) % size;
      const target: number = this.indexOfId(order[cursor]);
      if (target >= 0 && !this.blocklist.isBlocked(order[cursor]) && !this.songs[target].cloudOnly) {
        return this.songs[target];
      }
    }
    return undefined;
  }

  private peekShuffleSong(step: number): Song | undefined {
    const order: number[] = this.shuffleOrder;
    if (order.length === 0) {
      return undefined;
    }
    if (this.currentIndex < 0) {
      let start: number = step >= 0 ? -1 : 0;
      for (let i = 0; i < order.length; i++) {
        start = (start + step + order.length) % order.length;
        const candidate: Song | undefined = this.songs[order[start]];
        if (candidate !== undefined && !this.blocklist.isBlocked(candidate.id) && !candidate.cloudOnly) {
          return candidate;
        }
      }
      return undefined;
    }
    let cursor: number = this.shuffleCursor;
    if (cursor < 0) {
      cursor = order.indexOf(this.currentIndex);
      if (cursor < 0) {
        this.rebuildShuffleOrder();
        cursor = this.shuffleCursor >= 0 ? this.shuffleCursor : 0;
      }
    }
    for (let i = 0; i < order.length; i++) {
      cursor = (cursor + step + order.length) % order.length;
      const candidate: Song | undefined = this.songs[order[cursor]];
      if (candidate !== undefined && !this.blocklist.isBlocked(candidate.id) && !candidate.cloudOnly) {
        return candidate;
      }
    }
    return undefined;
  }

  /** 用户清空队列后回落到音乐库顺序时，让队列面板显示真实顺序。 */
  private releaseClearedQueueFlag(): void {
    if (this.queueClearedByUser) {
      this.queueClearedByUser = false;
      this.queueVersion++;
    }
  }

  previous(): void {
    if (this.songs.length === 0) {
      return;
    }
    if (this.positionMs > PREVIOUS_RESTART_THRESHOLD_MS) {
      this.seekTo(0);
      return;
    }
    this.previousTrack();
  }
  private nextPlayableIndex(index: number, step: number): number {
    if (this.songs.length === 0) {
      return -1;
    }
    let cursor: number = index >= 0 && index < this.songs.length ? index : 0;
    for (let i = 0; i < this.songs.length; i++) {
      const song: Song | undefined = this.songs[cursor];
      if (song !== undefined && !this.blocklist.isBlocked(song.id) && !song.cloudOnly) {
        return cursor;
      }
      cursor += step;
      if (cursor >= this.songs.length) {
        cursor = 0;
      }
      else if (cursor < 0) {
        cursor = this.songs.length - 1;
      }
    }
    return -1;
  }

  // ---------------- 播放队列 ----------------

  /**
  * 歌单播放队列（仅存歌曲 id）。
  * 为空时按音乐库顺序播放；currentIndex 始终指向音乐库，保证封面/歌词/实况窗等逻辑不变。
  */
  private playQueueIds: string[] = [];
  private queueClearedByUser: boolean = false;
  /** 队列中当前歌曲被移除后的位置，供“下一首/上一首”从相邻项继续。 */
  private queueRemovedAt: number = -1;
  private prefetchCloudNextEnabled: boolean = false;

  clearPlayQueue(): void {
    this.playQueueIds = [];
    this.queueClearedByUser = false;
    this.queueRemovedAt = -1;
    this.prefetchCloudNextEnabled = false;
    this.queueVersion++;
  }

  /** 用户主动清空队列：列表保持空态，直到重新点歌或重新入队。 */
  clearPlayQueueByUser(): void {
    this.playQueueIds = [];
    this.queueClearedByUser = true;
    this.queueRemovedAt = -1;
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
    this.playQueueIds = ids;
    this.queueClearedByUser = false;
    this.queueVersion++;
  }

  private nextQueueSongForPrefetch(): Song | undefined {
    const ids: string[] = this.playQueueIds;
    if (ids.length === 0 || this.playMode === PlayModeType.SINGLE) {
      return undefined;
    }
    const currentId: string = this.currentIndex >= 0 && this.currentIndex < this.songs.length
      ? this.songs[this.currentIndex].id : '';
    if (currentId.length === 0) {
      return undefined;
    }
    if (this.playMode === PlayModeType.SHUFFLE) {
      if (this.queueShuffleVersion !== this.queueVersion ||
        this.queueShuffleOrder.length !== ids.length) {
        this.rebuildQueueShuffleOrder(ids);
      }
      const order: string[] = this.queueShuffleOrder;
      if (order.length === 0) {
        return undefined;
      }
      let cursor: number = order.indexOf(currentId);
      for (let i = 0; i < order.length; i++) {
        cursor = (cursor + 1) % order.length;
        const id: string = order[cursor];
        if (id === currentId) {
          continue;
        }
        const target: number = this.indexOfId(id);
        if (target >= 0 && !this.blocklist.isBlocked(id)) {
          return this.songs[target];
        }
      }
      return undefined;
    }
    const pos: number = ids.indexOf(currentId);
    if (pos < 0) {
      return undefined;
    }
    for (let i = 1; i <= ids.length; i++) {
      let nextPos: number = pos + i;
      if (nextPos >= ids.length) {
        if (this.playMode === PlayModeType.SEQUENCE) {
          return undefined;
        }
        nextPos = nextPos % ids.length;
      }
      const id: string = ids[nextPos];
      if (id === currentId) {
        continue;
      }
      const target: number = this.indexOfId(id);
      if (target >= 0 && !this.blocklist.isBlocked(id)) {
        return this.songs[target];
      }
    }
    return undefined;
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
    if (this.playQueueIds.length > 0) {
      return;
    }
    if (this.queueClearedByUser) {
      this.queueClearedByUser = false;
      return;
    }
    const visible: Song[] = this.visibleSongs();
    const ids: string[] = [];
    for (let i = 0; i < visible.length; i++) {
      ids.push(visible[i].id);
    }
    this.playQueueIds = ids;
    this.queueClearedByUser = false;
    this.queueVersion++;
  }

  removeFromQueue(songId: string): void {
    this.ensureQueueMaterialized();
    const index: number = this.playQueueIds.indexOf(songId);
    if (index < 0) {
      return;
    }
    const current: Song | undefined = this.currentSong();
    this.playQueueIds.splice(index, 1);
    if (current !== undefined && current.id === songId) {
      this.queueRemovedAt = index;
    }
    if (this.playQueueIds.length === 0) {
      this.queueClearedByUser = true;
    }
    this.queueVersion++;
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
    this.playQueueIds = ids;
    this.queueClearedByUser = false;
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
    const ids: string[] = this.playQueueIds.filter((id: string) => id !== songId);
    let pos: number = ids.indexOf(currentId);
    if (pos < 0) {
      pos = -1;
    }
    ids.splice(pos + 1, 0, songId);
    this.playQueueIds = ids;
    this.queueClearedByUser = false;
    this.queueRemovedAt = -1;
    this.queueVersion++;
    return true;
  }
  /** 歌曲是否已在当前播放队列中（队列为空且未被清空时，音乐库本身就是隐式队列）。 */
  isInPlayQueue(songId: string): boolean {
    if (songId.length === 0) {
      return false;
    }
    if (this.playQueueIds.length > 0) {
      return this.playQueueIds.indexOf(songId) >= 0;
    }
    if (this.queueClearedByUser) {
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
    if (this.playQueueIds.indexOf(songId) >= 0) {
      return true;
    }
    this.playQueueIds = this.playQueueIds.concat([songId]);
    this.queueClearedByUser = false;
    this.queueRemovedAt = -1;
    this.queueVersion++;
    return true;
  }

  /** 在歌单队列内前后切换；跳过已被删除/屏蔽的歌曲。 */
  private playQueueStep(step: number): void {
    const ids: string[] = this.playQueueIds;
    if (ids.length === 0) {
      return;
    }
    if (this.playMode === PlayModeType.SHUFFLE) {
      this.playQueueShuffleStep(step, ids);
      return;
    }
    const currentId: string = this.currentIndex >= 0 && this.currentIndex < this.songs.length
      ? this.songs[this.currentIndex].id : '';
    let pos: number = ids.indexOf(currentId);
    if (pos < 0) {
      if (this.queueRemovedAt >= 0) {
        // 当前歌曲已从队列移除：从它原来的位置继续，而不是回到队首。
        pos = this.queueRemovedAt - step;
      }
      else {
        pos = step > 0 ? -1 : 0;
      }
    }
    if (step < 0 && pos === 0 && this.playMode === PlayModeType.SEQUENCE) {
      const first: number = this.indexOfId(ids[0]);
      if (first >= 0 && !this.songs[first].cloudOnly) {
        this.playIndex(first);
      }
      return;
    }
    for (let i = 1; i <= ids.length; i++) {
      let nextPos: number = pos + step * i;
      while (nextPos < 0) {
        nextPos += ids.length;
      }
      nextPos = nextPos % ids.length;
      const target: number = this.indexOfId(ids[nextPos]);
      if (target >= 0 && !this.songs[target].cloudOnly) {
        this.playIndex(target);
        return;
      }
    }
  }

  /**
  * 队列随机：按洗牌序列前后移动，一轮内不重复；
  * 跳过已删除/屏蔽的歌曲，队列只有一首时重播该曲。
  */
  private playQueueShuffleStep(step: number, ids: string[]): void {
    if (ids.length === 0) {
      return;
    }
    if (this.queueShuffleVersion !== this.queueVersion ||
      this.queueShuffleOrder.length !== ids.length) {
      this.rebuildQueueShuffleOrder(ids);
    }
    const order: string[] = this.queueShuffleOrder;
    const currentId: string = this.currentIndex >= 0 && this.currentIndex < this.songs.length
      ? this.songs[this.currentIndex].id : '';
    let cursor: number = order.indexOf(currentId);
    if (cursor < 0) {
      cursor = step > 0 ? -1 : 0;
    }
    const size: number = order.length;
    for (let i = 0; i < size; i++) {
      cursor = (cursor + step + size) % size;
      const target: number = this.indexOfId(order[cursor]);
      if (target >= 0 && !this.blocklist.isBlocked(order[cursor]) && !this.songs[target].cloudOnly) {
        this.playIndex(target);
        return;
      }
    }
  }

  private rebuildQueueShuffleOrder(ids: string[]): void {
    const order: string[] = ids.slice();
    for (let i = order.length - 1; i > 0; i--) {
      const j: number = Math.floor(Math.random() * (i + 1));
      const temp: string = order[i];
      order[i] = order[j];
      order[j] = temp;
    }
    this.queueShuffleOrder = order;
    this.queueShuffleVersion = this.queueVersion;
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
      if (this.playQueueIds.length > 0) {
        const currentId: string = this.currentIndex >= 0 && this.currentIndex < this.songs.length
          ? this.songs[this.currentIndex].id : '';
        const pos: number = this.playQueueIds.indexOf(currentId);
        if (pos < 0 || pos < this.playQueueIds.length - 1) {
          this.playQueueStep(1);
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
        const nextIndex: number = this.nextPlayableIndex(this.currentIndex + 1, 1);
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
      this.rebuildShuffleOrder();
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

  private rebuildShuffleOrder(): void {
    PLAYER_CACHE_STATE.shuffleOrderDirty = false;
    const order: number[] = [];
    for (let i = 0; i < this.songs.length; i++) {
      order.push(i);
    }
    for (let i = order.length - 1; i > 0; i--) {
      const j: number = Math.floor(Math.random() * (i + 1));
      const temp: number = order[i];
      order[i] = order[j];
      order[j] = temp;
    }
    this.shuffleOrder = order;
    this.shuffleCursor = this.currentIndex >= 0 ? order.indexOf(this.currentIndex) : -1;
  }

  private playShuffle(step: number): void {
    if (this.songs.length === 0) {
      return;
    }
    if (PLAYER_CACHE_STATE.shuffleOrderDirty || this.shuffleOrder.length !== this.songs.length) {
      this.rebuildShuffleOrder();
    }
    if (this.currentIndex < 0) {
      let start: number = step >= 0 ? -1 : 0;
      for (let i = 0; i < this.shuffleOrder.length; i++) {
        start = (start + step + this.shuffleOrder.length) % this.shuffleOrder.length;
        const candidate: Song | undefined = this.songs[this.shuffleOrder[start]];
        if (candidate !== undefined && !this.blocklist.isBlocked(candidate.id) && !candidate.cloudOnly) {
          this.shuffleCursor = start;
          this.playIndex(this.shuffleOrder[start]);
          return;
        }
      }
      return;
    }
    if (this.shuffleCursor < 0) {
      this.shuffleCursor = this.shuffleOrder.indexOf(this.currentIndex);
      if (this.shuffleCursor < 0) {
        this.rebuildShuffleOrder();
        this.shuffleCursor = 0;
      }
    }
    const size: number = this.shuffleOrder.length;
    let cursor: number = this.shuffleCursor;
    for (let i = 0; i < size; i++) {
      cursor = (cursor + step + size) % size;
      const candidate: Song | undefined = this.songs[this.shuffleOrder[cursor]];
      if (candidate !== undefined && !this.blocklist.isBlocked(candidate.id) && !candidate.cloudOnly) {
        this.shuffleCursor = cursor;
        this.playIndex(this.shuffleOrder[cursor]);
        return;
      }
    }
  }

  folders(): string[] {
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < this.songs.length; i++) {
      const folder: string = this.songs[i].folder.length > 0 ? this.songs[i].folder : ROOT_FOLDER_NAME;
      seen.add(folder);
    }
    const result: string[] = [];
    seen.forEach((folder: string) => {
      result.push(folder);
    });
    result.sort((a: string, b: string) => a.localeCompare(b, 'zh-Hans-CN'));
    return result;
  }

  artists(): string[] {
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < this.songs.length; i++) {
      const artist: string = this.songs[i].artist.length > 0 ? this.songs[i].artist : UNKNOWN_ARTIST;
      seen.add(artist);
    }
    const result: string[] = [];
    seen.forEach((artist: string) => {
      result.push(artist);
    });
    result.sort((a: string, b: string) => a.localeCompare(b, 'zh-Hans-CN'));
    return result;
  }

  albums(): string[] {
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < this.songs.length; i++) {
      const album: string = this.songs[i].album.length > 0 ? this.songs[i].album : UNKNOWN_ALBUM;
      seen.add(album);
    }
    const result: string[] = [];
    seen.forEach((album: string) => {
      result.push(album);
    });
    result.sort((a: string, b: string) => a.localeCompare(b, 'zh-Hans-CN'));
    return result;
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
      PLAYER_CACHE_STATE.cachedAccountLoggedIn = AccountService.load().isLoggedIn() && cloudSyncService.isEnabled();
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

  /** 合并首轮同步的多条通知，避免连续重载曲库与封面扫描。 */
  private async removeCloudOnlyEntries(ids: string[]): Promise<void> {
    if (ids.length === 0) {
      return;
    }
    this.playQueueIds = this.playQueueIds.filter((id: string) => ids.indexOf(id) < 0);
    this.queueVersion++;
    const oldIndex: number = this.currentIndex;
    const currentId: string = oldIndex >= 0 && oldIndex < this.songs.length
      ? this.songs[oldIndex].id : '';
    let removingCurrent: boolean = false;
    if (currentId.length > 0 && ids.indexOf(currentId) >= 0) {
      removingCurrent = true;
    }
    const remaining: Song[] = [];
    const removed: Song[] = [];
    for (const song of this.songs) {
      if (ids.indexOf(song.id) >= 0) {
        removed.push(song);
      } else {
        remaining.push(song);
      }
    }
    if (removed.length === 0) {
      return;
    }
    if (removingCurrent) {
      await this.audio.stop();
      this.isPlaying = false;
      this.isSeeking = false;
      this.positionMs = 0;
      this.durationMs = 0;
      this.lyrics.resetState(false);
    }
    this.songs = remaining;
    this.bumpLibraryVersion();
    this.rebuildSongIndex();
    if (removingCurrent) {
      if (remaining.length > 0) {
        const nextIndex: number = Math.max(0, Math.min(oldIndex, remaining.length - 1));
        this.currentIndex = nextIndex;
        this.durationMs = remaining[nextIndex].durationMs;
        this.lyrics.loadLyricsFromCache(remaining[nextIndex]);
        this.audio.setDisplaySong(remaining[nextIndex], this.isFavorite(remaining[nextIndex].id));
        this.saveProgress();
      } else {
        this.currentIndex = -1;
        this.cache.putString('lastSongId', '');
        this.cache.putNumber('lastPosition', 0);
      }
    } else if (currentId.length > 0) {
      this.currentIndex = this.indexOfId(currentId);
    }
    this.cache.saveSongs(this.songs);
    const context: common.UIAbilityContext | undefined = this.context;
    for (const song of removed) {
      SongInfoService.invalidate(song.filePath);
      this.cache.deleteSong(song, this.songs);
      this.cache.removeCloudAudioCopy(song);
      if (context !== undefined && song.cloudPath.length > 0) {
        this.cache.removeCloudLibraryAudioCopy(context, song.id, song.cloudPath);
        this.cache.removeLegacyCloudAudioCopy(context, song);
      }
    }
    this.rebuildShuffleOrder();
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

  /** 音乐库中未被屏蔽的歌曲。返回的数组只读，调用方不得修改。 */
  visibleSongs(): Song[] {
    const key: string = `${this.libraryVersion}|${this.blockedVersion}|${this.songs.length}`;
    if (key === PLAYER_CACHE_STATE.visibleSongsKey) {
      return PLAYER_CACHE_STATE.visibleSongs;
    }
    const result: Song[] = [];
    for (let i = 0; i < this.songs.length; i++) {
      const song: Song = this.songs[i];
      if (this.blocklist.isBlocked(song.id)) {
        continue;
      }
      result.push(song);
    }
    PLAYER_CACHE_STATE.visibleSongs = result;
    PLAYER_CACHE_STATE.visibleSongsKey = key;
    return result;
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

  /** 当前播放队列：有歌单队列时按队列顺序，否则为音乐库顺序。返回的数组只读。 */
  currentQueueSongs(): Song[] {
    // 读取 queueVersion 以建立 UI 依赖：私有队列数组变化时队列面板需要刷新
    const version: number = this.queueVersion;
    if (version < 0) {
      return [];
    }
    const key: string = `${version}|${this.queueClearedByUser ? 1 : 0}|${this.playQueueIds.length}|` +
      `${this.libraryVersion}|${this.blockedVersion}`;
    if (key === PLAYER_CACHE_STATE.queueSongsKey) {
      return PLAYER_CACHE_STATE.queueSongs;
    }
    let result: Song[] = [];
    if (this.queueClearedByUser) {
      result = [];
    } else if (this.playQueueIds.length === 0) {
      result = this.visibleSongs();
    } else {
      for (let i = 0; i < this.playQueueIds.length; i++) {
        const index: number = this.indexOfId(this.playQueueIds[i]);
        if (index >= 0 && !this.blocklist.isBlocked(this.playQueueIds[i])) {
          result.push(this.songs[index]);
        }
      }
    }
    PLAYER_CACHE_STATE.queueSongs = result;
    PLAYER_CACHE_STATE.queueSongsKey = key;
    return result;
  }

  playlistSongs(id: string): Song[] {
    const playlist: Playlist | undefined = this.playlistManager.getPlaylist(id);
    const result: Song[] = [];
    if (playlist === undefined) {
      return result;
    }
    for (let i = 0; i < playlist.songIds.length; i++) {
      const song: Song | undefined = this.songById(playlist.songIds[i]);
      if (song !== undefined && !this.blocklist.isBlocked(song.id)) {
        result.push(song);
      }
    }
    return result;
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
    const sorted: Song[] = this.songs.slice();
    sorted.sort((a: Song, b: Song) => this.compareSongs(a, b));
    this.songs = sorted;
    this.rebuildSongIndex();
    if (currentId.length > 0) {
      this.currentIndex = this.indexOfId(currentId);
    }
    // 随机播放顺序依赖歌曲下标：排序后按需重建，避免每次排序都做 O(n) 洗牌。
    PLAYER_CACHE_STATE.shuffleOrderDirty = true;
    if (persist) {
      this.cache.saveSongs(this.songs);
      this.cache.putNumber('sortMode', this.sortMode);
      this.cache.putBoolean('sortAsc', this.sortAscending);
    }
  }

  /** 按指定方式排序一组歌曲并返回新数组，不修改曲库顺序（二级页局部排序）。 */
  sortSongList(songs: Song[], mode: SongSortMode, ascending: boolean): Song[] {
    const sorted: Song[] = songs.slice();
    sorted.sort((a: Song, b: Song) => this.compareSongsWith(a, b, mode, ascending));
    return sorted;
  }

  private compareSongs(a: Song, b: Song): number {
    return this.compareSongsWith(a, b, this.sortMode, this.sortAscending);
  }

  private compareSongsWith(a: Song, b: Song, mode: SongSortMode, ascending: boolean): number {
    let result: number = 0;
    switch (mode) {
      case SongSortMode.TITLE:
        result = a.title.localeCompare(b.title, 'zh-Hans-CN');
        break;
      case SongSortMode.ADDED_AT:
        result = a.addedAt - b.addedAt;
        break;
      case SongSortMode.RECENT: {
        const aStat: PlayStat | undefined = this.combinedStatForSong(a);
        const bStat: PlayStat | undefined = this.combinedStatForSong(b);
        const aAt: number = aStat !== undefined ? aStat.lastPlayedAt : 0;
        const bAt: number = bStat !== undefined ? bStat.lastPlayedAt : 0;
        result = aAt - bAt;
        break;
      }
      case SongSortMode.PLAY_COUNT: {
        const aStat: PlayStat | undefined = this.combinedStatForSong(a);
        const bStat: PlayStat | undefined = this.combinedStatForSong(b);
        const aCount: number = aStat !== undefined ? aStat.count : 0;
        const bCount: number = bStat !== undefined ? bStat.count : 0;
        result = aCount - bCount;
        break;
      }
      default:
        result = a.addedAt - b.addedAt;
        break;
    }
    if (result === 0) {
      result = a.addedAt - b.addedAt;
    }
    if (result === 0) {
      result = a.id.localeCompare(b.id);
    }
    return ascending ? result : -result;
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
