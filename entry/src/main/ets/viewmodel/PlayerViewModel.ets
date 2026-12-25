import { appUiState } from './AppUiState';
import { gripState } from './GripState';
import { musicServerState } from './MusicServerState';
import { notificationSettingsState } from './NotificationSettingsState';
import { RevisionDomain } from './state/RevisionDomain';
import { common } from '@kit.AbilityKit';
import { UIContext } from '@kit.ArkUI';
import { relationalStore } from '@kit.ArkData';
import { image } from '@kit.ImageKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { MINI_PLAYER_TRACK_INFO_DURATION_MS } from '../common/library/MiniPlayerWideRules';
import { CloudLyricsRecordSource } from '../common/CloudLyricsSourceRules';
import { lyricsCopyrightSourceLabel } from '../common/LyricsCopyright';
import { noteFailure } from '../common/BackgroundFailure';
import { showAppToast } from '../common/Toast';
import { NetworkState } from '../common/NetworkState';
import { Song, SongSortMode, sortModeFromNumber } from '../model/Song';
import { ContinuationSnapshot } from '../model/ContinuationSnapshot';
import { PlayStat } from '../model/PlayStat';
import { FAVORITE_PLAYLIST_ID, Playlist } from '../model/Playlist';
import { sortSongsWith } from '../common/SongSorting';
import { modeFromNumber, PlayModeType } from '../model/PlayMode';
import { DEFAULT_PLAYBACK_SPEED, isPlaybackSpeedSupported } from '../model/PlaybackSpeed';
import { hasLyricsRomaji, hasLyricsTranslation, LyricsLine } from '../model/Lyrics';
import { AudioCallbacks, AudioService } from '../service/AudioService';
import { LibraryStorageService } from '../service/LibraryStorageService';
import { SongLoudnessUpdate } from '../service/storage/SongRepository';
import { LyricsSource } from '../service/storage/LyricsSource';
import { CardCommandController } from './controllers/CardCommandController';
import { PlayStatsController } from './controllers/PlayStatsController';
import { CloudUiBridgeController } from './controllers/CloudUiBridgeController';
import { PlaybackProgressController, PlaybackProgressHost } from './controllers/PlaybackProgressController';
import { ContinuationMatcher } from './controllers/ContinuationMatcher';
import { ContinuationController } from './controllers/ContinuationController';
import {
  cloneNasSong, ContinuationMetadataController, ContinuationMetadataHost
} from './controllers/ContinuationMetadataController';
import { ContinuationAuthPromptState } from './ContinuationAuthPromptState';
import { LyricsController } from './controllers/LyricsController';
import { LibraryMutationController } from './controllers/LibraryMutationController';
import { BlocklistController } from './controllers/BlocklistController';
import { CoverController } from './controllers/CoverController';
import { ImportController } from './controllers/ImportController';
import { NasImportController } from '../service/nas/NasImportController';
import { gateNasImportHostToNasTab } from '../service/nas/NasTabPopupGate';
import { REMOTE_TAB_TEMP_DIR_NAME } from '../common/LocalStorageNamingRules';
import { NasProbeOutcome } from '../service/nas/NasConnectionProbe';
import { NasStreamSource } from '../service/nas/NasStreamSource';
import { NasPlaybackQueue } from './NasPlaybackQueue';
import { MusicFolderListController } from './controllers/MusicFolderListController';
import { MusicFolderSyncController } from './controllers/MusicFolderSyncController';
import { PlaylistController } from './controllers/PlaylistController';
import { CloudAudioController } from './controllers/CloudAudioController';
import { CloudCoverController } from './controllers/CloudCoverController';
import { CloudLibraryController } from './controllers/CloudLibraryController';
import { TrackNumberController } from './controllers/TrackNumberController';
import {
  DESKTOP_LYRIC_ENABLED_KEY, LYRICS_ROMAJI_ENABLED_KEY, LYRICS_TRANSLATION_ENABLED_KEY,
  PLAY_WITH_OTHER_APPS_KEY, PLAYBACK_SPEED_KEY, PlaybackPreferencesAudio, PlaybackPreferencesController
} from './controllers/PlaybackPreferencesController';
import { StatsSortScheduler } from './controllers/StatsSortScheduler';
import { MusicFolderAutoSyncScheduler } from './controllers/MusicFolderAutoSyncScheduler';
import { LyricsUiSignalController } from './controllers/LyricsUiSignalController';
import {
  NasPlaybackAudio, NasPlaybackController, NasPlaybackCoverCache
} from './controllers/NasPlaybackController';
import { LyricsPlaybackOutput } from './controllers/LyricsTimelinePresenter';
import { SongShareExportController } from './controllers/SongShareExportController';
import { backgroundTaskCoordinator } from '../service/BackgroundTaskCoordinator';
import { DefaultCoverService } from '../service/DefaultCoverService';
import { MusicServerEnv, musicServerController } from '../service/musicweb/MusicServerController';
import { buildMusicWebHost, MusicServerHostContext } from './hosts/MusicServerHosts';
import { importSyncNotificationService } from '../service/ImportSyncNotificationService';
import { cloudTransferNotificationService } from '../service/CloudTransferNotificationService';
import { nasTransferNotificationService } from '../service/NasTransferNotificationService';
import { OnlineLyricsService } from '../service/OnlineLyricsService';
import { ShareService } from '../service/ShareService';
import { fileExtension } from '../common/FolderPath';
import { SongSourceService } from '../service/SongSourceService';
import { PROGRESS_RESTORE_GUARD_MS } from '../common/PlaybackTiming';
import { TOAST_DEFAULT_MS, TOAST_LONG_MS, TOAST_SHORT_MS } from '../common/UiTiming';
import { I18n } from '../common/I18n';
import { AccountService } from '../service/AccountService';
import { cloudTableSyncService } from '../service/CloudTableSyncService';
import { TABLE_NAS_CONNECTIONS } from '../service/cloud/CloudTableDefinitions';
import { SongMetaRow } from '../model/SongMetaRow';
import { SongKey } from '../common/SongKey';
import { applyCloudLoudnessToLocalSong } from '../service/cloud/LoudnessCloudRules';
import { PlaybackLoudnessController } from './controllers/PlaybackLoudnessController';
import { LoudnessCalibrationController } from './controllers/LoudnessCalibrationController';
import { LocalLoudnessResult, resolveLocalLoudness } from '../service/audio/LocalLoudnessResolver';
import { needsPlaybackLoudnessScan, playbackLoudnessScanKey } from '../service/audio/LoudnessPlaybackRules';
import { NasConnection } from '../model/NasConnection';
import { PlaybackQueue } from './PlaybackQueue';
import { LibraryShuffle, pickShuffleStartIndex } from './LibraryShuffle';
import {
  derivePlaylistSongs, deriveQueueSongs, deriveSortedSongs, deriveVisibleSongs, nearestVisibleIndex
} from './PlayerQueries';
import {
  PlaybackNavigator,
  PREVIOUS_RESTART_THRESHOLD_MS
} from './controllers/PlaybackNavigator';
import { buildPlayerHosts, PlayerHosts } from './hosts/PlayerHosts';
import { CloudHostContext, CloudUiHostContext } from './hosts/CloudHosts';
import { LibraryHostContext } from './hosts/LibraryHosts';
import { LyricsHostContext } from './hosts/LyricsHosts';
import { PlaybackHostContext } from './hosts/PlaybackHosts';
import { SongFileRow } from '../model/SongFileRow';
import { CoverFileRow } from '../model/CoverFileRow';
import { CloudBadgeUiState } from '../model/CloudBadgeUiState';

const PLAY_PROGRESS_SAVE_INTERVAL_MS: number = 5000;
/** 进度 UI 刷新间隔：timeUpdate 默认 100ms，无需每次都重建进度组件。*/
const UI_POSITION_INTERVAL_MS: number = 200;
const MISSING_PRUNE_DELAY_MS: number = 800;
/** 首帧后才扫描历史封面，避免启动阶段集中读文件。*/
const COVER_INTEGRITY_SCAN_DELAY_MS: number = 1500;
const PLAY_FAILURE_RETRY_DELAY_MS: number = 800;
const SEEK_IDLE_TIMEOUT_MS: number = 2000;
const SEEK_RESUME_DEBOUNCE_MS: number = 400;
const NOTIFICATION_PROMPT_SUPPRESSED: string = 'notificationPromptSuppressed';

/**
 * 渲染路径运行时状态（非派生数据）。
 *
 * 必须是普通类（不能加 @ObservedV2）：行渲染/滚动回调里写入时不能触发状态通知。
 * 否则会与 @Monitor 重入形成栈溢出。派生列表一律改为 @Computed / 即时计算，不在此缓存。
 */
class PlayerRuntimeState {
  accountStateValid: boolean = false;
  cachedAccountLoggedIn: boolean = false;
}

/** 模块级运行时状态：不能被 V2 观察，避免 UI 读取时触发 @Monitor 重入。*/
const PLAYER_RUNTIME_STATE: PlayerRuntimeState = new PlayerRuntimeState();

/**
 * 播放状态唯一来源。
 *
 * 使用 @ObservedV2 模块单例：接收它的 V2 组件通过 @Param 共享同一实例。
 * @Trace 字段提供深度观测，@Computed 负责派生数据缓存与失效。
 * 非组件服务（EntryAbility / CloudTableSyncService 等）可直接写 @Trace 字段。
 */
@ObservedV2
export class PlayerViewModel {
  /** 延迟创建：确保 @ObservedV2 装饰器已生效后再实例化单例。*/
  private static instance: PlayerViewModel | undefined = undefined;
  private uiContext: UIContext | undefined = undefined;

  setUIContext(ui: UIContext): void {
    this.uiContext = ui;
    this.importer.flushPendingExternalToast();
    this.continuation.flushToast();
    musicServerController.onUiReady();
  }

  /**
   * UI 首次挂载后重新绑定音频回调。
   * 卡片冷启动可能在没有 Index 的情况下完成 init，此时 AudioService 捕获的是原始实例。
   * 通过 @State 代理调用本方法后，回调改由代理触发，播放进度/状态才能刷新界面。
   */
  rebindUiAndAudioCallbacks(ui: UIContext): void {
    this.uiContext = ui;
    this.importer.flushPendingExternalToast();
    this.continuation.flushToast();
    musicServerController.onUiReady();
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined) {
      return;
    }
    this.audio.init(context, this.buildCallbacks());
    this.audio.setVolumeBalance(this.volumeBalance, this.currentSong());
    Logger.info('PlayerVM', 'ui attached');
  }

  /** 系统语言变化：让列表缓存失效并刷新播控中心本地化元数据。*/
  onLocaleChanged(): void {
    this.bumpLibraryVersion();
    this.audio.refreshLocale();
  }

  /** 登记外部打开的 .lrc；不直接操作 UI，交由 Index 在页面就绪后弹层。 */
  queueExternalLyrics(uri: string, fileName: string): void {
    this.lyricsUiSignals.queueExternalLyrics(uri, fileName);
  }

  /** 选择面板接管请求后清空，避免重复弹出。 */
  clearExternalLyrics(): void {
    this.lyricsUiSignals.clearExternalLyrics();
  }

  /** 曲库整体变化：推进 @Trace 版本，Index 通过 @Monitor 据此重建数据源。*/
  private bumpLibraryVersion(): void {
    this.bumpRevision(RevisionDomain.LIBRARY);
  }

  /**
   * 唯一失效入口：所有领域版本号只能在这里自增。
   * 直接写 xxxVersion++ 会被 scripts/check-invalidation.mjs 拦截。
   */
  bumpRevision(domain: RevisionDomain): void {
    switch (domain) {
      case RevisionDomain.LIBRARY: this.libraryVersion++; break;
      case RevisionDomain.PLAYLIST: this.playlistVersion++; break;
      case RevisionDomain.COVER: this.coverVersion++; break;
      default: break;
    }
  }

  /** 统一更新当前歌曲索引；@Trace 字段变化会通知全部读取方。*/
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
    if (this.uiContext === undefined) {
      // 冷启动接续等场景 UI 尚未挂载：暂存提示，待 setUIContext/rebindUiAndAudioCallbacks 后补显。
      this.continuation.queueToast(message, duration);
      return;
    }
    showAppToast(this.uiContext, message, duration);
  }

  /** 通知权限未开启时，先询问用户是否去开启。*/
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
        this.storage.putBoolean(NOTIFICATION_PROMPT_SUPPRESSED, true);
        return false;
      }
      return true;
    } catch (err) {
      Logger.warn('Notification', `permission dialog failed: ${(err as BusinessError).message}`);
      return false;
    }
  }

  /** 确保通知权限；未开启时弹应用内对话框并跳转系统通知设置。并发调用复用同一次处理。*/
  async requestNotificationPermission(): Promise<boolean> {
    const pending: Promise<boolean> | undefined = this.notificationPermissionPending;
    if (pending !== undefined) {
      return pending;
    }
    const request: Promise<boolean> = this.requestNotificationPermissionOnce();
    this.notificationPermissionPending = request;
    try {
      return await request;
    }
    finally {
      if (this.notificationPermissionPending === request) {
        this.notificationPermissionPending = undefined;
      }
    }
  }

  private async requestNotificationPermissionOnce(): Promise<boolean> {
    if (await importSyncNotificationService.checkNotificationPermission()) {
      return true;
    }
    if (this.storage.getBoolean(NOTIFICATION_PROMPT_SUPPRESSED, false)) {
      return false;
    }
    if (!await this.confirmNotificationPermission()) {
      return false;
    }
    const opened: boolean = await importSyncNotificationService.openSettings();
    if (opened) {
      return await importSyncNotificationService.checkNotificationPermission();
    }
    return await importSyncNotificationService.requestEnable();
  }

  /** 打开本应用的系统通知管理页；关闭系统窗口后刷新通知入口状态，失败时提示。 */
  openNotificationSettings(): void {
    importSyncNotificationService.openSettingsAndWait().then((opened: boolean) => {
      if (!opened) {
        this.showToast(I18n.t('notification_management_failed'));
        return;
      }
      notificationSettingsState.refresh();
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
  @Trace nasSong: Song | undefined = undefined;
  @Trace nasQueueVersion: number = 0;
  private nasQueue: NasPlaybackQueue = new NasPlaybackQueue();
  /** 当前歌曲身份版本：只有当前歌曲 ID 变化时才递增，排序索引重映射不递增。 */
  @Trace backgroundSongVersion: number = 0;
  @Trace sortMode: SongSortMode = SongSortMode.ADDED_AT;
  @Trace sortAscending: boolean = false;
  /** 设置页“平衡歌曲音量”开关；默认关闭。*/
  @Trace volumeBalance: boolean = false;
  /** 设置页批量校准状态：运行中、已处理数、总数。 */
  @Trace loudnessCalibrationRunning: boolean = false;
  @Trace loudnessCalibrationProcessed: number = 0;
  @Trace loudnessCalibrationTotal: number = 0;
  @Trace desktopLyricEnabled: boolean = false;
  @Trace desktopLyricSupported: boolean = false;
  /** 允许和其他应用同时播放：开启后通过应用音频会话混音，默认关闭。 */
  @Trace playWithOtherApps: boolean = false;
  /** 当前歌曲响度增益的响应式状态，供歌曲信息面板直接刷新。*/
  @Trace currentLoudnessSongId: string = '';
  @Trace currentLoudnessGainDb: number = 0;
  @Trace currentLoudnessPeak: number = 0;
  @Trace currentLoudnessReady: boolean = false;
  @Trace currentLoudnessSource: string = '';
  /** 用户自建歌单，持久化到 Preferences。*/
  @Trace playlists: Playlist[] = [];

  // ---- 播放状态 ----
  @Trace isPlaying: boolean = false;
  @Trace positionMs: number = 0;
  @Trace durationMs: number = 0;
  /** 宽屏迷你播放器是否处于切歌/起播后的 5 秒歌曲信息展示窗口。 */
  @Trace miniPlayerTrackInfoVisible: boolean = true;
  /** 上一次刷新 positionMs 的时间；用于限制进度 UI 刷新频率。*/
  private lastUiPositionAt: number = 0;
  @Trace playMode: PlayModeType = PlayModeType.LIST;
  /** 播放倍速（0.5–2.0 七档）：全局持久化，由播放页倍速入口与拨盘调整。 */
  @Trace playbackSpeed: number = DEFAULT_PLAYBACK_SPEED;
  /** 可观察队列 id 快照，替代 queueVersion。*/
  @Trace queueIds: string[] = [];
  /** 接续成功后请求打开播放页的序号。*/
  @Trace continuationOpenPlayerRequestId: number = 0;
  /** 曲库内容版本号：歌曲数组被整体替换（导入/删除/同步）时自增，用于列表缓存失效。*/
  @Trace libraryVersion: number = 0;
  /** 歌单结构版本号：歌单增删改名或成员变化时自增，用于歌单相关缓存失效。*/
  @Trace playlistVersion: number = 0;
  /** NAS 连接数量变化序号：云同步刷新连接后驱动 Index 重算标签可见性。 */
  @Trace nasConnectionsSeq: number = 0;
  /** 屏蔽名单：命中这些 id 的歌曲不在列表与播放队列中出现。 */
  @Trace blocklistIds: string[] = [];
  @Trace isImporting: boolean = false;
  @Trace isSeeking: boolean = false;

  // ---- 音乐文件夹 ----
  /** 参与同步的音乐文件夹 URI 列表，持久化到 Preferences。*/
  @Trace musicFolderUris: string[] = [];
  @Trace musicFolderSyncing: boolean = false;
  /** 回前台/冷启动自动触发的文件夹同步；仅此时导入图标不显示 loading。 */
  @Trace musicFolderAutoSyncing: boolean = false;
  /** 当前正在同步的文件夹与整体进度，用于设置页展示。*/
  @Trace musicFolderSyncUri: string = '';
  @Trace musicFolderSyncIndex: number = 0;
  @Trace musicFolderSyncTotal: number = 0;
  /** 当前文件夹已处理/已扫描数量。*/
  @Trace musicFolderSyncProcessed: number = 0;
  @Trace musicFolderSyncScanned: number = 0;
  /** 当前文件夹同步前的歌曲数，以及本次已新增数量。*/
  @Trace musicFolderSyncBaseCount: number = 0;
  @Trace musicFolderSyncAddedCount: number = 0;
  /** 已开启自动同步的文件夹身份键（MusicFolderService.dedupKey）；默认关闭，回前台/冷启动时自动同步。 */
  @Trace musicFolderAutoSyncKeys: string[] = [];

  // ---- 设置 ----
  // 歌词字号不提供设置项，全应用统一使用大字号（见 LyricsPage.lineSize。

  // ---- 封面 ----
  /** 封面异步下载完成后自增，驱动列表/背景/播放页重新读取 coverPath。*/
  @Trace coverVersion: number = 0;
  /** 后台期间歌曲/封面变化后，回前台递增以通知可动画封面跳过推拉并立即同步。 */
  @Trace coverForegroundSyncSeq: number = 0;

  // ---- 歌词 ----
  @Trace lyricsLines: LyricsLine[] = [];
  @Trace currentLyricIndex: number = -1;
  /** 翻译显示开关：歌词页双行、宽屏迷你播放器、桌面歌词/播控中心/卡片是否显示译文。 */
  @Trace lyricsTranslationEnabled: boolean = true;
  /** 罗马音显示开关：歌词页、宽屏迷你播放器、桌面歌词/播控中心/卡片是否显示罗马音。 */
  @Trace lyricsRomajiEnabled: boolean = true;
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
  /** 用户主动清除歌词后置 true，确保空状态优先于残留加载态。*/
  @Trace lyricsCleared: boolean = false;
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
  private nasTabPageActiveProvider: () => boolean = (): boolean => false;
  private audio: AudioService = AudioService.getInstance();
  private storage: LibraryStorageService = LibraryStorageService.getInstance();
  private onlineLyricsService: OnlineLyricsService = OnlineLyricsService.getInstance();
  private lastSaveTime: number = 0;
  private backgroundCoverSongVersion: number = -1;
  private backgroundCoverPath: string = '';
  private backgroundCoverVersion: number = 0;
  private seekTimer: number = -1;
  private miniPlayerTrackInfoTimer: number = -1;
  private miniPlayerTrackInfoDeadline: number = 0;
  private libraryShuffle: LibraryShuffle = new LibraryShuffle();
  private songIndex: Map<string, number> = new Map<string, number>();
  private favoriteSetVersion: number = -1;
  private favoriteIdSet: Set<string> = new Set<string>();
  private playStatsController: PlayStatsController = new PlayStatsController(
    this.storage.data.stats, this.storage,
    (id: string) => this.songById(id),
    (songId: string) => {
      if (songId.length > 0) {
        this.cloudLibrary.pushSongMetaForSong(songId);
      } else {
        this.cloudLibrary.pushSongMeta();
      }
    },
    (countChanged: boolean) => {
      this.statsSort.onStatsChanged(countChanged);
    });
  private playbackProgress: PlaybackProgressController =
    new PlaybackProgressController(this.storage, this.buildPlaybackProgressHost());
  private consecutivePlayFailures: number = 0;
  private initializing: boolean = false;
  private notificationPermissionPending: Promise<boolean> | undefined = undefined;
  private releasePromise: Promise<void> | undefined = undefined;
  private cardCommands: CardCommandController = new CardCommandController(
    () => this.initialized,
    () => this.previousOrRestart(),
    () => this.nextTrack(),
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
    (id: string) => this.blocklist.isBlocklisted(id),
    (id: string) => this.songById(id));
  private queue: PlaybackQueue = new PlaybackQueue();
  private prefetchCloudNextEnabled: boolean = false;
  private readonly playbackHostContext: PlaybackHostContext = this.buildPlaybackHostContext();
  private readonly libraryHostContext: LibraryHostContext = this.buildLibraryHostContext();
  private readonly cloudHostContext: CloudHostContext = this.buildCloudHostContext();
  private readonly cloudUiHostContext: CloudUiHostContext = this.buildCloudUiHostContext();
  private readonly lyricsHostContext: LyricsHostContext = this.buildLyricsHostContext();
  private readonly hosts: PlayerHosts = buildPlayerHosts(this.playbackHostContext, this.libraryHostContext,
    this.cloudHostContext, this.cloudUiHostContext, this.lyricsHostContext);
  private readonly playbackPrefs: PlaybackPreferencesController =
    new PlaybackPreferencesController(this.storage, this.buildPlaybackPreferencesAudio(),
      this.hosts.playbackPreferences);
  private readonly statsSort: StatsSortScheduler = new StatsSortScheduler(this.hosts.statsSort);
  private readonly musicFolderAutoSync: MusicFolderAutoSyncScheduler =
    new MusicFolderAutoSyncScheduler(this.storage, this.hosts.musicFolderAutoSync);
  private readonly lyricsUiSignals: LyricsUiSignalController =
    new LyricsUiSignalController(this.hosts.lyricsUiSignals);
  private readonly nasPlayback: NasPlaybackController =
    new NasPlaybackController(this.buildNasPlaybackCache(), this.buildNasPlaybackAudio(),
      this.nasQueue, this.hosts.nasPlayback);
  private readonly continuationMetadata: ContinuationMetadataController =
    new ContinuationMetadataController(this.buildContinuationMetadataHost());
  private readonly songShareExport: SongShareExportController =
    new SongShareExportController(this.storage.data.songs, this.hosts.songShareExport);
  private readonly cloudUiBridge: CloudUiBridgeController =
    new CloudUiBridgeController(this.storage.data.songs, this.hosts.cloudUiBridge);

  readonly lyrics: LyricsController =
    new LyricsController(this.storage.data.lyrics, this.storage.data.imports, this.onlineLyricsService,
      this.buildLyricsPlaybackOutput(), this.hosts.lyrics);
  readonly libraryMutation: LibraryMutationController = new LibraryMutationController(
    this.storage.data.songs, this.storage.data.cloudAudio, this.storage, this.audio,
    this.hosts.libraryMutation);
  readonly blocklist: BlocklistController = new BlocklistController(
    this.storage.data.blocklist, this.storage.data.status, this.storage, this.audio, this.hosts.blocklist);
  readonly covers: CoverController = new CoverController(
    this.storage.data.songs, this.storage.data.cover, this.storage, this.audio, this.hosts.cover);
  readonly importer: ImportController =
    new ImportController(this.storage.data.songs, this.storage.data.imports, this.hosts.importHost);
  readonly nasLibraryController: NasImportController =
    new NasImportController(this.importer, this.hosts.nasImport);
  @Trace readonly nasTabController: NasImportController =
    new NasImportController(this.importer,
      gateNasImportHostToNasTab(this.hosts.nasImport, (): boolean => this.isNasTabPageActive()),
      REMOTE_TAB_TEMP_DIR_NAME, true);
  readonly musicFolderSyncController: MusicFolderSyncController = new MusicFolderSyncController(
    this.storage.data.songs, this.storage.data.imports, this.storage.data.lyrics,
    this.storage.data.cloudAudio, this.storage, this.importer, this.hosts.musicFolderSync);
  readonly musicFolderRegistry: MusicFolderListController = new MusicFolderListController(this.storage, this.hosts.musicFolderRegistry);
  readonly playlistController: PlaylistController = new PlaylistController(
    this.storage.data.playlists, this.storage.data.status, this.storage, this.storage, this.hosts.playlist);
  readonly cloudAudio: CloudAudioController = new CloudAudioController(
    this.storage.data.songs, this.storage.data.cloudAudio, this.storage, this.hosts.cloudAudio);
  readonly cloudCovers: CloudCoverController = new CloudCoverController(
    this.storage.data.songs, this.storage.data.cover, this.audio, this.covers, this.hosts.cloudCover);
  readonly cloudLibrary: CloudLibraryController = new CloudLibraryController(
    this.storage.data.songs, this.storage.data.playlists, this.storage.data.cover, this.storage,
    this.hosts.cloudLibrary, this.playStatsController, this.playlistController,
    this.cloudAudio, this.cloudCovers, this.blocklist, this.covers, this.lyrics, this.libraryMutation);
  private readonly playbackLoudness: PlaybackLoudnessController = new PlaybackLoudnessController({
    scanLocal: (filePath: string): Promise<LocalLoudnessResult | undefined> =>
      resolveLocalLoudness(filePath),
    isScanResultCurrent: (songId: string, key: string): boolean =>
      this.isPlaybackScanResultCurrent(songId, key),
    applyLoudness: (songId: string, result: LocalLoudnessResult): void =>
      this.applyPlaybackLoudness(songId, result)
  });
  private readonly loudnessCalibration: LoudnessCalibrationController = new LoudnessCalibrationController({
    scanLocal: (filePath: string): Promise<LocalLoudnessResult | undefined> =>
      resolveLocalLoudness(filePath),
    isScanResultCurrent: (songId: string, key: string): boolean =>
      this.isPlaybackScanResultCurrent(songId, key),
    applyLoudness: (songId: string, result: LocalLoudnessResult): void =>
      this.applyPlaybackLoudness(songId, result),
    onProgress: (processed: number, total: number, running: boolean): void => {
      this.loudnessCalibrationRunning = running;
      this.loudnessCalibrationProcessed = processed;
      this.loudnessCalibrationTotal = total;
    },
    onFinished: (): void => {
      this.loudnessCalibrationProcessed = 0;
      this.loudnessCalibrationTotal = 0;
      this.showToast(I18n.t('loudness_calibrate_done'), TOAST_DEFAULT_MS);
    }
  });
  @Trace readonly continuationAuthPrompt: ContinuationAuthPromptState = new ContinuationAuthPromptState();
  readonly continuation: ContinuationController = new ContinuationController(
    this.hosts.continuation, this.continuationMatcher, this.blocklist, this.cloudAudio,
    this.cloudLibrary, this.continuationAuthPrompt);
  readonly trackNumbers: TrackNumberController = new TrackNumberController(
    this.storage.data.songs, () => this.songs, () => this.bumpLibraryVersion());

  private handleNasConnectionRemoved(connectionId: string): void {
    void this.nasPlayback.stopForRemovedConnection(connectionId).then((stopped: boolean) => {
      if (!stopped) {
        return;
      }
      this.selectFirstVisibleSongIfNeeded();
    }).catch((err: BusinessError) => {
      noteFailure('Player', 'stop online playback for removed NAS connection', err);
      this.selectFirstVisibleSongIfNeeded();
    });
  }

  private buildNasPlaybackCache(): NasPlaybackCoverCache {
    const cache: NasPlaybackCoverCache = {
      saveNasCover: (id: string, pixelMap: image.PixelMap): Promise<string> =>
        this.storage.data.cover.saveNasCover(id, pixelMap)
    };
    return cache;
  }

  private buildContinuationMetadataHost(): ContinuationMetadataHost {
    const host: ContinuationMetadataHost = {
      resolveSource: (connectionId: string, remotePath: string): Promise<NasStreamSource | undefined> =>
        this.nasTabController.resolveStreamSource(connectionId, remotePath),
      saveCover: (songId: string, pixelMap: image.PixelMap): Promise<string> =>
        this.saveNasCover(songId, pixelMap),
      currentNasSong: (): Song | undefined => this.nasSong,
      onMetadataApplied: (song: Song): void => {
        this.applyContinuationMetadataToUi(song);
      }
    };
    return host;
  }

  /** 接续恢复的在线歌曲元数据/封面到达：克隆替换刷新 V2 页面、封面版本与播控中心，并重试在线歌词。 */
  private applyContinuationMetadataToUi(song: Song): void {
    this.nasSong = cloneNasSong(song);
    this.nasPlayback.notifyNasCoverChanged();
    this.audio.refreshMetadata();
    if (this.lyricsLines.length === 0 && !this.lyricsLoading) {
      this.lyrics.clearNasLyricsMiss(song.id);
      this.lyrics.ensureLyricsForCurrent();
    }
  }

  private buildNasPlaybackAudio(): NasPlaybackAudio {
    const audio: NasPlaybackAudio = {
      setFavoriteState: (favorite: boolean): void => {
        this.audio.setFavoriteState(favorite);
      },
      loadNasStream: (song: Song, source: NasStreamSource, autoPlay: boolean,
        startPosition: number): Promise<void> =>
        this.audio.loadNasStream(song, source, autoPlay, startPosition),
      stop: (): Promise<void> => this.audio.stop(),
      invalidatePlayerCallbacks: (): void => {
        this.audio.invalidatePlayerCallbacks();
      }
    };
    return audio;
  }

  private buildPlaybackPreferencesAudio(): PlaybackPreferencesAudio {
    const audio: PlaybackPreferencesAudio = {
      setLoopMode: (mode: PlayModeType): void => {
        this.audio.setLoopMode(mode);
      },
      setSpeed: (speed: number): void => {
        this.audio.setSpeed(speed);
      },
      setVolumeBalance: (enabled: boolean, song: Song | undefined): void => {
        this.audio.setVolumeBalance(enabled, song);
      },
      setPlayWithOtherApps: (enabled: boolean): void => {
        this.audio.setPlayWithOtherApps(enabled);
      },
      setDesktopLyricEnabled: (enabled: boolean): void => {
        this.audio.setDesktopLyricEnabled(enabled);
      },
      isDesktopLyricSupported: (): Promise<boolean | undefined> => this.audio.isDesktopLyricSupported()
    };
    return audio;
  }

  private buildLyricsPlaybackOutput(): LyricsPlaybackOutput {
    const output: LyricsPlaybackOutput = {
      setLyrics: (lyric: string, singleLine: string, nextLine: string = '',
        translation: string = '', romaji: string = '', desktopText: string = ''): void => {
        this.audio.setLyrics(lyric, singleLine, nextLine, translation, romaji, desktopText);
      },
      updateLyricLine: (singleLine: string, nextLine: string = '',
        translation: string = '', romaji: string = '', desktopText: string = ''): void => {
        this.audio.updateLyricLine(singleLine, nextLine, translation, romaji, desktopText);
      }
    };
    return output;
  }

  private buildPlaybackHostContext(): PlaybackHostContext {
    const ctx: PlaybackHostContext = {
      hasUiContext: (): boolean => this.uiContext !== undefined,
      isInitialized: (): boolean => this.initialized,
      isPlaying: (): boolean => this.isPlaying,
      showToast: (message: string, durationMs: number = TOAST_DEFAULT_MS): void => {
        this.showToast(message, durationMs);
      },
      currentSong: (): Song | undefined => this.currentSong(),
      getSongs: (): Song[] => this.songs,
      songAt: (index: number): Song => this.songs[index],
      indexOfId: (id: string): number => this.indexOfId(id),
      getCurrentIndex: (): number => this.currentIndex,
      setCurrentIndex: (index: number): void => {
        this.applyCurrentIndex(index);
      },
      getPlayMode: (): PlayModeType => this.playMode,
      getPlaybackSpeed: (): number => this.playbackSpeed,
      getPositionMs: (): number => this.positionMs,
      getQueueSignature: (): string => this.queue.ids.join('\u0001'),
      bumpQueueVersion: (): void => {
        this.queueIds = this.queue.ids.slice();
      },
      playIndex: (index: number): void => this.playIndex(index),
      seekTo: (positionMs: number): void => this.seekTo(positionMs),
      isBlocklisted: (id: string): boolean => this.blocklist.isBlocklisted(id),
      pause: (): void => this.pause(),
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
        this.playbackProgress.resetForSong(song.id);
        this.playbackPrefs.applyContinuationPlaybackSpeed(speed);
        this.audio.load(song, playing, positionMs);
        this.audio.setFavoriteState(this.isFavorite(song.id));
        this.restartMiniPlayerTrackInfoWindow();
        this.lyrics.loadLyrics(song, false);
        this.covers.ensureCover(song, true);
        this.saveProgress();
        this.continuationOpenPlayerRequestId = Date.now();
      },
      nasConnections: (): NasConnection[] => this.nasTabController.connections,
      refreshNasBrowseConnections: (): NasConnection[] => {
        this.nasTabController.refreshConnections();
        return this.nasTabController.connections;
      },
      probeNasConnection: (connectionId: string): Promise<NasProbeOutcome> =>
        this.nasTabController.probeConnectionAccess(connectionId),
      saveNasCredential: (connection: NasConnection, username: string, password: string):
        Promise<NasConnection | undefined> =>
        this.nasTabController.saveAuthCredential(connection, username, password),
      restoreNasPlayback: (song: Song, positionMs: number, playing: boolean, speed: number): void => {
        this.playbackPrefs.applyContinuationPlaybackSpeed(speed);
        this.nasPlayback.restoreNasPlayback(song, positionMs, playing);
        this.continuationOpenPlayerRequestId = Date.now();
        this.continuationMetadata.request(song);
      },
      rebuildShuffleOrder: (): void => {
        this.libraryShuffle.rebuild(this.songs.length, this.currentIndex);
      },
      invalidateQueueShuffle: (): void => {
        this.queue.invalidateShuffle();
      },
      setPlayModeState: (mode: PlayModeType): void => {
        this.playMode = mode;
      },
      setPlaybackSpeedState: (speed: number): void => {
        this.playbackSpeed = speed;
      },
      getVolumeBalance: (): boolean => this.volumeBalance,
      setVolumeBalanceState: (enabled: boolean): void => {
        this.volumeBalance = enabled;
      },
      getPlayWithOtherApps: (): boolean => this.playWithOtherApps,
      setPlayWithOtherAppsState: (enabled: boolean): void => {
        this.playWithOtherApps = enabled;
      },
      getDesktopLyricEnabled: (): boolean => this.desktopLyricEnabled,
      setDesktopLyricEnabledState: (enabled: boolean): void => {
        this.desktopLyricEnabled = enabled;
      },
      setDesktopLyricSupportedState: (supported: boolean): void => {
        this.desktopLyricSupported = supported;
      },
      getSortMode: (): SongSortMode => this.sortMode,
      applySort: (persist: boolean): void => {
        this.applySort(persist);
      },
      bumpLibraryVersion: (): void => {
        this.bumpLibraryVersion();
      },
      getNasSong: (): Song | undefined => this.nasSong,
      setNasSongState: (song: Song | undefined): void => {
        if (song === undefined || (this.nasSong !== undefined && this.nasSong.id !== song.id)) {
          this.continuationMetadata.cancel();
        }
        this.nasSong = song;
      },
      bumpNasQueueVersion: (): void => {
        this.nasQueueVersion++;
      },
      bumpBackgroundSongVersion: (): void => {
        this.backgroundSongVersion++;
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
      setSeeking: (seeking: boolean): void => {
        this.isSeeking = seeking;
      },
      bumpPlayRequestGeneration: (): void => {
        this.playRequestGeneration++;
      },
      notifyPlaybackStarted: (): void => {
        this.restartMiniPlayerTrackInfoWindow();
      },
      setQueueRemovedAt: (index: number): void => {
        this.queue.removedAt = index;
      },
      resetPlayFailures: (): void => {
        this.consecutivePlayFailures = 0;
      },
      resetLyrics: (): void => {
        this.lyrics.resetState(false);
      },
      loadLyrics: (song: Song, force: boolean): Promise<void> => this.lyrics.loadLyrics(song, force),
      bumpCoverVersionNow: (): void => {
        this.bumpRevision(RevisionDomain.COVER);
      },
      isNasSelfSignedTls: (connectionId: string): boolean => this.nasTabController.isSelfSignedTls(connectionId),
      resolveNasStreamSource: (connectionId: string, remotePath: string): Promise<NasStreamSource | undefined> =>
        this.nasTabController.resolveStreamSource(connectionId, remotePath),
      isNonWifiConnected: (): Promise<boolean> => NetworkState.isNonWifiConnected()
    };
    return ctx;
  }

  private buildLibraryHostContext(): LibraryHostContext {
    const ctx: LibraryHostContext = {
      getContext: (): common.UIAbilityContext | undefined => this.context,
      getUiContext: (): UIContext | undefined => this.uiContext,
      showToast: (message: string, durationMs: number = TOAST_DEFAULT_MS): void => {
        this.showToast(message, durationMs);
      },
      isNasTabPageActive: (): boolean => this.isNasTabPageActive(),
      cloudAccountLoggedIn: (): boolean => this.cloudAccountLoggedIn(),
      isInitialized: (): boolean => this.initialized,
      isImporting: (): boolean => this.isImporting,
      isMusicFolderSyncing: (): boolean => this.musicFolderSyncing,
      isPlaying: (): boolean => this.isPlaying,
      isFavorite: (id: string): boolean => this.isFavorite(id),
      getSongs: (): Song[] => this.songs,
      setSongs: (songs: Song[]): void => {
        this.songs = songs;
      },
      getPlaylists: (): Playlist[] => this.playlists,
      setPlaylists: (playlists: Playlist[]): void => {
        this.playlists = playlists;
      },
      songById: (id: string): Song | undefined => this.songById(id),
      currentSong: (): Song | undefined => this.currentSong(),
      indexOfId: (id: string): number => this.indexOfId(id),
      firstVisibleSongIndex: (): number => this.firstVisibleSongIndex(),
      selectFirstVisibleSongIfNeeded: (): void => this.selectFirstVisibleSongIfNeeded(),
      rebuildSongIndex: (): void => {
        this.rebuildSongIndex();
      },
      setSongIndexEntry: (id: string, index: number): void => {
        this.songIndex.set(id, index);
      },
      notifyMissingSongs: (count: number): void => this.notifyMissingSongs(count),
      rebuildAndPersistPlaylistSongIds: (): void => {
        this.playlistController.rebuildAndPersistPlaylistSongIds();
      },
      removeIdsFromPlaylists: (ids: string[]): void => {
        this.playlistController.removeIdsFromPlaylists(ids);
      },
      removeSongs: (ids: string[]): Promise<void> => this.libraryMutation.removeSongs(ids),
      removeSongsForMusicFolderSync: (ids: string[]): Promise<void> =>
        this.libraryMutation.removeSongsForMusicFolderSync(ids),
      nextVisibleIndexIn: (songs: Song[], startIndex: number): number =>
        nearestVisibleIndex(songs, this.blocklistIds, this.isCloudSongsHidden(), startIndex),
      isCloudSyncEnabled: (): boolean => cloudTableSyncService.isEnabled(),
      publishImportedSong: (song: Song): void => {
        this.libraryMutation.publishImportedSong(song);
      },
      applySort: (persist: boolean): void => {
        this.applySort(persist);
      },
      bumpLibraryVersion: (): void => {
        this.bumpLibraryVersion();
      },
      getCurrentIndex: (): number => this.currentIndex,
      setCurrentIndex: (index: number): void => {
        this.applyCurrentIndex(index);
      },
      getPlaylistVersion: (): number => this.playlistVersion,
      bumpPlaylistVersion: (): void => {
        this.bumpPlaylistVersion();
      },
      applyBlocklistStatesToNewSongs: (): void => {
        this.blocklist.applyBlocklistStatesToNewSongs();
      },
      setAudioFavoriteState: (favorite: boolean): void => {
        this.audio.setFavoriteState(favorite);
      },
      getBlocklistIds: (): string[] => this.blocklistIds,
      setBlocklistIds: (ids: string[]): void => {
        this.blocklistIds = ids;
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
        this.queueIds = ids.slice();
      },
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
      nextTrack: (): void => this.nextTrack(),
      nextPlayableIndex: (index: number, step: number): number =>
        this.playbackNavigator.nextPlayableIndex(index, step),
      audioStop: (): Promise<void> => this.audio.stop(),
      isBlocklisted: (id: string): boolean => this.blocklist.isBlocklisted(id),
      saveProgress: (): void => {
        this.saveProgress();
      },
      resetLyrics: (): void => {
        this.lyrics.resetState(false);
      },
      loadLyricsFromCache: (song: Song): void => {
        this.lyrics.loadLyricsFromCache(song);
      },
      recomputeLyricsSourceSignature: (): void => {
        this.recomputeLyricsSourceSignature();
      },
      bumpCoverVersion: (): void => {
        this.cloudCovers.bumpCoverVersion();
      },
      getCloudCoverForSong: (song: Song): CoverFileRow | undefined => this.cloudCovers.cloudCoverForSong(song),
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
      pushPlaylistToCloud: (playlist: Playlist): Promise<void> => this.cloudLibrary.pushPlaylistToCloud(playlist),
      markPlaylistMembershipPending: (playlistId: string): void =>
        this.cloudLibrary.markPlaylistMembershipPending(playlistId),
      removePlaylistFromCloud: (id: string): Promise<void> => this.cloudLibrary.removePlaylistFromCloud(id),
      localCloudPlaylists: (): Playlist[] => this.cloudLibrary.localCloudPlaylists(),
      reloadPlaylistsFromCloud: (): Promise<void> => this.cloudLibrary.reloadPlaylistsFromCloud(),
      forceUploadNasConnections: (): Promise<number> =>
        this.nasLibraryController.forceUploadConnections(),
      buildSongMetaRows: (): SongMetaRow[] => this.cloudLibrary.buildSongMetaRows(),
      markNasConnectionsPending: (ids: string[]): void => {
        this.cloudLibrary.markNasConnectionsPending(ids);
      },
      removeNasConnectionState: (id: string): void => {
        this.cloudLibrary.onNasConnectionRemoved(id);
        this.handleNasConnectionRemoved(id);
      },
      clearCloudStatusForKeys: (keys: string[]): void => {
        this.cloudLibrary.clearCloudStatusForKeys(keys);
      },
      autoUploadImportedSongs: (songs: Song[]): void => {
        this.cloudAudio.autoUploadImportedSongs(songs);
      },
      requestNotificationPermission: (): Promise<boolean> => this.requestNotificationPermission(),
      setMusicFolderSyncing: (syncing: boolean): void => {
        this.musicFolderSyncing = syncing;
      },
      getMusicFolderUris: (): string[] => this.musicFolderUris,
      setMusicFolderUris: (uris: string[]): void => {
        this.musicFolderUris = uris;
      },
      setMusicFolderSyncUri: (uri: string): void => {
        this.musicFolderSyncUri = uri;
      },
      getMusicFolderSyncIndex: (): number => this.musicFolderSyncIndex,
      setMusicFolderSyncIndex: (index: number): void => {
        this.musicFolderSyncIndex = index;
      },
      getMusicFolderSyncTotal: (): number => this.musicFolderSyncTotal,
      setMusicFolderSyncTotal: (total: number): void => {
        this.musicFolderSyncTotal = total;
      },
      setMusicFolderSyncProcessed: (processed: number): void => {
        this.musicFolderSyncProcessed = processed;
      },
      setMusicFolderSyncScanned: (scanned: number): void => {
        this.musicFolderSyncScanned = scanned;
      },
      getMusicFolderSyncBaseCount: (): number => this.musicFolderSyncBaseCount,
      setMusicFolderSyncBaseCount: (count: number): void => {
        this.musicFolderSyncBaseCount = count;
      },
      getMusicFolderSyncAddedCount: (): number => this.musicFolderSyncAddedCount,
      setMusicFolderSyncAddedCount: (count: number): void => {
        this.musicFolderSyncAddedCount = count;
      },
      getMusicFolderSyncStartedAt: (): number => this.musicFolderSyncStartedAt,
      setMusicFolderSyncStartedAt: (value: number): void => {
        this.musicFolderSyncStartedAt = value;
      },
      getMusicFolderSyncProgressAt: (): number => this.musicFolderSyncProgressAt,
      setMusicFolderSyncProgressAt: (value: number): void => {
        this.musicFolderSyncProgressAt = value;
      },
      getMusicFolderSyncSession: (): number => this.musicFolderSyncSession,
      setMusicFolderSyncSession: (session: number): void => {
        this.musicFolderSyncSession = session;
      },
      syncMusicFolder: (uri: string, showToast: boolean): Promise<void> =>
        this.musicFolderSyncController.syncMusicFolder(uri, showToast),
      recoverStaleFolderState: (now: number): void => {
        this.recoverStaleFolderState(now);
      },
      setImporting: (importing: boolean): void => {
        this.isImporting = importing;
      },
      getMusicFolderAutoSyncKeys: (): string[] => this.musicFolderAutoSyncKeys,
      setMusicFolderAutoSyncKeys: (keys: string[]): void => {
        this.musicFolderAutoSyncKeys = keys;
      },
      setFolderAutoSyncing: (syncing: boolean): void => {
        this.musicFolderAutoSyncing = syncing;
      },
      syncMusicFoldersAuto: (uris: string[]): Promise<void> => this.musicFolderSyncController.syncMusicFoldersAuto(uris),
      prepareLyricsForSave: (song: Song): Promise<string> => this.lyrics.prepareLyricsForSave(song)
    };
    return ctx;
  }

  private buildCloudUiHostContext(): CloudUiHostContext {
    const ctx: CloudUiHostContext = {
      scheduleCloudSyncChanged: (): void => {
        this.cloudLibrary.scheduleCloudSyncChanged();
      },
      onCloudSyncCompleted: (): void => {
        this.lyrics.onCloudSyncCompleted();
      },
      refreshNasImportConnections: (): void => {
        this.nasLibraryController.refreshConnections();
      },
      getNasConnectionCount: (): number => this.nasTabController.connections.length,
      refreshNasBrowseConnections: (): void => {
        this.nasTabController.refreshConnections();
      },
      bumpNasConnectionsSeq: (): void => {
        this.nasConnectionsSeq++;
      },
      onCloudSyncSucceeded: (syncedTables: string[]): void => {
        this.cloudLibrary.onCloudSyncSucceeded(syncedTables);
      },
      onCloudSyncFailed: (failedTables: string[]): void => {
        this.cloudLibrary.onCloudSyncFailed(failedTables);
      },
      updateSyncBadge: (): void => {
        this.cloudLibrary.updateSyncBadge();
      },
      setAudioWifiOnlyEnabled: (enabled: boolean): void => {
        this.audioWifiOnlyEnabled = enabled;
      },
      setAutoUploadImportedEnabled: (enabled: boolean): void => {
        this.autoUploadImportedEnabled = enabled;
      },
      refreshSourceFilterAvailable: (): void => {
        this.cloudLibrary.refreshSourceFilterAvailable();
      },
      pullPlaylistsFromCloud: (): Promise<void> => this.cloudLibrary.pullPlaylistsFromCloud(),
      syncCloudAudioAndReconcile: (): Promise<void> => this.cloudLibrary.syncCloudAudioAndReconcile(),
      cloudAccountLoggedIn: (): boolean => this.cloudAccountLoggedIn(),
      refreshCloudFileStatusFromDb: (): Promise<void> => this.cloudLibrary.refreshCloudFileStatusFromDb(),
      isRestoringLibrary: (): boolean => this.cloudLibrary.isRestoringLibrary(),
      pushSongMeta: (): void => {
        this.cloudLibrary.pushSongMeta();
      },
      pushSongCovers: (force: boolean = false): void => {
        this.cloudCovers.pushSongCovers(force);
      }
    };
    return ctx;
  }

  private buildCloudHostContext(): CloudHostContext {
    const ctx: CloudHostContext = {
      getContext: (): common.UIAbilityContext | undefined => this.context,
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
      getNasConnectionIds: (): string[] => this.nasTabController.connections.map(
        (connection: NasConnection): string => connection.id),
      getCloudLibraryAvailable: (): boolean => this.cloudLibraryAvailable,
      setCloudLibraryAvailable: (available: boolean): void => {
        this.cloudLibraryAvailable = available;
        appUiState.cloudLibraryAvailable = available;
      },
      getCloudBadge: (): CloudBadgeUiState => this.cloudBadge,
      setCloudBadge: (state: CloudBadgeUiState): void => {
        this.cloudBadge = state;
      },
      setCloudAudioCount: (count: number): void => {
        this.cloudAudioCount = count;
        appUiState.cloudAudioCount = count;
      },
      setCloudAudioBytes: (bytes: number): void => {
        this.cloudAudioBytes = bytes;
        appUiState.cloudAudioBytes = bytes;
      },
      bumpLibraryVersion: (): void => {
        this.bumpLibraryVersion();
      },
      selectFirstVisibleSongIfNeeded: (): void => this.selectFirstVisibleSongIfNeeded(),
      bumpPlaylistVersion: (): void => {
        this.bumpPlaylistVersion();
      },
      songById: (id: string): Song | undefined => this.songById(id),
      currentSong: (): Song | undefined => this.currentSong(),
      indexOfId: (id: string): number => this.indexOfId(id),
      rebuildSongIndex: (): void => {
        this.rebuildSongIndex();
      },
      mergeCloudPlayCounts: (metas: SongMetaRow[]): boolean => this.mergeCloudPlayCounts(metas),
      mergeCloudLoudness: (metas: SongMetaRow[]): boolean => this.mergeCloudLoudness(metas),
      removeCloudOnlyEntries: (ids: string[]): Promise<void> => this.libraryMutation.removeCloudOnlyEntries(ids),
      invalidateAccountCache: (): void => {
        PLAYER_RUNTIME_STATE.accountStateValid = false;
      },
      bumpCoverVersionNow: (): void => {
        this.bumpRevision(RevisionDomain.COVER);
      },
      getCloudAudioBusy: (): boolean => this.cloudAudioBusy,
      setCloudAudioBusy: (busy: boolean): void => {
        this.cloudAudioBusy = busy;
      },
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
      buildSongMetaRowsForSongs: (songs: Song[]): SongMetaRow[] =>
        this.cloudLibrary.buildSongMetaRows(songs),
      pushSongMetaForSong: (songId: string): void => {
        this.cloudLibrary.pushSongMetaForSong(songId);
      },
      prepareCoversForPublish: (songs: Song[]): Promise<CoverFileRow[]> =>
        this.cloudCovers.prepareCoversForPublish(songs),
      commitCoversForPublish: (rows: CoverFileRow[]): Promise<boolean> =>
        this.cloudCovers.commitCoversForPublish(rows),
      pushSongCovers: (force: boolean = false): void => {
        this.cloudCovers.pushSongCovers(force);
      }
    };
    return ctx;
  }

  private buildLyricsHostContext(): LyricsHostContext {
    const ctx: LyricsHostContext = {
      getSongs: (): Song[] => this.songs,
      getCurrentIndex: (): number => this.currentIndex,
      currentSong: (): Song | undefined => this.currentSong(),
      getPositionMs: (): number => this.positionMs,
      getDurationMs: (): number => this.durationMs,
      getContext: (): common.UIAbilityContext | undefined => this.context,
      showToast: (message: string, durationMs: number = TOAST_DEFAULT_MS): void => {
        this.showToast(message, durationMs);
      },
      getLyricsLines: (): LyricsLine[] => this.lyricsLines,
      getCurrentLyricIndex: (): number => this.currentLyricIndex,
      isLyricsTranslationVisible: (): boolean => this.lyricsTranslationEnabled,
      isLyricsRomajiVisible: (): boolean => this.lyricsRomajiEnabled,
      indexOfId: (songId: string): number => this.indexOfId(songId),
      setLyricsLines: (lines: LyricsLine[]): void => {
        this.lyricsLines = lines;
        this.lyricsUiSignals.markDirtyIfBackgrounded();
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
      recomputeLyricsSourceSignature: (): void => {
        this.recomputeLyricsSourceSignature();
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
      setExternalLyricsUri: (uri: string): void => {
        this.externalLyricsUri = uri;
      },
      setExternalLyricsFileName: (fileName: string): void => {
        this.externalLyricsFileName = fileName;
      },
      bumpExternalLyricsSeq: (): void => {
        this.externalLyricsSeq++;
      },
      bumpLyricsRecenterSeq: (): void => {
        this.lyricsRecenterSeq++;
      },
      bumpLyricsRebuildSeq: (): void => {
        this.lyricsRebuildSeq++;
      }
    };
    return ctx;
  }

  private recoverStaleFolderState(now: number): void {
    this.musicFolderRegistry.recoverStalePicker(now);
    this.musicFolderSyncController.recoverStaleSync(now);
  }
  private musicFolderSyncStartedAt: number = 0;
  private musicFolderSyncProgressAt: number = 0;
  private musicFolderSyncSession: number = 0;

  @Trace audioWifiOnlyEnabled: boolean = true;
  @Trace autoUploadImportedEnabled: boolean = true;
  @Trace cloudAudioBusy: boolean = false;
  /** 云端管理上传时当前正在处理的歌曲 ID。*/
  @Trace cloudAudioUploadingSongId: string = '';
  /** 云端管理多选下载中尚未完成的歌曲 ID。*/
  @Trace cloudAudioDownloadingIds: string[] = [];
  /** 云角标整体快照；歌曲/歌单角标都从这里读取。*/
  @Trace cloudBadge: CloudBadgeUiState = new CloudBadgeUiState();
  /** 云端曲库/云功能是否可用；可用时显示全部/本地/云端来源切换。*/
  @Trace cloudLibraryAvailable: boolean = false;
  /** 云端音频行统计；设置页“云端管理”直接读取。*/
  @Trace cloudAudioCount: number = 0;
  @Trace cloudAudioBytes: number = 0;
  /** 另存为时正在联网获取歌词，用于界面加载遮罩。*/
  @Trace saveAsPreparingLyrics: boolean = false;
  private playRequestGeneration: number = 0;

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
    this.initPlatformServices(context);
    try {
      const songsOk: boolean = this.initializeLibraryState(context);
      this.attachCloudListeners();
      this.restoreSortAndPlaybackSettings();
      this.initFolderAndSourceState();
      this.initMusicServer();
      this.restoreLastSession();
      this.attachAudioSession(context);
      this.initialized = true;
      this.scheduleDeferredWork(songsOk);
    }
    catch (err) {
      this.initialized = false;
      this.musicFolderAutoSync.clearPending();
      Logger.error('PlayerVM',
        `init failed: ${(err as BusinessError).message} cloudStateLoaded=${cloudTableSyncService.isStateLoaded()}`);
    }
    finally {
      this.initializing = false;
    }
  }

  // ---- init 步骤：语句顺序与 init 拆分前逐字一致，全部同步执行，异常交由 init 的 try/catch 处理 ----

  /** 通知/后台任务/账号初始化与云同步开关缓存（只依赖 preferences，在曲库加载之前）。 */
  private initPlatformServices(context: common.UIAbilityContext): void {
    importSyncNotificationService.init(context);
    cloudTransferNotificationService.init(context);
    nasTransferNotificationService.init(context);
    backgroundTaskCoordinator.init(context);
    AccountService.init(context);
    // 云同步开关只依赖 preferences：先于曲库初始化加载，避免任一曲库步骤抛异常导致状态被跳过。
    cloudTableSyncService.loadAndApplyCachedState(context);
  }

  /** 加载曲库与歌单并建立索引；返回歌曲是否读取成功。 */
  private initializeLibraryState(context: common.UIAbilityContext): boolean {
    this.storage.init(context);
    gripState.start();
    ShareService.cleanup(context);
    this.songs = this.storage.data.songs.loadSongs();
    const songsOk: boolean = !this.storage.data.songs.didSongsLoadFail();
    Logger.info('LibraryStartup',
      `loaded songs=${this.songs.length} loadFailed=${!songsOk}`);
    if (songsOk) {
      this.covers.normalizeCoverPaths();
    }
    this.rebuildSongIndex();
    this.playlists = this.storage.data.playlists.loadPlaylists();
    const playlistsOk: boolean = !this.storage.data.playlists.didPlaylistsLoadFail();
    if (songsOk && playlistsOk) {
      this.playlistController.prunePlaylists();
      this.playlistController.ensureAndNormalizeFavoritesPlaylist(true);
    }
    else {
      // 读取失败时只保证内存里有收藏入口，绝不把空数据写回偏好。
      this.playlistController.ensureAndNormalizeFavoritesPlaylist(false);
    }
    this.playlistController.migratePlaylistIdsIfNeeded(playlistsOk);
    this.bumpPlaylistVersion();
    this.rebuildSongIndex();
    this.playlistController.loadAndBackfillMemberships();
    this.cloudCovers.initQueue();
    return songsOk;
  }

  /** 注册云同步/状态/曲库变更监听，并触发启动时的云端拉取与封面推送。 */
  private attachCloudListeners(): void {
    this.cloudUiBridge.attachListeners();
    this.syncNasConnectionsOnStartup();
  }

  /** 启动补同步 NAS 表，把上次未上传的连接修改/删除墓碑补上。 */
  private syncNasConnectionsOnStartup(): void {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined || !cloudTableSyncService.isEnabled() || !AccountService.load().isLoggedIn()) {
      return;
    }
    cloudTableSyncService.syncNow(context, relationalStore.SyncMode.SYNC_MODE_TIME_FIRST,
      [TABLE_NAS_CONNECTIONS]).catch((err: BusinessError) => {
      noteFailure('PlayerVM', 'startup NAS connections sync', err);
    });
  }

  /** 恢复播放统计、排序与播放偏好。 */
  private restoreSortAndPlaybackSettings(): void {
    this.loadPlayStats();
    this.sortMode = sortModeFromNumber(this.storage.getNumber('sortMode', SongSortMode.ADDED_AT));
    this.sortAscending = this.storage.getBoolean('sortAsc', false);
    this.volumeBalance = this.storage.getBoolean('volumeBalance', false);
    this.desktopLyricEnabled = this.storage.getBoolean(DESKTOP_LYRIC_ENABLED_KEY, false);
    this.lyricsTranslationEnabled = this.storage.getBoolean(LYRICS_TRANSLATION_ENABLED_KEY, true);
    this.lyricsRomajiEnabled = this.storage.getBoolean(LYRICS_ROMAJI_ENABLED_KEY, true);
    this.playWithOtherApps = this.storage.getBoolean(PLAY_WITH_OTHER_APPS_KEY, false);
    if (!this.storage.getBoolean('sortNewestFirstMigrated', false)) {
      this.sortAscending = false;
      this.storage.putBoolean('sortAsc', false);
      this.storage.putBoolean('sortNewestFirstMigrated', true);
    }
    this.applySort(false);
    this.playMode = modeFromNumber(this.storage.getNumber('playMode', PlayModeType.LIST));
    const savedPlaybackSpeed: number = this.storage.getNumber(PLAYBACK_SPEED_KEY, DEFAULT_PLAYBACK_SPEED);
    this.playbackSpeed = isPlaybackSpeedSupported(savedPlaybackSpeed)
      ? savedPlaybackSpeed : DEFAULT_PLAYBACK_SPEED;
  }

  /** 音乐文件夹、NAS 连接、自动同步键、直连音源授权与屏蔽名单。 */
  private initFolderAndSourceState(): void {
    // 版本兼容保留（后续删除）：启动时强制迁移 folder/autoSync 旧 Preferences 键到新键。
    this.musicFolderRegistry.initialize();
    if (this.context !== undefined) {
      this.nasTabController.ensureOpen();
    }
    this.musicFolderAutoSyncKeys = this.musicFolderAutoSync.loadKeys();
    const directSongs: Song[] = this.songs.filter((song: Song): boolean =>
      !song.cloudOnly && !this.storage.data.songs.isOwnedAudioPath(song.filePath));
    if (directSongs.length > 0) {
      void SongSourceService.activateSongs(directSongs);
    }
    Logger.info('LibraryStartup', `musicFolderUris=${this.musicFolderUris.length}`);
    this.blocklist.initialize();
  }

  /** 本地音乐 Web 服务器：注入宿主能力（服务器开关不持久化，启动默认关闭；低功耗偏好按保存值恢复，仅局域网私有地址可用）。 */
  private initMusicServer(): void {
    musicServerController.init(this.buildMusicServerEnv());
  }

  private buildMusicServerEnv(): MusicServerEnv {
    const context: common.UIAbilityContext | undefined = this.context;
    const hostContext: MusicServerHostContext = {
      songs: (): Song[] => this.songs,
      songById: (id: string): Song | undefined => this.songById(id),
      isBlocklisted: (id: string): boolean => this.blocklist.isBlocklisted(id),
      blocklistCount: (): number => this.blocklistIds.length,
      isFavorite: (id: string): boolean => this.isFavorite(id),
      toggleFavorite: (id: string): boolean => this.toggleFavorite(id),
      libraryVersion: (): number => this.libraryVersion,
      playlistVersion: (): number => this.playlistVersion,
      lyricsContent: (songId: string): string => this.lyrics.lyricsContent(songId),
      lyricsSource: (songId: string): LyricsSource => this.storage.data.lyrics.getLyricsSource(songId),
      coverPathFor: (song: Song): string => this.storage.data.cover.resolveCoverPath(song),
      defaultCoverPath: (): Promise<string> => {
        if (context === undefined) {
          return Promise.resolve('');
        }
        return DefaultCoverService.getInstance().ensurePngFile(context);
      },
      rawFileContent: (rawPath: string): Uint8Array | undefined => {
        if (context === undefined) {
          return undefined;
        }
        try {
          return context.resourceManager.getRawFileContentSync(rawPath);
        } catch (error) {
          const err: BusinessError = error as BusinessError;
          Logger.warn('MusicWeb', `raw file missing ${rawPath}: ${err.message}`);
          return undefined;
        }
      },
      lowPower: (): boolean => musicServerState.lowPower,
      playCount: (songId: string): number => this.playCount(songId),
      lastPlayedAt: (songId: string): number => this.lastPlayedAt(songId)
    };
    const env: MusicServerEnv = {
      storage: this.storage,
      retainBackground: (): Promise<boolean> => backgroundTaskCoordinator.retainOnDemandTransfer(),
      releaseBackground: (): Promise<void> => backgroundTaskCoordinator.releaseOnDemandTransfer(),
      ensureNotificationPermission: (): Promise<boolean> => this.requestNotificationPermission(),
      showToast: (message: string, durationMs?: number): void => {
        this.showToast(message, durationMs === undefined ? TOAST_DEFAULT_MS : durationMs);
      },
      getUiContext: (): UIContext | undefined => this.uiContext,
      host: buildMusicWebHost(hostContext)
    };
    return env;
  }

  /** 恢复上次播放的歌曲与进度。 */
  private restoreLastSession(): void {
    const lastSongId: string = this.storage.getString('lastSongId', '');
    if (lastSongId.length > 0) {
      for (let i = 0; i < this.songs.length; i++) {
        if (this.songs[i].id === lastSongId) {
          if (!this.blocklist.isBlocklisted(lastSongId) &&
            (!this.songs[i].cloudOnly || !this.isCloudSongsHidden())) {
            this.applyCurrentIndex(i);
          }
          break;
        }
      }
    }
    if (this.currentIndex >= 0) {
      this.durationMs = this.songs[this.currentIndex].durationMs;
      const saved: number = this.storage.getNumber('lastPosition', 0);
      const restored: number = Math.max(0, Math.min(saved, this.durationMs));
      this.positionMs =
        this.durationMs > 0 && restored >= this.durationMs - PROGRESS_RESTORE_GUARD_MS ? 0 : restored;
      if (!this.songs[this.currentIndex].cloudOnly) {
        this.covers.ensureCover(this.songs[this.currentIndex], true);
      }
    }
  }

  /** 绑定音频服务并下发播放会话设置。 */
  private attachAudioSession(context: common.UIAbilityContext): void {
    this.audio.init(context, this.buildCallbacks());
    this.audio.setPlayWithOtherApps(this.playWithOtherApps);
    this.audio.setDesktopLyricEnabled(this.desktopLyricEnabled);
    this.ensureDesktopLyricSupport();
    if (this.currentIndex >= 0) {
      const restoredSong: Song = this.songs[this.currentIndex];
      this.audio.setDisplaySong(restoredSong, this.isFavorite(restoredSong.id), true, this.positionMs);
      this.lyrics.loadLyricsFromCache(restoredSong);
    }
    this.audio.setVolumeBalance(this.volumeBalance, this.currentSong());
    this.audio.setLoopMode(this.playMode);
    this.audio.setSpeed(this.playbackSpeed);
    if (this.currentIndex >= 0) {
      this.audio.setFavoriteState(this.isFavorite(this.songs[this.currentIndex].id));
    }
    this.libraryShuffle.rebuild(this.songs.length, this.currentIndex);
  }

  /** initialized 置位后的延迟任务：封面补齐/修复、排队命令与缺失文件校验。 */
  private scheduleDeferredWork(songsOk: boolean): void {
    // 后台补齐从未尝试过的歌曲封面，不阻塞启动；启动流程已归一化封面路径，不再逐首探测文件。
    this.covers.refreshMissingCovers(false, true);
    // 一次性清理历史截断 PNG，并自动重新补齐封面。
    setTimeout(() => {
      this.covers.repairCorruptCovers().catch((err: BusinessError) => {
        Logger.warn('Cover', `repair corrupt covers failed: ${err.message}`);
      });
    }, COVER_INTEGRITY_SCAN_DELAY_MS);
    this.continuation.flushPending();
    this.flushCardCommands();
    this.importer.drainExternalImports();
    this.musicFolderAutoSync.flushPendingAfterInit();
    // 首屏渲染后再异步校验缺失文件，避免逐首同步 IO 阻塞启动。
    if (songsOk) {
      this.schedulePruneMissingSongs();
    }
  }
  // ---------------- 桌面卡片命令 ----------------
  /** 卡片按钮入口：未初始化时排队，避免冷启动第一次点击无效。*/
  handleCardCommand(command: string): void {
    this.cardCommands.handle(command);
  }
  private flushCardCommands(): void {
    this.cardCommands.flush();
  }

  // ---------------- 音乐库索引与统计 ----------------

  /** 首屏之后异步检查缺失文件，避免启动时逐首同步 access。*/
  private schedulePruneMissingSongs(): void {
    setTimeout(() => {
      this.libraryMutation.pruneMissingSongs().catch((err: BusinessError) => {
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

  indexOfId(id: string): number {
    const index: number | undefined = this.songIndex.get(id);
    if (index !== undefined && index >= 0 && index < this.songs.length && this.songs[index].id === id) {
      return index;
    }
    // 索引尚未建立或已过期时回退到线性查找，保证正确。
    for (let i = 0; i < this.songs.length; i++) {
      if (this.songs[i].id === id) {
        return i;
      }
    }
    return -1;
  }

  /** 歌单结构变化：推进 @Trace 版本，歌单列表/详情据此重算。*/
  private bumpPlaylistVersion(): void {
    this.bumpRevision(RevisionDomain.PLAYLIST);
  }

  private loadPlayStats(): void {
    this.playStatsController.loadAndMigrate();
  }

  /** 云端 playCount 与本地统计取较大值，避免跨设备次数回退。*/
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

  /** 播放补扫完成前校验歌曲仍存在、文件未变化且仍缺少可信响度。 */
  private isPlaybackScanResultCurrent(songId: string, key: string): boolean {
    const song: Song | undefined = this.songById(songId);
    return song !== undefined && playbackLoudnessScanKey(song) === key &&
      needsPlaybackLoudnessScan(song);
  }

  /** 应用播放补扫得到的响度：持久化、刷新当前增益/信息面板并推送云 songmeta。 */
  private applyPlaybackLoudness(songId: string, result: LocalLoudnessResult): void {
    const song: Song | undefined = this.songById(songId);
    if (song === undefined) {
      return;
    }
    song.loudnessGainDb = result.gainDb;
    song.loudnessPeak = result.peak;
    song.loudnessReady = true;
    song.loudnessSource = result.source;
    if (!this.storage.data.songs.updateSongLoudness(song.id, result.gainDb, result.peak, true,
      result.source)) {
      this.covers.scheduleSaveSongs();
    }
    const current: Song | undefined = this.currentSong();
    if (current !== undefined && current.id === song.id) {
      this.currentLoudnessSongId = song.id;
      this.currentLoudnessGainDb = song.loudnessGainDb;
      this.currentLoudnessPeak = song.loudnessPeak;
      this.currentLoudnessReady = song.loudnessReady;
      this.currentLoudnessSource = song.loudnessSource;
      this.audio.setVolumeBalance(this.volumeBalance, song);
    }
    this.bumpLibraryVersion();
    this.cloudLibrary.pushSongMetaForSong(song.id);
  }

  /** 云端 songmeta 的 LUFS/峰值在本地换算为规范增益并合并到无可信响度的歌曲。 */
  private mergeCloudLoudness(metas: SongMetaRow[]): boolean {
    const metaByKey: Map<string, SongMetaRow> = new Map<string, SongMetaRow>();
    for (const meta of metas) {
      if (meta.songKey.length > 0) {
        metaByKey.set(meta.songKey, meta);
      }
    }
    let changed: boolean = false;
    const updates: SongLoudnessUpdate[] = [];
    const songs: Song[] = this.songs;
    for (const song of songs) {
      const meta: SongMetaRow | undefined = metaByKey.get(SongKey.of(song));
      if (meta === undefined || !applyCloudLoudnessToLocalSong(song, meta)) {
        continue;
      }
      changed = true;
      const update: SongLoudnessUpdate = new SongLoudnessUpdate();
      update.id = song.id;
      update.gainDb = song.loudnessGainDb;
      update.peak = song.loudnessPeak;
      update.ready = song.loudnessReady;
      update.source = song.loudnessSource;
      updates.push(update);
      const current: Song | undefined = this.currentSong();
      if (current !== undefined && current.id === song.id) {
        this.currentLoudnessSongId = song.id;
        this.currentLoudnessGainDb = song.loudnessGainDb;
        this.currentLoudnessPeak = song.loudnessPeak;
        this.currentLoudnessReady = song.loudnessReady;
        this.currentLoudnessSource = song.loudnessSource;
        this.audio.setVolumeBalance(this.volumeBalance, song);
      }
    }
    if (changed) {
      if (!this.storage.data.songs.updateSongLoudnessBatch(updates)) {
        this.covers.scheduleSaveSongs();
      }
      this.bumpLibraryVersion();
    }
    return changed;
  }

  /** 本机播放统计；无记录返回 undefined。*/
  private combinedStatForSong(song: Song): PlayStat | undefined {
    return this.playStatsController.get(song);
  }

  /** 列表页是否可见：播放页/设置页停留时暂缓统计排序与列表重建。*/
  setLibraryListVisible(visible: boolean): void {
    this.statsSort.setLibraryListVisible(visible);
  }

  /** 注册 NAS 标签页弹窗可见性提供者：由 Index 提供当前页面状态，缺省不可见。 */
  setNasTabPageActiveProvider(provider: () => boolean): void {
    this.nasTabPageActiveProvider = provider;
  }

  private isNasTabPageActive(): boolean {
    return this.nasTabPageActiveProvider();
  }

  private buildPlaybackProgressHost(): PlaybackProgressHost {
    const host: PlaybackProgressHost = {
      isNasPlayback: (): boolean => this.nasSong !== undefined,
      currentLocalSong: (): Song | undefined => this.songs[this.currentIndex],
      isPlaying: (): boolean => this.isPlaying,
      getPositionMs: (): number => this.positionMs,
      getDurationMs: (): number => this.durationMs,
      isPlayCounted: (): boolean => this.playStatsController.isCounted(),
      resetPlayCounted: (): void => {
        this.playStatsController.resetCounted();
      },
      recordPlay: (songId: string): boolean => this.playStatsController.recordPlay(songId),
      markRecentPlay: (songId: string): void => {
        this.playStatsController.markRecent(songId);
      }
    };
    return host;
  }

  private buildCallbacks(): AudioCallbacks {
    const callbacks: AudioCallbacks = {
      onPlayingChange: (playing: boolean) => {
        this.isPlaying = playing;
        if (playing) {
          this.consecutivePlayFailures = 0;
          this.playbackLoudness.onLocalPlaybackStarted(this.currentSong());
        }
        else {
          this.playbackProgress.onPlayingStopped();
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
        this.nextTrack();
      },
      onPreviousCommand: () => {
        this.previousOrRestart();
      },
      onSeekCommand: (timeMs: number) => {
        Logger.info('Seek', `system seek command=${timeMs}`);
        this.seekTo(timeMs);
      },
      onLoopModeCommand: (mode: PlayModeType, isTarget: boolean) => {
        this.playbackPrefs.applyLoopModeCommand(mode, isTarget);
      },
      onFavoriteCommand: (assetId: string) => {
        const song: Song | undefined = this.currentSong();
        if (song !== undefined && !song.remoteOnly && song.id === assetId) {
          this.toggleFavorite(assetId);
        }
      },
      onOutputDeviceChanged: (deviceName: string, isRemote: boolean): void => {
        Logger.info('Cast', `background output device=${deviceName} remote=${isRemote}`);
      },
      onCastError: (message: string): void => {
        Logger.warn('Cast', `background cast error: ${message}`);
      },
      onDesktopLyricEnabledChanged: (enabled: boolean): void => {
        this.playbackPrefs.syncDesktopLyricEnabledFromSystem(enabled);
      },
      onDesktopLyricApplyFailed: (targetEnabled: boolean): void => {
        this.playbackPrefs.handleDesktopLyricApplyFailed(targetEnabled);
      }
    };
    return callbacks;
  }

  /** 分享歌曲文件到系统分享面板；失败时提示，不影响当前播放。 */
  shareSong(song: Song): Promise<void> {
    return this.songShareExport.shareSong(song);
  }

  /** 另存为：把音频与缓存歌词写入用户选择的本地文件夹。 */
  saveSongAs(song: Song): Promise<void> {
    return this.songShareExport.saveSongAs(song);
  }

  // ---------------- 应用接续 ----------------

  /** 源端生成接续快照；无当前歌曲或尚未初始化时返回 undefined。 */
  createContinuationSnapshot(): ContinuationSnapshot | undefined {
    return this.continuation.createSnapshot();
  }

  /** 源端迁移前暂停并保存进度，避免目标设备接续后双端同时出声。*/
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
    if (this.nasSong !== undefined) {
      if (!this.audio.hasPlayer()) {
        void this.nasPlayback.startNasTarget(this.nasSong, this.positionMs > 0 ? this.positionMs : 0);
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
      const startIndex: number = this.playbackNavigator.firstPlayIndex();
      if (startIndex >= 0) {
        this.playIndex(startIndex);
      }
      return;
    }
    if (!this.audio.hasPlayer()) {
      const song: Song = this.songs[this.currentIndex];
      if (song.cloudOnly) {
        const requestId: number = ++this.playRequestGeneration;
        this.downloadCloudSongAndPlay(song, requestId).catch((err: BusinessError) => {
          noteFailure('PlayerVM', 'downloadCloudSongAndPlay on play', err);
        });
        return;
      }
      this.playbackProgress.resetForSong(song.id);
      // 先 load：AudioService.load 会同步 resetForLoad 清空旧歌词，再写新歌词。
      this.audio.load(song, true, this.positionMs);
      this.audio.setFavoriteState(this.isFavorite(song.id));
      this.restartMiniPlayerTrackInfoWindow();
      this.lyrics.loadLyrics(song, false);
      return;
    }
    this.audio.toggle();
  }

  resume(): void {
    if (this.nasSong !== undefined) {
      if (!this.audio.hasPlayer()) {
        void this.nasPlayback.startNasTarget(this.nasSong, this.positionMs > 0 ? this.positionMs : 0);
        return;
      }
      this.audio.play();
      return;
    }
    if (this.currentIndex < 0) {
      if (this.songs.length > 0) {
        const startIndex: number = this.playbackNavigator.firstPlayIndex();
        if (startIndex >= 0) {
          this.playIndex(startIndex);
        }
      }
      return;
    }
    if (!this.audio.hasPlayer()) {
      const song: Song = this.songs[this.currentIndex];
      if (song.cloudOnly) {
        const requestId: number = ++this.playRequestGeneration;
        this.downloadCloudSongAndPlay(song, requestId).catch((err: BusinessError) => {
          noteFailure('PlayerVM', 'downloadCloudSongAndPlay on resume', err);
        });
        return;
      }
      this.playbackProgress.resetForSong(song.id);
      this.audio.load(song, true, this.positionMs);
      this.audio.setFavoriteState(this.isFavorite(song.id));
      this.restartMiniPlayerTrackInfoWindow();
      this.lyrics.loadLyrics(song, false);
      return;
    }
    this.audio.play();
  }

  pause(): void {
    this.audio.pause();
  }

  /** 播放失败：跳下一首，连续失败达到曲库数量后停止，避免死循环。*/
  private handlePlayError(message: string): void {
    if (this.nasSong !== undefined) {
      this.consecutivePlayFailures++;
      const failedSong: Song = this.nasSong;
      this.showToast(message, TOAST_DEFAULT_MS);
      setTimeout(() => {
        if (this.nasSong === undefined || this.nasSong.id !== failedSong.id) {
          return;
        }
        if (this.consecutivePlayFailures <= 2 && this.nasQueue.count() > 1) {
          if (!this.nasPlayback.nextNasSong()) {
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
      Logger.warn('PlayerVM', `error toast failed: ${(err as BusinessError).message}`);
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
        this.nextTrack();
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
      // 保持当前播放（含 NAS 在线）、进度与队列不变，仅登记目标并后台下载；
      // 下载成功后由 downloadCloudSongAndPlay 校验 requestId 再走正常切歌。
      const requestId: number = ++this.playRequestGeneration;
      this.downloadCloudSongAndPlay(target, requestId).catch((err: BusinessError) => {
        noteFailure('PlayerVM', 'downloadCloudSongAndPlay on playIndex', err);
      });
      return;
    }
    this.nasPlayback.leaveNasMode();
    this.playRequestGeneration++;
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
    this.playbackProgress.resetForSong(song.id);
    this.restartMiniPlayerTrackInfoWindow();
    this.saveProgress();
    // 提前预热播控中心与根层背景共用的大图解码，缩短切歌后封面就绪时间
    if (song.coverPath.length > 0) {
      this.storage.data.cover.loadCover(song.coverPath).catch((err: BusinessError) => {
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

  nextTrack(): void {
    if (this.nasSong !== undefined) {
      if (!this.nasPlayback.nextNasSong()) {
        this.showToast(this.nasQueue.count() === 0
          ? I18n.t('queue_empty') : I18n.t('queue_last_song'), TOAST_SHORT_MS);
      }
      return;
    }
    this.playbackNavigator.nextTrack();
  }

  /** 强制切到上一首；用于滑动切歌，不按播放进度回到开头。*/
  previousTrack(): void {
    if (this.nasSong !== undefined) {
      this.nasPlayback.previousNasSong();
      return;
    }
    this.playbackNavigator.previousTrack();
  }

  /** 预览相对当前歌曲 offset 步的目标（0=当前曲，+k=后 k 首，-k=前 k 首），不改播放/队列/随机游标。*/
  peekRelativeSong(offset: number): Song | undefined {
    if (!Number.isFinite(offset)) {
      return undefined;
    }
    const step: number = Math.trunc(offset);
    if (step === 0) {
      return this.currentSong();
    }
    if (this.nasSong !== undefined) {
      return this.nasQueue.peekOffset(step, this.playMode);
    }
    return this.playbackNavigator.peekRelativeSong(step);
  }

  /** 预览下一首，不改变当前播放、队列或随机游标。*/
  peekNextSong(): Song | undefined {
    return this.peekRelativeSong(1);
  }

  /** 预览上一首，不改变当前播放、队列或随机游标。*/
  peekPreviousSong(): Song | undefined {
    return this.peekRelativeSong(-1);
  }

  previousOrRestart(): void {
    if (this.nasSong !== undefined) {
      if (this.positionMs > PREVIOUS_RESTART_THRESHOLD_MS) {
        this.seekTo(0);
        return;
      }
      if (!this.nasPlayback.previousNasSong()) {
        this.showToast(this.nasQueue.count() === 0
          ? I18n.t('queue_empty') : I18n.t('queue_first_song'), TOAST_SHORT_MS);
      }
      return;
    }
    this.playbackNavigator.previousOrRestart();
  }

  // ---------------- 播放队列 ----------------

  /**
  * 歌单播放队列（仅存歌曲 id）。
  * 为空时按音乐库顺序播放；currentIndex 始终指向音乐库，保证封面/歌词/实况窗等逻辑不变。
  */
  private readonly playbackNavigator: PlaybackNavigator =
    new PlaybackNavigator(this.hosts.playbackNavigator, this.queue, this.libraryShuffle);

  clearPlayQueue(): void {
    this.queue.clear();
    this.prefetchCloudNextEnabled = false;
    this.queueIds = this.queue.ids.slice();
  }

  /** 用户主动清空队列：列表保持空态，直到重新点歌或重新入队。*/
  clearPlayQueueByUser(): void {
    this.queue.clearByUser();
    this.prefetchCloudNextEnabled = false;
    this.queueIds = this.queue.ids.slice();
  }

  /** 用户主动清空 NAS 在线队列：当前歌曲继续播放，之后下一首只提示不再切歌。 */
  clearNasQueueByUser(): void {
    if (this.nasSong === undefined) {
      return;
    }
    this.nasQueue.clear();
    this.nasQueueVersion++;
  }

  /** 全部播放一组歌曲（文件夹/歌手/专辑分组）。*/
  playSongs(songs: Song[]): boolean {
    if (songs.length === 0) {
      return false;
    }
    this.prefetchCloudNextEnabled = true;
    this.applySongQueue(songs);
    let startIndex: number = this.indexOfId(songs[0].id);
    if (this.playMode === PlayModeType.SHUFFLE) {
      const playable: boolean[] = [];
      for (let i = 0; i < songs.length; i++) {
        const index: number = this.indexOfId(songs[i].id);
        playable.push(index >= 0 && !this.blocklist.isBlocklisted(songs[i].id));
      }
      const pick: number = pickShuffleStartIndex(playable, Math.random());
      if (pick >= 0) {
        startIndex = this.indexOfId(songs[pick].id);
      }
    }
    this.playIndex(startIndex);
    return true;
  }

  /** 从一组歌曲中的指定一首开始播放；队列按传入顺序。*/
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
  playNasQueue(songs: Song[], startId: string): boolean {
    return this.nasPlayback.playNasQueue(songs, startId);
  }

  /** 全部播放 NAS 在线目录：随机模式从随机一首在线歌曲开始。 */
  playNasAll(songs: Song[]): boolean {
    return this.nasPlayback.playNasAll(songs);
  }

  isNasPlayback(): boolean {
    return this.nasPlayback.isNasPlayback();
  }

  /** 保存 NAS 在线条目封面；仅落缓存文件，不写入本地封面索引。 */
  saveNasCover(songId: string, pixelMap: image.PixelMap): Promise<string> {
    return this.nasPlayback.saveNasCover(songId, pixelMap);
  }

  /** 在线元数据补全封面后刷新使用封面的可见组件。 */
  notifyNasCoverChanged(): void {
    this.nasPlayback.notifyNasCoverChanged();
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
      this.queue.ids.join('\u0001'), (id: string): boolean => this.indexOfId(id) >= 0 && !this.blocklist.isBlocklisted(id));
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
      Logger.warn('PlayerVM', `prefetch cloud song failed: ${err.message}`);
    });
  }

  /** 队列为空时按当前可见歌曲生成队列，供删除/排序使用。*/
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
    if (this.nasSong !== undefined) {
      if (this.nasQueue.remove(songId)) {
        this.nasQueueVersion++;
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

  /** 按歌曲 ID 播放；用于队列面板等只持有复制对象的场景。*/
  playSongById(songId: string): boolean {
    if (this.nasSong !== undefined) {
      const nasQueueIndex: number = this.nasQueue.indexOf(songId);
      if (nasQueueIndex >= 0) {
        this.nasPlayback.playNasIndex(nasQueueIndex);
        return true;
      }
    }
    const index: number = this.indexOfId(songId);
    if (index < 0 || this.blocklist.isBlocklisted(songId)) {
      return false;
    }
    this.playIndex(index);
    return true;
  }

  /** 从歌单中的指定歌曲开始播放，保留歌单队列。*/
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

  /** 设为本首播放：把歌曲插到当前播放之后。*/
  playNextInQueue(songId: string): boolean {
    if (this.nasSong !== undefined) {
      return false;
    }
    if (songId.length === 0 || this.blocklist.isBlocklisted(songId) || this.indexOfId(songId) < 0) {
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
    this.queueIds = this.queue.ids.slice();
    return true;
  }
  /** 歌曲是否已在当前播放队列中（队列为空且未被清空时，音乐库本身就是隐式队列）。*/
  isInPlayQueue(songId: string): boolean {
    if (songId.length === 0) {
      return false;
    }
    if (this.nasSong !== undefined) {
      return this.nasQueue.indexOf(songId) >= 0;
    }
    if (this.queue.ids.length > 0) {
      return this.queue.contains(songId);
    }
    if (this.queue.clearedByUser) {
      return false;
    }
    return this.indexOfId(songId) >= 0 && !this.blocklist.isBlocklisted(songId);
  }

  /** 追加到播放队列末尾；已在队列中时不重复添加。*/
  addToQueueEnd(songId: string): boolean {
    if (this.nasSong !== undefined) {
      return false;
    }
    if (songId.length === 0 || this.blocklist.isBlocklisted(songId) || this.indexOfId(songId) < 0) {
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

  /** 点击歌词行：定位到该行时间，并把高亮锁定到该行。*/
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

  private handleTime(timeMs: number): void {
    if (this.isSeeking) {
      return;
    }
    const now: number = Date.now();
    if (!this.isPlaying || now - this.lastUiPositionAt >= UI_POSITION_INTERVAL_MS) {
      this.lastUiPositionAt = now;
      this.positionMs = timeMs;
    }
    this.playbackProgress.accumulate(timeMs);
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
      const extension: string = fileExtension(candidates[i]).toUpperCase();
      if (extension === 'OGG' || extension === 'OPUS' || extension === 'OGA') {
        return true;
      }
    }
    return false;
  }

  private handleCompleted(): void {
    // 等 AVPlayer 的 stateChange 回调先返回，再切歌/重播，避免在回调里释放当前播放器
    setTimeout(() => {
      if (this.nasSong !== undefined) {
        if (!this.nasPlayback.nextNasSong()) {
          this.isPlaying = false;
          this.positionMs = this.durationMs;
        }
        return;
      }
      if (this.songs.length === 0) {
        return;
      }
      this.playbackProgress.finalize();
      if (this.playMode === PlayModeType.SINGLE) {
        const song: Song | undefined = this.songs[this.currentIndex];
        if (song !== undefined) {
          this.playbackProgress.resetForSong(song.id);
          this.restartMiniPlayerTrackInfoWindow();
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
        this.nextTrack();
        return;
      }
      if (this.playMode === PlayModeType.LIST) {
        this.nextTrack();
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
      // 顺序播放：最后一首自然结束后停在末尾，不自动回到第一。
      this.isPlaying = false;
      this.positionMs = this.durationMs;
      this.saveProgressAtStart();
    }, 0);
  }

  // ---------------- 播放模式 ----------------

  setPlayMode(mode: PlayModeType): void {
    this.playbackPrefs.setPlayMode(mode);
  }

  cyclePlayMode(): void {
    this.playbackPrefs.cyclePlayMode();
  }

  /** 播放倍速：仅接受七档固定值；全局持久化，由播放页倍速入口与拨盘调整。 */
  setPlaybackSpeed(speed: number): void {
    this.playbackPrefs.setPlaybackSpeed(speed);
  }

  // ---------------- 设置 ----------------

  resetAndRebuildCaches(): number {
    // 先中止在途歌词请求，避免清空后又被写回。
    this.lyrics.resetForCacheClear();
    this.covers.resetForCacheClear();

    const freed: number = this.storage.clearLyricsAndCoverCaches();
    for (let i = 0; i < this.songs.length; i++) {
      // 重新解析封面路径；内嵌封面源仍在音频文件内，稍后会自动重新提取。
      this.songs[i].coverPath = this.storage.data.cover.resolveCoverPath(this.songs[i]);
    }
    this.storage.data.songs.saveSongs(this.songs);
    this.cloudCovers.bumpCoverVersion();
    // 清理后立即重建缓存：全库封面后台补齐，当前歌曲歌词重新加载。
    this.covers.refreshMissingCovers();
    this.lyrics.ensureLyricsForCurrent();
    return freed;
  }

  getCacheSize(): number {
    return this.storage.data.lyrics.getLyricsCacheSize() + this.storage.data.cover.getCoverCacheSize();
  }

  private cloudAccountLoggedIn(): boolean {
    if (!PLAYER_RUNTIME_STATE.accountStateValid) {
      PLAYER_RUNTIME_STATE.cachedAccountLoggedIn = AccountService.load().isLoggedIn() &&
        cloudTableSyncService.isStateLoaded() && cloudTableSyncService.isEnabled();
      PLAYER_RUNTIME_STATE.accountStateValid = true;
    }
    return PLAYER_RUNTIME_STATE.cachedAccountLoggedIn;
  }

  private async downloadCloudSongAndPlay(song: Song, requestId: number): Promise<void> {
    await backgroundTaskCoordinator.retainOnDemandTransfer();
    try {
      const success: boolean = await this.cloudAudio.ensureCloudSongDownloaded(song.id);
      if (!success || requestId !== this.playRequestGeneration) {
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

  /** 非 UI/即时判定：按 playlistVersion 增量维护收藏 id 集合，避免逐行线性扫描。*/
  isFavorite(songId: string): boolean {
    if (this.favoriteSetVersion !== this.playlistVersion) {
      this.favoriteSetVersion = this.playlistVersion;
      this.favoriteIdSet.clear();
      const playlist: Playlist | undefined = this.playlistController.getPlaylist(FAVORITE_PLAYLIST_ID);
      if (playlist !== undefined) {
        for (let i = 0; i < playlist.songIds.length; i++) {
          this.favoriteIdSet.add(playlist.songIds[i]);
        }
      }
    }
    return this.favoriteIdSet.has(songId);
  }

  /** UI 收藏判定：读取 @Trace playlistVersion 建立渲染依赖，再直接查收藏歌单。*/
  isFavoriteForUi(songId: string): boolean {
    this.playlistVersion;
    return this.isFavorite(songId);
  }

  /** 批量收藏选中歌曲，返回实际新增数量；单首 toggleFavorite 保留。 */
  likeSongs(songIds: string[]): number {
    const playlist: Playlist | undefined = this.playlistController.getPlaylist(FAVORITE_PLAYLIST_ID);
    if (playlist === undefined) {
      return 0;
    }
    const seen: Set<string> = new Set<string>(playlist.songIds);
    const toAdd: string[] = [];
    for (let i = 0; i < songIds.length; i++) {
      const songId: string = songIds[i];
      if (seen.has(songId)) {
        continue;
      }
      const target: Song | undefined = this.songById(songId);
      if (target === undefined || target.remoteOnly) {
        continue;
      }
      seen.add(songId);
      toAdd.push(songId);
    }
    if (toAdd.length === 0) {
      return 0;
    }
    const added: number = this.playlistController.addSongsToPlaylist(FAVORITE_PLAYLIST_ID, toAdd);
    const addedSet: Set<string> = new Set<string>(toAdd);
    const current: Song | undefined = this.currentIndex >= 0 && this.currentIndex < this.songs.length
      ? this.songs[this.currentIndex] : undefined;
    if (current !== undefined && addedSet.has(current.id)) {
      this.audio.setFavoriteState(true);
    }
    return added;
  }

  toggleFavorite(songId: string): boolean {
    const target: Song | undefined = this.songById(songId);
    if (target !== undefined && target.remoteOnly) {
      return false;
    }
    const playlist: Playlist | undefined = this.playlistController.getPlaylist(FAVORITE_PLAYLIST_ID);
    if (playlist === undefined) {
      return false;
    }
    const wasFavorite: boolean = playlist.songIds.indexOf(songId) >= 0;
    if (wasFavorite) {
      this.playlistController.removeSongsFromPlaylist(FAVORITE_PLAYLIST_ID, [songId]);
    } else {
      this.playlistController.addSongsToPlaylist(FAVORITE_PLAYLIST_ID, [songId]);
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
    const current: Song | undefined = this.nasSong;
    if (current !== undefined && current.id === id) {
      return current;
    }
    const nasQueueSongs: Song[] = this.nasQueue.all();
    for (let i = 0; i < nasQueueSongs.length; i++) {
      if (nasQueueSongs[i].id === id) {
        return nasQueueSongs[i];
      }
    }
    return undefined;
  }

  /** 选中歌曲中带应用内自有音频副本（NAS 下载/云端拉取/沙箱导入副本）的数量。 */
  ownedAudioCopyCount(ids: string[]): number {
    const idSet: Set<string> = new Set<string>(ids);
    let count: number = 0;
    for (let i = 0; i < this.songs.length; i++) {
      const song: Song = this.songs[i];
      if (idSet.has(song.id) && !song.cloudOnly && this.storage.data.songs.isOwnedAudioPath(song.filePath)) {
        count++;
      }
    }
    return count;
  }

  /** 查询指定歌曲云端歌词记录的来源分类；只读，供歌词来源菜单标注。 */
  queryCloudLyricsRecordSource(songId: string): Promise<CloudLyricsRecordSource> {
    const song: Song | undefined = this.songById(songId);
    if (song === undefined || song.remoteOnly) {
      return Promise.resolve(CloudLyricsRecordSource.NONE);
    }
    return this.lyrics.queryCloudLyricsRecordSource(song);
  }

  /** 当前播放歌曲；在线模式返回远端 Song，否则返回本地曲库当前项。 */
  currentSong(): Song | undefined {
    if (this.nasSong !== undefined) {
      return this.nasSong;
    }
    if (this.currentIndex < 0 || this.currentIndex >= this.songs.length) {
      return undefined;
    }
    return this.songs[this.currentIndex];
  }

  /** 重算当前歌曲的歌词来源快照签名：来源/译文/罗马音变化时刷新信息页与操作面板。 */
  private recomputeLyricsSourceSignature(): void {
    const song: Song | undefined = this.currentSong();
    if (song === undefined) {
      this.lyricsSourceSignature = '';
      return;
    }
    const source: LyricsSource = song.remoteOnly
      ? new LyricsSource('api', this.lyrics.nasLyricsSource(song.id))
      : this.storage.data.lyrics.getLyricsSource(song.id);
    const content: string = this.lyrics.lyricsContent(song.id);
    const translated: boolean = hasLyricsTranslation(content);
    const romanized: boolean = hasLyricsRomaji(content);
    this.lyricsSourceSignature = `${song.id}:${source.type}:${source.detail}:${translated ? '1' : '0'}:` +
      `${romanized ? '1' : '0'}`;
  }

  /** 歌词页版权说明使用的当前歌词来源展示名；读取 lyricsSourceSignature 建立来源变化依赖。 */
  lyricsCopyrightSourceName(): string {
    const song: Song | undefined = this.currentSong();
    if (song === undefined) {
      return lyricsCopyrightSourceLabel('', '');
    }
    // 读取 @Trace 签名：歌词加载/换源/清除/云端回填后触发歌词页版权文案重算。
    this.lyricsSourceSignature;
    const source: LyricsSource = song.remoteOnly
      ? new LyricsSource('api', this.lyrics.nasLyricsSource(song.id))
      : this.storage.data.lyrics.getLyricsSource(song.id);
    return lyricsCopyrightSourceLabel(source.type, source.detail);
  }

  /** 歌曲累计完整播放次数（本机 + 其他设备）。*/
  playCount(songId: string): number {
    const song: Song | undefined = this.songById(songId);
    if (song !== undefined && song.remoteOnly) {
      return 0;
    }
    if (song === undefined) {
      const stat: PlayStat | undefined = this.playStatsController.statForKey(songId);
      return stat !== undefined ? stat.count : 0;
    }
    const stat: PlayStat | undefined = this.combinedStatForSong(song);
    return stat !== undefined ? stat.count : 0;
  }

  /** 歌曲最近一次播放时间（毫秒时间戳）；无记录或不可用返回 0。*/
  lastPlayedAt(songId: string): number {
    const song: Song | undefined = this.songById(songId);
    if (song === undefined || song.remoteOnly) {
      return 0;
    }
    const stat: PlayStat | undefined = this.combinedStatForSong(song);
    return stat !== undefined ? stat.lastPlayedAt : 0;
  }

  /** 音乐库中未被屏蔽的歌曲；云同步关闭/未登录时同时排除 cloudOnly。每次按当前状态计算。*/
  visibleSongs(): Song[] {
    return this.computeVisibleSongs();
  }

  private computeVisibleSongs(): Song[] {
    // 直接读取 @Trace blocklistIds / 云端状态：屏蔽名单或登录状态变化时派生列表必须失效。
    return deriveVisibleSongs(this.songs, this.blocklistIds, this.isCloudSongsHidden());
  }

  /** 云同步关闭/未登录时，cloudOnly 歌曲只保留数据，不参与展示、队列与点播。*/
  isCloudSongsHidden(): boolean {
    // 读取 @Trace 云端状态建立 UI 依赖：登录/开关变化后可见歌曲列表自动重算。
    const stateLoaded: boolean = appUiState.cloudSyncStateLoaded;
    const syncEnabled: boolean = appUiState.cloudSyncEnabled;
    if (!stateLoaded || !syncEnabled) {
      return true;
    }
    return !this.cloudAccountLoggedIn();
  }

  /** 关闭云同步时清理不可用的当前云歌曲；仅手动关闭路径调用，退出登录仍走 purge。*/
  clearCurrentCloudOnlySongOnSyncDisabled(): void {
    const song: Song | undefined = this.currentSong();
    if (song === undefined || !song.cloudOnly) {
      return;
    }
    this.audio.stop().catch((err: BusinessError) => {
      Logger.warn('PlayerVM', `stop hidden cloud song failed: ${err.message}`);
    });
    this.isPlaying = false;
    this.isSeeking = false;
    this.positionMs = 0;
    this.durationMs = 0;
    this.lyrics.resetState(false);
    this.storage.putString('lastSongId', '');
    this.storage.putNumber('lastPosition', 0);
    this.applyCurrentIndex(-1);
    Logger.info('PlayerVM', 'cleared hidden cloud-only current song after cloud sync disabled');
  }

  /** 当前歌曲列表（排序后）首个可见歌曲下标；空库或全部屏蔽时返回 -1。*/
  private firstVisibleSongIndex(): number {
    for (let i = 0; i < this.songs.length; i++) {
      if (!this.blocklist.isBlocklisted(this.songs[i].id)) {
        return i;
      }
    }
    return -1;
  }

  /** 首次有歌且没有当前歌曲时，选中当前高亮（列表首行可见）歌曲；只设为当前，不自动播放。*/
  private selectFirstVisibleSongIfNeeded(): void {
    if (this.nasSong !== undefined) {
      return;
    }
    Logger.info('MiniPlayer', `select begin index=${this.currentIndex} songs=${this.songs.length}`);
    if (this.currentIndex >= 0 && this.currentIndex < this.songs.length) {
      Logger.info('MiniPlayer', 'select skipped: current song already valid');
      return;
    }
    const visible: Song[] = this.visibleSongs();
    if (visible.length === 0) {
      Logger.info('MiniPlayer', 'select skipped: no visible songs');
      return;
    }
    const index: number = this.indexOfId(visible[0].id);
    if (index < 0) {
      Logger.info('MiniPlayer', `select skipped: index missing for ${visible[0].id}`);
      return;
    }
    this.applyCurrentIndex(index);
    this.positionMs = 0;
    this.durationMs = this.songs[index].durationMs;
    this.isSeeking = false;
    this.isPlaying = false;
    this.lyrics.loadLyricsFromCache(this.songs[index]);
    this.saveProgress();
    Logger.info('MiniPlayer',
      `select result index=${index} song=${this.songs[index].id} title=${this.songs[index].title}`);
    Logger.info('PlayerVM',
      `selected first visible song after library filled: ${this.songs[index].id}`);
  }

  /** 当前播放队列：有歌单队列时按队列顺序，否则为音乐库顺序。每次按当前状态计算。*/
  currentQueueSongs(): Song[] {
    if (this.nasSong !== undefined) {
      return this.nasQueue.all();
    }
    return this.computeQueueSongs();
  }

  private computeQueueSongs(): Song[] {
    return deriveQueueSongs(this.queue.ids, this.queue.clearedByUser, this.computeVisibleSongs(),
      (id: string): Song | undefined => this.songById(id),
      new Set<string>(this.blocklistIds), this.isCloudSongsHidden());
  }

  playlistSongs(id: string): Song[] {
    const playlist: Playlist | undefined = this.playlistController.getPlaylist(id);
    if (playlist === undefined) {
      return [];
    }
    return derivePlaylistSongs(playlist.songIds,
      (songId: string): Song | undefined => this.songById(songId),
      (songId: string): boolean => this.blocklist.isBlocklisted(songId),
      this.isCloudSongsHidden());
  }

  // ---------------- 歌单管理 ----------------

  /** 改变排序方式并持久化；当前播放歌曲通过 id 重新定位。*/
  sortSongs(mode: SongSortMode, ascending: boolean): void {
    // 用户主动排序优先：取消待执行的统计重排，避免 1.2s 后又被旧统计顺序覆盖。
    this.statsSort.cancelPending();
    this.sortMode = mode;
    this.sortAscending = ascending;
    this.applySort(true);
    // 排序即改变可见顺序，通知 Index 同步数据源，避免 LazyForEach 保持旧顺序。
    this.bumpLibraryVersion();
  }

  /** 设置页“平衡歌曲音量”开关：持久化并立即作用于当前歌曲。*/
  setVolumeBalance(enabled: boolean): void {
    this.playbackPrefs.setVolumeBalance(enabled);
  }

  /** 设置页「校准歌曲」可处理的未校准本地歌曲数量（排除本次会话已尝试项）。 */
  pendingLoudnessCalibrationCount(): number {
    return this.loudnessCalibration.pendingCount(this.songs);
  }

  /** 设置页「校准歌曲」：顺序扫描曲库内全部未校准本地歌曲。 */
  calibrateUncalibratedLoudness(): void {
    this.loudnessCalibration.start(this.songs);
  }

  /** 查询系统桌面歌词支持；不支持时关闭并隐藏设置项；失败下次设置页重试。 */
  ensureDesktopLyricSupport(): void {
    this.playbackPrefs.ensureDesktopLyricSupport();
  }

  setDesktopLyricEnabled(enabled: boolean): void {
    this.playbackPrefs.setDesktopLyricEnabled(enabled);
  }

  /** 翻译显示开关：持久化并立即刷新桌面歌词/播控中心/卡片输出（歌词页随 @Trace 刷新）。 */
  setLyricsTranslationEnabled(enabled: boolean): void {
    if (this.lyricsTranslationEnabled === enabled) {
      return;
    }
    this.lyricsTranslationEnabled = enabled;
    this.storage.putBoolean(LYRICS_TRANSLATION_ENABLED_KEY, enabled);
    this.lyrics.refreshLyricsDisplay();
  }

  /** 罗马音显示开关：持久化并立即刷新桌面歌词/播控中心/卡片输出（歌词页随 @Trace 刷新）。 */
  setLyricsRomajiEnabled(enabled: boolean): void {
    if (this.lyricsRomajiEnabled === enabled) {
      return;
    }
    this.lyricsRomajiEnabled = enabled;
    this.storage.putBoolean(LYRICS_ROMAJI_ENABLED_KEY, enabled);
    this.lyrics.refreshLyricsDisplay();
  }

  /** 允许和其他应用同时播放：持久化并立即更新应用音频会话并发模式。 */
  setPlayWithOtherApps(enabled: boolean): void {
    this.playbackPrefs.setPlayWithOtherApps(enabled);
  }

  isMusicFolderAutoSyncEnabled(uri: string): boolean {
    return this.musicFolderAutoSync.isEnabled(uri);
  }

  /** 逐文件夹自动同步开关：委托 MusicFolderAutoSyncScheduler 持久化并在自动同步调度中生效。 */
  setMusicFolderAutoSyncEnabled(uri: string, enabled: boolean): void {
    this.musicFolderAutoSync.setEnabled(uri, enabled);
  }

  /** 文件夹确认已从列表移除后清理其自动同步状态；仍在列表时不动。 */
  pruneMusicFolderAutoSyncKey(uri: string): void {
    this.musicFolderAutoSync.pruneKey(uri);
  }

  /** 歌词菜单注册开关镜像回调；菜单关闭时传 undefined 注销。 */
  setDesktopLyricUiListener(listener: (() => void) | undefined): void {
    this.playbackPrefs.setDesktopLyricUiListener(listener);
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
    // 随机播放顺序依赖歌曲下标：排序后按需重建，避免每次排序都做 O(n) 洗牌。
    this.libraryShuffle.invalidate();
    if (persist) {
      this.storage.data.songs.saveSongs(this.songs);
      this.storage.putNumber('sortMode', this.sortMode);
      this.storage.putBoolean('sortAsc', this.sortAscending);
    }
  }

  /** 按指定方式排序一组歌曲并返回新数组，不修改曲库顺序（二级页局部排序）。*/
  sortSongList(songs: Song[], mode: SongSortMode, ascending: boolean): Song[] {
    return deriveSortedSongs(songs, mode, ascending,
      (song: Song): PlayStat | undefined => this.combinedStatForSong(song));
  }

  // ---------------- 进度 ----------------

  private saveProgress(): void {
    this.playbackProgress.saveProgress();
  }

  /** 自然播完：界面停留在末尾，但记住下次从头开始。*/
  private saveProgressAtStart(): void {
    this.playbackProgress.saveProgressAtStart();
  }

  onBackground(): void {
    this.backgroundCoverSongVersion = this.backgroundSongVersion;
    const current: Song | undefined = this.currentSong();
    this.backgroundCoverPath = current !== undefined ? current.coverPath : '';
    this.backgroundCoverVersion = this.coverVersion;
    this.lyricsUiSignals.enterBackground();
    this.musicFolderAutoSync.onBackground();
    this.audio.setAppForeground(false);
    gripState.stop();
    musicServerController.onAppBackground();
    if (!this.initialized) {
      return;
    }
    this.saveProgress();
  }

  /** 后台期间歌曲或封面变化时递增序号，回前台由可动画封面直接同步到静态底层。 */
  private detectBackgroundCoverChanges(): void {
    const songVersionBefore: number = this.backgroundCoverSongVersion;
    if (songVersionBefore < 0) {
      return;
    }
    this.backgroundCoverSongVersion = -1;
    const current: Song | undefined = this.currentSong();
    const pathNow: string = current !== undefined ? current.coverPath : '';
    if (songVersionBefore !== this.backgroundSongVersion ||
      this.backgroundCoverPath !== pathNow ||
      this.backgroundCoverVersion !== this.coverVersion) {
      this.coverForegroundSyncSeq++;
    }
  }

  onForeground(): void {
    this.detectBackgroundCoverChanges();
    // 先取走后台期间的歌词脏标记，再恢复前台状态：只有歌词真的变化过才重建列表。
    const rebuildNeeded: boolean = this.lyricsUiSignals.enterForeground();
    // 长锁屏后上一轮云同步可能卡死：先放弃无进展的旧同步，恢复 UI 与可重试状态。
    cloudTableSyncService.recoverIfStalled();
    this.audio.setAppForeground(true);
    this.playbackPrefs.notifyDesktopLyricUi();
    notificationSettingsState.refresh();
    // 锁屏/后台自动切歌时，视图暂停期间收到的 lyricsLines 通知不会被消费，
    // 歌词页 List 会停留在旧歌曲的渲染行。普通回前台只重新居中；
    // 只有后台歌词脏标记为真时才请求歌词页卸载/重挂列表，避免每次回前台都闪烁。
    this.lyricsUiSignals.refreshAfterForeground(rebuildNeeded);
    musicServerController.onAppForeground();
    if (!this.initialized) {
      this.musicFolderAutoSync.deferUntilInitialized();
      return;
    }
    gripState.start();
    this.audio.syncState();
    // 后台期间可能错过云端变更通知：回到前台按节流静默补拉。
    this.cloudLibrary.refreshLibraryFromCloudOnForeground();
    this.musicFolderAutoSync.schedule();
  }

  /**
   * 请求歌词页刷新本地歌词镜像并重新居中当前行。
   * LyricsPage 监听 lyricsRecenterSeq，收到后用最新 lyricsLines 就地更新歌词行。
   */
  requestLyricsRecenter(): void {
    this.lyricsUiSignals.requestRecenter();
  }

  private clearMiniPlayerTrackInfoTimer(): void {
    if (this.miniPlayerTrackInfoTimer >= 0) {
      clearTimeout(this.miniPlayerTrackInfoTimer);
      this.miniPlayerTrackInfoTimer = -1;
    }
  }

  private scheduleMiniPlayerTrackInfoExpiry(): void {
    this.clearMiniPlayerTrackInfoTimer();
    const remaining: number = this.miniPlayerTrackInfoDeadline - Date.now();
    if (remaining <= 0) {
      this.miniPlayerTrackInfoVisible = false;
      return;
    }
    this.miniPlayerTrackInfoTimer = setTimeout(() => {
      this.miniPlayerTrackInfoTimer = -1;
      this.syncMiniPlayerTrackInfoWindow();
    }, remaining);
  }

  private syncMiniPlayerTrackInfoWindow(): void {
    if (!this.miniPlayerTrackInfoVisible) {
      return;
    }
    this.scheduleMiniPlayerTrackInfoExpiry();
  }

  /** 切歌/起播后重新开始墙钟 5 秒歌曲信息展示窗口。 */
  private restartMiniPlayerTrackInfoWindow(): void {
    this.miniPlayerTrackInfoVisible = true;
    this.miniPlayerTrackInfoDeadline = Date.now() + MINI_PLAYER_TRACK_INFO_DURATION_MS;
    this.scheduleMiniPlayerTrackInfoExpiry();
  }

  /** 页面重新可见：通知已打开的歌词菜单重读系统桌面歌词开关，并请求歌词页刷新/居中。 */
  onPageShown(): void {
    this.playbackPrefs.notifyDesktopLyricUi();
    notificationSettingsState.refresh();
    this.requestLyricsRecenter();
    this.syncMiniPlayerTrackInfoWindow();
  }

  async release(): Promise<void> {
    if (this.releasePromise !== undefined) {
      return this.releasePromise;
    }
    const wasInitialized: boolean = this.initialized;
    this.initialized = false;
    this.musicFolderAutoSync.reset();
    importSyncNotificationService.cancel();
    void cloudTransferNotificationService.cancel();
    nasTransferNotificationService.cancelAll();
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
    await musicServerController.release();
    cloudTableSyncService.setSyncStatusListener(undefined);
    gripState.stop();
    this.clearMiniPlayerTrackInfoTimer();
    this.playbackLoudness.dispose();
    this.loudnessCalibration.dispose();
    this.importer.dispose();
    this.statsSort.reset();
    this.lyricsUiSignals.dispose();
    this.playbackPrefs.dispose();
    this.covers.flushPendingSave();
    this.cloudCovers.dispose();
    this.cloudLibrary.dispose();
    this.lyrics.release();
    await this.audio.release();
    await this.storage.flush();
  }
}
