import { UNKNOWN_ARTIST, UNKNOWN_ALBUM, ROOT_FOLDER_NAME } from '../common/Constants';
import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { picker } from '@kit.CoreFileKit';
import { fileIo } from '@kit.CoreFileKit';
import { UIContext } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { delay } from '../common/Delay';
import { showAppToast } from '../common/Toast';
import { isUnknownAlbum } from '../common/LyricsQuery';
import { Song, SongSortMode, sortModeFromNumber } from '../model/Song';
import { ContinuationSnapshot } from '../model/ContinuationSnapshot';
import { PlayStat } from '../model/PlayStat';
import { BlockedState } from '../model/BlockedState';
import { FAVORITE_PLAYLIST_ID, FAVORITE_PLAYLIST_NAME, Playlist } from '../model/Playlist';
import { PlaylistMemberRow } from '../model/PlaylistMemberRow';
import { SongKey } from '../common/SongKey';
import { modeFromNumber, nextPlayMode, PlayModeType, playModeKey } from '../model/PlayMode';
import { estimateTimeline, findLineIndex, LyricsLine, parseLrc } from '../model/Lyrics';
import { AudioCallbacks, AudioService } from '../service/AudioService';
import { CacheService, LyricsSource } from '../service/CacheService';
import { CoverSource } from '../service/cache/CoverMetadataStore';
import { CloudCoverFile } from '../service/cache/CoverFileStore';
import { CardCommandController } from './controllers/CardCommandController';
import { PlayStatsController } from './controllers/PlayStatsController';
import { ContinuationMatcher } from './controllers/ContinuationMatcher';
import { SongCoverPathUpdate } from '../service/cache/SongRepository';
import { CloudAudioFile } from '../service/cache/CloudAudioStore';
import { CloudCoverRestoreItem, CloudCoverRestoreQueue } from '../service/CloudCoverRestoreQueue';
import { backgroundTaskCoordinator } from '../service/BackgroundTaskCoordinator';
import { importNotificationService } from '../service/ImportNotificationService';
import { AudioFingerprint, FolderScanResult, MusicFolderService, ScannedAudio } from '../service/MusicFolderService';
import { LyricsResult, LyricsService } from '../service/LyricsService';
import { CoverResult, CoverService } from '../service/CoverService';
import { SongInfoService } from '../service/SongInfoService';
import { ShareService } from '../service/ShareService';
import { SongSaveService, SongSaveStatus } from '../service/SongSaveService';
import { TOAST_DEFAULT_MS, TOAST_ERROR_MS, TOAST_LONG_MS, TOAST_SHORT_MS } from '../common/Timing';
import { I18n } from '../common/I18n';
import { AccountService } from '../service/AccountService';
import { cloudSyncService } from '../service/CloudSyncService';
import { cloudFileSyncService } from '../service/CloudFileSyncService';
import { SongMetaRow } from '../model/SongMetaRow';
import { SongFileRow } from '../model/SongFileRow';
import { CoverFileRow } from '../model/CoverFileRow';
import { CloudSyncBadgeState } from '../model/CloudSyncBadgeState';
import { CloudSyncPhase } from '../model/CloudSyncState';
import { CloudAudioEntry, CloudAudioUsage } from '../model/CloudAudioEntry';
import { CloudAudioActionResult } from '../model/CloudAudioActionResult';
import { NetworkState } from '../common/NetworkState';

const COVER_RATE_LIMIT_PAUSE_MS: number = 5000;
const COVER_REQUEST_INTERVAL_MS: number = 250;
const COVER_BATCH_PAUSE_MS: number = 1500;
/** 封面版本号合并通知间隔：云端封面分批恢复时避免每次恢复都整列表刷新。 */
const COVER_VERSION_BUMP_DEBOUNCE_MS: number = 200;
/** 云端封面路径按行持久化的合并间隔。 */
const CLOUD_COVER_PERSIST_DEBOUNCE_MS: number = 300;
/** 云同步通知合并间隔：首轮同步多条通知只触发一次曲库重载。 */
const CLOUD_SYNC_RELOAD_DEBOUNCE_MS: number = 250;
const IMPORT_COVER_META_WAIT_MS: number = 20000;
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
const SAVE_SONGS_DEBOUNCE_MS: number = 800;
const SONG_META_PUSH_DEBOUNCE_MS: number = 500;
const PLAYLIST_MEMBER_SEPARATOR: string = '\u001F';
const PROGRESS_RESTORE_GUARD_MS: number = 1000;
/** 接续跨设备匹配歌曲时允许的时长误差（毫秒）。 */

/** 文件夹同步进度的最小 UI 刷新间隔，避免大量跳过项导致频繁重绘。 */
const FOLDER_SYNC_PROGRESS_INTERVAL_MS: number = 100;
/** 导入前置步骤（后台任务/通知）的最长等待，超时后继续导入。 */
const IMPORT_SETUP_TIMEOUT_MS: number = 2000;
/** 单文件复制与解析的最长等待。 */
const IMPORT_FILE_TIMEOUT_MS: number = 120000;
/** 导入无进度心跳的最长时间，超过后强制复位门闩。 */
const IMPORT_STALL_TIMEOUT_MS: number = 60000;
/** 单批导入的硬超时，避免长时间占用导入门闩。 */
const IMPORT_HARD_TIMEOUT_MS: number = 180000;
/** 导入看门狗检查间隔。 */
const IMPORT_WATCHDOG_INTERVAL_MS: number = 10000;
/** 外部分享导入最大重试次数（约 3 分钟），避免门闩异常时无限排队。 */
const EXTERNAL_IMPORT_MAX_RETRIES: number = 600;
const NOTIFICATION_PROMPT_SUPPRESSED: string = 'notificationPromptSuppressed';
/** 文件夹同步无进度心跳的最长时间（扫描大目录可能较慢）。 */
const FOLDER_SYNC_STALL_TIMEOUT_MS: number = 300000;
/** 文件选择器用户取消时返回的错误码，不提示失败。 */
const FS_ERROR_USER_CANCEL: number = 13900042;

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
 * 必须是普通类（不能加 @Observed）：行渲染/滚动回调里写入缓存时不能触发 V1 状态通知，
 * 否则会与 @Watch 重入形成栈溢出。
 */
class NightSeaPlayerCacheState {
  favoriteIds: Set<string> = new Set<string>();
  playlistIndex: Map<string, Playlist> = new Map<string, Playlist>();
  playlistCacheSource: Playlist[] | undefined = undefined;
  playlistVersionAtCache: number = -1;
  accountCacheValid: boolean = false;
  cachedAccountLoggedIn: boolean = false;
  visibleSongs: Song[] = [];
  visibleSongsKey: string = '';
  queueSongs: Song[] = [];
  queueSongsKey: string = '';
  blockedSongs: Song[] = [];
  blockedSongsKey: string = '';
  folderCounts: Map<string, number> = new Map<string, number>();
  folderCountsKey: string = '';
  songKeys: Map<string, string> = new Map<string, string>();
  shuffleOrderDirty: boolean = true;
  statsSortTimer: number = -1;
  statsSortPending: boolean = false;
  libraryListVisible: boolean = true;
}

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
    this.flushPendingExternalToast();
    this.flushContinueToast();
  }

  /**
   * UI 首次挂载后重新绑定音频回调。
   * 卡片冷启动可能在无 Index 的情况下完成 init，此时 AudioService 捕获的是原始实例；
   * 通过 @State 代理调用本方法后，回调改由代理触发，播放进度/状态才能刷新界面。
   */
  attachUI(ui: UIContext): void {
    this.uiContext = ui;
    this.flushPendingExternalToast();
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
  private playlistMembers: Map<string, PlaylistMemberRow> = new Map<string, PlaylistMemberRow>();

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
  private lastFolderSyncProgressAt: number = 0;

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
  /** 歌词来源变更计数：歌曲信息页据此刷新来源显示。 */
  lyricsSourceVersion: number = 0;
  private lyricsRaw: string = '';

  private context: common.UIAbilityContext | undefined = undefined;
  private initialized: boolean = false;
  private audio: AudioService = AudioService.getInstance();
  private cache: CacheService = CacheService.getInstance();
  private lyricsService: LyricsService = LyricsService.getInstance();
  private lyricsToken: number = 0;
  private lyricsLoadingToken: number = -1;
  private lastSaveTime: number = 0;
  private seekTimer: number = -1;
  private shuffleOrder: number[] = [];
  private shuffleCursor: number = -1;
  private queueShuffleOrder: string[] = [];
  private queueShuffleVersion: number = -1;
  private coverFetching: string[] = [];
  private embeddedChecked: string[] = [];
  private coverBatchRunning: boolean = false;
  private coverGeneration: number = 0;
  private pendingCoverSongs: Song[] = [];
  private folderAdding: boolean = false;
  private songIndex: Map<string, number> = new Map<string, number>();
  private blockedSet: Set<string> = new Set<string>();
  private cacheState: NightSeaPlayerCacheState = new NightSeaPlayerCacheState();
  private playStatsController: PlayStatsController = new PlayStatsController(
    this.cache,
    (id: string) => this.songById(id),
    () => this.pushSongMeta(),
    (countChanged: boolean) => {
      this.statsVersion++;
      this.applyStatsSortIfNeeded(countChanged);
    });
  private blockedStates: Map<string, BlockedState> = new Map<string, BlockedState>();
  private blockedMetaStates: Map<string, BlockedState> = new Map<string, BlockedState>();
  private saveSongsTimer: number = -1;
  private consecutivePlayFailures: number = 0;
  private listenedMs: number = 0;
  private lastTickMs: number = -1;
  private initializing: boolean = false;
  private releasePromise: Promise<void> | undefined = undefined;
  private pendingExternalUris: string[] = [];
  private externalImportRunning: boolean = false;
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
    (id: string) => this.isBlocked(id),
    (id: string) => this.songById(id));
  private externalImportRetryTimer: number = -1;
  private externalImportRetries: number = 0;
  private importSession: number = 0;
  private importStartedAt: number = 0;
  private importProgressAt: number = 0;
  private importWatchdogTimer: number = -1;
  private folderAddingStartedAt: number = 0;
  private folderSyncStartedAt: number = 0;
  private folderSyncProgressAt: number = 0;
  private folderSyncSession: number = 0;
  private pendingExternalToast: string = '';
  private pendingContinuation: ContinuationSnapshot | undefined = undefined;
  private pendingContinueToast: string = '';
  private songMetaPushToken: number = 0;
  private songMetaPushTimer: number = -1;
  audioWifiOnlyEnabled: boolean = false;
  autoUploadImportedEnabled: boolean = true;
  cloudAudioBusy: boolean = false;
  private pullingCloudAudio: boolean = false;
  private songFilePushToken: number = 0;
  private restoringCloudLibrary: boolean = false;
  private reconcilingDeletedSongs: boolean = false;
  private cloudDownloadingIds: Set<string> = new Set<string>();
  private cloudDownloadTasks: Map<string, Promise<boolean>> = new Map<string, Promise<boolean>>();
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
  private cloudFileKeys: Set<string> = new Set<string>();
  private cloudUploadingKeys: Set<string> = new Set<string>();
  private cloudFileStatusReady: boolean = false;
  /** 已写入云端 playlists 同步表的歌单 id，不含收藏固定歌单。 */
  private cloudPlaylistKeys: Set<string> = new Set<string>();
  /** 正在写入云端同步表的歌单 id。 */
  private pendingPlaylistKeys: Set<string> = new Set<string>();
  private cloudPlaylistStatusReady: boolean = false;
  /** 另存为时正在联网获取歌词，用于界面加载遮罩。 */
  saveAsPreparingLyrics: boolean = false;
  private cloudPlayRequestId: number = 0;
  private cloudCoverRows: Map<string, CoverFileRow> = new Map<string, CoverFileRow>();
  private cloudCoverQueue: CloudCoverRestoreQueue | undefined = undefined;
  private coverVersionBumpTimer: number = -1;
  private coverWorkPaused: boolean = false;
  private coverVersionDeferred: boolean = false;
  private pendingSongCoverUpdates: SongCoverPathUpdate[] = [];
  private cloudCoverPersistTimer: number = -1;
  private cloudCoverFileSyncPending: boolean = false;
  private cloudSyncReloadTimer: number = -1;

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
        this.normalizeCoverPaths();
      }
      this.rebuildSongIndex();
      this.playlists = this.cache.loadPlaylists();
      const playlistsOk: boolean = !this.cache.didPlaylistsLoadFail();
      if (songsOk && playlistsOk) {
        this.prunePlaylists();
        this.ensureFavoritesPlaylist(true);
      }
      else {
        // 读取失败时只保证内存里有收藏入口，绝不把空数据写回偏好。
        this.ensureFavoritesPlaylist(false);
      }
      this.migratePlaylistIdsIfNeeded(playlistsOk);
      this.bumpPlaylistVersion();
      this.rebuildSongIndex();
      this.loadPlaylistMemberships();
      this.initCloudCoverQueue();
      cloudSyncService.setSyncListener(() => {
        this.scheduleCloudSyncChanged();
      });
      cloudSyncService.loadCachedState(context);
      this.audioWifiOnlyEnabled = cloudSyncService.audioWifiOnlyEnabled;
      this.autoUploadImportedEnabled = cloudSyncService.autoUploadImportedEnabled;
      this.refreshCloudSourceFilterAvailable();
      if (this.cloudAccountLoggedIn()) {
        this.refreshCloudFileStatusFromDb().catch(() => {
        });
      }
      this.cache.setSongsChangedListener(() => {
        if (this.restoringCloudLibrary) {
          return;
        }
        this.pushSongMeta();
        this.pushSongCovers();
      });
      this.pullPlaylistsFromCloud()
        .then(() => this.pullCloudAudioFromCloud())
        .catch(() => {
        });
      this.pushSongCovers(true);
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
      this.folderUris = this.loadMusicFolderUris();
      Logger.info('LibraryStartup', `folderUris=${this.folderUris.length}`);
      this.blockedIds = this.readBlockedIds();
      this.rebuildBlockedSet();
      this.loadBlockedStates();
      AppStorage.setOrCreate('blockedVersion', this.blockedVersion);
      AppStorage.setOrCreate('libraryVersion', this.libraryVersion);
      AppStorage.setOrCreate('coverVersion', this.coverVersion);
      const lastSongId: string = this.cache.getString('lastSongId', '');
      if (lastSongId.length > 0) {
        for (let i = 0; i < this.songs.length; i++) {
          if (this.songs[i].id === lastSongId) {
            if (!this.isBlocked(lastSongId)) {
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
        this.loadLyricsFromCache(this.songs[this.currentIndex]);
        if (!this.songs[this.currentIndex].cloudOnly) {
          this.ensureCover(this.songs[this.currentIndex], true);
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
      this.refreshMissingCovers(false);
      this.flushPendingContinuation();
      this.flushCardCommands();
      this.consumeExternalImports();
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
      this.setLyricsLines([]);
      this.currentLyricIndex = -1;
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

  private rebuildBlockedSet(): void {
    this.blockedSet.clear();
    for (let i = 0; i < this.blockedIds.length; i++) {
      this.blockedSet.add(this.blockedIds[i]);
    }
  }

  /** 歌单结构变化：仅推进版本号，派生缓存按需重建。 */
  private bumpPlaylistVersion(): void {
    this.playlistVersion++;
  }

  /** 构建歌单 id 索引与收藏集合；数组引用或版本变化时重建。 */
  private ensurePlaylistCaches(): void {
    if (this.cacheState.playlistCacheSource === this.playlists &&
      this.cacheState.playlistVersionAtCache === this.playlistVersion) {
      return;
    }
    this.cacheState.playlistCacheSource = this.playlists;
    this.cacheState.playlistVersionAtCache = this.playlistVersion;
    this.cacheState.playlistIndex.clear();
    this.cacheState.favoriteIds.clear();
    for (let i = 0; i < this.playlists.length; i++) {
      const playlist: Playlist = this.playlists[i];
      // 与原有线性查找一致：重复 id 时取第一个。
      if (!this.cacheState.playlistIndex.has(playlist.id)) {
        this.cacheState.playlistIndex.set(playlist.id, playlist);
      }
      if (playlist.id === FAVORITE_PLAYLIST_ID) {
        for (let j = 0; j < playlist.songIds.length; j++) {
          this.cacheState.favoriteIds.add(playlist.songIds[j]);
        }
      }
    }
  }

  /** 歌曲稳定键缓存：渲染路径避免重复 trim/lower/concat。 */
  private songKeyOf(song: Song): string {
    const cacheKey: string = `${song.id}\u001F${song.contentHash}`;
    const cached: string | undefined = this.cacheState.songKeys.get(cacheKey);
    if (cached !== undefined) {
      return cached;
    }
    const value: string = SongKey.of(song);
    this.cacheState.songKeys.set(cacheKey, value);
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
    this.cacheState.statsSortPending = true;
    if (!this.cacheState.libraryListVisible || this.cacheState.statsSortTimer >= 0) {
      return;
    }
    this.cacheState.statsSortTimer = setTimeout(() => {
      this.cacheState.statsSortTimer = -1;
      this.flushStatsSort();
    }, STATS_SORT_DEBOUNCE_MS);
  }

  private flushStatsSort(): void {
    if (!this.cacheState.statsSortPending || !this.cacheState.libraryListVisible) {
      return;
    }
    this.cacheState.statsSortPending = false;
    this.applySort(false);
    // 统计排序改变了可见顺序，需要让 Index 同步 LazyForEach 数据源。
    this.bumpLibraryVersion();
  }

  /** 列表页是否可见：播放页/设置页停留时暂缓统计排序与列表重建。 */
  setLibraryListVisible(visible: boolean): void {
    if (this.cacheState.libraryListVisible === visible) {
      return;
    }
    this.cacheState.libraryListVisible = visible;
    if (visible && this.cacheState.statsSortPending) {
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
          this.scheduleSaveSongs();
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
      const lyrics: string = await this.ensureLyricsForSave(song);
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

  /** 另存为前确保有歌词；本地无缓存时在线拉取。 */
  private async ensureLyricsForSave(song: Song): Promise<string> {
    const cached: string = this.cache.loadLyrics(song.id);
    if (cached.length > 0) {
      return cached;
    }
    this.saveAsPreparingLyrics = true;
    try {
      const result: LyricsResult = await this.searchLyricsForSong(song);
      if (result.cancelled || result.content.length === 0) {
        return '';
      }
      Logger.info('Save', `fetched lyrics before save: ${song.title}`);
      if (this.cache.saveLyrics(song.id, result.content, 'api', result.source)) {
        this.lyricsSourceVersion++;
      }
      if (this.currentIndex >= 0 && this.currentIndex < this.songs.length &&
        this.songs[this.currentIndex].id === song.id) {
        this.applyLyrics(result.content, song);
      }
      return result.content;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Save', `fetch lyrics before save failed: ${err.code} ${err.message}`);
      return '';
    } finally {
      this.saveAsPreparingLyrics = false;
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
   * 目标端恢复接续：按 id → 来源路径 → 标题/歌手/时长匹配歌曲。
   * 找不到时只提示，不打断当前播放。
   */
  applyContinuation(snapshot: ContinuationSnapshot): void {
    if (!this.initialized) {
      this.pendingContinuation = snapshot;
      return;
    }
    const song: Song | undefined = this.continuationMatcher.resolve(snapshot);
    if (song === undefined) {
      Logger.warn('Continue', `song not found: id=${snapshot.songId} size=${snapshot.size} ` +
        `duration=${snapshot.durationMs} title=${snapshot.title}`);
      this.pendingContinueToast =
        I18n.t('continue_song_missing', I18n.displaySongTitle(snapshot.title));
      this.flushContinueToast();
      return;
    }
    const index: number = this.indexOfId(song.id);
    if (index < 0) {
      return;
    }
    if (song.cloudOnly) {
      Logger.info('Continue', `skip cloud-only song until user taps it: ${song.id}`);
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
    this.loadLyrics(song, false);
    this.ensureCover(song, true);
    this.saveProgress();
    AppStorage.setOrCreate('playerOpenVersion', Date.now());
    Logger.info('Continue', `restored ${song.id} at ${position}ms playing=${snapshot.playing}`);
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
      this.loadLyrics(song, false);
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
    this.currentIndex = index;
    if (this.playMode === PlayModeType.SHUFFLE) {
      if (this.cacheState.shuffleOrderDirty || this.shuffleOrder.length !== this.songs.length) {
        this.rebuildShuffleOrder();
      }
      const pos: number = this.shuffleOrder.indexOf(index);
      if (pos >= 0) {
        this.shuffleCursor = pos;
      }
    }
    const song: Song = this.songs[index];
    // 切歌时如果本来在播放，保持播放态直到新曲目真正开始，避免按钮图标短暂跳成暂停
    const wasPlaying: boolean = this.isPlaying;
    this.positionMs = 0;
    this.durationMs = song.durationMs;
    if (!wasPlaying) {
      this.isPlaying = false;
    }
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
    this.loadLyrics(song, false);
    this.ensureCover(song);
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
      if (song !== undefined && !this.isBlocked(song.id) && !song.cloudOnly) {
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

  clearPlayQueue(): void {
    this.playQueueIds = [];
    this.queueClearedByUser = false;
    this.queueRemovedAt = -1;
    this.queueVersion++;
  }

  /** 用户主动清空队列：列表保持空态，直到重新点歌或重新入队。 */
  clearPlayQueueByUser(): void {
    this.playQueueIds = [];
    this.queueClearedByUser = true;
    this.queueRemovedAt = -1;
    this.queueVersion++;
  }

  /** 全部播放一组歌曲（文件夹/歌手/专辑分组）。 */
  playSongs(songs: Song[]): boolean {
    if (songs.length === 0) {
      return false;
    }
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
    if (index < 0 || this.isBlocked(songId)) {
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
    this.playQueueIds = ids;
    this.queueClearedByUser = false;
    this.queueVersion++;
    this.playIndex(index);
    return true;
  }

  /** 设为本首播放：把歌曲插到当前播放之后。 */
  playNextInQueue(songId: string): boolean {
    if (songId.length === 0 || this.isBlocked(songId) || this.indexOfId(songId) < 0) {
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
    return this.indexOfId(songId) >= 0 && !this.isBlocked(songId);
  }

  /** 追加到播放队列末尾；已在队列中时不重复添加。 */
  addToQueueEnd(songId: string): boolean {
    if (songId.length === 0 || this.isBlocked(songId) || this.indexOfId(songId) < 0) {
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
      if (target >= 0 && !this.isBlocked(order[cursor]) && !this.songs[target].cloudOnly) {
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
    if (this.lyricsLines.length > 0) {
      const index: number = findLineIndex(this.lyricsLines, target);
      if (index !== this.currentLyricIndex) {
        this.currentLyricIndex = index;
        this.audio.updateLyricLine(this.currentLyricText());
      }
    }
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
    if (this.lyricsLines.length > 0) {
      const index: number = findLineIndex(this.lyricsLines, timeMs);
      if (index !== this.currentLyricIndex) {
        this.currentLyricIndex = index;
        this.audio.updateLyricLine(this.currentLyricText());
      }
    }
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
      const estimated: LyricsLine[] = estimateTimeline(this.lyricsLines, durationMs);
      this.setLyricsLines(estimated.slice());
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

  // ---------------- 屏蔽名单 ----------------

  isBlocked(songId: string): boolean {
    return this.blockedSet.has(songId);
  }

  /** 通知 UI 屏蔽名单已变更，Index 据此强制刷新列表/网格。 */
  private notifyBlockedChanged(): void {
    this.blockedVersion++;
    AppStorage.setOrCreate('blockedVersion', this.blockedVersion);
  }

  /** 启动时加载屏蔽状态；把旧版 blockedIds 补齐为状态记录并重建本机名单。 */
  private loadBlockedStates(): void {
    const loaded: BlockedState[] = this.cache.loadBlockedStates();
    this.blockedStates.clear();
    for (let i = 0; i < loaded.length; i++) {
      this.blockedStates.set(loaded[i].songKey, loaded[i]);
    }
    let changed: boolean = false;
    for (let i = 0; i < this.blockedIds.length; i++) {
      const song: Song | undefined = this.songById(this.blockedIds[i]);
      if (song === undefined) {
        continue;
      }
      const key: string = SongKey.of(song);
      if (!this.blockedStates.has(key)) {
        const state: BlockedState = new BlockedState();
        state.songKey = key;
        state.title = song.title;
        state.artist = song.artist;
        state.album = song.album;
        state.durationSec = Math.round(song.durationMs / 1000);
        state.blocked = true;
        state.updatedAt = Date.now();
        this.blockedStates.set(key, state);
        changed = true;
      }
    }
    this.rebuildBlockedStateIndex();
    const idsChanged: boolean = this.rebuildBlockedIdsFromStates();
    if (changed || idsChanged) {
      this.saveBlockedStates(false);
    }
    if (idsChanged) {
      this.saveBlockedIds();
    }
  }

  private saveBlockedStates(syncCloud: boolean = true): void {
    const states: BlockedState[] = [];
    this.blockedStates.forEach((state: BlockedState) => {
      states.push(state);
    });
    this.cache.saveBlockedStates(states);
    const context: common.UIAbilityContext | undefined = this.context;
    if (!syncCloud || context === undefined || !this.cloudAccountLoggedIn()) {
      return;
    }
    cloudSyncService.upsertBlockedStates(context, states).catch(() => {
    });
  }

  /** 拉取云端屏蔽状态，按 updatedAt 合并，并把本机较新的记录回传。 */
  async reloadBlockedStatesFromCloud(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined || !this.cloudAccountLoggedIn() ||
      !cloudSyncService.hasBlockedStateTable()) {
      return;
    }
    try {
      const cloudRows: BlockedState[] = await cloudSyncService.queryBlockedStates();
      const current: Song | undefined = this.currentSong();
      const wasBlocked: boolean = current !== undefined && this.isBlocked(current.id);
      let localChanged: boolean = false;
      const toPush: BlockedState[] = [];
      const cloudKeys: Set<string> = new Set<string>();
      for (const row of cloudRows) {
        cloudKeys.add(row.songKey);
        const local: BlockedState | undefined = this.blockedStates.get(row.songKey);
        if (local === undefined || row.updatedAt > local.updatedAt) {
          this.blockedStates.set(row.songKey, row);
          localChanged = true;
        } else if (local.updatedAt > row.updatedAt) {
          toPush.push(local);
        }
      }
      this.blockedStates.forEach((state: BlockedState, key: string) => {
        if (!cloudKeys.has(key)) {
          toPush.push(state);
        }
      });
      if (localChanged) {
        this.rebuildBlockedStateIndex();
        const idsChanged: boolean = this.rebuildBlockedIdsFromStates();
        this.saveBlockedStates(false);
        if (idsChanged) {
          this.saveBlockedIds();
        }
        this.notifyBlockedChanged();
        if (!wasBlocked && current !== undefined && this.isBlocked(current.id)) {
          this.handleCurrentBlocked(current.id);
        }
        Logger.info('CloudSync', `blockedstates merged from cloud: ${cloudRows.length}`);
      }
      if (toPush.length > 0) {
        cloudSyncService.upsertBlockedStates(context, toPush).catch(() => {
        });
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `reload blockedstates failed: ${err.code} ${err.message}`);
    }
  }

  private rebuildBlockedStateIndex(): void {
    this.blockedMetaStates.clear();
    this.blockedStates.forEach((state: BlockedState) => {
      const meta: string = SongKey.metaSec(state.title, state.artist, state.album, state.durationSec);
      const existing: BlockedState | undefined = this.blockedMetaStates.get(meta);
      if (existing === undefined || state.updatedAt > existing.updatedAt) {
        this.blockedMetaStates.set(meta, state);
      }
    });
  }

  private songBlockedByState(song: Song): boolean {
    const key: string = SongKey.of(song);
    const exact: BlockedState | undefined = this.blockedStates.get(key);
    if (exact !== undefined) {
      return exact.blocked;
    }
    const meta: string = SongKey.meta(song.title, song.artist, song.album, song.durationMs);
    const fallback: BlockedState | undefined = this.blockedMetaStates.get(meta);
    return fallback !== undefined && fallback.blocked;
  }

  /** 根据已记录的屏蔽状态重建本机 blockedIds；返回列表是否变化。 */
  private rebuildBlockedIdsFromStates(): boolean {
    const ids: string[] = [];
    const set: Set<string> = new Set<string>();
    for (let i = 0; i < this.songs.length; i++) {
      const song: Song = this.songs[i];
      if (this.songBlockedByState(song)) {
        ids.push(song.id);
        set.add(song.id);
      }
    }
    let changed: boolean = ids.length !== this.blockedIds.length;
    if (!changed) {
      for (let i = 0; i < ids.length; i++) {
        if (ids[i] !== this.blockedIds[i]) {
          changed = true;
          break;
        }
      }
    }
    this.blockedIds = ids;
    this.blockedSet = set;
    return changed;
  }

  /** 歌曲导入完成后，把已记录的屏蔽状态应用到新歌曲。 */
  applyBlockedStatesToNewSongs(): void {
    if (this.blockedStates.size === 0) {
      return;
    }
    const current: Song | undefined = this.songs[this.currentIndex];
    const wasBlocked: boolean = current !== undefined && this.isBlocked(current.id);
    const changed: boolean = this.rebuildBlockedIdsFromStates();
    if (!changed) {
      return;
    }
    this.saveBlockedIds();
    this.notifyBlockedChanged();
    if (!wasBlocked && current !== undefined && this.isBlocked(current.id)) {
      this.handleCurrentBlocked(current.id);
    }
  }

  private updateBlockedState(song: Song, blocked: boolean): void {
    const key: string = SongKey.of(song);
    const existing: BlockedState | undefined = this.blockedStates.get(key);
    const state: BlockedState = existing !== undefined ? existing : new BlockedState();
    state.songKey = key;
    state.title = song.title;
    state.artist = song.artist;
    state.album = song.album;
      state.durationSec = Math.round(song.durationMs / 1000);
    state.blocked = blocked;
    state.updatedAt = Date.now();
    this.blockedStates.set(key, state);
    this.rebuildBlockedStateIndex();
    this.saveBlockedStates();
  }

  /** 当前歌曲被屏蔽后的处理：从队列移除并切到下一首或停止。 */
  private handleCurrentBlocked(songId: string): void {
    const queueIndex: number = this.playQueueIds.indexOf(songId);
    if (queueIndex >= 0) {
      const queueCurrent: Song | undefined = this.currentSong();
      if (queueCurrent !== undefined && queueCurrent.id === songId) {
        this.queueRemovedAt = queueIndex;
      }
      this.playQueueIds = this.playQueueIds.filter((id: string) => id !== songId);
      this.queueVersion++;
    }
    const current: Song | undefined = this.songs[this.currentIndex];
    if (current !== undefined && current.id === songId) {
      if (this.isPlaying) {
        this.next();
      } else {
        const nextIndex: number = this.nextPlayableIndex(this.currentIndex + 1, 1);
        this.isPlaying = false;
        this.positionMs = 0;
        if (nextIndex >= 0) {
          this.currentIndex = nextIndex;
          this.durationMs = this.songs[nextIndex].durationMs;
          this.loadLyricsFromCache(this.songs[nextIndex]);
          this.saveProgress();
        } else {
          this.currentIndex = -1;
          this.durationMs = 0;
          this.cache.putString('lastSongId', '');
          this.cache.putNumber('lastPosition', 0);
        }
        this.audio.stop().catch((err: BusinessError) => {
          Logger.warn('Player', `stop blocked song failed: ${err.message}`);
        });
      }
    }
  }

  /** 屏蔽歌曲：从列表与队列中移除；若正在播放则自动跳到下一首。 */
  blockSong(songId: string): boolean {
    if (songId.length === 0 || this.isBlocked(songId)) {
      return false;
    }
    const song: Song | undefined = this.songById(songId);
    // 先更新集合，避免观察者在 blockedIds 已变而集合未变时缓存到旧过滤结果。
    this.blockedSet.add(songId);
    this.blockedIds = this.blockedIds.concat([songId]);
    this.rebuildBlockedSet();
    this.saveBlockedIds();
    if (song !== undefined) {
      this.updateBlockedState(song, true);
    }
    this.handleCurrentBlocked(songId);
    this.notifyBlockedChanged();
    return true;
  }

  unblockSong(songId: string): void {
    const index: number = this.blockedIds.indexOf(songId);
    if (index < 0) {
      return;
    }
    const song: Song | undefined = this.songById(songId);
    this.blockedSet.delete(songId);
    const next: string[] = this.blockedIds.slice();
    next.splice(index, 1);
    this.blockedIds = next;
    this.rebuildBlockedSet();
    this.saveBlockedIds();
    if (song !== undefined) {
      this.updateBlockedState(song, false);
    }
    this.notifyBlockedChanged();
  }

  unblockAll(): void {
    if (this.blockedIds.length === 0) {
      return;
    }
    for (let i = 0; i < this.blockedIds.length; i++) {
      const song: Song | undefined = this.songById(this.blockedIds[i]);
      if (song === undefined) {
        continue;
      }
      const key: string = SongKey.of(song);
      const existing: BlockedState | undefined = this.blockedStates.get(key);
      const state: BlockedState = existing !== undefined ? existing : new BlockedState();
      state.songKey = key;
      state.title = song.title;
      state.artist = song.artist;
      state.album = song.album;
    state.durationSec = Math.round(song.durationMs / 1000);
      state.blocked = false;
      state.updatedAt = Date.now();
      this.blockedStates.set(key, state);
    }
    this.rebuildBlockedStateIndex();
    this.saveBlockedStates();
    this.blockedSet.clear();
    this.blockedIds = [];
    this.rebuildBlockedSet();
    this.saveBlockedIds();
    this.notifyBlockedChanged();
  }

  /** 屏蔽名单中的歌曲（按音乐库顺序，已删除的自动忽略）。返回的数组只读。 */
  blockedSongs(): Song[] {
    const key: string = `${this.blockedVersion}|${this.libraryVersion}`;
    if (key === this.cacheState.blockedSongsKey) {
      return this.cacheState.blockedSongs;
    }
    const result: Song[] = [];
    for (let i = 0; i < this.blockedIds.length; i++) {
      const song: Song | undefined = this.songById(this.blockedIds[i]);
      if (song !== undefined) {
        result.push(song);
      }
    }
    this.cacheState.blockedSongs = result;
    this.cacheState.blockedSongsKey = key;
    return result;
  }

  private readBlockedIds(): string[] {
    return this.cache.loadBlockedIds();
  }

  private saveBlockedIds(): void {
    this.cache.saveBlockedIds(this.blockedIds);
  }

  private rebuildShuffleOrder(): void {
    this.cacheState.shuffleOrderDirty = false;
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
    if (this.cacheState.shuffleOrderDirty || this.shuffleOrder.length !== this.songs.length) {
      this.rebuildShuffleOrder();
    }
    if (this.currentIndex < 0) {
      let start: number = step >= 0 ? -1 : 0;
      for (let i = 0; i < this.shuffleOrder.length; i++) {
        start = (start + step + this.shuffleOrder.length) % this.shuffleOrder.length;
        const candidate: Song | undefined = this.songs[this.shuffleOrder[start]];
        if (candidate !== undefined && !this.isBlocked(candidate.id) && !candidate.cloudOnly) {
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
      if (candidate !== undefined && !this.isBlocked(candidate.id) && !candidate.cloudOnly) {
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
    this.lyricsService.cancel();
    this.lyricsToken++;
    this.lyricsLoadingToken = -1;
    this.lyricsRaw = '';
    this.setLyricsLines([]);
    this.currentLyricIndex = -1;
    this.lyricsLoading = false;
    this.lyricsFailed = false;
    this.lyricsNoTimeline = false;
    this.audio.setLyrics('', '');
    this.lyricsSourceVersion++;
    this.coverGeneration++;
    this.coverBatchRunning = false;
    this.pendingCoverSongs = [];
    this.coverFetching = [];

    const freed: number = this.cache.clearAll();
    for (let i = 0; i < this.songs.length; i++) {
      // 只清理网络封面缓存；本地内嵌封面（.png）保留
      this.songs[i].coverPath = this.cache.resolveCoverPath(this.songs[i]);
    }
    this.cache.saveSongs(this.songs);
    this.bumpCoverVersion();
    // 歌词懒加载：清缓存后不立即重新请求，等再次播放/重新搜索时再拉取。
    return freed;
  }

  getCacheSize(): number {
    return this.cache.getLyricsCacheSize() + this.cache.getCoverCacheSize();
  }


  /**
  */
  refreshMissingCovers(includeMissed: boolean = true): number {
    const missing: Song[] = [];
    for (let i = 0; i < this.songs.length; i++) {
      const song: Song = this.songs[i];
      if (this.cache.resolveCoverPath(song).length > 0) {
        continue;
      }
      if (!includeMissed && this.cache.isCoverMissed(song.id)) {
        continue;
      }
      missing.push(song);
    }
    if (missing.length > 0) {
      this.fetchMissingCovers(missing);
    }
    return missing.length;
  }

  /** 单曲手动重试封面（歌曲信息面板“暂无封面”右侧的刷新按钮）。 */
  async refreshCover(songId: string): Promise<boolean> {
    const song: Song | undefined = this.songById(songId);
    if (song === undefined || !this.initialized) {
      return false;
    }
    return await this.ensureCover(song);
  }

  /**
  * 批量补齐缺失封面：串行请求，每首间隔 250ms，每 20 首暂停 1.5s。
  * 被歌词源限流时暂停 5s；连续 3 次限流则提前结束本次任务，剩余封面下次启动继续补。
  */
  async fetchMissingCovers(list: Song[]): Promise<void> {
    if (list.length === 0) {
      return;
    }
    if (this.coverBatchRunning) {
      for (let i = 0; i < list.length; i++) {
        if (this.pendingCoverSongs.indexOf(list[i]) < 0) {
          this.pendingCoverSongs.push(list[i]);
        }
      }
      return;
    }
    this.coverBatchRunning = true;
    const generation: number = this.coverGeneration;
    let consecutiveRateLimits: number = 0;
    let stoppedByRateLimit: boolean = false;
    Logger.info('Cover', `batch start, ${list.length} song(s)`);
    try {
      for (let i = 0; i < list.length; i++) {
        if (!this.initialized || generation !== this.coverGeneration) {
          return;
        }
        while (this.coverWorkPaused) {
          if (!this.initialized || generation !== this.coverGeneration) {
            return;
          }
          await delay(100);
        }
        await this.ensureCover(list[i]);
        const coverService: CoverService = CoverService.getInstance();
        if (this.cache.resolveCoverPath(list[i]).length === 0 && coverService.wasRateLimited()) {
          consecutiveRateLimits++;
          Logger.warn('Cover', `rate limited, pause 5s (${consecutiveRateLimits})`);
          await delay(COVER_RATE_LIMIT_PAUSE_MS);
          if (consecutiveRateLimits >= 3) {
            stoppedByRateLimit = true;
            Logger.warn('Cover', `batch stopped at ${i + 1}/${list.length}, retry on next refresh/trigger`);
            return;
          }
        }
        else {
          consecutiveRateLimits = 0;
        }
        if (i < list.length - 1) {
          await delay(COVER_REQUEST_INTERVAL_MS);
        }
        if ((i + 1) % 20 === 0 && i < list.length - 1) {
          Logger.info('Cover', `batch progress ${i + 1}/${list.length}`);
          await delay(COVER_BATCH_PAUSE_MS);
        }
      }
      Logger.info('Cover', `batch done, ${list.length} song(s)`);
    }
    finally {
      this.coverBatchRunning = false;
      const pending: Song[] = this.pendingCoverSongs;
      this.pendingCoverSongs = [];
      if (!stoppedByRateLimit && pending.length > 0 && this.initialized && generation === this.coverGeneration) {
        await this.fetchMissingCovers(pending);
      }
    }
  }

  private async uploadSongCoversAfterCoverFetch(songs: Song[]): Promise<void> {
    const startedAt: number = Date.now();
    try {
      await this.withTimeout(this.fetchMissingCovers(songs),
        IMPORT_COVER_META_WAIT_MS, 'import cover fetch');
      while (this.coverBatchRunning && Date.now() - startedAt < IMPORT_COVER_META_WAIT_MS) {
        await delay(200);
      }
    } catch (err) {
      Logger.warn('Cover', `import cover wait ended: ${(err as Error).message}`);
    } finally {
      this.pushSongCovers();
    }
  }

  private applyCoverPath(song: Song, path: string): void {
    if (path.length > 0) {
      this.cache.clearCoverMissed(song.id);
    }
    if (song.coverPath === path) {
      return;
    }
    const previous: string = song.coverPath;
    song.coverPath = path;
    this.scheduleSaveSongs();
    this.bumpCoverVersion();
    const current: Song | undefined = this.currentSong();
    if (current !== undefined && current.id === song.id) {
      this.audio.refreshMetadata();
    }
    if (previous.length > 0 && previous !== path) {
      this.releaseCoverPath(previous);
    }
  }

  /** 旧封面路径不再被任何歌曲引用时才删除文件。 */
  private releaseCoverPath(path: string): void {
    for (let i = 0; i < this.songs.length; i++) {
      if (this.songs[i].coverPath === path) {
        return;
      }
    }
    this.cache.removeCoverFile(path);
  }

  /** 封面补全时合并写盘，避免每首封面都序列化整个歌曲列表。 */
  private scheduleSaveSongs(): void {
    if (this.saveSongsTimer >= 0) {
      return;
    }
    this.saveSongsTimer = setTimeout(() => {
      this.saveSongsTimer = -1;
      this.cache.saveSongs(this.songs);
    }, SAVE_SONGS_DEBOUNCE_MS);
  }

  /** 校正封面路径：只保留仍存在的共享封面路径，失效路径清空。 */
  private normalizeCoverPaths(): void {
    for (let i = 0; i < this.songs.length; i++) {
      this.songs[i].coverPath = this.cache.resolveCoverPath(this.songs[i]);
    }
  }

  /** 封面优先级：本地内嵌 > 网络缓存 > 在线检索；失败保持占位图，不阻断播放。 */
  /**
  * 封面兜底用的集合名：优先专辑标签，缺失时退回有意义的上层文件夹名
  * （如 "Mozart Le Nozze di Figaro"）；"Music" 这类通用目录不参与兜底。
  */
  private coverCollectionName(song: Song): string {
    const album: string = song.album.trim();
    if (!isUnknownAlbum(album) && !this.isGenericCollection(album)) {
      return album;
    }
    const folder: string = song.folder.trim();
    if (folder.length === 0 || this.isGenericCollection(folder)) {
      return '';
    }
    return folder;
  }

  private isGenericCollection(name: string): boolean {
    const key: string = name.trim().toLowerCase();
    return key === 'music' || key === ROOT_FOLDER_NAME || key === 'download' || key === 'downloads' ||
      key === 'misc' || key === 'other' || key === '其他' || key === '其它' || key === 'unknown';
  }

  private async ensureCover(song: Song, respectMissed: boolean = false): Promise<boolean> {
    if (this.coverFetching.indexOf(song.id) >= 0) {
      return song.coverPath.length > 0 && this.cache.hasFile(song.coverPath);
    }
    if (song.coverPath.length > 0 && this.cache.hasFile(song.coverPath)) {
      this.cache.clearCoverMissed(song.id);
      return true;
    }
    const coverMissed: boolean = this.cache.isCoverMissed(song.id);
    const generation: number = this.coverGeneration;
    const context: common.UIAbilityContext | undefined = this.context;
    this.coverFetching.push(song.id);
    try {
      const coverRow: CoverFileRow | undefined = this.cloudCoverForSong(song);
      // 云来源歌曲优先使用云端封面，避免下载音频后又被内嵌封面替换。
      if (context !== undefined && song.cloudPath.length > 0 && coverRow !== undefined) {
        const restored: string = await this.cache.restoreCloudCoverFile(context, song.id, coverRow);
        if (!this.initialized || generation !== this.coverGeneration) {
          return false;
        }
        if (restored.length > 0) {
          this.cache.setCoverSource(song.id, 'cloud', coverRow.cloudPath);
          this.applyCoverPath(song, restored);
          return true;
        }
      }
      // 本地音频文件内嵌封面优先；每个会话对同一首歌只尝试提取一次
      if (!song.cloudOnly && song.filePath.length > 0 && this.embeddedChecked.indexOf(song.id) < 0) {
        this.embeddedChecked.push(song.id);
        const embedded: string = await this.cache.extractEmbeddedCover(song.filePath, song.id);
        if (!this.initialized || generation !== this.coverGeneration) {
          return false;
        }
        if (embedded.length > 0) {
          this.applyCoverPath(song, embedded);
          return true;
        }
      }
      // 本地歌曲无内嵌时，优先用云端同步封面，最后才联网检索。
      if (context !== undefined && coverRow !== undefined && song.cloudPath.length === 0) {
        const restored: string = await this.cache.restoreCloudCoverFile(context, song.id, coverRow);
        if (!this.initialized || generation !== this.coverGeneration) {
          return false;
        }
        if (restored.length > 0) {
          this.cache.setCoverSource(song.id, 'cloud', coverRow.cloudPath);
          this.applyCoverPath(song, restored);
          return true;
        }
      }
      // 启动/接续等自动路径：已确认无封面的歌曲不再重复联网，内嵌检查仍然保留。
      if (respectMissed && coverMissed) {
        Logger.info('Cover', `skip online cover (missed): ${song.title}`);
        return false;
      }
      const fetched: CoverResult | undefined = await CoverService.getInstance()
        .fetchCover(song.title, song.artist, song.durationMs, this.coverCollectionName(song));
      if (!this.initialized || generation !== this.coverGeneration) {
        return false;
      }
      if (fetched === undefined) {
        if (song.title.trim().length > 0) {
          this.cache.markCoverMissed(song.id);
          this.bumpCoverVersion();
        }
        return false;
      }
      const savedPath: string = await this.cache.saveCoverFromData(song.id, fetched.data, 'api', fetched.source);
      if (generation !== this.coverGeneration) {
        return false;
      }
      this.applyCoverPath(song, savedPath);
      Logger.info('Cover', `cached cover for ${song.title}`);
      return savedPath.length > 0;
    }
    catch (err) {
      Logger.warn('Cover', `fetch failed: ${(err as BusinessError).message}`);
    }
    finally {
      const index: number = this.coverFetching.indexOf(song.id);
      if (index >= 0) {
        this.coverFetching.splice(index, 1);
      }
    }
    return false;
  }

  // ---------------- 导入 ----------------

  async importSongs(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined) {
      this.showToast(I18n.t('import_failed'), TOAST_DEFAULT_MS);
      return;
    }
    if (this.isImporting) {
      this.showToast(I18n.t('import_in_progress'), TOAST_DEFAULT_MS);
      return;
    }
    try {
      const documentPicker = new picker.DocumentViewPicker(context);
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 50;
      options.fileSuffixFilters = ['音频文件|.mp3,.flac,.wav,.m4a,.aac,.ogg,.opus'];
      const uris: string[] = await documentPicker.select(options);
      if (uris.length === 0) {
        return;
      }
      await this.importUris(uris, false);
    }
    catch (err) {
      const error: BusinessError = err as BusinessError;
      Logger.warn('Import', `picker canceled/failed: code=${error.code}, message=${error.message}`);
      if (error.code !== FS_ERROR_USER_CANCEL) {
        this.showToast(I18n.t('picker_open_failed'), TOAST_DEFAULT_MS);
      }
    }
  }

  /** 文件管理器/系统分享入口：暂存 URI，串行导入后立即播放第一首。 */
  enqueueExternalImport(uris: string[]): void {
    for (let i = 0; i < uris.length; i++) {
      const uri: string = uris[i];
      if (uri.length > 0 && this.pendingExternalUris.indexOf(uri) < 0) {
        this.pendingExternalUris.push(uri);
      }
    }
    this.externalImportRetries = 0;
    this.consumeExternalImports();
  }

  /** UI/Ability 回到前台时主动排空外部分享队列。 */
  drainExternalImports(): void {
    this.externalImportRetries = 0;
    this.consumeExternalImports();
  }

  private consumeExternalImports(): void {
    if (this.externalImportRunning || !this.initialized || this.pendingExternalUris.length === 0) {
      return;
    }
    if (this.isImporting) {
      const now: number = Date.now();
      const stalled: boolean = this.importProgressAt > 0 && now - this.importProgressAt > IMPORT_STALL_TIMEOUT_MS;
      const hardTimeout: boolean = this.importStartedAt > 0 && now - this.importStartedAt > IMPORT_HARD_TIMEOUT_MS;
      if (stalled || hardTimeout) {
        // 前一次导入已无进度：复位门闩后立即继续处理分享文件。
        this.forceResetImportState();
      } else {
        if (this.externalImportRetries >= EXTERNAL_IMPORT_MAX_RETRIES) {
          Logger.warn('Import', 'external import gave up: import busy');
          this.pendingExternalUris = [];
          this.externalImportRetries = 0;
          this.notifyImport(I18n.t('import_failed'));
          return;
        }
        this.externalImportRetries++;
        if (this.externalImportRetryTimer < 0) {
          this.externalImportRetryTimer = setTimeout(() => {
            this.externalImportRetryTimer = -1;
            this.consumeExternalImports();
          }, 300);
        }
        return;
      }
    }
    this.externalImportRetries = 0;
    this.externalImportRunning = true;
    const batch: string[] = this.pendingExternalUris.splice(0);
    this.importUris(batch, true).then((started: boolean) => {
      if (!started && batch.length > 0) {
        this.pendingExternalUris = batch.concat(this.pendingExternalUris);
      }
    }).catch((err: BusinessError) => {
      Logger.warn('Import', `external import failed: ${err.message}`);
      if (batch.length > 0) {
        this.pendingExternalUris = batch.concat(this.pendingExternalUris);
      }
    }).finally(() => {
      this.externalImportRunning = false;
      if (this.pendingExternalUris.length > 0) {
        this.consumeExternalImports();
      }
    });
  }

  /** 通用 URI 导入：选择器、文件管理器、系统分享共用；返回是否真正启动。 */
  private async importUris(uris: string[], playFirst: boolean): Promise<boolean> {
    if (this.isImporting) {
      return false;
    }
    const session: number = ++this.importSession;
    this.isImporting = true;
    this.importStartedAt = Date.now();
    this.importProgressAt = this.importStartedAt;
    this.startImportWatchdog(session);
    const startedAt: number = this.importStartedAt;
    let addedCount: number = 0;
    let importNoNewReason: string = '';
    let importSucceeded: boolean = false;
    try {
      // 前置步骤只是尽力而为：失败或超时都不能阻塞导入、也不能把门闩卡住。
      try {
        await this.withTimeout(backgroundTaskCoordinator.setImportActive(true),
          IMPORT_SETUP_TIMEOUT_MS, 'background task setup');
      } catch (err) {
        Logger.warn('Import', `background task setup skipped: ${(err as Error).message}`);
      }
      void this.ensureNotificationPermission();
      void importNotificationService.start(uris.length);
      this.touchImportProgress();
      if (!this.isImportSessionActive(session)) {
        return false;
      }
      const existingByKey: Map<string, Song> = new Map<string, Song>();
      const existingByHash: Map<string, Song> = new Map<string, Song>();
      const bySize: Map<number, Song[]> = new Map<number, Song[]>();
      for (let i = 0; i < this.songs.length; i++) {
        const song: Song = this.songs[i];
        const key: string = MusicFolderService.dedupKey(song.sourcePath);
        if (key.length > 0 && !existingByKey.has(key)) {
          existingByKey.set(key, song);
        }
        this.addToSizeBucket(song, bySize);
        if (song.contentHash.length > 0 && !existingByHash.has(song.contentHash)) {
          existingByHash.set(song.contentHash, song);
        }
      }
      let hashesDirty: boolean = false;
      const added: Song[] = [];
      let existingFallback: Song | undefined = undefined;
      let blockedDuplicate: boolean = false;
      let failedCount: number = 0;
      for (let i = 0; i < uris.length; i++) {
        if (!this.isImportSessionActive(session)) {
          Logger.warn('Import', `session ${session} aborted before file ${i}`);
          return false;
        }
        this.touchImportProgress();
        importNotificationService.update(i, uris.length);
        const uri: string = uris[i];
        if (uri.length === 0) {
          continue;
        }
        const sourceKey: string = MusicFolderService.dedupKey(uri);
        if (sourceKey.length > 0) {
          const existing: Song | undefined = existingByKey.get(sourceKey);
          if (existing !== undefined) {
            if (this.isBlocked(existing.id)) {
              blockedDuplicate = true;
            } else if (existingFallback === undefined) {
              existingFallback = existing;
            }
            continue;
          }
        }
        // 路径未命中时按内容指纹判重：同内容不同路径不再复制第二份。
        let fingerprint: AudioFingerprint = new AudioFingerprint();
        try {
          fingerprint = await this.withTimeout(MusicFolderService.fingerprint(uri),
            IMPORT_FILE_TIMEOUT_MS, `fingerprint ${i}`);
        } catch (err) {
          Logger.warn('Import', `fingerprint ${i} failed: ${(err as Error).message}`);
        }
        if (!this.isImportSessionActive(session)) {
          return false;
        }
        if (fingerprint.key.length > 0) {
          if (bySize.has(fingerprint.size) &&
            await this.ensureContentHashes(fingerprint.size, bySize, existingByHash)) {
            hashesDirty = true;
          }
          const duplicate: Song | undefined = existingByHash.get(fingerprint.key);
          if (duplicate !== undefined) {
            if (this.isBlocked(duplicate.id)) {
              blockedDuplicate = true;
            } else if (existingFallback === undefined) {
              existingFallback = duplicate;
            }
            continue;
          }
        }
        const songId: string = CacheService.newSongId();
        let song: Song | undefined = undefined;
        try {
          song = await this.withTimeout(this.cache.importAudio(uri, songId),
            IMPORT_FILE_TIMEOUT_MS, `import file ${i}`);
        } catch (err) {
          Logger.warn('Import', `import file ${i} failed: ${(err as Error).message}`);
          song = undefined;
        }
        if (!this.isImportSessionActive(session)) {
          return false;
        }
        if (song !== undefined) {
          song.contentHash = fingerprint.key;
          if (sourceKey.length > 0) {
            existingByKey.set(sourceKey, song);
          }
          this.addToSizeBucket(song, bySize);
          if (song.contentHash.length > 0) {
            existingByHash.set(song.contentHash, song);
          }
          added.push(song);
        }
        else {
          failedCount++;
        }
        Logger.info('Import', `file ${i + 1}/${uris.length} done, added=${added.length}, failed=${failedCount}`);
      }

      if (!this.isImportSessionActive(session)) {
        return false;
      }
      if (added.length === 0) {
        importNoNewReason = this.importNoNewReasonText(blockedDuplicate,
          existingFallback !== undefined, failedCount);
      }

      if (added.length > 0) {
        const currentId: string = this.currentIndex >= 0 && this.currentIndex < this.songs.length
          ? this.songs[this.currentIndex].id : '';
        this.songs = this.songs.concat(added);
        this.applySort(false);
        this.bumpLibraryVersion();
        this.cache.saveSongs(this.songs);
        if (!playFirst) {
          if (currentId.length > 0) {
            const currentPos: number = this.indexOfId(currentId);
            if (currentPos >= 0) {
              this.currentIndex = currentPos;
            }
          }
          else {
            // 首次导入：选中当前列表显示的第一首，保证背景/迷你播放器与列表首行一致。
            const firstIndex: number = this.firstVisibleSongIndex();
            if (firstIndex >= 0) {
              this.currentIndex = firstIndex;
              this.durationMs = this.songs[firstIndex].durationMs;
              this.loadLyricsFromCache(this.songs[firstIndex]);
              this.saveProgress();
            }
          }
        }
        this.notifyImport(I18n.plural('imported_song_count', added.length));
        this.uploadSongCoversAfterCoverFetch(added).catch(() => {
        });
        this.autoUploadImportedSongs(added);
      }
      else {
        if (hashesDirty) {
          this.cache.saveSongs(this.songs);
        }
        if (existingFallback !== undefined && playFirst) {
          this.notifyImport(I18n.t('import_duplicate_played'));
        }
        else if (blockedDuplicate) {
          this.notifyImport(I18n.t('already_blocked'));
        }
        else {
          this.notifyImport(I18n.t('import_no_new'));
        }
      }

      if (playFirst) {
        const target: Song | undefined = added.length > 0 ? added[0] : existingFallback;
        if (target !== undefined && !this.isBlocked(target.id)) {
          const targetIndex: number = this.indexOfId(target.id);
          if (targetIndex >= 0) {
            this.playIndex(targetIndex);
          }
        }
      }
      Logger.info('Import', `batch done: session=${session}, added=${added.length}, ` +
        `elapsed=${Date.now() - startedAt}ms`);
      addedCount = added.length;
      importSucceeded = true;
    }
    finally {
      if (session === this.importSession) {
        // 先复位门闩，再处理通知/后台任务，清理异常也不影响后续导入。
        this.isImporting = false;
        this.importStartedAt = 0;
        this.importProgressAt = 0;
        this.stopImportWatchdog();
        if (importSucceeded) {
          void importNotificationService.finish(addedCount, importNoNewReason);
        } else {
          void importNotificationService.fail();
        }
        void backgroundTaskCoordinator.setImportActive(false);
        if (importSucceeded) {
          try {
            this.applyBlockedStatesToNewSongs();
            this.rebuildPlaylistSongIds();
          } catch (err) {
            Logger.warn('Import', `apply blocked states failed: ${(err as BusinessError).message}`);
          }
        }
      }
    }
    return true;
  }

  /** 单个异步步骤的最长等待，超时后继续后续流程。 */
  private withTimeout<T>(task: Promise<T>, ms: number, label: string): Promise<T> {
    return new Promise<T>((resolve: (value: T) => void, reject: (reason: Error) => void) => {
      let settled: boolean = false;
      const timer: number = setTimeout(() => {
        if (settled) {
          return;
        }
        settled = true;
        Logger.warn('Import', `${label} timeout after ${ms}ms`);
        reject(new Error(`${label} timeout`));
      }, ms);
      task.then((value: T) => {
        if (settled) {
          return;
        }
        settled = true;
        clearTimeout(timer);
        resolve(value);
      }).catch((err: BusinessError) => {
        if (settled) {
          return;
        }
        settled = true;
        clearTimeout(timer);
        reject(new Error(err.message));
      });
    });
  }

  private touchImportProgress(): void {
    this.importProgressAt = Date.now();
  }

  private isImportSessionActive(session: number): boolean {
    return this.isImporting && session === this.importSession;
  }

  /** 插入阶段等待期（未开始写曲库）允许看门狗强制复位。 */
  private startImportWatchdog(session: number): void {
    this.stopImportWatchdog();
    this.importWatchdogTimer = setTimeout(() => {
      this.importWatchdogTimer = -1;
      if (!this.isImporting || session !== this.importSession) {
        return;
      }
      const now: number = Date.now();
      const stalled: boolean = this.importProgressAt > 0 && now - this.importProgressAt > IMPORT_STALL_TIMEOUT_MS;
      const hardTimeout: boolean = this.importStartedAt > 0 && now - this.importStartedAt > IMPORT_HARD_TIMEOUT_MS;
      if (stalled || hardTimeout) {
        Logger.warn('Import', `watchdog reset: stalled=${stalled}, hard=${hardTimeout}`);
        this.forceResetImportState();
        this.notifyImport(I18n.t('import_timeout'));
        return;
      }
      this.startImportWatchdog(session);
    }, IMPORT_WATCHDOG_INTERVAL_MS);
  }

  private stopImportWatchdog(): void {
    if (this.importWatchdogTimer >= 0) {
      clearTimeout(this.importWatchdogTimer);
      this.importWatchdogTimer = -1;
    }
  }

  /** 强制复位导入门闩：旧会话号失效，后续步骤不会再写曲库。 */
  private forceResetImportState(): void {
    this.importSession++;
    this.isImporting = false;
    this.importStartedAt = 0;
    this.importProgressAt = 0;
    this.stopImportWatchdog();
    this.externalImportRunning = false;
    if (this.externalImportRetryTimer >= 0) {
      clearTimeout(this.externalImportRetryTimer);
      this.externalImportRetryTimer = -1;
    }
    this.externalImportRetries = 0;
    void importNotificationService.fail();
    void backgroundTaskCoordinator.setImportActive(false);
  }

  /** UI/Ability 回前台时修复陈旧导入状态，避免门闩永久占用。 */
  recoverStaleImportState(): void {
    const now: number = Date.now();
    if (this.isImporting) {
      const stalled: boolean = this.importProgressAt > 0 && now - this.importProgressAt > IMPORT_STALL_TIMEOUT_MS;
      const hardTimeout: boolean = this.importStartedAt > 0 && now - this.importStartedAt > IMPORT_HARD_TIMEOUT_MS;
      if (stalled || hardTimeout) {
        Logger.warn('Import', `recover stale import: stalled=${stalled}, hard=${hardTimeout}`);
        this.forceResetImportState();
      }
    }
    if (this.folderAdding && this.folderAddingStartedAt > 0 &&
      now - this.folderAddingStartedAt > IMPORT_HARD_TIMEOUT_MS) {
      Logger.warn('Import', 'recover stale folder picker state');
      this.folderAdding = false;
      this.folderAddingStartedAt = 0;
    }
    if (this.folderSyncing &&
      ((this.folderSyncProgressAt > 0 && now - this.folderSyncProgressAt > FOLDER_SYNC_STALL_TIMEOUT_MS) ||
        (now - this.folderSyncStartedAt > FOLDER_SYNC_STALL_TIMEOUT_MS))) {
      Logger.warn('Import', 'recover stale folder sync state');
      this.folderSyncSession++;
      this.resetFolderSyncState();
      void importNotificationService.failFolderSync();
      void backgroundTaskCoordinator.setSyncActive(false);
    }
  }

  /** 按文件大小分桶：同内容文件必然同大小，只需与同桶候选比较指纹。 */
  private addToSizeBucket(song: Song, bySize: Map<number, Song[]>): void {
    if (song.size <= 0) {
      return;
    }
    const list: Song[] | undefined = bySize.get(song.size);
    if (list === undefined) {
      bySize.set(song.size, [song]);
    }
    else {
      list.push(song);
    }
  }

  /** 只为同大小且尚无指纹的存量歌曲补算指纹，返回是否有写入。 */
  private async ensureContentHashes(size: number, bySize: Map<number, Song[]>,
    existingByHash: Map<string, Song>): Promise<boolean> {
    const candidates: Song[] | undefined = bySize.get(size);
    if (candidates === undefined) {
      return false;
    }
    let dirty: boolean = false;
    for (let i = 0; i < candidates.length; i++) {
      if (await this.ensureSongContentHash(candidates[i], existingByHash)) {
        dirty = true;
      }
    }
    return dirty;
  }

  /** 为单首歌曲补算内容指纹（优先沙箱副本），返回是否写入。 */
  private async ensureSongContentHash(song: Song, existingByHash: Map<string, Song>): Promise<boolean> {
    if (song.contentHash.length > 0) {
      if (!existingByHash.has(song.contentHash)) {
        existingByHash.set(song.contentHash, song);
      }
      return false;
    }
    const source: string = song.filePath.length > 0 ? song.filePath : song.sourcePath;
    if (source.length === 0) {
      return false;
    }
    let fingerprint: AudioFingerprint = new AudioFingerprint();
    try {
      fingerprint = await this.withTimeout(MusicFolderService.fingerprint(source),
        IMPORT_FILE_TIMEOUT_MS, 'fingerprint existing');
    } catch (err) {
      Logger.warn('Import', `existing fingerprint failed: ${(err as Error).message}`);
    }
    if (fingerprint.key.length === 0) {
      return false;
    }
    song.contentHash = fingerprint.key;
    if (!existingByHash.has(fingerprint.key)) {
      existingByHash.set(fingerprint.key, song);
    }
    return true;
  }

  /** 在本文件夹扫描不到的歌曲里按内容指纹找改名/移动候选。 */
  private findMissingByHash(candidates: Song[], contentHash: string, claimed: Set<string>): Song | undefined {
    for (let i = 0; i < candidates.length; i++) {
      const song: Song = candidates[i];
      if (song.contentHash === contentHash && !claimed.has(song.id) && this.indexOfId(song.id) >= 0) {
        return song;
      }
    }
    return undefined;
  }

  /** 同路径内容刷新后更新指纹与索引，返回指纹是否发生变化。 */
  private async updateSongContentHash(previous: Song, refreshed: Song, sourceUri: string,
    existingByHash: Map<string, Song>): Promise<boolean> {
    const oldHash: string = previous.contentHash;
    const fingerprint: AudioFingerprint = await MusicFolderService.fingerprint(sourceUri);
    refreshed.contentHash = fingerprint.key;
    if (oldHash.length > 0 && oldHash !== fingerprint.key) {
      const stale: Song | undefined = existingByHash.get(oldHash);
      if (stale !== undefined && stale.id === previous.id) {
        existingByHash.delete(oldHash);
      }
    }
    if (fingerprint.key.length > 0) {
      existingByHash.set(fingerprint.key, refreshed);
    }
    return oldHash !== refreshed.contentHash;
  }

  /** 把歌曲原地迁移到扫描到的文件，并按新路径重解析元数据；返回封面是否变化。 */
  private async moveSongToFolder(song: Song, item: ScannedAudio, folderUri: string): Promise<boolean> {
    const previousSource: string = song.sourcePath;
    song.sourcePath = item.uri;
    song.sourceFolder = folderUri;
    song.folder = item.folderName;
    song.size = item.sourceSize;
    song.modifiedAt = item.sourceModifiedAt;
    return this.cache.refreshMovedMetadata(item.uri, song, previousSource);
  }

  /** 判断匹配歌曲的原来源文件是否已不存在；权限不足等未知情况按"仍存在"处理。 */
  private async isSourceFileMissing(song: Song, activatedFolders: Set<string>): Promise<boolean> {
    if (song.sourcePath.length === 0) {
      return false;
    }
    const folderKey: string = MusicFolderService.dedupKey(song.sourceFolder);
    if (folderKey.length > 0 && !activatedFolders.has(folderKey)) {
      activatedFolders.add(folderKey);
      await MusicFolderService.activatePermission(song.sourceFolder);
    }
    return MusicFolderService.isSourceMissing(song.sourcePath);
  }

  /** 歌曲来源是否属于当前配置的同步文件夹（文件选择器导入/已移除文件夹返回 false）。 */
  private isManagedSourceFolder(folder: string): boolean {
    const key: string = MusicFolderService.dedupKey(folder);
    if (key.length === 0) {
      return false;
    }
    for (let i = 0; i < this.folderUris.length; i++) {
      if (MusicFolderService.dedupKey(this.folderUris[i]) === key) {
        return true;
      }
    }
    return false;
  }

  private notifyImport(message: string): void {
    if (this.uiContext !== undefined) {
      this.showToast(message, TOAST_DEFAULT_MS);
    }
    else {
      this.pendingExternalToast = message;
    }
  }

  private flushPendingExternalToast(): void {
    if (this.pendingExternalToast.length > 0 && this.uiContext !== undefined) {
      const message: string = this.pendingExternalToast;
      this.pendingExternalToast = '';
      this.showToast(message, TOAST_DEFAULT_MS);
    }
  }

  // ---------------- 音乐文件夹 ----------------

  /** 当前设备是否支持系统文件夹选择（API 26 起手机支持）。 */
  canPickMusicFolder(): boolean {
    return MusicFolderService.canPickFolder();
  }

  /** 读取持久化的同步文件夹列表；旧 folderUri 做一次性迁移后清空。 */
  private loadMusicFolderUris(): string[] {
    const raw: string = this.cache.getString('folderUris', '');
    if (raw.length > 0) {
      try {
        const parsed: string[] = JSON.parse(raw) as string[];
        if (Array.isArray(parsed)) {
          const list: string[] = [];
          for (let i = 0; i < parsed.length; i++) {
            const uri: string = parsed[i];
            if (uri.length > 0 && !this.hasMusicFolderUri(list, uri)) {
              list.push(uri);
            }
          }
          return list;
        }
      }
      catch (err) {
        Logger.warn('ViewModel', `read folderUris failed: ${(err as BusinessError).message}`);
        return [];
      }
    }
    const legacy: string = this.cache.getString('folderUri', '');
    if (legacy.length > 0) {
      const list: string[] = [legacy];
      this.saveMusicFolderList(list);
      // 一次性迁移：清空旧 key，不再为旧版本/回滚保留。
      this.cache.putString('folderUri', '');
      return list;
    }
    return [];
  }

  private saveMusicFolderList(list: string[]): void {
    this.cache.putString('folderUris', JSON.stringify(list));
  }

  private hasMusicFolderUri(list: string[], uri: string): boolean {
    const key: string = MusicFolderService.dedupKey(uri);
    for (let i = 0; i < list.length; i++) {
      if (MusicFolderService.dedupKey(list[i]) === key) {
        return true;
      }
    }
    return false;
  }

  /** 阻止父子目录同时存在，避免同一文件被两个同步项重复导入。 */
  private hasMusicFolderOverlap(uri: string): boolean {
    const key: string = MusicFolderService.dedupKey(uri);
    for (let i = 0; i < this.folderUris.length; i++) {
      const other: string = MusicFolderService.dedupKey(this.folderUris[i]);
      if (other === key) {
        continue;
      }
      if (key.startsWith(`${other}/`) || other.startsWith(`${key}/`)) {
        return true;
      }
    }
    return false;
  }

  /** 添加音乐文件夹并立即同步，授权会持久化。 */
  async addMusicFolder(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined) {
      this.showToast(I18n.t('folder_select_failed'), TOAST_DEFAULT_MS);
      return;
    }
    if (this.folderAdding || this.folderSyncing || this.isImporting) {
      this.showToast(I18n.t('import_in_progress'), TOAST_DEFAULT_MS);
      return;
    }
    if (!MusicFolderService.canPickFolder()) {
      this.showToast(I18n.t('folder_unsupported'), TOAST_LONG_MS);
      return;
    }
    this.folderAdding = true;
    this.folderAddingStartedAt = Date.now();
    try {
      const uri: string = await MusicFolderService.pickFolder(context);
      if (uri.length === 0) {
        return;
      }
      Logger.info('Import', `picked folder: ${uri}`);
      if (this.hasMusicFolderUri(this.folderUris, uri)) {
        await this.syncMusicFolder(uri, true);
        return;
      }
      if (this.hasMusicFolderOverlap(uri)) {
        this.showToast(I18n.t('folder_overlap'), TOAST_DEFAULT_MS);
        return;
      }
      let persisted: boolean = false;
      try {
        persisted = await this.withTimeout(MusicFolderService.persistPermission(uri),
          IMPORT_SETUP_TIMEOUT_MS, 'persist folder permission');
      } catch (err) {
        Logger.warn('Import', `persist permission failed: ${(err as Error).message}`);
      }
      if (!persisted) {
        Logger.warn('Import', 'folder permission not persisted, rescan requires picking again');
      }
      this.folderUris = this.folderUris.concat([uri]);
      this.saveMusicFolderList(this.folderUris);
      await this.syncMusicFolder(uri, true);
    }
    catch (err) {
      Logger.warn('Import', `add folder failed: ${(err as BusinessError).message}`);
      this.showToast(I18n.t('folder_select_failed'), TOAST_DEFAULT_MS);
    }
    finally {
      this.folderAdding = false;
      this.folderAddingStartedAt = 0;
    }
  }

  /** 从同步列表移除文件夹；deleteSongs 为 true 时同时删除该文件夹导入的歌曲。 */
  async removeMusicFolder(uri: string, deleteSongs: boolean): Promise<void> {
    if (this.folderSyncing || this.isImporting) {
      return;
    }
    const key: string = MusicFolderService.dedupKey(uri);
    const next: string[] = [];
    let found: boolean = false;
    for (let i = 0; i < this.folderUris.length; i++) {
      if (MusicFolderService.dedupKey(this.folderUris[i]) === key) {
        found = true;
      }
      else {
        next.push(this.folderUris[i]);
      }
    }
    if (!found) {
      return;
    }
    this.folderUris = next;
    this.saveMusicFolderList(next);
    if (deleteSongs) {
      const ids: string[] = [];
      for (let i = 0; i < this.songs.length; i++) {
        if (MusicFolderService.dedupKey(this.songs[i].sourceFolder) === key) {
          ids.push(this.songs[i].id);
        }
      }
      if (ids.length > 0) {
        await this.removeSongs(ids);
      }
    }
    await MusicFolderService.revokePermission(uri);
  }

  /** 某个文件夹当前导入的歌曲数。结果按曲库版本缓存，避免设置页逐行全库扫描。 */
  folderSongCount(uri: string): number {
    if (this.cacheState.folderCountsKey !== `${this.libraryVersion}`) {
      this.cacheState.folderCounts.clear();
      for (let i = 0; i < this.songs.length; i++) {
        const key: string = MusicFolderService.dedupKey(this.songs[i].sourceFolder);
        const current: number | undefined = this.cacheState.folderCounts.get(key);
        this.cacheState.folderCounts.set(key, current !== undefined ? current + 1 : 1);
      }
      this.cacheState.folderCountsKey = `${this.libraryVersion}`;
    }
    const key: string = MusicFolderService.dedupKey(uri);
    const count: number | undefined = this.cacheState.folderCounts.get(key);
    return count !== undefined ? count : 0;
  }

  /** 单文件夹同步：加锁、更新进度并在结束后提示结果。 */
  async syncMusicFolder(uri: string, showToast: boolean): Promise<void> {
    if (this.folderSyncing || this.isImporting) {
      if (showToast) {
        this.showToast(I18n.t('import_in_progress'), TOAST_DEFAULT_MS);
      }
      return;
    }
    if (uri.length === 0) {
      if (showToast) {
        this.showToast(I18n.t('choose_folder_first'), TOAST_DEFAULT_MS);
      }
      return;
    }
    this.folderSyncing = true;
    const session: number = ++this.folderSyncSession;
    this.folderSyncStartedAt = Date.now();
    this.folderSyncProgressAt = this.folderSyncStartedAt;
    this.folderSyncUri = uri;
    this.folderSyncIndex = 1;
    this.folderSyncTotal = 1;
    this.resetFolderSyncProgress();
    let result: FolderSyncResult = new FolderSyncResult();
    let syncSucceeded: boolean = false;
    try {
      // 通知权限只影响进度展示，不阻塞同步。
      void this.ensureNotificationPermission();
      void importNotificationService.startFolderSync(1);
      try {
        await this.withTimeout(backgroundTaskCoordinator.setSyncActive(true),
          IMPORT_SETUP_TIMEOUT_MS, 'sync background task setup');
      } catch (err) {
        Logger.warn('Import', `sync background task skipped: ${(err as Error).message}`);
      }
      result = await this.syncOneMusicFolder(uri, false, undefined, session);
      syncSucceeded = result.ok;
    }
    finally {
      if (session === this.folderSyncSession) {
        this.resetFolderSyncState();
        if (syncSucceeded) {
          void importNotificationService.finishFolderSync(result.added, result.blocked,
            this.folderSyncNoNewReason(result));
        } else {
          void importNotificationService.failFolderSync();
        }
        void backgroundTaskCoordinator.setSyncActive(false);
        if (syncSucceeded) {
          try {
            this.applyBlockedStatesToNewSongs();
          } catch (err) {
            Logger.warn('Import', `apply blocked states failed: ${(err as BusinessError).message}`);
          }
        }
      }
    }
    if (session !== this.folderSyncSession || !showToast) {
      return;
    }
    if (!result.ok) {
      this.showToast(I18n.t('scan_failed', result.error), TOAST_ERROR_MS);
      return;
    }
    if (result.keptEmpty) {
      this.showToast(I18n.t('folder_sync_kept'), TOAST_LONG_MS);
      return;
    }
    if (result.keptPartial) {
      this.showToast(I18n.t('folder_sync_partial_kept'), TOAST_LONG_MS);
      return;
    }
    this.showSyncResultToast(result, 0, 0);
  }

  /** 同步全部文件夹：第一轮只处理新增/更新/移动，第二轮统一删除确认缺失的歌曲。 */
  async syncAllMusicFolders(showToast: boolean): Promise<void> {
    if (this.folderSyncing || this.isImporting) {
      if (showToast) {
        this.showToast(I18n.t('import_in_progress'), TOAST_DEFAULT_MS);
      }
      return;
    }
    const uris: string[] = this.folderUris.slice();
    if (uris.length === 0) {
      if (showToast) {
        this.showToast(I18n.t('no_music_folders'), TOAST_DEFAULT_MS);
      }
      return;
    }
    this.folderSyncing = true;
    const session: number = ++this.folderSyncSession;
    this.folderSyncStartedAt = Date.now();
    this.folderSyncProgressAt = this.folderSyncStartedAt;
    const total: FolderSyncResult = new FolderSyncResult();
    const snapshots: FolderSyncSnapshot[] = [];
    let failedFolders: number = 0;
    let keptFolders: number = 0;
    let allFailed: boolean = true;
    try {
      // 通知权限只影响进度展示，不阻塞同步。
      void this.ensureNotificationPermission();
      void importNotificationService.startFolderSync(uris.length);
      try {
        await this.withTimeout(backgroundTaskCoordinator.setSyncActive(true),
          IMPORT_SETUP_TIMEOUT_MS, 'sync background task setup');
      } catch (err) {
        Logger.warn('Import', `sync background task skipped: ${(err as Error).message}`);
      }
      // 先激活全部授权：跨文件夹移动判断才能区分"文件已不存在"和"权限不足"。
      for (let i = 0; i < uris.length; i++) {
        await MusicFolderService.activatePermission(uris[i]);
      }
      for (let i = 0; i < uris.length; i++) {
        if (!this.isFolderSyncSessionActive(session)) {
          return;
        }
        this.folderSyncUri = uris[i];
        this.folderSyncIndex = i + 1;
        this.folderSyncTotal = uris.length;
        this.resetFolderSyncProgress();
        const snapshot: FolderSyncSnapshot = new FolderSyncSnapshot();
        const one: FolderSyncResult = await this.syncOneMusicFolder(uris[i], true, snapshot, session);
        if (!this.isFolderSyncSessionActive(session)) {
          return;
        }
        total.merge(one);
        if (snapshot.deletable) {
          snapshots.push(snapshot);
        }
        if (!one.ok) {
          failedFolders++;
        }
        else {
          allFailed = false;
        }
        if (one.keptEmpty || one.keptPartial) {
          keptFolders++;
        }
      }
      // 第二轮：所有文件夹处理完再删除缺失歌曲，避免跨文件夹移动先被旧位置删除。
      if (!this.isFolderSyncSessionActive(session)) {
        return;
      }
      const removalIds: string[] = [];
      for (let i = 0; i < snapshots.length; i++) {
        const snapshot: FolderSyncSnapshot = snapshots[i];
        const snapshotFolderKey: string = MusicFolderService.dedupKey(snapshot.uri);
        for (let j = 0; j < this.songs.length; j++) {
          const song: Song = this.songs[j];
          if (MusicFolderService.dedupKey(song.sourceFolder) !== snapshotFolderKey) {
            continue;
          }
          const songSourceKey: string = MusicFolderService.dedupKey(song.sourcePath);
          if (!snapshot.scannedKeys.has(songSourceKey)) {
            removalIds.push(song.id);
          }
        }
      }
      if (removalIds.length > 0) {
        await this.removeSongs(removalIds);
        total.removed += removalIds.length;
      }
    }
    finally {
      if (session === this.folderSyncSession) {
        this.resetFolderSyncState();
        if (allFailed) {
          void importNotificationService.failFolderSync();
        } else {
          void importNotificationService.finishFolderSync(total.added, total.blocked,
            this.folderSyncNoNewReason(total));
        }
        void backgroundTaskCoordinator.setSyncActive(false);
        if (!allFailed) {
          try {
            this.applyBlockedStatesToNewSongs();
          } catch (err) {
            Logger.warn('Import', `apply blocked states failed: ${(err as BusinessError).message}`);
          }
        }
      }
    }
    if (session !== this.folderSyncSession || !showToast) {
      return;
    }
    if (allFailed) {
      this.showToast(I18n.t('sync_failed'), TOAST_ERROR_MS);
      return;
    }
    this.showSyncResultToast(total, failedFolders, keptFolders);
  }

  private resetFolderSyncState(): void {
    this.folderSyncing = false;
    this.folderSyncUri = '';
    this.folderSyncIndex = 0;
    this.folderSyncTotal = 0;
    this.folderSyncStartedAt = 0;
    this.folderSyncProgressAt = 0;
    this.resetFolderSyncProgress();
  }

  private isFolderSyncSessionActive(session: number): boolean {
    if (session <= 0) {
      return this.folderSyncing;
    }
    return this.folderSyncing && session === this.folderSyncSession;
  }

  /** 节流刷新当前文件夹同步进度。 */
  private updateFolderSyncProgress(processed: number, total: number, force: boolean = false,
    session: number = 0): void {
    if (session > 0 && !this.isFolderSyncSessionActive(session)) {
      return;
    }
    const now: number = Date.now();
    if (!force && processed < total && now - this.lastFolderSyncProgressAt < FOLDER_SYNC_PROGRESS_INTERVAL_MS) {
      return;
    }
    this.lastFolderSyncProgressAt = now;
    this.folderSyncProgressAt = now;
    this.folderSyncProcessed = processed;
    this.folderSyncScanned = total;
    importNotificationService.updateFolderSync(
      this.folderSyncIndex, this.folderSyncTotal, processed, total);
  }

  private resetFolderSyncProgress(): void {
    this.folderSyncProcessed = 0;
    this.folderSyncScanned = 0;
    this.folderSyncBaseCount = 0;
    this.folderSyncAddedCount = 0;
    this.lastFolderSyncProgressAt = 0;
  }

  /** 单文件导入通知中 added=0 时的原因。 */
  private importNoNewReasonText(blockedDuplicate: boolean, hasExisting: boolean,
    failedCount: number): string {
    if (hasExisting) {
      return I18n.t('sync_no_new_existing');
    }
    if (blockedDuplicate) {
      return I18n.t('sync_no_new_blocked');
    }
    if (failedCount > 0) {
      return I18n.t('sync_no_new_failed');
    }
    return I18n.t('import_no_new_empty');
  }

  /** 同步通知中 added=0 时的原因；added>0 时返回空串。 */
  private folderSyncNoNewReason(result: FolderSyncResult): string {
    if (result.added > 0) {
      return '';
    }
    if (result.keptEmpty) {
      return I18n.t('folder_sync_kept');
    }
    if (result.keptPartial) {
      return I18n.t('folder_sync_partial_kept');
    }
    if (result.failed > 0) {
      return I18n.t('sync_no_new_failed');
    }
    if (result.blocked > 0) {
      return I18n.t('sync_no_new_blocked');
    }
    if (result.updated > 0) {
      return I18n.t('sync_no_new_updated');
    }
    if (result.removed > 0) {
      return I18n.t('sync_no_new_removed');
    }
    if (result.skipped > 0) {
      return I18n.t('sync_no_new_existing');
    }
    return I18n.t('sync_no_changes');
  }

  private showSyncResultToast(result: FolderSyncResult, failedFolders: number, keptFolders: number): void {
    const parts: string[] = [];
    if (result.added > 0) {
      parts.push(I18n.t('sync_added', result.added));
    }
    if (result.removed > 0) {
      parts.push(I18n.t('sync_removed', result.removed));
    }
    if (result.updated > 0) {
      parts.push(I18n.t('sync_updated', result.updated));
    }
    if (result.skipped > 0) {
      parts.push(I18n.t('sync_skipped', result.skipped));
    }
    if (result.blocked > 0) {
      parts.push(I18n.t('sync_blocked', result.blocked));
    }
    if (result.failed > 0) {
      parts.push(I18n.t('sync_failed_count', result.failed));
    }
    if (result.lyricsImported > 0) {
      parts.push(I18n.t('sync_lyrics', result.lyricsImported));
    }
    if (keptFolders > 0) {
      parts.push(I18n.t('sync_kept_folders', keptFolders));
    }
    if (failedFolders > 0) {
      parts.push(I18n.t('sync_failed_folders', failedFolders));
    }
    if (parts.length === 0) {
      this.showToast(I18n.t('sync_no_changes'), TOAST_DEFAULT_MS);
      return;
    }
    this.showToast(I18n.t('sync_summary', parts.join(I18n.t('clause_separator'))), TOAST_LONG_MS);
  }

  /**
   * 扫描单个音乐文件夹：新增歌曲、导入同名 .lrc、刷新同路径已变化文件、
   * 识别改名/移动文件，并移除文件夹中已不存在的歌曲。
   * 扫描失败或结果为空时不会移除任何已有歌曲，避免权限失效导致误删。
   */
  private async syncOneMusicFolder(uri: string, deferDeletion: boolean = false,
    snapshot: FolderSyncSnapshot | undefined = undefined,
    session: number = 0): Promise<FolderSyncResult> {
    const result: FolderSyncResult = new FolderSyncResult();
    try {
      if (!this.isFolderSyncSessionActive(session)) {
        return result;
      }
      const activated: boolean = await MusicFolderService.activatePermission(uri);
      if (!activated) {
        Logger.warn('ViewModel', 'folder permission activation failed, scan will be validated before deletion');
      }
      const scanResult: FolderScanResult = await MusicFolderService.scan(uri);
      if (!this.isFolderSyncSessionActive(session)) {
        return result;
      }
      Logger.info('ViewModel', `scan folder ok=${scanResult.ok}, count=${scanResult.items.length}, error=${scanResult.error}`);
      const scanned: ScannedAudio[] = scanResult.items;
      if (!scanResult.ok) {
        result.ok = false;
        result.error = scanResult.error.length > 0 ? scanResult.error : I18n.t('folder_unreadable');
        return result;
      }

      const folderKey: string = MusicFolderService.dedupKey(uri);
      let existingInFolder: number = 0;
      for (let i = 0; i < this.songs.length; i++) {
        if (MusicFolderService.dedupKey(this.songs[i].sourceFolder) === folderKey) {
          existingInFolder++;
        }
      }
      this.folderSyncBaseCount = existingInFolder;
      // 空结果可能来自权限异常/部分挂载，不能作为删除依据。
      if (scanned.length === 0 && existingInFolder > 0) {
        Logger.warn('ViewModel', 'empty folder scan ignored to protect existing songs');
        result.keptEmpty = true;
        return result;
      }
      // 曲库较大但只扫到不足一半文件，视为权限/挂载异常，不做删除。
      if (existingInFolder >= 5 && scanned.length * 2 < existingInFolder) {
        Logger.warn('ViewModel', 'partial folder scan ignored to protect existing songs');
        result.keptPartial = true;
        return result;
      }
      this.updateFolderSyncProgress(0, scanned.length, true, session);
      const scannedKeys: Set<string> = new Set<string>();
      for (let i = 0; i < scanned.length; i++) {
        const key: string = MusicFolderService.dedupKey(scanned[i].uri);
        if (key.length > 0) {
          scannedKeys.add(key);
        }
      }
      if (snapshot !== undefined) {
        snapshot.uri = uri;
        // 共享同一个 Set：处理过程中新增/移动写入的路径也会被后续删除阶段看到。
        snapshot.scannedKeys = scannedKeys;
      }
      const added: Song[] = [];
      const removedIds: string[] = [];
      const removedSongs: Song[] = [];
      const refreshedById: Map<string, Song> = new Map<string, Song>();
      const movedById: Map<string, Song> = new Map<string, Song>();
      const claimedMovedIds: Set<string> = new Set<string>();
      const processedKeys: Set<string> = new Set<string>();
      const blockedSeen: Set<string> = new Set<string>();
      let skipped: number = 0;
      let updated: number = 0;
      let moved: number = 0;
      let failed: number = 0;
      let lyricsImported: number = 0;
      let removed: number = 0;
      let hashesDirty: boolean = false;
      let coversChanged: boolean = false;
      /** 已激活过的来源文件夹，避免跨文件夹存在性判断反复申请权限。 */
      const activatedFolders: Set<string> = new Set<string>();
      activatedFolders.add(folderKey);

      // 建立稳定的文件身份索引，用于匹配扫描结果
      const existingByKey: Map<string, Song> = new Map<string, Song>();
      const existingByHash: Map<string, Song> = new Map<string, Song>();
      const bySize: Map<number, Song[]> = new Map<number, Song[]>();
      const missingByStats: Map<string, Song[]> = new Map<string, Song[]>();
      /** 本文件夹中扫描不到的歌曲：内容命中时优先按改名/移动处理，保留其 id。 */
      const folderMissing: Song[] = [];
      for (let i = 0; i < this.songs.length; i++) {
        const song: Song = this.songs[i];
        const sourceKey: string = MusicFolderService.dedupKey(song.sourcePath);
        if (sourceKey.length > 0 && !existingByKey.has(sourceKey)) {
          existingByKey.set(sourceKey, song);
        }
        this.addToSizeBucket(song, bySize);
        if (song.contentHash.length > 0 && !existingByHash.has(song.contentHash)) {
          existingByHash.set(song.contentHash, song);
        }
        if (MusicFolderService.dedupKey(song.sourceFolder) === folderKey &&
          sourceKey.length > 0 && !scannedKeys.has(sourceKey)) {
          folderMissing.push(song);
        }
        if (MusicFolderService.dedupKey(song.sourceFolder) === folderKey &&
          sourceKey.length > 0 && !scannedKeys.has(sourceKey) &&
          (song.size > 0 || song.modifiedAt > 0)) {
          const statsKey: string = this.folderStatsKey(song.size, song.modifiedAt);
          const list: Song[] | undefined = missingByStats.get(statsKey);
          if (list === undefined) {
            missingByStats.set(statsKey, [song]);
          }
          else {
            list.push(song);
          }
        }
      }

      for (let i = 0; i < scanned.length; i++) {
        if (!this.isFolderSyncSessionActive(session)) {
          this.discardFolderSyncAdditions(added);
          return result;
        }
        if (i > 0) {
          await delay(0);
        }
        this.updateFolderSyncProgress(i, scanned.length, false, session);
        const item: ScannedAudio = scanned[i];
        const sourceKey: string = MusicFolderService.dedupKey(item.uri);
        if (sourceKey.length > 0) {
          if (processedKeys.has(sourceKey)) {
            skipped++;
            continue;
          }
          processedKeys.add(sourceKey);
        }
        const existing: Song | undefined = existingByKey.get(sourceKey);
        if (existing !== undefined) {
          // 扫描期间被用户删除的歌曲不要因同步复活。
          if (this.indexOfId(existing.id) < 0) {
            continue;
          }
          if (this.isBlocked(existing.id)) {
            blockedSeen.add(existing.id);
          }
          if (item.sourceSize > 0 &&
            (existing.size !== item.sourceSize || existing.modifiedAt !== item.sourceModifiedAt)) {
            const refreshed: Song | undefined = await this.cache.refreshAudioFromFolder(item.uri, existing, item.folderName, uri, item.sourceSize, item.sourceModifiedAt);
            if (refreshed !== undefined) {
              // 同路径内容已变化：旧的技术信息缓存不能再用。
              SongInfoService.invalidate(existing.filePath);
              if (await this.updateSongContentHash(existing, refreshed, item.uri, existingByHash)) {
                hashesDirty = true;
              }
              refreshedById.set(existing.id, refreshed);
              existingByKey.set(sourceKey, refreshed);
              this.addToSizeBucket(refreshed, bySize);
              updated++;
            }
            else {
              failed++;
            }
          }
          else {
            skipped++;
          }
          if (item.lrcUri.length > 0 && this.shouldImportSidecarLyrics(existing.id, item.lrcUri) &&
            this.cache.importLyricsFromUri(item.lrcUri, existing.id)) {
            lyricsImported++;
          }
          continue;
        }
        // 路径未命中：先用内容指纹识别同内容副本与改名/移动。
        const fingerprint: AudioFingerprint =
          item.sourceSize > 0 ? await MusicFolderService.fingerprint(item.uri) : new AudioFingerprint();
        if (!this.isFolderSyncSessionActive(session)) {
          this.discardFolderSyncAdditions(added);
          return result;
        }
        if (fingerprint.key.length > 0) {
          const hashChanged: boolean = await this.ensureContentHashes(fingerprint.size, bySize, existingByHash);
          if (hashChanged) {
            hashesDirty = true;
          }
          // 优先匹配本文件夹中已消失的歌曲：改名/移动，保留原 id 与歌单引用。
          const localMoved: Song | undefined =
            this.findMissingByHash(folderMissing, fingerprint.key, claimedMovedIds);
          if (localMoved !== undefined) {
            if (this.isBlocked(localMoved.id)) {
              blockedSeen.add(localMoved.id);
            }
            localMoved.contentHash = fingerprint.key;
            const localMoveChanged: boolean = await this.moveSongToFolder(localMoved, item, uri);
            if (localMoveChanged) {
              coversChanged = true;
            }
            movedById.set(localMoved.id, localMoved);
            claimedMovedIds.add(localMoved.id);
            existingByKey.set(sourceKey, localMoved);
            scannedKeys.add(sourceKey);
            moved++;
            if (item.lrcUri.length > 0 && this.shouldImportSidecarLyrics(localMoved.id, item.lrcUri) &&
              this.cache.importLyricsFromUri(item.lrcUri, localMoved.id)) {
              lyricsImported++;
            }
            continue;
          }
          const contentMatch: Song | undefined = existingByHash.get(fingerprint.key);
          if (contentMatch !== undefined && this.isBlocked(contentMatch.id)) {
            blockedSeen.add(contentMatch.id);
          }
          let adoptMatch: boolean = false;
          if (contentMatch !== undefined && !claimedMovedIds.has(contentMatch.id) &&
            this.indexOfId(contentMatch.id) >= 0) {
            const managed: boolean = this.isManagedSourceFolder(contentMatch.sourceFolder);
            const sourceMissing: boolean = managed
              ? await this.isSourceFileMissing(contentMatch, activatedFolders) : false;
            // 非受管来源（文件选择器导入/文件夹已移除）直接认领新路径，
            // 避免旧 URI 授权失效时被当成"同内容副本"跳过。
            adoptMatch = !managed || sourceMissing;
            Logger.info('ViewModel', `content match id=${contentMatch.id} managed=${managed} ` +
              `missing=${sourceMissing} adopt=${adoptMatch}`);
          }
          if (contentMatch !== undefined && adoptMatch) {
            // 原路径已消失或来源不受管：把新路径认领到原记录，保留 id 与歌单引用。
            contentMatch.contentHash = fingerprint.key;
            const contentMoveChanged: boolean = await this.moveSongToFolder(contentMatch, item, uri);
            if (contentMoveChanged) {
              coversChanged = true;
            }
            movedById.set(contentMatch.id, contentMatch);
            claimedMovedIds.add(contentMatch.id);
            existingByKey.set(sourceKey, contentMatch);
            scannedKeys.add(sourceKey);
            moved++;
            if (item.lrcUri.length > 0 && this.shouldImportSidecarLyrics(contentMatch.id, item.lrcUri) &&
              this.cache.importLyricsFromUri(item.lrcUri, contentMatch.id)) {
              lyricsImported++;
            }
            continue;
          }
          // 其余命中均为同内容副本：不复制、不改动已有歌曲与歌词。
          if (contentMatch !== undefined) {
            skipped++;
            continue;
          }
        }
        // 指纹不可用时退回 size/mtime 唯一命中的移动识别。
        if (fingerprint.key.length === 0 && item.sourceSize > 0) {
          const candidates: Song[] | undefined = missingByStats.get(this.folderStatsKey(item.sourceSize, item.sourceModifiedAt));
          if (candidates !== undefined && candidates.length === 1 &&
            !claimedMovedIds.has(candidates[0].id) && this.indexOfId(candidates[0].id) >= 0) {
            const movedSong: Song = candidates[0];
            if (this.isBlocked(movedSong.id)) {
              blockedSeen.add(movedSong.id);
            }
            const statsMoveChanged: boolean = await this.moveSongToFolder(movedSong, item, uri);
            if (statsMoveChanged) {
              coversChanged = true;
            }
            movedById.set(movedSong.id, movedSong);
            claimedMovedIds.add(movedSong.id);
            existingByKey.set(sourceKey, movedSong);
            scannedKeys.add(sourceKey);
            moved++;
            if (item.lrcUri.length > 0 && this.shouldImportSidecarLyrics(movedSong.id, item.lrcUri) &&
              this.cache.importLyricsFromUri(item.lrcUri, movedSong.id)) {
              lyricsImported++;
            }
            continue;
          }
        }
        if (!this.isFolderSyncSessionActive(session)) {
          return result;
        }
        const songId: string = CacheService.newSongId();
        const song: Song | undefined = await this.cache.importAudioFromFolder(item.uri, songId, item.folderName, uri, item.sourceSize, item.sourceModifiedAt);
        if (!this.isFolderSyncSessionActive(session)) {
          if (song !== undefined) {
            this.cache.deleteSong(song, this.songs);
          }
          this.discardFolderSyncAdditions(added);
          return result;
        }
        if (song === undefined) {
          failed++;
          continue;
        }
        song.contentHash = fingerprint.key;
        if (item.lrcUri.length > 0 && this.cache.importLyricsFromUri(item.lrcUri, song.id)) {
          lyricsImported++;
        }
        if (sourceKey.length > 0) {
          existingByKey.set(sourceKey, song);
          scannedKeys.add(sourceKey);
        }
        this.addToSizeBucket(song, bySize);
        if (song.contentHash.length > 0) {
          existingByHash.set(song.contentHash, song);
        }
        added.push(song);
        this.folderSyncAddedCount++;
        this.publishImportedSong(song);
      }
      if (!this.isFolderSyncSessionActive(session)) {
        this.discardFolderSyncAdditions(added);
        return result;
      }
      this.updateFolderSyncProgress(scanned.length, scanned.length, true, session);
      // 提交时基于当前 this.songs 重建，避免扫描期间删除的歌曲被旧快照复活。
      const nextSongs: Song[] = [];
      for (let i = 0; i < this.songs.length; i++) {
        const song: Song = this.songs[i];
        const refreshed: Song | undefined = refreshedById.get(song.id);
        if (refreshed !== undefined) {
          nextSongs.push(refreshed);
          continue;
        }
        const songFolderKey: string = MusicFolderService.dedupKey(song.sourceFolder);
        const songSourceKey: string = MusicFolderService.dedupKey(song.sourcePath);
        if (songFolderKey === folderKey && !scannedKeys.has(songSourceKey) &&
          !movedById.has(song.id) && !deferDeletion) {
          removed++;
          removedIds.push(song.id);
          removedSongs.push(song);
          continue;
        }
        nextSongs.push(song);
      }
      if (added.length > 0 || removed > 0 || updated > 0 || moved > 0) {
        const currentId: string = this.currentIndex >= 0 && this.currentIndex < this.songs.length
          ? this.songs[this.currentIndex].id : '';
        if (added.length > 0) {
          this.folderSyncBaseCount += added.length;
          this.folderSyncAddedCount = 0;
        }
        this.songs = nextSongs;
        this.applySort(false);
        this.bumpLibraryVersion();
        this.cache.saveSongs(this.songs);
        if (updated > 0 || coversChanged) {
          this.bumpCoverVersion();
        }
        if (removedIds.length > 0) {
          this.playQueueIds = this.playQueueIds.filter((id: string) => removedIds.indexOf(id) < 0);
          this.queueVersion++;
          this.removeIdsFromPlaylists(removedIds);
          this.rebuildShuffleOrder();
          for (let i = 0; i < removedSongs.length; i++) {
            SongInfoService.invalidate(removedSongs[i].filePath);
            this.cache.deleteSong(removedSongs[i], this.songs);
          }
        }
        if (currentId.length > 0 && this.indexOfId(currentId) < 0) {
          await this.audio.stop();
          this.isPlaying = false;
          this.positionMs = 0;
          this.currentIndex = this.songs.length > 0 ? 0 : -1;
          if (this.currentIndex >= 0) {
            this.durationMs = this.songs[0].durationMs;
            this.loadLyricsFromCache(this.songs[0]);
            this.saveProgress();
          }
          else {
            this.durationMs = 0;
            this.cache.putString('lastSongId', '');
            this.cache.putNumber('lastPosition', 0);
          }
        }
        else if (currentId.length > 0) {
          this.currentIndex = this.indexOfId(currentId);
        }
        else if (added.length > 0) {
          // 首次导入：选中当前列表显示的第一首，保证背景/迷你播放器与列表首行一致。
          const firstIndex: number = this.firstVisibleSongIndex();
          if (firstIndex >= 0) {
            this.currentIndex = firstIndex;
            this.durationMs = this.songs[firstIndex].durationMs;
            this.positionMs = 0;
            this.loadLyricsFromCache(this.songs[firstIndex]);
            this.saveProgress();
          }
        }
        if (added.length > 0) {
          this.uploadSongCoversAfterCoverFetch(added).catch(() => {
          });
          this.autoUploadImportedSongs(added);
        }
      }
      else if (hashesDirty) {
        this.cache.saveSongs(this.songs);
      }

      if (lyricsImported > 0) {
        this.lyricsSourceVersion++;
      }
      if (snapshot !== undefined && this.isFolderSyncSessionActive(session)) {
        // 只有完整处理成功后才允许批量同步在第二轮删除该文件夹的缺失歌曲。
        snapshot.deletable = true;
      }
      result.added = added.length;
      result.removed = removed;
      result.updated = updated + moved;
      result.skipped = skipped;
      result.failed = failed;
      result.lyricsImported = lyricsImported;
      result.blocked = blockedSeen.size;
      return result;
    }
    catch (err) {
      Logger.warn('ViewModel', `sync folder failed: ${(err as BusinessError).message}`);
      result.ok = false;
      result.error = (err as BusinessError).message;
      return result;
    }
  }
  private publishImportedSong(song: Song): void {
    if (this.indexOfId(song.id) >= 0) {
      return;
    }
    this.songs = this.songs.concat([song]);
    this.songIndex.set(song.id, this.songs.length - 1);
    this.bumpLibraryVersion();
  }

  private discardFolderSyncAdditions(songs: Song[]): void {
    if (songs.length === 0) {
      return;
    }
    const ids: Set<string> = new Set<string>();
    for (const song of songs) {
      if (song.id.length > 0) {
        ids.add(song.id);
      }
    }
    const before: number = this.songs.length;
    this.songs = this.songs.filter((song: Song) => !ids.has(song.id));
    if (this.songs.length !== before) {
      this.rebuildSongIndex();
      if (this.currentIndex >= this.songs.length) {
        this.currentIndex = this.songs.length - 1;
      }
      this.bumpLibraryVersion();
    }
    for (const song of songs) {
      this.cache.deleteSong(song, this.songs);
    }
  }

  private folderStatsKey(size: number, modifiedAt: number): string {
    return `${size}|${modifiedAt}`;
  }
  /** 手动歌词/在线歌词优先；只有没有歌词或来源就是同一个 .lrc 时才允许侧车歌词覆盖。 */
  private shouldImportSidecarLyrics(songId: string, lrcUri: string): boolean {
    if (!this.cache.hasLyrics(songId)) {
      return true;
    }
    const source: LyricsSource = this.cache.getLyricsSource(songId);
    if (source.type !== 'local') {
      return false;
    }
    const oldKey: string = MusicFolderService.dedupKey(source.detail).toLowerCase();
    const newKey: string = MusicFolderService.dedupKey(lrcUri).toLowerCase();
    return oldKey.length > 0 && oldKey === newKey;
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

  // ---------------- 自建歌单 ----------------

  private playlistMemberId(playlistId: string, songKey: string): string {
    return `${playlistId}${PLAYLIST_MEMBER_SEPARATOR}${songKey}`;
  }

  private loadPlaylistMemberships(): void {
    const loaded: PlaylistMemberRow[] = this.cache.loadPlaylistMemberships();
    this.playlistMembers.clear();
    for (const row of loaded) {
      this.playlistMembers.set(row.id, row);
    }
    const missing: PlaylistMemberRow[] = [];
    for (const playlist of this.playlists) {
      for (let i = 0; i < playlist.songIds.length; i++) {
        const song: Song | undefined = this.songById(playlist.songIds[i]);
        if (song === undefined) {
          continue;
        }
        const songKey: string = SongKey.of(song);
        if (songKey.length === 0) {
          continue;
        }
        const id: string = this.playlistMemberId(playlist.id, songKey);
        if (this.playlistMembers.has(id)) {
          continue;
        }
        const row: PlaylistMemberRow = new PlaylistMemberRow();
        row.id = id;
        row.playlistId = playlist.id;
        row.songKey = songKey;
        row.member = 1;
        row.updatedAt = playlist.updatedAt > 0 ? playlist.updatedAt : Date.now();
        this.playlistMembers.set(id, row);
        missing.push(row);
      }
    }
    if (missing.length > 0) {
      this.cache.upsertPlaylistMemberships(missing);
    }
    this.rebuildPlaylistSongIds();
  }

  private setPlaylistMembership(playlistId: string, songId: string, member: number): void {
    const song: Song | undefined = this.songById(songId);
    if (song === undefined) {
      return;
    }
    const songKey: string = SongKey.of(song);
    if (songKey.length === 0) {
      return;
    }
    const id: string = this.playlistMemberId(playlistId, songKey);
    const existing: PlaylistMemberRow | undefined = this.playlistMembers.get(id);
    const row: PlaylistMemberRow = existing !== undefined ? existing : new PlaylistMemberRow();
    row.id = id;
    row.playlistId = playlistId;
    row.songKey = songKey;
    row.member = member;
    row.updatedAt = Date.now();
    this.playlistMembers.set(id, row);
    this.cache.upsertPlaylistMemberships([row]);
    this.pushPlaylistMembershipToCloud(row);
  }

  private pushPlaylistMembershipToCloud(row: PlaylistMemberRow): void {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined || !this.cloudAccountLoggedIn()) {
      return;
    }
    cloudSyncService.queuePlaylistMemberUpload(context, [row]);
  }

  /** 强制上传本机歌单、成员关系与歌曲元数据；返回上传条目数，-1 表示失败。 */
  async forceUploadLocalData(): Promise<number> {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined || !this.cloudAccountLoggedIn()) {
      return -1;
    }
    const startedAt: number = Date.now();
    const locals: Playlist[] = this.localCloudPlaylists();
    const metaRows: SongMetaRow[] = this.buildSongMetaRows();
    if (locals.length === 0 && metaRows.length === 0) {
      return 0;
    }
    const members: PlaylistMemberRow[] = [];
    this.playlistMembers.forEach((row: PlaylistMemberRow) => {
      if (row.playlistId !== FAVORITE_PLAYLIST_ID) {
        members.push(row);
      }
    });
    const listsOk: boolean = await cloudSyncService.forceUploadPlaylists(context, locals);
    if (!listsOk) {
      return -1;
    }
    const membersOk: boolean = await cloudSyncService.forceUploadPlaylistMembers(context, members);
    if (!membersOk) {
      return -1;
    }
    const metaOk: boolean = await cloudSyncService.forceUploadSongMeta(context, metaRows);
    if (!metaOk) {
      return -1;
    }
    await cloudSyncService.syncNow(context, relationalStore.SyncMode.SYNC_MODE_TIME_FIRST,
      ['playlists', 'playlistmembers', 'songmeta']);
    if (cloudSyncService.phase !== CloudSyncPhase.SUCCESS ||
      cloudSyncService.lastSyncAt < startedAt) {
      return -1;
    }
    await this.reloadPlaylistsFromCloud();
    return locals.length + metaRows.length;
  }

  private async pushAllPlaylistMemberships(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined || !this.cloudAccountLoggedIn()) {
      return;
    }
    const rows: PlaylistMemberRow[] = [];
    this.playlistMembers.forEach((row: PlaylistMemberRow) => {
      rows.push(row);
    });
    await cloudSyncService.uploadPlaylistMembersNow(context, rows);
  }

  private async mergePlaylistMemberships(cloudRows: PlaylistMemberRow[]): Promise<void> {
    const cloudById: Map<string, PlaylistMemberRow> = new Map<string, PlaylistMemberRow>();
    for (const row of cloudRows) {
      cloudById.set(row.id, row);
      const local: PlaylistMemberRow | undefined = this.playlistMembers.get(row.id);
      if (local === undefined || row.updatedAt > local.updatedAt) {
        this.playlistMembers.set(row.id, row);
        this.cache.upsertPlaylistMemberships([row]);
      }
    }
    const toPush: PlaylistMemberRow[] = [];
    this.playlistMembers.forEach((row: PlaylistMemberRow) => {
      const cloud: PlaylistMemberRow | undefined = cloudById.get(row.id);
      if (cloud === undefined || row.updatedAt > cloud.updatedAt) {
        toPush.push(row);
      }
    });
    this.rebuildPlaylistSongIds();
    const context: common.UIAbilityContext | undefined = this.context;
    if (toPush.length > 0 && context !== undefined && this.cloudAccountLoggedIn()) {
      cloudSyncService.queuePlaylistMemberUpload(context, toPush);
    }
  }

  private rebuildPlaylistSongIds(): void {
    const idBySongKey: Map<string, string> = new Map<string, string>();
    for (const song of this.songs) {
      const songKey: string = SongKey.of(song);
      if (songKey.length > 0 && !idBySongKey.has(songKey)) {
        idBySongKey.set(songKey, song.id);
      }
    }
    let changed: boolean = false;
    for (const playlist of this.playlists) {
      const memberRows: PlaylistMemberRow[] = [];
      this.playlistMembers.forEach((row: PlaylistMemberRow) => {
        if (row.playlistId === playlist.id) {
          memberRows.push(row);
        }
      });
      const next: string[] = [];
      const seen: Set<string> = new Set<string>();
      // 保留本机现有顺序，只应用移除墓碑。
      for (const songId of playlist.songIds) {
        const song: Song | undefined = this.songById(songId);
        if (song === undefined) {
          if (!seen.has(songId)) {
            next.push(songId);
            seen.add(songId);
          }
          continue;
        }
        const songKey: string = SongKey.of(song);
        let state: PlaylistMemberRow | undefined = undefined;
        for (const row of memberRows) {
          if (row.songKey === songKey) {
            state = row;
            break;
          }
        }
        if (state !== undefined && state.member === 0) {
          continue;
        }
        if (!seen.has(songId)) {
          next.push(songId);
          seen.add(songId);
        }
      }
      // 新同步到的成员按加入时间追加到末尾。
      const additions: PlaylistMemberRow[] = [];
      for (const row of memberRows) {
        if (row.member !== 1) {
          continue;
        }
        const resolved: string | undefined = idBySongKey.get(row.songKey);
        if (resolved !== undefined && !seen.has(resolved)) {
          additions.push(row);
        }
      }
      additions.sort((a: PlaylistMemberRow, b: PlaylistMemberRow) => a.updatedAt - b.updatedAt);
      for (const row of additions) {
        const resolved: string | undefined = idBySongKey.get(row.songKey);
        if (resolved !== undefined && !seen.has(resolved)) {
          next.push(resolved);
          seen.add(resolved);
        }
      }
      if (next.length !== playlist.songIds.length) {
        changed = true;
      } else {
        for (let i = 0; i < next.length; i++) {
          if (next[i] !== playlist.songIds[i]) {
            changed = true;
            break;
          }
        }
      }
      playlist.songIds = next;
    }
    if (changed) {
      this.playlists = this.playlists.slice();
      this.bumpPlaylistVersion();
      this.cache.savePlaylists(this.playlists);
    }
  }

  createPlaylist(name: string): Playlist | undefined {
    const trimmed: string = name.trim();
    if (trimmed.length === 0) {
      return undefined;
    }
    for (let i = 0; i < this.playlists.length; i++) {
      if (this.playlists[i].name === trimmed || I18n.displayPlaylistName(this.playlists[i]) === trimmed) {
        return undefined;
      }
    }
    const playlist: Playlist = new Playlist();
    playlist.id = CacheService.newUuid();
    const now: number = Date.now();
    playlist.createdAt = now;
    playlist.updatedAt = now;
    playlist.name = trimmed;
    this.playlists = this.playlists.concat([playlist]);
    this.bumpPlaylistVersion();
    this.cache.savePlaylists(this.playlists);
    this.pushPlaylistToCloud(playlist).catch(() => {
    });
    return playlist;
  }

  /** 重命名自建歌单；空名、重名、歌单不存在或固定收藏歌单时返回 false。 */
  renamePlaylist(id: string, name: string): boolean {
    if (id === FAVORITE_PLAYLIST_ID) {
      return false;
    }
    const trimmed: string = name.trim();
    if (trimmed.length === 0) {
      return false;
    }
    let target: Playlist | undefined = undefined;
    for (let i = 0; i < this.playlists.length; i++) {
      const item: Playlist = this.playlists[i];
      if (item.id === id) {
        target = item;
      }
      else if (item.name === trimmed || I18n.displayPlaylistName(item) === trimmed) {
        return false;
      }
    }
    if (target === undefined) {
      return false;
    }
    if (target.name === trimmed) {
      return true;
    }
    target.name = trimmed;
    target.updatedAt = Date.now();
    this.playlists = this.playlists.slice();
    this.bumpPlaylistVersion();
    this.cache.savePlaylists(this.playlists);
    this.pushPlaylistToCloud(target).catch(() => {
    });
    return true;
  }

  deletePlaylist(id: string): void {
    // 「我的收藏」是固定歌单，不可删除
    if (id === FAVORITE_PLAYLIST_ID) {
      return;
    }
    const next: Playlist[] = [];
    for (let i = 0; i < this.playlists.length; i++) {
      if (this.playlists[i].id !== id) {
        next.push(this.playlists[i]);
      }
    }
    if (next.length !== this.playlists.length) {
      this.playlists = next;
      this.bumpPlaylistVersion();
      this.cache.savePlaylists(this.playlists);
      this.cache.deletePlaylistMemberships(id);
      if (this.cloudAccountLoggedIn()) {
        this.removePlaylistFromCloud(id).catch(() => {
        });
      } else {
        // 同步关闭或未登录：先记录待删除，避免重新开启同步时被云端拉回。
        const context: common.UIAbilityContext | undefined = this.context;
        if (context !== undefined) {
          cloudSyncService.queuePlaylistDelete(context, id);
        }
      }
    }
  }

  getPlaylist(id: string): Playlist | undefined {
    this.ensurePlaylistCaches();
    return this.cacheState.playlistIndex.get(id);
  }

  private cloudAccountLoggedIn(): boolean {
    if (!this.cacheState.accountCacheValid) {
      this.cacheState.cachedAccountLoggedIn = AccountService.load().isLoggedIn() && cloudSyncService.isEnabled();
      this.cacheState.accountCacheValid = true;
    }
    return this.cacheState.cachedAccountLoggedIn;
  }

  refreshCloudSourceFilterAvailable(): void {
    this.cacheState.accountCacheValid = false;
    this.cloudSourceFilterAvailable = this.cloudAccountLoggedIn();
  }

  /** 封面右下角云端角标状态；未开启音频同步或未登录时隐藏。 */
  cloudSyncBadgeState(song: Song): number {
    // 读取版本号，确保集合变化时使用该方法的列表会刷新。
    if (this.cloudSyncStatusVersion < 0) {
      return CloudSyncBadgeState.HIDDEN;
    }
    if (!this.cloudAccountLoggedIn()) {
      return CloudSyncBadgeState.HIDDEN;
    }
    if (this.cloudDownloadingIds.has(song.id)) {
      return CloudSyncBadgeState.DOWNLOADING;
    }
    const key: string = this.songKeyOf(song);
    if (key.length > 0 && this.cloudUploadingKeys.has(key)) {
      return CloudSyncBadgeState.UPLOADING;
    }
    if (!this.cloudFileStatusReady) {
      return CloudSyncBadgeState.LOADING;
    }
    if (key.length === 0) {
      return CloudSyncBadgeState.NOT_UPLOADED;
    }
    // 纯云端歌曲使用已上传角标；本地已有文件且云端也有记录时使用“云端与本地均有”角标。
    if (song.cloudOnly) {
      return CloudSyncBadgeState.UPLOADED;
    }
    if (this.cloudFileKeys.has(key)) {
      return CloudSyncBadgeState.CLOUD_AND_LOCAL;
    }
    return CloudSyncBadgeState.NOT_UPLOADED;
  }

  /** 歌单封面右下角云同步状态；未登录与收藏歌单隐藏。 */
  playlistCloudState(playlist: Playlist): number {
    if (this.cloudSyncStatusVersion < 0) {
      return CloudSyncBadgeState.HIDDEN;
    }
    if (playlist.id === FAVORITE_PLAYLIST_ID || !this.cloudAccountLoggedIn()) {
      return CloudSyncBadgeState.HIDDEN;
    }
    if (this.pendingPlaylistKeys.has(playlist.id)) {
      return CloudSyncBadgeState.UPLOADING;
    }
    if (cloudSyncService.phase === CloudSyncPhase.SYNCING) {
      return CloudSyncBadgeState.LOADING;
    }
    if (!this.cloudPlaylistStatusReady) {
      return CloudSyncBadgeState.LOADING;
    }
    if (this.cloudPlaylistKeys.has(playlist.id)) {
      return CloudSyncBadgeState.UPLOADED;
    }
    return CloudSyncBadgeState.NOT_UPLOADED;
  }

  /** 指定歌曲是否正在下载；读取版本号以响应集合变化。 */
  isCloudSongDownloading(songId: string): boolean {
    if (this.cloudSyncStatusVersion < 0) {
      return false;
    }
    return this.cloudDownloadingIds.has(songId);
  }

  private bumpCloudSyncStatus(): void {
    this.cloudSyncStatusVersion++;
    this.bumpLibraryVersion();
  }

  private async refreshCloudFileStatusFromDb(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined) {
      return;
    }
    const ready: boolean = await cloudSyncService.init(context);
    if (!ready) {
      return;
    }
    const rows: SongFileRow[] = await cloudSyncService.querySongFiles();
    this.refreshCloudFileKeys(rows);
  }

  /** 刷新云端音频数量与占用；供设置页进入和手动同步后调用。 */
  async refreshCloudAudioUsage(): Promise<void> {
    await this.refreshCloudFileStatusFromDb();
  }

  /** 主动拉取 songfiles；不依赖 autoSync 通知，避免其他设备手动上传后本机不刷新。 */
  async pullCloudAudioFromCloud(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined || !this.cloudAccountLoggedIn() ||
      this.cloudAudioBusy || this.pullingCloudAudio) {
      return;
    }
    this.pullingCloudAudio = true;
    try {
      const ok: boolean = await cloudSyncService.syncSongFilesNow(context,
        relationalStore.SyncMode.SYNC_MODE_CLOUD_FIRST);
      if (!ok) {
        return;
      }
      await this.reconcileCloudAudioEntriesFromCloud();
      await this.reloadCloudLibrary();
      await this.refreshCloudAudioUsage();
    } finally {
      this.pullingCloudAudio = false;
    }
  }

  private refreshCloudFileKeys(rows: SongFileRow[]): void {
    const next: Set<string> = new Set<string>();
    let count: number = 0;
    let bytes: number = 0;
    for (const row of rows) {
      if (row.songKey.length > 0) {
        next.add(row.songKey);
        count++;
        bytes += Math.max(0, row.sizeBytes);
      }
    }
    this.cloudFileKeys = next;
    this.cloudAudioCount = count;
    this.cloudAudioBytes = bytes;
    const uploaded: string[] = [];
    this.cloudUploadingKeys.forEach((key: string) => {
      if (next.has(key)) {
        uploaded.push(key);
      }
    });
    for (const key of uploaded) {
      this.cloudUploadingKeys.delete(key);
    }
    this.cloudFileStatusReady = true;
    this.bumpCloudSyncStatus();
  }

  private markCloudUploading(rows: SongFileRow[]): void {
    let changed: boolean = false;
    for (const row of rows) {
      if (row.songKey.length > 0 && !this.cloudFileKeys.has(row.songKey) &&
        !this.cloudUploadingKeys.has(row.songKey)) {
        this.cloudUploadingKeys.add(row.songKey);
        changed = true;
      }
    }
    if (changed) {
      this.bumpCloudSyncStatus();
    }
  }

  private clearCloudStatusForKeys(keys: string[]): void {
    let changed: boolean = false;
    for (const key of keys) {
      if (this.cloudFileKeys.delete(key)) {
        changed = true;
      }
      if (this.cloudUploadingKeys.delete(key)) {
        changed = true;
      }
    }
    if (changed) {
      this.bumpCloudSyncStatus();
    }
  }

  private clearCloudUploadingForSongs(songs: Song[]): void {
    let changed: boolean = false;
    for (const song of songs) {
      const key: string = SongKey.of(song);
      if (key.length > 0 && this.cloudUploadingKeys.delete(key)) {
        changed = true;
      }
    }
    if (changed) {
      this.bumpCloudSyncStatus();
    }
  }

  private async pushPlaylistToCloud(playlist: Playlist): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined || playlist.id.length === 0 ||
      playlist.id === FAVORITE_PLAYLIST_ID || !this.cloudAccountLoggedIn()) {
      return;
    }
    this.pendingPlaylistKeys.add(playlist.id);
    this.bumpCloudSyncStatus();
    try {
      const ok: boolean = await cloudSyncService.upsertPlaylists(context, [playlist]);
      if (ok) {
        this.cloudPlaylistKeys.add(playlist.id);
      }
    } finally {
      this.pendingPlaylistKeys.delete(playlist.id);
      this.bumpCloudSyncStatus();
    }
  }

  private async removePlaylistFromCloud(id: string): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined || id === FAVORITE_PLAYLIST_ID || !this.cloudAccountLoggedIn()) {
      return;
    }
    const removed: boolean = await cloudSyncService.deletePlaylistRow(context, id);
    await cloudSyncService.deletePlaylistMembers(context, id);
    if (removed) {
      this.cloudPlaylistKeys.delete(id);
      this.pendingPlaylistKeys.delete(id);
      this.bumpCloudSyncStatus();
    }
  }

  private pushSongCovers(force: boolean = false): void {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined || !this.cloudAccountLoggedIn() || this.cache.didSongsLoadFail()) {
      return;
    }
    this.pushSongCoversAsync(context, force).catch(() => {
    });
  }

  private async pushSongCoversAsync(context: common.UIAbilityContext, force: boolean): Promise<void> {
    const existingRows: CoverFileRow[] = await cloudSyncService.queryCoverFiles();
    const existingByKey: Map<string, CoverFileRow> = new Map<string, CoverFileRow>();
    for (const row of existingRows) {
      existingByKey.set(row.songKey, row);
    }
    const uploads: Map<string, CoverFileRow> = new Map<string, CoverFileRow>();
    for (const song of this.songs) {
      if (song.cloudOnly || song.coverPath.length === 0) {
        continue;
      }
      const source: CoverSource = this.cache.getCoverSource(song.id);
      if (source.type === 'cloud') {
        continue;
      }
      const file: CloudCoverFile | undefined = await this.cache.prepareCloudCoverFile(context, song);
      if (file === undefined) {
        continue;
      }
      const existing: CoverFileRow | undefined = existingByKey.get(file.songKey);
      if (!force && existing !== undefined && existing.cloudPath === file.cloudPath &&
        existing.sizeBytes === file.sizeBytes) {
        continue;
      }
      const row: CoverFileRow = new CoverFileRow();
      row.songKey = file.songKey;
      row.cloudPath = file.cloudPath;
      row.sizeBytes = file.sizeBytes;
      row.updatedAt = file.updatedAt;
      uploads.set(file.songKey, row);
    }
    const rows: CoverFileRow[] = [];
    uploads.forEach((row: CoverFileRow) => {
      rows.push(row);
    });
    cloudSyncService.queueCoverFileUpload(context, rows);
  }

  onAccountLoggedIn(): void {
    this.refreshCloudSourceFilterAvailable();
    this.cloudFileStatusReady = false;
    this.cloudPlaylistStatusReady = false;
    this.cloudPlaylistKeys.clear();
    this.pendingPlaylistKeys.clear();
    this.bumpCloudSyncStatus();
    this.pushSongMeta(true);
    this.pushSongCovers(true);
    const context: common.UIAbilityContext | undefined = this.context;
    if (context !== undefined) {
      this.prepareLocalPlaylistsForSync().then(() => {
        return cloudSyncService.syncNow(context);
      }).then(() => {
        this.refreshCloudFileStatusFromDb().catch(() => {
        });
      }).catch(() => {
        this.refreshCloudFileStatusFromDb().catch(() => {
        });
      });
    }
  }

  /** 组装本机全部歌曲元数据并交给云同步服务防抖上传。 */
  private pushSongMeta(fullUpload: boolean = false): void {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined || !this.cloudAccountLoggedIn() || this.cache.didSongsLoadFail()) {
      return;
    }
    const token: number = ++this.songMetaPushToken;
    if (fullUpload) {
      if (this.songMetaPushTimer >= 0) {
        clearTimeout(this.songMetaPushTimer);
        this.songMetaPushTimer = -1;
      }
      this.pushSongMetaAsync(context, token, true).catch(() => {
      });
      return;
    }
    if (this.songMetaPushTimer >= 0) {
      return;
    }
    this.songMetaPushTimer = setTimeout(() => {
      this.songMetaPushTimer = -1;
      const flushToken: number = ++this.songMetaPushToken;
      this.pushSongMetaAsync(context, flushToken, false).catch(() => {
      });
    }, SONG_META_PUSH_DEBOUNCE_MS);
  }

  private buildSongMetaRows(): SongMetaRow[] {
    const rows: SongMetaRow[] = [];
    for (let i = 0; i < this.songs.length; i++) {
      const song: Song = this.songs[i];
      const songKey: string = this.songKeyOf(song);
      if (songKey.length === 0) {
        continue;
      }
      const stat: PlayStat | undefined = this.playStatsController.statForKey(songKey);
      const row: SongMetaRow = new SongMetaRow();
      row.songKey = songKey;
      row.title = song.title;
      row.artist = song.artist;
      row.album = song.album;
      row.durationSec = Math.round(song.durationMs / 1000);
      row.sizeBytes = Math.max(0, Math.round(song.size));
      row.playCount = stat !== undefined ? stat.count : 0;
      row.contentHash = song.contentHash;
      row.folder = song.folder;
      row.updatedAt = Math.max(song.addedAt, song.modifiedAt,
        stat !== undefined ? stat.lastPlayedAt : 0);
      rows.push(row);
    }
    return rows;
  }

  private async pushSongMetaAsync(context: common.UIAbilityContext, token: number,
    fullUpload: boolean): Promise<void> {
    const cloudMetas: SongMetaRow[] = await cloudSyncService.querySongMeta();
    if (token !== this.songMetaPushToken) {
      return;
    }
    this.mergeCloudPlayCounts(cloudMetas);
    const rows: SongMetaRow[] = this.buildSongMetaRows();
    if (token !== this.songMetaPushToken) {
      return;
    }
    cloudSyncService.queueSongMetaUpload(context, rows, fullUpload);
  }

  setAudioWifiOnlyEnabled(enabled: boolean): void {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined) {
      return;
    }
    this.audioWifiOnlyEnabled = enabled;
    cloudSyncService.setAudioWifiOnlyEnabled(context, enabled);
  }

  setAutoUploadImportedEnabled(enabled: boolean): void {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined) {
      return;
    }
    this.autoUploadImportedEnabled = enabled;
    cloudSyncService.setAutoUploadImportedEnabled(context, enabled);
  }

  /** 导入新增歌曲后按偏好自动上传；失败不阻塞导入流程。 */
  private autoUploadImportedSongs(songs: Song[]): void {
    if (!this.autoUploadImportedEnabled || songs.length === 0 || !this.cloudAccountLoggedIn()) {
      return;
    }
    const ids: string[] = [];
    for (const song of songs) {
      ids.push(song.id);
    }
    this.uploadSongsToCloud(ids).catch(() => {
    });
  }

  private async canTransferCloudAudio(notifyWifiBlocked: boolean): Promise<boolean> {
    if (!this.audioWifiOnlyEnabled) {
      return true;
    }
    const wifi: boolean = await NetworkState.isWifi();
    if (wifi) {
      return true;
    }
    if (notifyWifiBlocked) {
      this.showToast(I18n.t('cloud_audio_wifi_required'), TOAST_DEFAULT_MS);
    }
    return false;
  }

  /** 下载选中的云端歌曲；已有本地副本的歌曲自动跳过。 */
  async downloadCloudAudioForSongs(songIds: string[]): Promise<CloudAudioActionResult> {
    if (this.cloudAudioBusy) {
      return CloudAudioActionResult.BUSY;
    }
    if (songIds.length === 0) {
      return CloudAudioActionResult.NOTHING_TO_TRANSFER;
    }
    if (!this.cloudAccountLoggedIn()) {
      return CloudAudioActionResult.NOT_LOGGED_IN;
    }
    if (!(await this.canTransferCloudAudio(false))) {
      return CloudAudioActionResult.WIFI_REQUIRED;
    }
    this.cloudAudioDownloadingIds = songIds.slice();
    try {
      let attempted: boolean = false;
      let downloaded: boolean = false;
      for (const id of songIds) {
        try {
          const song: Song | undefined = this.songById(id);
          if (song === undefined || !song.cloudOnly) {
            continue;
          }
          attempted = true;
          if (await this.ensureCloudSongDownloaded(id, false)) {
            downloaded = true;
          }
        } finally {
          this.removeCloudAudioDownloadingId(id);
        }
      }
      if (downloaded) {
        return CloudAudioActionResult.SUCCESS;
      }
      return attempted ? CloudAudioActionResult.FAILED : CloudAudioActionResult.NOTHING_TO_TRANSFER;
    } finally {
      this.cloudAudioDownloadingIds = [];
    }
  }

  private removeCloudAudioDownloadingId(songId: string): void {
    if (this.cloudAudioDownloadingIds.length === 0) {
      return;
    }
    this.cloudAudioDownloadingIds =
      this.cloudAudioDownloadingIds.filter((id: string) => id !== songId);
  }

  /** 只上传用户选中的歌曲，songfiles 行即上传清单。 */
  async uploadSongsToCloud(songIds: string[]): Promise<CloudAudioActionResult> {
    const context: common.UIAbilityContext | undefined = this.context;
    if (this.cloudAudioBusy) {
      return CloudAudioActionResult.BUSY;
    }
    if (context === undefined) {
      return CloudAudioActionResult.FAILED;
    }
    if (songIds.length === 0) {
      return CloudAudioActionResult.NOTHING_TO_TRANSFER;
    }
    if (!this.cloudAccountLoggedIn()) {
      return CloudAudioActionResult.NOT_LOGGED_IN;
    }
    if (!(await this.canTransferCloudAudio(false))) {
      return CloudAudioActionResult.WIFI_REQUIRED;
    }
    const selected: Song[] = [];
    for (const id of songIds) {
      const song: Song | undefined = this.songById(id);
      if (song === undefined || song.cloudOnly) {
        continue;
      }
      if (song.filePath.length === 0 || song.filePath.startsWith('cloud://') ||
        !this.cache.hasFile(song.filePath)) {
        continue;
      }
      selected.push(song);
    }
    if (selected.length === 0) {
      return CloudAudioActionResult.NOTHING_TO_TRANSFER;
    }
    this.cloudAudioBusy = true;
    this.cloudAudioUploadingSongId = selected[0].id;
    try {
      // 先补齐云端 songmeta，避免只上传 songfiles 后在其它设备变成无标题的孤儿音频。
      const metaRows: SongMetaRow[] = this.buildSongMetaRows();
      const metaReady: boolean = await cloudSyncService.uploadSongMetaNow(context, metaRows, true);
      if (!metaReady) {
        Logger.warn('CloudAudio', 'songmeta upload before audio failed');
        return CloudAudioActionResult.FAILED;
      }
      const token: number = ++this.songFilePushToken;
      const rows: SongFileRow[] | undefined =
        await this.buildSongFileRows(context, token, selected);
      if (rows === undefined) {
        return CloudAudioActionResult.BUSY;
      }
      if (rows.length === 0) {
        return CloudAudioActionResult.NOTHING_TO_TRANSFER;
      }
      const changed: boolean = await cloudSyncService.uploadSongFilesNow(context, rows);
      await cloudSyncService.syncNow(context);
      cloudFileSyncService.start().catch(() => {
      });
      if (!changed) {
        return CloudAudioActionResult.FAILED;
      }
      await this.refreshCloudFileStatusFromDb();
      return CloudAudioActionResult.SUCCESS;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudAudio', `upload songs failed: ${err.code} ${err.message}`);
      return CloudAudioActionResult.FAILED;
    } finally {
      this.cloudAudioBusy = false;
      this.cloudAudioUploadingSongId = '';
      this.clearCloudUploadingForSongs(selected);
    }
  }

  /** 多选清理云端音频；本地有文件的歌曲保留，只清除云端标记。 */
  async removeCloudAudioForSongs(songIds: string[]): Promise<boolean> {
    if (songIds.length === 0) {
      return false;
    }
    const keys: string[] = [];
    for (const id of songIds) {
      const song: Song | undefined = this.songById(id);
      if (song !== undefined) {
        const key: string = SongKey.of(song);
        if (key.length > 0) {
          keys.push(key);
        }
      } else if (id.length > 0) {
        // 管理面板中的孤儿云端行用 songKey 作为选择 ID。
        keys.push(id);
      }
    }
    return await this.removeCloudAudioByKeys(keys);
  }

  async getCloudAudioUsage(): Promise<CloudAudioUsage> {
    const rows: SongFileRow[] = await cloudSyncService.querySongFiles();
    const usage: CloudAudioUsage = new CloudAudioUsage();
    for (const row of rows) {
      usage.count++;
      usage.bytes += Math.max(0, row.sizeBytes);
    }
    return usage;
  }

  async getCloudAudioEntries(): Promise<CloudAudioEntry[]> {
    const rows: SongFileRow[] = await cloudSyncService.querySongFiles();
    const rowByKey: Map<string, SongFileRow> = new Map<string, SongFileRow>();
    for (const row of rows) {
      if (row.songKey.length > 0) {
        rowByKey.set(row.songKey, row);
      }
    }
    const entries: CloudAudioEntry[] = [];
    const seenKeys: Set<string> = new Set<string>();
    for (const song of this.songs) {
      const key: string = SongKey.of(song);
      if (key.length === 0) {
        continue;
      }
      seenKeys.add(key);
      const row: SongFileRow | undefined = rowByKey.get(key);
      const entry: CloudAudioEntry = new CloudAudioEntry();
      entry.songId = song.id;
      entry.songKey = key;
      entry.title = song.title;
      entry.artist = song.artist;
      entry.coverPath = song.coverPath;
      entry.uploaded = row !== undefined;
      entry.cloudOnly = song.cloudOnly;
      entry.sizeBytes = row !== undefined ? row.sizeBytes : song.size;
      entry.canUpload = !song.cloudOnly && song.filePath.length > 0 &&
        !song.filePath.startsWith('cloud://') && this.cache.hasFile(song.filePath);
      entries.push(entry);
    }
    const metas: SongMetaRow[] = await cloudSyncService.querySongMeta();
    const metaByKey: Map<string, SongMetaRow> = new Map<string, SongMetaRow>();
    for (const meta of metas) {
      if (meta.songKey.length > 0) {
        metaByKey.set(meta.songKey, meta);
      }
    }
    for (const row of rows) {
      if (row.songKey.length === 0 || seenKeys.has(row.songKey)) {
        continue;
      }
      const meta: SongMetaRow | undefined = metaByKey.get(row.songKey);
      const entry: CloudAudioEntry = new CloudAudioEntry();
      // 孤儿云端行（本机已无歌曲条目）直接用 songKey 作为选择 ID。
      entry.songId = row.songKey;
      entry.songKey = row.songKey;
      entry.title = meta !== undefined && meta.title.length > 0 ? meta.title : row.fileName;
      entry.artist = meta !== undefined ? meta.artist : '';
      entry.coverPath = '';
      entry.uploaded = true;
      entry.cloudOnly = true;
      entry.sizeBytes = row.sizeBytes;
      entry.canUpload = false;
      entries.push(entry);
    }
    return entries;
  }

  private async removeCloudAudioByKeys(keys: string[]): Promise<boolean> {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined || keys.length === 0 || this.cloudAudioBusy) {
      return false;
    }
    this.cloudAudioBusy = true;
    try {
      const rows: SongFileRow[] = await cloudSyncService.querySongFiles();
      const wanted: Set<string> = new Set<string>();
      for (const row of rows) {
        if (keys.indexOf(row.songKey) >= 0) {
          wanted.add(row.songKey);
          this.cache.removeCloudFile(context, row.cloudPath);
        }
      }
      if (wanted.size === 0) {
        return false;
      }
      const removeKeys: string[] = [];
      wanted.forEach((key: string) => {
        removeKeys.push(key);
      });
      await cloudSyncService.deleteSongFiles(context, removeKeys);
      await cloudSyncService.syncNow(context);
      cloudFileSyncService.start().catch(() => {
      });
      await this.applyCloudAudioRemoval(removeKeys);
      await this.refreshCloudFileStatusFromDb();
      return true;
    } finally {
      this.cloudAudioBusy = false;
    }
  }

  private async applyCloudAudioRemoval(keys: string[]): Promise<void> {
    const keySet: Set<string> = new Set<string>();
    for (const key of keys) {
      keySet.add(key);
    }
    const removeIds: string[] = [];
    let changed: boolean = false;
    for (const song of this.songs) {
      const key: string = SongKey.of(song);
      if (!keySet.has(key)) {
        continue;
      }
      if (song.cloudOnly) {
        removeIds.push(song.id);
      } else if (song.cloudPath.length > 0) {
        song.cloudPath = '';
        changed = true;
      }
    }
    if (removeIds.length > 0) {
      await this.removeCloudOnlyEntries(removeIds);
    }
    if (changed) {
      this.cache.saveSongs(this.songs);
      this.rebuildSongIndex();
      this.bumpLibraryVersion();
    }
  }

  /** 移除没有本地文件的云端条目；不删除 songmeta 和云端歌单引用。 */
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
      this.lyricsToken++;
      this.lyricsLoading = false;
      this.lyricsFailed = false;
      this.lyricsNoTimeline = false;
      this.setLyricsLines([]);
      this.currentLyricIndex = -1;
    }
    this.songs = remaining;
    this.bumpLibraryVersion();
    this.rebuildSongIndex();
    if (removingCurrent) {
      if (remaining.length > 0) {
        const nextIndex: number = Math.max(0, Math.min(oldIndex, remaining.length - 1));
        this.currentIndex = nextIndex;
        this.durationMs = remaining[nextIndex].durationMs;
        this.loadLyricsFromCache(remaining[nextIndex]);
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

  private async buildSongFileRows(context: common.UIAbilityContext, token: number,
    songs: Song[]): Promise<SongFileRow[] | undefined> {
    const rows: SongFileRow[] = [];
    for (const song of songs) {
      if (token !== this.songFilePushToken) {
        return undefined;
      }
      const songKey: string = SongKey.of(song);
      if (songKey.length === 0 || song.cloudOnly) {
        continue;
      }
      this.cloudAudioUploadingSongId = song.id;
      const file: CloudAudioFile | undefined = await this.cache.prepareCloudAudioFile(context, song);
      if (file === undefined) {
        continue;
      }
      const row: SongFileRow = new SongFileRow();
      row.songKey = songKey;
      row.fileName = file.fileName;
      row.sizeBytes = file.sizeBytes;
      row.updatedAt = file.updatedAt;
      row.cloudPath = `audio/${file.fileName}`;
      rows.push(row);
    }
    this.markCloudUploading(rows);
    return rows;
  }

  private cloudCoverForSong(song: Song): CoverFileRow | undefined {
    return this.cloudCoverRows.get(SongKey.of(song));
  }

  /** 初始化云端封面恢复队列；恢复是低频 IO，不能阻塞列表滚动与标签切换。 */
  private initCloudCoverQueue(): void {
    if (this.cloudCoverQueue !== undefined) {
      return;
    }
    this.cloudCoverQueue = new CloudCoverRestoreQueue(
      (item: CloudCoverRestoreItem) => this.restoreCloudCoverItem(item),
      (item: CloudCoverRestoreItem, path: string) => this.applyRestoredCloudCover(item, path),
      () => this.bumpCoverVersion(),
      () => this.onCloudCoverQueueDrained(),
      (item: CloudCoverRestoreItem) => this.onCloudCoverRestoreFailed(item)
    );
  }

  private async restoreCloudCoverItem(item: CloudCoverRestoreItem): Promise<string> {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined || !this.cloudAccountLoggedIn()) {
      return '';
    }
    const song: Song | undefined = this.songById(item.songId);
    if (song === undefined || !song.cloudOnly || song.coverPath.length > 0) {
      return '';
    }
    const cover: CoverFileRow | undefined = this.cloudCoverRows.get(item.songKey);
    if (cover === undefined) {
      return '';
    }
    const path: string = await this.cache.restoreCloudCoverFile(context, song.id, cover);
    if (path.length === 0) {
      this.requestCloudCoverFileSync();
    }
    return path;
  }

  private applyRestoredCloudCover(item: CloudCoverRestoreItem, path: string): void {
    const song: Song | undefined = this.songById(item.songId);
    if (song === undefined || path.length === 0) {
      return;
    }
    song.coverPath = path;
    let found: boolean = false;
    for (let i = 0; i < this.pendingSongCoverUpdates.length; i++) {
      if (this.pendingSongCoverUpdates[i].id === song.id) {
        this.pendingSongCoverUpdates[i].coverPath = path;
        found = true;
        break;
      }
    }
    if (!found) {
      const update: SongCoverPathUpdate = new SongCoverPathUpdate();
      update.id = song.id;
      update.coverPath = path;
      this.pendingSongCoverUpdates.push(update);
    }
    const current: Song | undefined = this.currentSong();
    if (current !== undefined && current.id === song.id) {
      this.audio.refreshMetadata();
    }
    this.scheduleCloudCoverPersist();
  }

  private scheduleCloudCoverPersist(): void {
    if (this.cloudCoverPersistTimer >= 0) {
      return;
    }
    this.cloudCoverPersistTimer = setTimeout(() => {
      this.cloudCoverPersistTimer = -1;
      this.flushCloudCoverBatch();
    }, CLOUD_COVER_PERSIST_DEBOUNCE_MS);
  }

  /** 合并写回封面路径并通知可见行；不触发全量歌曲表重写。 */
  private flushCloudCoverBatch(): void {
    if (this.pendingSongCoverUpdates.length === 0) {
      return;
    }
    const updates: SongCoverPathUpdate[] = this.pendingSongCoverUpdates;
    this.pendingSongCoverUpdates = [];
    if (!this.cache.updateSongCoverPaths(updates)) {
      this.scheduleSaveSongs();
    }
    this.bumpCoverVersion();
  }

  private onCloudCoverQueueDrained(): void {
    this.flushCloudCoverBatch();
    this.cache.flushCoverSources();
  }

  private onCloudCoverRestoreFailed(item: CloudCoverRestoreItem): void {
    const song: Song | undefined = this.songById(item.songId);
    if (song === undefined || !song.cloudOnly || song.coverPath.length > 0) {
      return;
    }
    this.fetchMissingCovers([song]).catch(() => {
    });
  }

  /** 把 cloudOnly 且缺封面的歌曲加入队列；已恢复或没有云端封面的跳过。 */
  private enqueueCloudCovers(songs: Song[]): void {
    const queue: CloudCoverRestoreQueue | undefined = this.cloudCoverQueue;
    if (queue === undefined) {
      return;
    }
    const items: CloudCoverRestoreItem[] = [];
    for (let i = 0; i < songs.length; i++) {
      const song: Song = songs[i];
      if (!song.cloudOnly || song.coverPath.length > 0) {
        continue;
      }
      const key: string = SongKey.of(song);
      const cover: CoverFileRow | undefined = this.cloudCoverRows.get(key);
      if (cover === undefined || cover.cloudPath.length === 0) {
        continue;
      }
      const item: CloudCoverRestoreItem = new CloudCoverRestoreItem();
      item.songId = song.id;
      item.songKey = key;
      item.cloudPath = cover.cloudPath;
      items.push(item);
    }
    if (items.length > 0) {
      queue.enqueue(items);
    }
  }

  /** 列表滚动/分类标签切换时调用；暂停后台封面恢复与版本刷新。 */
  setCoverRestorePaused(paused: boolean): void {
    this.coverWorkPaused = paused;
    const queue: CloudCoverRestoreQueue | undefined = this.cloudCoverQueue;
    if (queue !== undefined) {
      queue.setPaused(paused);
    }
    if (!paused && this.coverVersionDeferred) {
      this.coverVersionDeferred = false;
      this.bumpCoverVersionNow();
    }
  }

  private requestCloudCoverFileSync(): void {
    if (this.cloudCoverFileSyncPending) {
      return;
    }
    this.cloudCoverFileSyncPending = true;
    cloudFileSyncService.start().then(() => {
      this.cloudCoverFileSyncPending = false;
    }).catch(() => {
      this.cloudCoverFileSyncPending = false;
    });
  }

  private bumpCoverVersion(): void {
    if (this.coverWorkPaused) {
      this.coverVersionDeferred = true;
      return;
    }
    if (this.coverVersionBumpTimer >= 0) {
      return;
    }
    this.coverVersionBumpTimer = setTimeout(() => {
      this.coverVersionBumpTimer = -1;
      this.bumpCoverVersionNow();
    }, COVER_VERSION_BUMP_DEBOUNCE_MS);
  }

  private bumpCoverVersionNow(): void {
    if (this.coverVersionBumpTimer >= 0) {
      clearTimeout(this.coverVersionBumpTimer);
      this.coverVersionBumpTimer = -1;
    }
    this.coverVersion++;
    AppStorage.setOrCreate('coverVersion', this.coverVersion);
  }

  /** 退出登录/关闭云同步：停止恢复旧账号封面，并清掉未落盘的路径。 */
  onAccountLoggedOut(): void {
    const queue: CloudCoverRestoreQueue | undefined = this.cloudCoverQueue;
    if (queue !== undefined) {
      queue.clear();
    }
    if (this.cloudSyncReloadTimer >= 0) {
      clearTimeout(this.cloudSyncReloadTimer);
      this.cloudSyncReloadTimer = -1;
    }
    this.flushCloudCoverBatch();
    this.cache.flushCoverSources();
    this.pendingSongCoverUpdates = [];
    this.refreshCloudSourceFilterAvailable();
  }

  onCloudSyncDisabled(): void {
    this.cacheState.accountCacheValid = false;
    const queue: CloudCoverRestoreQueue | undefined = this.cloudCoverQueue;
    if (queue !== undefined) {
      queue.clear();
    }
    if (this.cloudSyncReloadTimer >= 0) {
      clearTimeout(this.cloudSyncReloadTimer);
      this.cloudSyncReloadTimer = -1;
    }
    this.flushCloudCoverBatch();
    this.cache.flushCoverSources();
    this.pendingSongCoverUpdates = [];
  }

  /** 确保仅云端歌曲已下载到本地；已下载或下载成功返回 true。 */
  async ensureCloudSongDownloaded(songId: string, notifyWifiBlocked: boolean = true): Promise<boolean> {
    const index: number = this.indexOfId(songId);
    if (index < 0) {
      return false;
    }
    const song: Song = this.songs[index];
    if (!song.cloudOnly) {
      return true;
    }
    if (!(await this.canTransferCloudAudio(notifyWifiBlocked))) {
      return false;
    }
    const existing: Promise<boolean> | undefined = this.cloudDownloadTasks.get(song.id);
    if (existing !== undefined) {
      return await existing;
    }
    const task: Promise<boolean> = this.performCloudDownload(song);
    this.cloudDownloadTasks.set(song.id, task);
    try {
      return await task;
    } finally {
      this.cloudDownloadTasks.delete(song.id);
    }
  }

  private async downloadCloudOnlySong(song: Song, requestId: number): Promise<void> {
    const success: boolean = await this.ensureCloudSongDownloaded(song.id);
    if (!success || requestId !== this.cloudPlayRequestId) {
      return;
    }
    const index: number = this.indexOfId(song.id);
    if (index >= 0) {
      this.playIndex(index);
    }
  }

  private async performCloudDownload(song: Song): Promise<boolean> {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined || song.cloudPath.length === 0) {
      this.showToast(I18n.t('cloud_song_download_failed'), TOAST_ERROR_MS);
      return false;
    }
    this.cloudDownloadingIds.add(song.id);
    this.bumpCloudSyncStatus();
    this.showToast(I18n.t('cloud_song_downloading'), TOAST_DEFAULT_MS);
    try {
      cloudFileSyncService.start().catch(() => {
      });
      const row: SongFileRow = new SongFileRow();
      row.songKey = SongKey.of(song);
      row.cloudPath = song.cloudPath;
      row.fileName = song.cloudPath.substring(song.cloudPath.lastIndexOf('/') + 1);
      row.sizeBytes = song.size;
      row.updatedAt = song.modifiedAt;
      let audioPath: string = '';
      for (let attempt = 0; attempt < 60; attempt++) {
        audioPath = await this.cache.restoreCloudAudio(context, song.id, row);
        if (audioPath.length > 0) {
          break;
        }
        if (attempt % 10 === 9) {
          cloudFileSyncService.start().catch(() => {
          });
        }
        await delay(1000);
      }
      if (audioPath.length === 0) {
        Logger.warn('CloudAudio', `download cloud song timed out: ${song.cloudPath}`);
        this.showToast(I18n.t('cloud_song_download_failed'), TOAST_ERROR_MS);
        return false;
      }
      song.filePath = audioPath;
      song.cloudOnly = false;
      this.cache.saveSongs(this.songs);
      this.rebuildSongIndex();
      this.bumpLibraryVersion();
      return true;
    } finally {
      this.cloudDownloadingIds.delete(song.id);
      this.bumpCloudSyncStatus();
    }
  }

  /** 合并首轮同步的多条通知，避免连续重载曲库与封面扫描。 */
  private scheduleCloudSyncChanged(): void {
    if (this.cloudSyncReloadTimer >= 0) {
      clearTimeout(this.cloudSyncReloadTimer);
    }
    this.cloudSyncReloadTimer = setTimeout(() => {
      this.cloudSyncReloadTimer = -1;
      this.handleCloudSyncChanged().catch(() => {
      });
    }, CLOUD_SYNC_RELOAD_DEBOUNCE_MS);
  }

  private async handleCloudSyncChanged(): Promise<void> {
    await this.reloadPlaylistsFromCloud().catch(() => {
    });
    await this.reloadBlockedStatesFromCloud().catch(() => {
    });
    await this.reconcileDeletedSongsFromCloud().catch(() => {
    });
    await this.reconcileCloudAudioEntriesFromCloud().catch(() => {
    });
    await this.reloadCloudLibrary().catch(() => {
    });
  }

  private async reconcileDeletedSongsFromCloud(): Promise<void> {
    if (this.reconcilingDeletedSongs) {
      return;
    }
    if (!this.cloudAccountLoggedIn() || !cloudSyncService.hasTables()) {
      return;
    }
    if (cloudSyncService.phase !== CloudSyncPhase.SUCCESS || cloudSyncService.lastSyncAt <= 0) {
      return;
    }
    this.reconcilingDeletedSongs = true;
    try {
      const metas: SongMetaRow[] = await cloudSyncService.querySongMeta();
      const cloudKeys: Set<string> = new Set<string>();
      for (const meta of metas) {
        if (meta.songKey.length > 0) {
          cloudKeys.add(meta.songKey);
        }
      }
      const staleIds: string[] = [];
      for (const song of this.songs) {
        if (song.cloudPath.length === 0) {
          continue;
        }
        const key: string = SongKey.of(song);
        if (key.length > 0 && !cloudKeys.has(key)) {
          staleIds.push(song.id);
        }
      }
      if (staleIds.length > 0) {
        Logger.info('CloudSync', `reconcile deleted songs: ${staleIds.length}`);
        await this.removeSongs(staleIds);
      }
    } finally {
      this.reconcilingDeletedSongs = false;
    }
  }

  /** 其他设备清理云端音频后，移除本机没有本地文件的 cloud-only 条目。 */
  private async reconcileCloudAudioEntriesFromCloud(): Promise<void> {
    if (this.cloudAudioBusy || !this.cloudAccountLoggedIn() || !cloudSyncService.hasTables()) {
      return;
    }
    if (cloudSyncService.phase !== CloudSyncPhase.SUCCESS || cloudSyncService.lastSyncAt <= 0) {
      return;
    }
    const files: SongFileRow[] = await cloudSyncService.querySongFiles();
    const cloudKeys: Set<string> = new Set<string>();
    for (const row of files) {
      if (row.songKey.length > 0) {
        cloudKeys.add(row.songKey);
      }
    }
    const removeIds: string[] = [];
    let changed: boolean = false;
    for (const song of this.songs) {
      const key: string = SongKey.of(song);
      if (key.length === 0 || cloudKeys.has(key)) {
        continue;
      }
      if (song.cloudOnly) {
        removeIds.push(song.id);
      } else if (song.cloudPath.length > 0) {
        song.cloudPath = '';
        changed = true;
      }
    }
    if (removeIds.length > 0) {
      Logger.info('CloudSync', `reconcile cloud audio entries: ${removeIds.length}`);
      await this.removeCloudOnlyEntries(removeIds);
    }
    if (changed) {
      this.cache.saveSongs(this.songs);
      this.rebuildSongIndex();
      this.bumpLibraryVersion();
    }
  }

  async reloadCloudLibrary(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined || !this.cloudAccountLoggedIn() || this.restoringCloudLibrary) {
      return;
    }
    this.restoringCloudLibrary = true;
    try {
      const metas: SongMetaRow[] = await cloudSyncService.querySongMeta();
      this.mergeCloudPlayCounts(metas);
      const files: SongFileRow[] = await cloudSyncService.querySongFiles();
      this.refreshCloudFileKeys(files);
      const coverRows: CoverFileRow[] = await cloudSyncService.queryCoverFiles();
      Logger.info('CloudSync',
        `reload cloud library metas=${metas.length} files=${files.length} covers=${coverRows.length}`);
      this.cloudCoverRows.clear();
      for (const coverRow of coverRows) {
        if (coverRow.cloudPath.length > 0) {
          this.cloudCoverRows.set(coverRow.songKey, coverRow);
        }
      }
      const metaByKey: Map<string, SongMetaRow> = new Map<string, SongMetaRow>();
      for (const meta of metas) {
        metaByKey.set(meta.songKey, meta);
      }
      const existingKeys: Set<string> = new Set<string>();
      for (const song of this.songs) {
        existingKeys.add(SongKey.of(song));
      }
      const added: Song[] = [];
      const addedWithoutCloudCover: Song[] = [];
      for (const row of files) {
        if (existingKeys.has(row.songKey)) {
          continue;
        }
        const meta: SongMetaRow | undefined = metaByKey.get(row.songKey);
        if (meta === undefined) {
          continue;
        }
        const songId: string = CacheService.newSongId();
        const cloudUpdatedAt: number = meta.updatedAt > 0 ? meta.updatedAt
          : (row.updatedAt > 0 ? row.updatedAt : Date.now());
        const song: Song = new Song();
        song.id = songId;
        song.title = meta.title;
        song.artist = meta.artist;
        song.album = meta.album;
        song.durationMs = meta.durationSec * 1000;
        song.filePath = `cloud://${row.cloudPath}`;
        song.coverPath = '';
        song.addedAt = cloudUpdatedAt;
        song.folder = meta.folder.length > 0 ? meta.folder : ROOT_FOLDER_NAME;
        song.size = row.sizeBytes;
        song.modifiedAt = cloudUpdatedAt;
        song.contentHash = row.songKey.startsWith('v1:') ? row.songKey : meta.contentHash;
        song.cloudOnly = true;
        song.cloudPath = row.cloudPath;
        if (!this.cloudCoverRows.has(row.songKey)) {
          addedWithoutCloudCover.push(song);
        }
        existingKeys.add(row.songKey);
        added.push(song);
      }
      if (added.length === 0) {
        this.enqueueCloudCovers(this.songs);
        return;
      }
      this.songs = this.songs.concat(added);
      this.applySort(false);
      this.cache.saveSongs(this.songs);
      this.bumpLibraryVersion();
      this.rebuildPlaylistSongIds();
      Logger.info('CloudSync', `added ${added.length} cloud-only song(s)`);
      this.enqueueCloudCovers(this.songs);
      if (addedWithoutCloudCover.length > 0) {
        this.fetchMissingCovers(addedWithoutCloudCover).catch(() => {
        });
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `restore cloud library failed: ${err.code} ${err.message}`);
    } finally {
      this.restoringCloudLibrary = false;
    }
  }

  /** 可写入云端 playlists 表的本地歌单；收藏固定歌单只保存在本机。 */
  private localCloudPlaylists(): Playlist[] {
    const locals: Playlist[] = [];
    for (const playlist of this.playlists) {
      if (playlist.id.length > 0 && playlist.id !== FAVORITE_PLAYLIST_ID) {
        locals.push(playlist);
      }
    }
    return locals;
  }

  /**
   * 把上次同步之后新建/修改的本机歌单写入 playlists 同步表（只落库，不额外触发同步）。
   * 只补传 updatedAt 不早于上一轮同步时间的行：更早的本地独有歌单按“他端删除”处理，
   * 若全量补传会把云端已删除的歌单重新写回，反向复活删除。
   */
  async pushLocalPlaylistsBeforeSync(): Promise<boolean> {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined || !AccountService.load().isLoggedIn()) {
      return false;
    }
    const previousSyncAt: number = cloudSyncService.lastPlaylistSyncAt;
    const candidates: Playlist[] = [];
    const locals: Playlist[] = this.localCloudPlaylists();
    for (const playlist of locals) {
      if (previousSyncAt <= 0 || playlist.updatedAt >= previousSyncAt) {
        candidates.push(playlist);
      }
    }
    if (candidates.length === 0) {
      return true;
    }
    const ok: boolean = await cloudSyncService.upsertPlaylists(context, candidates, false);
    Logger.info('CloudSync', `local playlists queued before sync: ${candidates.length} ok=${ok}`);
    return ok;
  }

  /**
   * 同步前把本机歌单的增删落到同步表：
   * 1. 先 flush 待删除，避免被云端拉回；
   * 2. 再补传新增/修改，避免被首轮同步当成他端删除。
   */
  async prepareLocalPlaylistsForSync(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined || !AccountService.load().isLoggedIn()) {
      return;
    }
    await cloudSyncService.flushPendingPlaylistDeletes(context);
    await this.pushLocalPlaylistsBeforeSync();
  }

  async pullPlaylistsFromCloud(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined || !this.cloudAccountLoggedIn()) {
      return;
    }
    await this.prepareLocalPlaylistsForSync();
    const firstSync: boolean = !this.cache.getBoolean('playlistCloudMigratedV2', false);
    if (firstSync) {
      const locals: Playlist[] = this.localCloudPlaylists();
      if (locals.length > 0) {
        const pushed: boolean = await cloudSyncService.upsertPlaylists(context, locals);
        if (!pushed) {
          return;
        }
      }
      await this.pushAllPlaylistMemberships();
    }
    const previousSyncAt: number = cloudSyncService.lastPlaylistSyncAt;
    let rows: Playlist[] | undefined = await cloudSyncService.syncAndQueryPlaylists(context);
    if (rows === undefined) {
      return;
    }
    if (firstSync) {
      this.cache.putBoolean('playlistCloudMigratedV2', true);
    }
    if (rows.length === 0 && !firstSync) {
      const locals: Playlist[] = this.localCloudPlaylists();
      if (locals.length > 0) {
        const pushed: boolean = await cloudSyncService.upsertPlaylists(context, locals);
        if (!pushed) {
          return;
        }
        await this.pushAllPlaylistMemberships();
        const recovered: Playlist[] = await cloudSyncService.queryPlaylists();
        if (recovered.length === 0) {
          return;
        }
        rows = recovered;
        Logger.info('CloudSync', `restored empty cloud playlists: ${locals.length}`);
      }
    }
    this.mergeCloudPlaylists(rows, previousSyncAt);
    const memberships: PlaylistMemberRow[] = await cloudSyncService.queryPlaylistMemberships();
    await this.mergePlaylistMemberships(memberships);
  }

  /** 手动同步成功后只读取本地同步表并合并，避免再次触发同步。 */
  async reloadPlaylistsFromCloud(): Promise<void> {
    if (!this.cloudAccountLoggedIn() || cloudSyncService.phase !== CloudSyncPhase.SUCCESS ||
      cloudSyncService.lastPlaylistSyncAt < cloudSyncService.lastSyncAt) {
      return;
    }
    const rows: Playlist[] = await cloudSyncService.queryPlaylists();
    // 用“本轮同步之前”的时间判断他端删除；本轮同步的 lastPlaylistSyncAt 已是最新，
    // 用它会把同步关闭期间新建、尚未上云的歌单误判为已删除。
    this.mergeCloudPlaylists(rows, cloudSyncService.previousPlaylistSyncAt);
    const memberships: PlaylistMemberRow[] = await cloudSyncService.queryPlaylistMemberships();
    await this.mergePlaylistMemberships(memberships);
  }

  /**
   * 合并云端歌单：同 id 取 updatedAt 较新者；云端新增则补齐；
   * 本地独有且早于上次同步成功的视为他端删除；收藏固定歌单不参与。
   */
  private mergeCloudPlaylists(rows: Playlist[], previousSyncAt: number): void {
    const cloudById: Map<string, Playlist> = new Map<string, Playlist>();
    for (let i = 0; i < rows.length; i++) {
      if (rows[i].id !== FAVORITE_PLAYLIST_ID) {
        cloudById.set(rows[i].id, rows[i]);
      }
    }
    const merged: Playlist[] = [];
    let favorite: Playlist | undefined = undefined;
    for (let i = 0; i < this.playlists.length; i++) {
      if (this.playlists[i].id === FAVORITE_PLAYLIST_ID) {
        favorite = this.playlists[i];
        break;
      }
    }
    if (favorite !== undefined) {
      merged.push(favorite);
    }
    for (let i = 0; i < this.playlists.length; i++) {
      const local: Playlist = this.playlists[i];
      if (local.id === FAVORITE_PLAYLIST_ID) {
        continue;
      }
      const cloud: Playlist | undefined = cloudById.get(local.id);
      if (cloud !== undefined) {
        if (cloud.updatedAt > local.updatedAt) {
          local.name = cloud.name;
          local.updatedAt = cloud.updatedAt;
          if (local.createdAt <= 0) {
            local.createdAt = cloud.createdAt;
          }
        }
        merged.push(local);
        cloudById.delete(local.id);
      } else if (previousSyncAt <= 0 || local.updatedAt >= previousSyncAt) {
        merged.push(local);
      }
    }
    for (let i = 0; i < rows.length; i++) {
      const row: Playlist = rows[i];
      if (row.id !== FAVORITE_PLAYLIST_ID && cloudById.has(row.id)) {
        const created: Playlist = new Playlist();
        created.id = row.id;
        created.name = row.name;
        created.createdAt = row.createdAt;
        created.updatedAt = row.updatedAt;
        merged.push(created);
        cloudById.delete(row.id);
      }
    }
    const cloudKeys: Set<string> = new Set<string>();
    for (const row of rows) {
      if (row.id.length > 0 && row.id !== FAVORITE_PLAYLIST_ID) {
        cloudKeys.add(row.id);
      }
    }
    this.cloudPlaylistKeys = cloudKeys;
    this.cloudPlaylistStatusReady = true;
    this.playlists = merged;
    this.bumpPlaylistVersion();
    this.cache.savePlaylists(this.playlists);
    this.bumpCloudSyncStatus();
  }

  private ensureFavoritesPlaylist(persist: boolean): void {
    let favorite: Playlist | undefined = undefined;
    const others: Playlist[] = [];
    for (let i = 0; i < this.playlists.length; i++) {
      if (this.playlists[i].id === FAVORITE_PLAYLIST_ID) {
        favorite = this.playlists[i];
      }
      else {
        others.push(this.playlists[i]);
      }
    }
    if (favorite === undefined) {
      const created: Playlist = new Playlist();
      created.id = FAVORITE_PLAYLIST_ID;
      created.name = FAVORITE_PLAYLIST_NAME;
      const now: number = Date.now();
      created.createdAt = now;
      created.updatedAt = now;
      this.playlists = [created].concat(others);
      this.bumpPlaylistVersion();
      if (persist) {
        this.cache.savePlaylists(this.playlists);
      }
      return;
    }
    let changed: boolean = false;
    if (favorite.createdAt <= 0) {
      favorite.createdAt = Date.now();
      changed = true;
    }
    if (favorite.updatedAt <= 0) {
      favorite.updatedAt = favorite.createdAt;
      changed = true;
    }
    if (favorite.name !== FAVORITE_PLAYLIST_NAME) {
      favorite.name = FAVORITE_PLAYLIST_NAME;
      changed = true;
    }
    if (this.playlists.length === 0 || this.playlists[0].id !== FAVORITE_PLAYLIST_ID) {
      this.playlists = [favorite].concat(others);
      this.bumpPlaylistVersion();
      changed = true;
    }
    if (changed && persist) {
      this.cache.savePlaylists(this.playlists);
    }
  }

  /** 一次性把自建歌单 ID 迁移为 UUID，并补齐 createdAt / updatedAt。 */
  private migratePlaylistIdsIfNeeded(playlistsOk: boolean): void {
    if (this.cache.getNumber('playlistIdScheme', 1) >= 2) {
      return;
    }
    if (!playlistsOk) {
      Logger.warn('Migration', 'playlist id migration skipped: load failed');
      return;
    }
    const now: number = Date.now();
    const count: number = this.playlists.length;
    for (let i = 0; i < this.playlists.length; i++) {
      const playlist: Playlist = this.playlists[i];
      if (playlist.id !== FAVORITE_PLAYLIST_ID && !CacheService.isUuid(playlist.id)) {
        playlist.id = CacheService.newUuid();
      }
      if (playlist.createdAt <= 0) {
        playlist.createdAt = now - (count - i) * 1000;
      }
      if (playlist.updatedAt <= 0) {
        playlist.updatedAt = playlist.createdAt;
      }
    }
    this.cache.savePlaylists(this.playlists);
    this.cache.putNumber('playlistIdScheme', 2);
    this.cache.flushSync();
    this.bumpPlaylistVersion();
    Logger.info('Migration', `playlist ids migrated: ${count}`);
  }

  isFavorite(songId: string): boolean {
    this.ensurePlaylistCaches();
    return this.cacheState.favoriteIds.has(songId);
  }

  /** 切换收藏状态，返回切换后是否已收藏。 */
  toggleFavorite(songId: string): boolean {
    const playlist: Playlist | undefined = this.getPlaylist(FAVORITE_PLAYLIST_ID);
    if (playlist === undefined) {
      return false;
    }
    const index: number = playlist.songIds.indexOf(songId);
    let added: boolean = false;
    if (index >= 0) {
      playlist.songIds.splice(index, 1);
    }
    else {
      playlist.songIds.push(songId);
      added = true;
    }
    playlist.updatedAt = Date.now();
    // 替换数组引用，触发 @ObjectLink 刷新
    this.playlists = this.playlists.slice();
    this.bumpPlaylistVersion();
    this.cache.savePlaylists(this.playlists);
    this.setPlaylistMembership(FAVORITE_PLAYLIST_ID, songId, added ? 1 : 0);
    this.pushPlaylistToCloud(playlist).catch(() => {
    });
    if (this.currentIndex >= 0 && this.currentIndex < this.songs.length &&
      this.songs[this.currentIndex].id === songId) {
      this.audio.setFavoriteState(added);
    }
    return added;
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
    if (key === this.cacheState.visibleSongsKey) {
      return this.cacheState.visibleSongs;
    }
    const result: Song[] = [];
    for (let i = 0; i < this.songs.length; i++) {
      const song: Song = this.songs[i];
      if (this.isBlocked(song.id)) {
        continue;
      }
      result.push(song);
    }
    this.cacheState.visibleSongs = result;
    this.cacheState.visibleSongsKey = key;
    return result;
  }

  /** 当前歌曲列表（排序后）首个可见歌曲下标；空库或全部屏蔽时返回 -1。 */
  private firstVisibleSongIndex(): number {
    for (let i = 0; i < this.songs.length; i++) {
      if (!this.isBlocked(this.songs[i].id)) {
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
    if (key === this.cacheState.queueSongsKey) {
      return this.cacheState.queueSongs;
    }
    let result: Song[] = [];
    if (this.queueClearedByUser) {
      result = [];
    } else if (this.playQueueIds.length === 0) {
      result = this.visibleSongs();
    } else {
      for (let i = 0; i < this.playQueueIds.length; i++) {
        const index: number = this.indexOfId(this.playQueueIds[i]);
        if (index >= 0 && !this.isBlocked(this.playQueueIds[i])) {
          result.push(this.songs[index]);
        }
      }
    }
    this.cacheState.queueSongs = result;
    this.cacheState.queueSongsKey = key;
    return result;
  }

  playlistSongs(id: string): Song[] {
    const playlist: Playlist | undefined = this.getPlaylist(id);
    const result: Song[] = [];
    if (playlist === undefined) {
      return result;
    }
    for (let i = 0; i < playlist.songIds.length; i++) {
      const song: Song | undefined = this.songById(playlist.songIds[i]);
      if (song !== undefined && !this.isBlocked(song.id)) {
        result.push(song);
      }
    }
    return result;
  }

  /** 返回新增数量；重复歌曲自动跳过。 */
  addSongsToPlaylist(id: string, songIds: string[]): number {
    const playlist: Playlist | undefined = this.getPlaylist(id);
    if (playlist === undefined) {
      return 0;
    }
    let added: number = 0;
    const addedIds: string[] = [];
    for (let i = 0; i < songIds.length; i++) {
      if (this.indexOfId(songIds[i]) < 0) {
        continue;
      }
      if (playlist.songIds.indexOf(songIds[i]) < 0) {
        playlist.songIds.push(songIds[i]);
        addedIds.push(songIds[i]);
        added++;
      }
    }
    if (added > 0) {
      playlist.updatedAt = Date.now();
      this.playlists = this.playlists.slice();
      this.bumpPlaylistVersion();
      this.cache.savePlaylists(this.playlists);
      for (const addedId of addedIds) {
        this.setPlaylistMembership(id, addedId, 1);
      }
      this.pushPlaylistToCloud(playlist).catch(() => {
      });
      if (id === FAVORITE_PLAYLIST_ID) {
        const current: Song | undefined = this.currentSong();
        if (current !== undefined && songIds.indexOf(current.id) >= 0) {
          this.audio.setFavoriteState(true);
        }
      }
    }
    return added;
  }

  /** 批量移出歌单，返回实际移出的数量。 */
  removeSongsFromPlaylist(playlistId: string, songIds: string[]): number {
    const playlist: Playlist | undefined = this.getPlaylist(playlistId);
    if (playlist === undefined || songIds.length === 0) {
      return 0;
    }
    const next: string[] = playlist.songIds.filter((id: string) => songIds.indexOf(id) < 0);
    const removed: number = playlist.songIds.length - next.length;
    if (removed > 0) {
      const removedIds: string[] = playlist.songIds.filter((id: string) => songIds.indexOf(id) >= 0);
      playlist.songIds = next;
      playlist.updatedAt = Date.now();
      this.playlists = this.playlists.slice();
      this.bumpPlaylistVersion();
      this.cache.savePlaylists(this.playlists);
      for (const removedId of removedIds) {
        this.setPlaylistMembership(playlistId, removedId, 0);
      }
      this.pushPlaylistToCloud(playlist).catch(() => {
      });
      if (playlistId === FAVORITE_PLAYLIST_ID && this.currentIndex >= 0 &&
        this.currentIndex < this.songs.length &&
        songIds.indexOf(this.songs[this.currentIndex].id) >= 0) {
        this.audio.setFavoriteState(false);
      }
    }
    return removed;
  }

  private removeIdsFromPlaylists(ids: string[]): void {
    let changed: boolean = false;
    for (let i = 0; i < this.playlists.length; i++) {
      const playlist: Playlist = this.playlists[i];
      const next: string[] = playlist.songIds.filter((id: string) => ids.indexOf(id) < 0);
      if (next.length !== playlist.songIds.length) {
        for (const removedId of playlist.songIds) {
          if (ids.indexOf(removedId) >= 0) {
            this.setPlaylistMembership(playlist.id, removedId, 0);
          }
        }
        playlist.songIds = next;
        playlist.updatedAt = Date.now();
        changed = true;
        this.pushPlaylistToCloud(playlist).catch(() => {
        });
      }
    }
    if (changed) {
      this.playlists = this.playlists.slice();
      this.bumpPlaylistVersion();
      this.cache.savePlaylists(this.playlists);
    }
  }

  private prunePlaylists(): void {
    let changed: boolean = false;
    for (let i = 0; i < this.playlists.length; i++) {
      const playlist: Playlist = this.playlists[i];
      const next: string[] = playlist.songIds.filter((id: string) => this.indexOfId(id) >= 0);
      if (next.length !== playlist.songIds.length) {
        playlist.songIds = next;
        changed = true;
      }
    }
    if (changed) {
      this.playlists = this.playlists.slice();
      this.bumpPlaylistVersion();
      this.cache.savePlaylists(this.playlists);
    }
  }

  // ---------------- 歌单管理 ----------------

  /** 改变排序方式并持久化；当前播放歌曲通过 id 重新定位。 */
  sortSongs(mode: SongSortMode, ascending: boolean): void {
    // 用户主动排序优先：取消待执行的统计重排，避免 1.2s 后又被旧统计顺序覆盖。
    if (this.cacheState.statsSortTimer >= 0) {
      clearTimeout(this.cacheState.statsSortTimer);
      this.cacheState.statsSortTimer = -1;
    }
    this.cacheState.statsSortPending = false;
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
    this.cacheState.shuffleOrderDirty = true;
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

  /** 从曲库删除歌曲；删除当前曲目时停止播放并选中相邻歌曲。 */
  async removeSongs(ids: string[]): Promise<void> {
    if (ids.length === 0) {
      return;
    }
    this.playQueueIds = this.playQueueIds.filter((id: string) => ids.indexOf(id) < 0);
    this.queueVersion++;
    const oldIndex: number = this.currentIndex;
    const currentId: string = oldIndex >= 0 && oldIndex < this.songs.length
      ? this.songs[oldIndex].id : '';
    let removingCurrent: boolean = false;
    if (currentId.length > 0) {
      for (let i = 0; i < ids.length; i++) {
        if (ids[i] === currentId) {
          removingCurrent = true;
          break;
        }
      }
    }

    const remaining: Song[] = [];
    const removed: Song[] = [];
    for (let i = 0; i < this.songs.length; i++) {
      const song: Song = this.songs[i];
      if (ids.indexOf(song.id) >= 0) {
        removed.push(song);
      }
      else {
        remaining.push(song);
      }
    }
    if (removed.length === 0) {
      return;
    }

    const removedKeys: string[] = [];
    for (const song of removed) {
      const key: string = SongKey.of(song);
      removedKeys.push(key);
    }
    this.clearCloudStatusForKeys(removedKeys);
    const fileRows: SongFileRow[] = await cloudSyncService.querySongFiles();
    const fileByKey: Map<string, SongFileRow> = new Map<string, SongFileRow>();
    for (const row of fileRows) {
      fileByKey.set(row.songKey, row);
    }

    if (removingCurrent) {
      await this.audio.stop();
      this.isPlaying = false;
      this.isSeeking = false;
      this.positionMs = 0;
      this.durationMs = 0;
      this.lyricsToken++;
      this.lyricsLoading = false;
      this.lyricsFailed = false;
      this.lyricsNoTimeline = false;
      this.setLyricsLines([]);
      this.currentLyricIndex = -1;
    }

    this.songs = remaining;
    this.bumpLibraryVersion();
    this.rebuildSongIndex();
    if (removingCurrent) {
      if (remaining.length > 0) {
        const nextIndex: number = Math.max(0, Math.min(oldIndex, remaining.length - 1));
        this.currentIndex = nextIndex;
        this.durationMs = remaining[nextIndex].durationMs;
        this.loadLyricsFromCache(remaining[nextIndex]);
        this.audio.setDisplaySong(remaining[nextIndex], this.isFavorite(remaining[nextIndex].id));
        this.saveProgress();
      }
      else {
        this.currentIndex = -1;
        this.cache.putString('lastSongId', '');
        this.cache.putNumber('lastPosition', 0);
      }
    }
    else if (currentId.length > 0) {
      this.currentIndex = this.indexOfId(currentId);
    }

    this.cache.saveSongs(this.songs);
    this.removeIdsFromPlaylists(ids);
    const context: common.UIAbilityContext | undefined = this.context;
    if (context !== undefined) {
      await cloudSyncService.deleteSongMetaRows(context, removedKeys);
      await cloudSyncService.deleteCoverFiles(context, removedKeys);
      await cloudSyncService.deleteSongFiles(context, removedKeys);
      let fileDeleted: boolean = false;
      for (const key of removedKeys) {
        const row: SongFileRow | undefined = fileByKey.get(key);
        if (row !== undefined && row.cloudPath.length > 0) {
          this.cache.removeCloudFile(context, row.cloudPath);
          fileDeleted = true;
        }
      }
      if (fileDeleted) {
        cloudFileSyncService.start().catch(() => {
        });
      }
    }
    for (let i = 0; i < removed.length; i++) {
      const song: Song = removed[i];
      SongInfoService.invalidate(song.filePath);
      this.cache.deleteSong(song, this.songs);
      this.cache.removeCloudAudioCopy(song);
      if (context !== undefined) {
        const row: SongFileRow | undefined = fileByKey.get(SongKey.of(song));
        const fileName: string = row !== undefined && row.fileName.length > 0
          ? row.fileName : (song.cloudPath.length > 0 ? song.cloudPath : song.filePath);
        this.cache.removeCloudLibraryAudioCopy(context, song.id, fileName);
        this.cache.removeLegacyCloudAudioCopy(context, song);
      }
    }
    this.rebuildShuffleOrder();
  }

  // ---------------- 歌词 ----------------

  refreshLyrics(): void {
    if (this.currentIndex < 0 || this.currentIndex >= this.songs.length) {
      return;
    }
    this.loadLyrics(this.songs[this.currentIndex], true);
  }

  /** 手动指定在线歌词源检索；命中后写入缓存并更新当前歌曲。 */
  async searchLyricsFromSource(songId: string, source: string): Promise<boolean> {
    const index: number = this.indexOfId(songId);
    if (index < 0) {
      return false;
    }
    const song: Song = this.songs[index];
    const isCurrent: boolean = this.currentIndex === index;
    let token: number = -1;
    if (isCurrent) {
      token = ++this.lyricsToken;
      this.lyricsLoadingToken = token;
      this.lyricsLoading = true;
      this.lyricsFailed = false;
    }
    const result: LyricsResult = await this.lyricsService.searchSource(source, song.title, song.artist, song.durationMs);
    if (isCurrent) {
      if (token !== this.lyricsToken) {
        return false;
      }
      this.lyricsLoading = false;
      this.lyricsLoadingToken = -1;
    }
    if (result.cancelled) {
      return false;
    }
    if (result.content.length === 0) {
      if (isCurrent) {
        this.lyricsFailed = result.networkFailed;
      }
      this.showToast(I18n.t(result.networkFailed ? 'lyrics_search_failed' : 'no_lyrics'), TOAST_DEFAULT_MS);
      return false;
    }
    this.cache.setLyricsSourcePreference(SongKey.of(song), result.source);
    if (this.cache.saveLyrics(song.id, result.content, 'api', result.source)) {
      this.lyricsSourceVersion++;
    }
    if (isCurrent) {
      this.applyLyrics(result.content, song);
    }
    this.showToast(I18n.t('lyrics_applied_online'), TOAST_DEFAULT_MS);
    return true;
  }

  /** 清除指定歌曲的歌词缓存；正在播放时同步清空歌词页。 */
  clearLyricsForSong(songId: string): void {
    this.cache.deleteLyrics(songId);
    this.lyricsSourceVersion++;
    const index: number = this.indexOfId(songId);
    if (index >= 0 && index === this.currentIndex) {
      this.lyricsToken++;
      this.lyricsLoadingToken = -1;
      this.lyricsRaw = '';
      this.setLyricsLines([]);
      this.currentLyricIndex = -1;
      this.lyricsLoading = false;
      this.lyricsFailed = false;
      this.lyricsNoTimeline = false;
      this.audio.setLyrics('', '');
    }
    this.showToast(I18n.t('lyrics_cleared'), TOAST_DEFAULT_MS);
  }

  /** 手动选择本地 .lrc，覆盖该歌曲当前歌词并记录来源路径。 */
  async pickLocalLyrics(songId: string): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined) {
      return;
    }
    const index: number = this.indexOfId(songId);
    if (index < 0) {
      return;
    }
    const song: Song = this.songs[index];
    try {
      const documentPicker = new picker.DocumentViewPicker(context);
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      options.fileSuffixFilters = [`${I18n.t('lyrics_file_filter')}|.lrc`];
      const uris: string[] = await documentPicker.select(options);
      if (uris.length === 0) {
        return;
      }
      const uri: string = uris[0];
      const key: string = MusicFolderService.dedupKey(uri).toLowerCase();
      if (!key.endsWith('.lrc')) {
        this.showToast(I18n.t('choose_lrc'), TOAST_DEFAULT_MS);
        return;
      }
      if (!this.cache.importLyricsFromUri(uri, song.id)) {
        this.showToast(I18n.t('lyrics_read_failed'), TOAST_DEFAULT_MS);
        return;
      }
      this.lyricsSourceVersion++;
      if (this.currentIndex >= 0 && this.currentIndex < this.songs.length &&
        this.songs[this.currentIndex].id === song.id) {
        this.loadLyricsFromCache(song);
      }
      this.showToast(I18n.t('lyrics_applied'), TOAST_DEFAULT_MS);
    }
    catch (err) {
      Logger.warn('Lyrics', `pick local lyrics failed: ${(err as BusinessError).message}`);
      this.showToast(I18n.t('lyrics_select_failed'), TOAST_DEFAULT_MS);
    }
  }

  /** 仅从本地缓存恢复歌词，不发起网络请求；用于启动时恢复上次歌曲。 */
  private loadLyricsFromCache(song: Song): void {
    this.lyricsToken++;
    this.lyricsLoadingToken = -1;
    this.lyricsRaw = '';
    this.setLyricsLines([]);
    this.currentLyricIndex = -1;
    this.lyricsFailed = false;
    this.lyricsNoTimeline = false;
    this.lyricsLoading = false;
    this.audio.setLyrics('', '');
    const cached: string = this.cache.loadLyrics(song.id);
    if (cached.length > 0) {
      this.applyLyrics(cached, song);
    }
  }

  private async loadLyrics(song: Song, force: boolean): Promise<void> {
    const token: number = ++this.lyricsToken;
    this.lyricsLoadingToken = -1;
    this.lyricsRaw = '';
    this.setLyricsLines([]);
    this.currentLyricIndex = -1;
    this.lyricsFailed = false;
    this.lyricsNoTimeline = false;
    this.lyricsLoading = false;
    this.audio.setLyrics('', '');

    const cached: string = this.cache.loadLyrics(song.id);
    if (!force && cached.length > 0) {
      this.applyLyrics(cached, song);
      return;
    }

    this.lyricsLoading = true;
    this.lyricsLoadingToken = token;
    let result: LyricsResult = new LyricsResult('', false);
    try {
      result = await this.searchLyricsForSong(song);
    }
    catch (err) {
      result = new LyricsResult('', true);
      Logger.warn('Lyrics', `search failed: ${(err as BusinessError).message}`);
    }
    finally {
      if (this.lyricsLoadingToken === token) {
        this.lyricsLoading = false;
        this.lyricsLoadingToken = -1;
      }
    }
    if (token !== this.lyricsToken || result.cancelled) {
      return;
    }
    if (result.content.length === 0) {
      this.lyricsFailed = result.networkFailed;
      this.audio.setLyrics('', '');
      if (!result.networkFailed) {
        this.cache.markLyricsMissed(song.id);
      }
      this.lyricsSourceVersion++;
      Logger.info('Lyrics', `${song.title}: miss, networkFailed=${result.networkFailed}`);
      return;
    }
    Logger.info('Lyrics', `${song.title}: hit from ${result.source.length > 0 ? result.source : 'unknown'}`);
    if (this.cache.saveLyrics(song.id, result.content, 'api', result.source)) {
      this.lyricsSourceVersion++;
    }
    this.applyLyrics(result.content, song);
  }

  /** 拉取歌词：有手动来源偏好时先试偏好源，未命中再回退多源搜索。 */
  private async searchLyricsForSong(song: Song): Promise<LyricsResult> {
    const songKey: string = SongKey.of(song);
    const preferred: string = this.cache.getLyricsSourcePreference(songKey);
    if (preferred.length === 0) {
      return this.lyricsService.search(song.title, song.artist, song.durationMs);
    }
    const manual: LyricsResult =
      await this.lyricsService.searchSource(preferred, song.title, song.artist, song.durationMs);
    if (manual.cancelled || manual.content.length > 0) {
      return manual;
    }
    return this.lyricsService.search(song.title, song.artist, song.durationMs);
  }

  private applyLyrics(content: string, song: Song): void {
    const parsed = parseLrc(content);
    if (parsed.lines.length === 0) {
      this.audio.setLyrics('', '');
      return;
    }
    let lines: LyricsLine[] = parsed.lines;
    if (!parsed.hasTimeline) {
      const total: number = this.durationMs > 0 ? this.durationMs : song.durationMs;
      lines = estimateTimeline(lines, total);
      this.lyricsNoTimeline = true;
    }
    this.setLyricsLines(lines);
    this.currentLyricIndex = findLineIndex(this.lyricsLines, this.positionMs);
    this.lyricsRaw = this.buildStandardLrc(lines);
    this.audio.setLyrics(this.lyricsRaw, this.currentLyricText());
  }

  /** 歌词行统一入口：替换数组时推进版本号，供歌词页刷新 LazyForEach。 */
  private setLyricsLines(lines: LyricsLine[]): void {
    this.lyricsLines = lines;
    this.lyricsContentVersion++;
  }

  private pad2(value: number): string {
    return value < 10 ? `0${value}` : `${value}`;
  }

  /** 播控中心要求标准 LRC：两位毫秒/厘秒时间戳 + \r\n 换行。 */
  private buildStandardLrc(lines: LyricsLine[]): string {
    let out: string = '';
    for (let i = 0; i < lines.length; i++) {
      const startMs: number = Math.max(0, lines[i].startTime);
      const totalSec: number = Math.floor(startMs / 1000);
      const minute: number = Math.floor(totalSec / 60);
      const second: number = totalSec % 60;
      const centi: number = Math.floor((startMs % 1000) / 10);
      out += `[${this.pad2(minute)}:${this.pad2(second)}.${this.pad2(centi)}]${lines[i].text}\r\n`;
    }
    return out;
  }

  // ---------------- 进度 ----------------

  private currentLyricText(): string {
    if (this.currentLyricIndex >= 0 && this.currentLyricIndex < this.lyricsLines.length) {
      return this.lyricsLines[this.currentLyricIndex].text;
    }
    return '';
  }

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
    await backgroundTaskCoordinator.setImportActive(false);
    await backgroundTaskCoordinator.setSyncActive(false);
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
    if (this.saveSongsTimer >= 0) {
      clearTimeout(this.saveSongsTimer);
      this.saveSongsTimer = -1;
      this.cache.saveSongs(this.songs);
    }
    if (this.cloudCoverQueue !== undefined) {
      this.cloudCoverQueue.clear();
    }
    this.flushCloudCoverBatch();
    if (this.coverVersionBumpTimer >= 0) {
      clearTimeout(this.coverVersionBumpTimer);
      this.coverVersionBumpTimer = -1;
    }
    if (this.cloudCoverPersistTimer >= 0) {
      clearTimeout(this.cloudCoverPersistTimer);
      this.cloudCoverPersistTimer = -1;
    }
    if (this.cloudSyncReloadTimer >= 0) {
      clearTimeout(this.cloudSyncReloadTimer);
      this.cloudSyncReloadTimer = -1;
    }
    if (this.songMetaPushTimer >= 0) {
      clearTimeout(this.songMetaPushTimer);
      this.songMetaPushTimer = -1;
    }
    this.lyricsService.release();
    await this.audio.release();
    await this.cache.flush();
  }
}
