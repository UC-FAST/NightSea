import { common } from '@kit.AbilityKit';
import { audio } from '@kit.AudioKit';
import { avSession } from '@kit.AVSessionKit';
import { media } from '@kit.MediaKit';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { I18n } from '../common/I18n';
import { Song } from '../model/Song';
import { PlayModeType } from '../model/PlayMode';
import { DEFAULT_PLAYBACK_SPEED, isPlaybackSpeedSupported } from '../model/PlaybackSpeed';
import { FormCardService } from './FormCardService';
import { backgroundTaskCoordinator } from './BackgroundTaskCoordinator';
import { toAvLoopMode, toAvPlaybackSpeed } from './audio/AudioMappings';
import { AudioLoudnessController } from './audio/AudioLoudnessController';
import { AudioMetadataWriter } from './audio/AudioMetadataWriter';
import { AudioCastController } from './audio/AudioCastController';
import { hasLoudnessTagGain } from './audio/AudioLoudnessMath';
import { SongSourceService } from './SongSourceService';

export interface AudioCallbacks {
  onPlayingChange: (playing: boolean) => void;
  onTime: (timeMs: number) => void;
  onDuration: (durationMs: number) => void;
  onCompleted: () => void;
  onError: (message: string) => void;
  onPlayCommand: () => void;
  onPauseCommand: () => void;
  onNextCommand: () => void;
  onPreviousCommand: () => void;
  onSeekCommand: (timeMs: number) => void;
  /** 播控中心循环模式按钮：isTarget 为 true 时是系统指定的模式，否则为当前模式（由应用决定下一个）。 */
  onLoopModeCommand: (mode: PlayModeType, isTarget: boolean) => void;
  onFavoriteCommand: (assetId: string) => void;
  /** 输出设备变化：deviceName 为空表示本机，isRemote 表示远端投播设备。 */
  onOutputDeviceChanged: (deviceName: string, isRemote: boolean) => void;
  /** 播放采样得到歌曲响度增益后回调，由 ViewModel 持久化到歌曲。 */
  onLoudnessLearned: (songId: string, gainDb: number) => void;
  /** 系统侧桌面歌词 enabled 状态变化，由 ViewModel 同步开关。 */
  onDesktopLyricEnabledChanged: (enabled: boolean) => void;
  /** 桌面歌词开关应用失败；targetEnabled 为本次尝试的目标状态。 */
  onDesktopLyricApplyFailed: (targetEnabled: boolean) => void;
}


const STATE_UPDATE_THROTTLE_MS: number = 1000;
const DESKTOP_LYRIC_VISIBILITY_GUARD_MS: number = 1000;
const CARD_LYRIC_MIN_INTERVAL_MS: number = 1000;

/**
 * AVPlayer 封装 + avSession + 长时任务。
 *
 * 状态机：idle -> initialized -> prepared -> playing/paused -> completed -> released。
 * - initialized 时才能 prepare；prepared 后才能 play/seek；
 * - 每次切歌用 token 作废旧回调，快速连点只会保留最后一次 load；
 * - release 前先 off 所有监听，再关闭文件描述符，避免 fd 泄漏。
 */
export class AudioService {
  private static readonly instance: AudioService = new AudioService();

  static getInstance(): AudioService {
    return AudioService.instance;
  }

  private context: common.UIAbilityContext | undefined = undefined;
  private callbacks: AudioCallbacks | undefined = undefined;
  private player: media.AVPlayer | undefined = undefined;
  private fd: number = -1;
  private state: string = 'idle';
  private token: number = 0;
  private autoPlay: boolean = false;
  private pendingSeek: number = 0;
  private currentSong: Song | undefined = undefined;
  private lastPosition: number = 0;
  private lastDuration: number = 0;
  private lastStateUpdate: number = 0;
  private lastCardSongId: string = '';
  private lastCardPlaying: boolean = false;
  private lastCardFavorite: boolean = false;
  private lastCardDesktopLyric: boolean = false;
  private lastCardLoopMode: number = 2;
  private lastCardLyric: string = '';
  private lastCardNextLyric: string = '';
  private currentLyricLine: string = '';
  private currentNextLyric: string = '';
  private cardLyricTimer: number = -1;
  private lastCardLyricPushAt: number = 0;
  private metadataWriter: AudioMetadataWriter = new AudioMetadataWriter(
    () => this.session,
    () => this.currentSong,
    () => this.lastDuration,
    (force: boolean) => this.syncFormCard(force));

  private session: avSession.AVSession | undefined = undefined;
  private sessionReady: boolean = false;
  private sessionInitializing: boolean = false;
  private sessionToken: number = 0;
  private desktopLyricEnabled: boolean = false;
  private desktopLyricApplied: boolean = false;
  /** 冷启动恢复的展示歌曲：允许在 idle 态显示桌面歌词。 */
  private desktopLyricDisplaySong: boolean = false;
  private desktopLyricVisible: boolean = false;
  private desktopLyricVisibilityRequested: boolean | undefined = undefined;
  private desktopLyricVisibilityToken: number = 0;
  private desktopLyricHideGuardUntil: number = 0;
  private appForeground: boolean = true;
  private desktopLyricQueue: Promise<void> = Promise.resolve();
  private desktopLyricController: avSession.AVSessionController | undefined = undefined;
  private desktopLyricEnabledCallback: (enabled: boolean) => void =
    (enabled: boolean): void => {
      this.onDesktopLyricEnabledFromSystem(enabled);
    };
  private desktopLyricVisibilityCallback: (visible: boolean) => void =
    (visible: boolean): void => {
      this.onDesktopLyricVisibilityChanged(visible);
    };
  private interruptedBySystem: boolean = false;
  private currentLoopMode: avSession.LoopMode = avSession.LoopMode.LOOP_MODE_LIST;
  private currentPlayMode: PlayModeType = PlayModeType.LIST;
  private currentSpeed: number = DEFAULT_PLAYBACK_SPEED;
  private currentFavorite: boolean = false;
  private cast: AudioCastController = new AudioCastController(
    () => this.context,
    () => this.session,
    (name: string, remote: boolean) => {
      if (this.callbacks !== undefined) {
        this.callbacks.onOutputDeviceChanged(name, remote);
      }
    },
    (mode: PlayModeType, isTarget: boolean) => {
      if (this.callbacks !== undefined) {
        this.callbacks.onLoopModeCommand(mode, isTarget);
      }
    },
    () => this.metadataWriter.updateMetadata());
  private loudness: AudioLoudnessController = new AudioLoudnessController(
    () => this.player,
    () => this.currentSong,
    () => this.state,
    () => this.token,
    (id: string, gain: number) => {
      if (this.callbacks !== undefined) {
        this.callbacks.onLoudnessLearned(id, gain);
      }
    });

  init(context: common.UIAbilityContext, callbacks: AudioCallbacks): void {
    this.context = context;
    backgroundTaskCoordinator.init(context);
    this.callbacks = callbacks;
    if (this.sessionReady || this.sessionInitializing) {
      return;
    }
    this.sessionInitializing = true;
    this.initSession();
  }

  /** 语言变化后刷新播控中心标题/歌手/专辑等本地化兜底文案。 */
  refreshLocale(): void {
    this.metadataWriter.updateMetadata();
  }

  private async initSession(): Promise<void> {
    this.unbindDesktopLyricController();
    this.desktopLyricApplied = false;
    this.desktopLyricVisible = false;
    this.desktopLyricVisibilityRequested = undefined;
    this.desktopLyricVisibilityToken++;
    this.desktopLyricHideGuardUntil = 0;
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined) {
      this.sessionInitializing = false;
      return;
    }
    const token: number = ++this.sessionToken;
    let session: avSession.AVSession | undefined = undefined;
    try {
      session = await avSession.createAVSession(context, I18n.t('app_name_short'), 'audio');
      if (token !== this.sessionToken) {
        await session.destroy();
        return;
      }
      this.session = session;
      session.on('play', () => {
        if (this.callbacks !== undefined) {
          this.callbacks.onPlayCommand();
        }
      });
      session.on('pause', () => {
        if (this.callbacks !== undefined) {
          this.callbacks.onPauseCommand();
        }
      });
      session.on('playNext', () => {
        if (this.callbacks !== undefined) {
          this.callbacks.onNextCommand();
        }
      });
      session.on('playPrevious', () => {
        if (this.callbacks !== undefined) {
          this.callbacks.onPreviousCommand();
        }
      });
      session.on('seek', (timeMs: number) => {
        if (this.callbacks !== undefined) {
          this.callbacks.onSeekCommand(timeMs);
        }
      });
      session.on('setLoopMode', (mode: avSession.LoopMode) => {
        this.handleLoopCommand(mode, false);
      });
      session.on('setTargetLoopMode', (mode: avSession.LoopMode) => {
        this.handleLoopCommand(mode, true);
      });
      try {
        session.on('toggleFavorite', (assetId: string) => {
          if (this.callbacks !== undefined) {
            this.callbacks.onFavoriteCommand(assetId);
          }
        });
      } catch (err) {
        Logger.warn('Audio', `favorite command unavailable: ${(err as BusinessError).message}`);
      }
      session.setSupportedLoopModes([
        avSession.LoopMode.LOOP_MODE_SEQUENCE,
        avSession.LoopMode.LOOP_MODE_SINGLE,
        avSession.LoopMode.LOOP_MODE_LIST,
        avSession.LoopMode.LOOP_MODE_SHUFFLE
      ]).catch((err: BusinessError) => {
        Logger.warn('Audio', `supported loop modes failed: ${err.message}`);
      });
      await session.activate();
      if (token !== this.sessionToken) {
        await session.destroy();
        return;
      }
      await this.metadataWriter.prepareEmptyArtwork();
      if (token !== this.sessionToken) {
        await session.destroy();
        return;
      }
      this.sessionReady = true;
      this.metadataWriter.updateMetadata();
      this.updateSessionState();
      this.installOutputDeviceWatcher(session);
      void this.bindDesktopLyricController(session);
      try {
        session.onDesktopLyricVisibilityChanged(this.desktopLyricVisibilityCallback);
      } catch (error) {
        const err = error as BusinessError;
        Logger.warn('Audio', `desktop lyric visibility watch failed: ${err.code} ${err.message}`);
      }
      if (this.desktopLyricEnabled) {
        this.scheduleDesktopLyricApply();
      }
    } catch (err) {
      this.sessionReady = false;
      if (this.session === session) {
        this.session = undefined;
      }
      if (session !== undefined) {
        try {
          await session.destroy();
        } catch (destroyErr) {
          Logger.warn('Audio', `destroy failed session failed: ${(destroyErr as BusinessError).message}`);
        }
      }
      Logger.error('Audio', `create session failed: ${(err as BusinessError).message}`);
    } finally {
      this.sessionInitializing = false;
    }
  }

  /** 当前设备是否支持 AVSession 投播能力。 */
  isCastSupported(): boolean {
    return this.cast.isCastSupported();
  }

  /** 当前设备是否支持系统桌面歌词；undefined 表示查询失败。 */
  async isDesktopLyricSupported(): Promise<boolean | undefined> {
    try {
      return await avSession.isDesktopLyricSupported();
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Audio', `desktop lyric support check failed: ${err.code} ${err.message}`);
      return undefined;
    }
  }

  /** 应用前后台变化；桌面歌词在后台保持显示，回前台先校正开关再补可见性同步。 */
  setAppForeground(visible: boolean): void {
    if (this.appForeground === visible) {
      return;
    }
    this.appForeground = visible;
    if (visible) {
      this.scheduleDesktopLyricForegroundSync();
    }
  }

  /** 回前台查询系统实际桌面歌词开关；系统回调可能因后台被延迟。 */
  private async refreshDesktopLyricEnabledFromSystem(): Promise<void> {
    const controller: avSession.AVSessionController | undefined = this.desktopLyricController;
    if (controller === undefined) {
      return;
    }
    try {
      const enabled: boolean = await controller.isDesktopLyricEnabled();
      if (this.desktopLyricController !== controller) {
        return;
      }
      if (this.desktopLyricEnabled !== enabled || this.desktopLyricApplied !== enabled) {
        Logger.info('Audio', `desktop lyric enabled synced from system: ${enabled}`);
      }
      this.onDesktopLyricEnabledFromSystem(enabled);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Audio', `desktop lyric enabled query failed: ${err.code} ${err.message}`);
    }
  }

  /** 串行排到 enable/disable apply 之后，避免查询结果覆盖 App 内刚切换的状态。 */
  private scheduleDesktopLyricForegroundSync(): void {
    this.desktopLyricQueue = this.desktopLyricQueue
      .then(() => this.refreshDesktopLyricEnabledFromSystem())
      .then(() => this.syncDesktopLyricVisibility())
      .catch((err: BusinessError) => {
        Logger.warn('Audio', `desktop lyric foreground sync failed: ${err.code} ${err.message}`);
      });
  }

  /** 设置桌面歌词开关；会话未就绪时先记录，initSession 完成后应用。 */
  setDesktopLyricEnabled(enabled: boolean): void {
    if (this.desktopLyricEnabled === enabled) {
      return;
    }
    this.desktopLyricEnabled = enabled;
    this.syncFormCard(true);
    this.scheduleDesktopLyricApply();
  }

  private scheduleDesktopLyricApply(): void {
    this.desktopLyricQueue = this.desktopLyricQueue
      .then(() => this.applyDesktopLyricEnabled())
      .catch((err: BusinessError) => {
        Logger.warn('Audio', `desktop lyric apply failed: ${err.code} ${err.message}`);
      });
  }

  private notifyDesktopLyricApplyFailed(targetEnabled: boolean): void {
    if (this.callbacks !== undefined) {
      this.callbacks.onDesktopLyricApplyFailed(targetEnabled);
    }
  }

  private async applyDesktopLyricEnabled(): Promise<void> {
    const session: avSession.AVSession | undefined = this.session;
    if (!this.sessionReady || session === undefined) {
      return;
    }
    if (this.desktopLyricEnabled === this.desktopLyricApplied) {
      this.syncDesktopLyricVisibility();
      return;
    }
    if (this.desktopLyricEnabled) {
      this.desktopLyricVisibilityToken++;
      this.desktopLyricVisibilityRequested = undefined;
      try {
        await session.enableDesktopLyric(true);
        if (this.session !== session || !this.sessionReady) {
          return;
        }
        this.desktopLyricApplied = true;
        if (!this.desktopLyricEnabled) {
          this.scheduleDesktopLyricApply();
          return;
        }
        this.syncDesktopLyricVisibility();
      } catch (error) {
        if (this.session === session && this.sessionReady && this.desktopLyricEnabled) {
          this.desktopLyricVisibilityToken++;
          this.desktopLyricVisibilityRequested = undefined;
          this.desktopLyricEnabled = false;
          this.desktopLyricApplied = false;
          this.desktopLyricVisible = false;
          this.syncFormCard(true);
          this.notifyDesktopLyricApplyFailed(true);
        }
        const err = error as BusinessError;
        Logger.warn('Audio', `desktop lyric enable failed: ${err.code} ${err.message}`);
      }
      return;
    }
    await this.hideDesktopLyricForDisable(session);
    try {
      await session.enableDesktopLyric(false);
      if (this.session !== session || !this.sessionReady) {
        return;
      }
      this.desktopLyricApplied = false;
      this.desktopLyricVisible = false;
      this.desktopLyricVisibilityRequested = undefined;
      this.desktopLyricVisibilityToken++;
      if (this.desktopLyricEnabled) {
        this.scheduleDesktopLyricApply();
      }
    } catch (error) {
      if (this.session === session && this.sessionReady && !this.desktopLyricEnabled) {
        this.desktopLyricEnabled = true;
        this.desktopLyricApplied = true;
        this.desktopLyricVisibilityToken++;
        this.desktopLyricVisibilityRequested = undefined;
        this.syncFormCard(true);
        this.notifyDesktopLyricApplyFailed(false);
        this.syncDesktopLyricVisibility();
      }
      const err = error as BusinessError;
      Logger.warn('Audio', `desktop lyric disable failed: ${err.code} ${err.message}`);
    }
  }

  /** 关闭流程单独隐藏，避免把 transient load/prepare 也当成用户关闭。 */
  private async hideDesktopLyricForDisable(session: avSession.AVSession): Promise<void> {
    this.desktopLyricVisibilityToken++;
    this.desktopLyricVisibilityRequested = undefined;
    this.desktopLyricHideGuardUntil = Date.now() + DESKTOP_LYRIC_VISIBILITY_GUARD_MS;
    if (!this.desktopLyricApplied && !this.desktopLyricVisible) {
      return;
    }
    try {
      await session.setDesktopLyricVisible(false);
      if (this.session === session) {
        this.desktopLyricVisible = false;
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Audio', `desktop lyric hide failed: ${err.code} ${err.message}`);
    }
  }

  /** 桌面歌词可显示：正在播放/暂停，或冷启动展示歌曲的 idle 态。 */
  private desktopLyricShowable(): boolean {
    if (this.currentSong === undefined) {
      return false;
    }
    if (this.state === 'playing' || this.state === 'paused') {
      return true;
    }
    return this.state === 'idle' && this.desktopLyricDisplaySong;
  }

  /** 只在播放/暂停或冷启动展示歌曲时显示；隐藏由禁用、stop、release 显式触发。 */
  private syncDesktopLyricVisibility(): void {
    if (!this.desktopLyricEnabled || !this.desktopLyricApplied || !this.sessionReady) {
      return;
    }
    if (!this.desktopLyricShowable()) {
      return;
    }
    this.requestDesktopLyricVisibility(true);
  }

  /** 串行化可见性请求，并用 token 防止旧 Promise 覆盖新状态。 */
  private requestDesktopLyricVisibility(visible: boolean): void {
    if (!this.sessionReady) {
      return;
    }
    const session: avSession.AVSession | undefined = this.session;
    if (session === undefined) {
      return;
    }
    if (visible && (!this.desktopLyricEnabled || !this.desktopLyricApplied)) {
      return;
    }
    if (!visible && !this.desktopLyricApplied && !this.desktopLyricVisible) {
      return;
    }
    if (this.desktopLyricVisibilityRequested === visible) {
      return;
    }
    if (this.desktopLyricVisibilityRequested === undefined && visible === this.desktopLyricVisible) {
      return;
    }
    this.desktopLyricVisibilityRequested = visible;
    const token: number = ++this.desktopLyricVisibilityToken;
    if (!visible) {
      this.desktopLyricHideGuardUntil = Date.now() + DESKTOP_LYRIC_VISIBILITY_GUARD_MS;
    }
    session.setDesktopLyricVisible(visible).then(() => {
      if (token !== this.desktopLyricVisibilityToken) {
        return;
      }
      this.desktopLyricVisible = visible;
      this.desktopLyricVisibilityRequested = undefined;
    }).catch((err: BusinessError) => {
      if (token !== this.desktopLyricVisibilityToken) {
        return;
      }
      this.desktopLyricVisibilityRequested = undefined;
      Logger.warn('Audio', `desktop lyric visible failed: ${err.code} ${err.message}`);
    });
  }

  private async bindDesktopLyricController(session: avSession.AVSession): Promise<void> {
    try {
      const controller: avSession.AVSessionController = await session.getController();
      if (this.session !== session || !this.sessionReady) {
        await controller.destroy();
        return;
      }
      this.unbindDesktopLyricController();
      this.desktopLyricController = controller;
      controller.onDesktopLyricEnabled(this.desktopLyricEnabledCallback);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Audio', `desktop lyric controller bind failed: ${err.code} ${err.message}`);
    }
  }

  private unbindDesktopLyricController(): void {
    const controller: avSession.AVSessionController | undefined = this.desktopLyricController;
    this.desktopLyricController = undefined;
    if (controller === undefined) {
      return;
    }
    try {
      controller.offDesktopLyricEnabled(this.desktopLyricEnabledCallback);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Audio', `desktop lyric controller off failed: ${err.code} ${err.message}`);
    }
    controller.destroy().catch((err: BusinessError) => {
      Logger.warn('Audio', `desktop lyric controller destroy failed: ${err.code} ${err.message}`);
    });
  }

  private onDesktopLyricEnabledFromSystem(enabled: boolean): void {
    if (this.desktopLyricEnabled === enabled && this.desktopLyricApplied === enabled) {
      return;
    }
    this.desktopLyricEnabled = enabled;
    this.desktopLyricApplied = enabled;
    if (!enabled) {
      this.desktopLyricVisibilityToken++;
      this.desktopLyricVisibilityRequested = undefined;
      this.desktopLyricHideGuardUntil = Date.now() + DESKTOP_LYRIC_VISIBILITY_GUARD_MS;
      const wasVisible: boolean = this.desktopLyricVisible;
      this.desktopLyricVisible = false;
      const session: avSession.AVSession | undefined = this.session;
      if (wasVisible && session !== undefined) {
        session.setDesktopLyricVisible(false).catch((err: BusinessError) => {
          Logger.warn('Audio', `desktop lyric hide failed: ${err.code} ${err.message}`);
        });
      }
    } else {
      this.syncDesktopLyricVisibility();
    }
    this.syncFormCard(true);
    if (this.callbacks !== undefined) {
      this.callbacks.onDesktopLyricEnabledChanged(enabled);
    }
  }

  private onDesktopLyricVisibilityChanged(visible: boolean): void {
    Logger.info('Audio', `desktop lyric visibility cb visible=${visible} ` +
      `requested=${this.desktopLyricVisibilityRequested} local=${this.desktopLyricVisible} ` +
      `fg=${this.appForeground} enabled=${this.desktopLyricEnabled} applied=${this.desktopLyricApplied} ` +
      `state=${this.state}`);
    if (this.desktopLyricVisibilityRequested === visible) {
      this.desktopLyricVisible = visible;
      this.desktopLyricVisibilityRequested = undefined;
      return;
    }
    // 有应用请求在途时，系统回调可能来自上一轮 hide/show，先忽略。
    if (this.desktopLyricVisibilityRequested !== undefined) {
      return;
    }
    if (visible === this.desktopLyricVisible) {
      return;
    }
    this.desktopLyricVisible = visible;
    if (visible) {
      return;
    }
    // 只保护应用自身 hide 的回调；气泡已显示后收到 false 视为用户关闭，后台同样生效。
    if (Date.now() < this.desktopLyricHideGuardUntil) {
      return;
    }
    if (!this.desktopLyricEnabled || !this.desktopLyricApplied || !this.desktopLyricShowable()) {
      return;
    }
    // 前台或后台无应用请求时收到 false，视为用户关闭系统歌词气泡。
    Logger.info('Audio', 'desktop lyric closed by user, disabling');
    this.desktopLyricVisibilityToken++;
    this.desktopLyricVisibilityRequested = undefined;
    this.desktopLyricEnabled = false;
    this.desktopLyricApplied = false;
    this.desktopLyricVisible = false;
    this.syncFormCard(true);
    const session: avSession.AVSession | undefined = this.session;
    if (session !== undefined) {
      session.enableDesktopLyric(false).catch((err: BusinessError) => {
        Logger.warn('Audio', `desktop lyric disable after close failed: ${err.code} ${err.message}`);
      });
    }
    if (this.callbacks !== undefined) {
      this.callbacks.onDesktopLyricEnabledChanged(false);
    }
  }

  /** 拉起系统投播选择器；由系统负责设备发现与音频输出切换。 */
  async openCastPicker(): Promise<void> {
    return this.cast.openCastPicker();
  }

  private installOutputDeviceWatcher(session: avSession.AVSession): void {
    this.cast.installOutputDeviceWatcher(session);
  }

  async load(song: Song, autoPlay: boolean, startPosition: number): Promise<void> {
    const token: number = ++this.token;
    this.desktopLyricDisplaySong = false;
    this.currentSong = song;
    this.resetCardLyric();
    this.loudness.reset();
    this.metadataWriter.resetForLoad();
    this.autoPlay = autoPlay;
    this.pendingSeek = startPosition > 0 ? startPosition : 0;
    this.lastPosition = this.pendingSeek;
    this.lastDuration = song.durationMs;

    await this.destroyPlayer();
    if (token !== this.token) {
      return;
    }

    try {
      const player: media.AVPlayer = await media.createAVPlayer();
      if (token !== this.token) {
        await player.release();
        return;
      }
      this.player = player;
      this.state = 'idle';
      this.bindEvents(player, token);

      await SongSourceService.ensureAccess(song);
      if (token !== this.token) {
        return;
      }
      const file = SongSourceService.openReadOnly(song);
      this.fd = file.fd;
      const stat: fileIo.Stat = fileIo.statSync(file.fd);
      player.fdSrc = { fd: file.fd, offset: 0, length: stat.size };
      if (song.coverPath.length === 0) {
        await this.metadataWriter.prepareEmptyArtwork();
        if (token !== this.token) {
          return;
        }
      }
      this.metadataWriter.updateMetadata();
    } catch (err) {
      if (token === this.token) {
        await this.destroyPlayer();
        await this.stopBackgroundTask();
        this.handlePlaybackFailure();
        if (this.callbacks !== undefined) {
          this.callbacks.onError(I18n.t('open_audio_failed'));
        }
        Logger.error('Audio', `load failed: ${(err as BusinessError).message}`);
      }
    }
  }

  private bindEvents(player: media.AVPlayer, token: number): void {
    player.on('stateChange', (state: media.AVPlayerState) => {
      if (token !== this.token) {
        return;
      }
      this.state = state;
      Logger.info('Audio', `state=${state}`);

      if (state === 'initialized') {
        try {
          // setLoudnessGain 要求 usage 为音乐；该属性只能在 initialized、prepare 之前设置。
          player.audioRendererInfo = {
            usage: audio.StreamUsage.STREAM_USAGE_MUSIC,
            rendererFlags: 0
          };
        } catch (err) {
          Logger.warn('Audio', `set renderer info failed: ${(err as BusinessError).message}`);
        }
        player.prepare().catch((err: BusinessError) => this.handleError(err));
      } else if (state === 'prepared') {
        this.lastDuration = player.duration;
        if (this.callbacks !== undefined) {
          if (player.duration > 0) {
            this.callbacks.onDuration(player.duration);
          }
        }
        this.loudness.resetGain();
        const song: Song | undefined = this.currentSong;
        if (this.loudness.isEnabled() && song !== undefined) {
          if (hasLoudnessTagGain(song)) {
            this.loudness.applyGainDirect(player, song.loudnessGainDb);
          } else if (!this.loudness.isMeasuring() && this.loudness.getMeasuredSongId() === song.id &&
            song.loudnessReady) {
            this.loudness.applyGainDirect(player, song.loudnessGainDb);
          }
        }
        this.applyPlayerSpeed(player);
        if (this.pendingSeek > 0) {
          const target: number = this.pendingSeek;
          try {
            player.seek(target, media.SeekMode.SEEK_CLOSEST);
            this.lastPosition = target;
            this.updateSessionState();
          } catch (err) {
            Logger.warn('Audio', `restore seek failed: ${(err as BusinessError).message}`);
          }
        }
        this.pendingSeek = 0;
        this.updateSessionState();
        if (this.autoPlay) {
          this.autoPlay = false;
          player.play().catch((err: BusinessError) => this.handleError(err));
        }
      } else if (state === 'playing') {
        if (this.callbacks !== undefined) {
          this.callbacks.onPlayingChange(true);
        }
        this.updateSessionState();
        this.startBackgroundTask();
        const song: Song | undefined = this.currentSong;
        if (song !== undefined) {
          if (hasLoudnessTagGain(song)) {
            if (this.loudness.isEnabled() && Math.abs(this.loudness.getCurrentGainDb() - song.loudnessGainDb) > 0.05) {
              this.loudness.applyGainRamp(song.loudnessGainDb);
            }
          } else if (this.loudness.getMeasuredSongId() === song.id) {
            if (!this.loudness.isMeasuring() && this.loudness.isEnabled() && song.loudnessReady &&
              Math.abs(this.loudness.getCurrentGainDb() - song.loudnessGainDb) > 0.05) {
              this.loudness.applyGainRamp(song.loudnessGainDb);
            }
          } else if (!this.loudness.isMeasuring()) {
            this.loudness.startMeasure();
          }
        }
      } else if (state === 'paused') {
        if (this.callbacks !== undefined) {
          this.callbacks.onPlayingChange(false);
        }
        this.updateSessionState();
        this.stopBackgroundTask();
      } else if (state === 'completed') {
        this.loudness.stop();
        if (this.callbacks !== undefined) {
          this.callbacks.onPlayingChange(false);
          this.callbacks.onCompleted();
        }
        this.updateSessionState();
        this.stopBackgroundTask();
      } else if (state === 'error') {
        if (this.callbacks !== undefined) {
          this.callbacks.onError(I18n.t('playback_failed'));
        }
        this.stopBackgroundTask();
        // 错误状态不可恢复；释放后让 hasPlayer() 为 false，下次播放重新加载。
        this.destroyPlayer().catch((err: BusinessError) => {
          Logger.warn('Audio', `destroy failed player failed: ${err.message}`);
        });
        this.handlePlaybackFailure();
      }
    });

    player.on('timeUpdate', (timeMs: number) => {
      if (token !== this.token) {
        return;
      }
      this.lastPosition = timeMs;
      if (this.callbacks !== undefined) {
        this.callbacks.onTime(timeMs);
      }
      this.updateSessionPosition();
    });

    player.on('durationUpdate', (durationMs: number) => {
      if (token !== this.token) {
        return;
      }
      this.lastDuration = durationMs;
      if (this.callbacks !== undefined) {
        this.callbacks.onDuration(durationMs);
      }
    });

    player.on('error', (err: BusinessError) => {
      if (token !== this.token) {
        return;
      }
      this.handleError(err);
    });

    player.on('audioInterrupt', (event: audio.InterruptEvent) => {
      if (token !== this.token) {
        return;
      }
      this.handleAudioInterrupt(event);
    });

    try {
      player.on('amplitudeUpdate', (levels: Array<number>) => {
        if (token !== this.token) {
          return;
        }
        this.loudness.onAmplitude(levels);
      });
    } catch (err) {
      Logger.warn('Audio', `subscribe amplitude failed: ${(err as BusinessError).message}`);
    }
  }

  async toggle(): Promise<void> {
    if (this.state === 'playing') {
      await this.pause();
    } else {
      await this.play();
    }
  }

  async play(): Promise<void> {
    const player: media.AVPlayer | undefined = this.player;
    if (player === undefined) {
      return;
    }
    try {
      if (this.state === 'completed') {
        // 先 seek 回 0，等状态真正离开 completed 再 play，避免在 completed 上直接 play 抛错
        try {
          player.seek(0, media.SeekMode.SEEK_CLOSEST);
          this.lastPosition = 0;
        } catch (err) {
          this.handleError(err);
          return;
        }
        setTimeout(() => {
          if (this.player === player) {
            this.applyPlayerSpeed(player);
            player.play().catch((err: BusinessError) => this.handleError(err));
          }
        }, 120);
        return;
      }
      if (this.state === 'prepared' || this.state === 'paused') {
        await player.play();
      }
    } catch (err) {
      this.handleError(err);
    }
  }

  async pause(): Promise<void> {
    const player: media.AVPlayer | undefined = this.player;
    if (player === undefined || this.state !== 'playing') {
      return;
    }
    // 用户/播控中心主动暂停后，焦点恢复时不再自动续播
    this.interruptedBySystem = false;
    try {
      await player.pause();
    } catch (err) {
      this.handleError(err);
    }
  }

  /** 删除当前歌曲时彻底释放播放器，避免文件句柄占用。 */
  async stop(): Promise<void> {
    const token: number = ++this.token;
    this.desktopLyricDisplaySong = false;
    this.requestDesktopLyricVisibility(false);
    await this.destroyPlayer();
    if (token !== this.token) {
      return;
    }
    this.currentSong = undefined;
    this.resetCardLyric();
    this.autoPlay = false;
    this.pendingSeek = 0;
    this.lastPosition = 0;
    this.lastDuration = 0;
    await this.stopBackgroundTask();
    this.updateSessionState();
  }

  seek(timeMs: number): void {
    const player: media.AVPlayer | undefined = this.player;
    if (player === undefined) {
      return;
    }
    if (this.state !== 'prepared' && this.state !== 'playing' &&
      this.state !== 'paused' && this.state !== 'completed') {
      return;
    }
    try {
      player.seek(timeMs, media.SeekMode.SEEK_CLOSEST);
      this.lastPosition = timeMs;
      this.updateSessionState();
    } catch (err) {
      this.handleError(err);
    }
  }

  hasPlayer(): boolean {
    return this.player !== undefined;
  }

  setVolumeBalance(enabled: boolean, song: Song | undefined): void {
    this.loudness.setVolumeBalance(enabled, song);
  }

  private handleLoopCommand(mode: avSession.LoopMode, isTarget: boolean): void {
    this.cast.handleLoopCommand(mode, isTarget);
  }

  /** 同步当前歌曲收藏状态到播控中心，并刷新爱心按钮。 */
  setFavoriteState(favorite: boolean): void {
    this.currentFavorite = favorite;
    this.updateSessionState();
    this.syncFormCard(false);
  }

  /** 封面异步补齐后刷新播控中心/卡片元数据。 */
  refreshMetadata(): void {
    this.metadataWriter.updateMetadata();
  }

  /** 展示歌曲的空闲态元数据：删除当前歌曲后的替身展示，或冷启动未播放时的当前歌曲。 */
  setDisplaySong(song: Song, favorite: boolean, allowDesktopLyric: boolean = false): void {
    this.desktopLyricDisplaySong = allowDesktopLyric;
    this.currentSong = song;
    this.currentFavorite = favorite;
    this.autoPlay = false;
    this.state = 'idle';
    this.lastPosition = 0;
    this.lastDuration = song.durationMs;
    this.metadataWriter.clearForDisplaySong();
    this.metadataWriter.updateMetadata();
    this.updateSessionState();
  }

  setLoopMode(mode: PlayModeType): void {
    this.currentPlayMode = mode;
    this.currentLoopMode = toAvLoopMode(mode);
    this.syncFormCard(true);
    const session: avSession.AVSession | undefined = this.session;
    if (session === undefined) {
      return;
    }
    session.setAVPlaybackState({ loopMode: this.currentLoopMode })
      .catch((err: BusinessError) => Logger.warn('Audio', `loop failed: ${err.message}`));
  }

  /**
   * 预埋倍速：暂无 UI 入口，由 PlayerViewModel 全局设置。
   * 播放器未就绪时只记录，prepared 后自动应用；切歌时新播放器也会重放。
   */
  setSpeed(speed: number): void {
    if (!isPlaybackSpeedSupported(speed)) {
      Logger.warn('Audio', `unsupported speed=${speed}`);
      return;
    }
    if (this.currentSpeed !== speed) {
      Logger.info('Audio', `speed=${speed}`);
    }
    this.currentSpeed = speed;
    const player: media.AVPlayer | undefined = this.player;
    if (player !== undefined && (this.state === 'prepared' || this.state === 'playing' ||
      this.state === 'paused' || this.state === 'completed')) {
      this.applyPlayerSpeed(player);
    }
    if (this.session !== undefined) {
      this.updateSessionState();
    }
  }

  private applyPlayerSpeed(player: media.AVPlayer): void {
    try {
      player.setSpeed(toAvPlaybackSpeed(this.currentSpeed));
    } catch (err) {
      Logger.warn('Audio', `set speed failed: ${(err as BusinessError).message}`);
    }
  }

  /** 同步完整 LRC 与当前行到播控中心（任务栏下拉菜单）。 */
  setLyrics(lyric: string, singleLine: string, nextLine: string = ''): void {
    this.currentLyricLine = singleLine;
    this.currentNextLyric = nextLine;
    this.metadataWriter.setLyrics(lyric, singleLine);
    this.scheduleCardLyricSync(true);
  }

  /** 歌词行变化时只更新当前行，避免重复加载封面。 */
  updateLyricLine(singleLine: string, nextLine: string = ''): void {
    if (singleLine === this.currentLyricLine && nextLine === this.currentNextLyric) {
      return;
    }
    this.currentLyricLine = singleLine;
    this.currentNextLyric = nextLine;
    this.metadataWriter.updateLyricLine(singleLine);
    this.scheduleCardLyricSync(false);
  }

  /** 卡片歌词最小 1 秒节流；定时器期间的行变化在触发时取最新行。 */
  private scheduleCardLyricSync(immediate: boolean): void {
    if (this.cardLyricTimer >= 0) {
      return;
    }
    const elapsed: number = Date.now() - this.lastCardLyricPushAt;
    const delay: number = immediate ? 0 : Math.max(0, CARD_LYRIC_MIN_INTERVAL_MS - elapsed);
    this.cardLyricTimer = setTimeout(() => {
      this.cardLyricTimer = -1;
      this.lastCardLyricPushAt = Date.now();
      FormCardService.updateLyric(this.context, this.currentLyricLine, this.currentNextLyric);
    }, delay);
  }

  /** 新歌/停止时清空卡片歌词，避免上一首残留。 */
  private resetCardLyric(): void {
    if (this.cardLyricTimer >= 0) {
      clearTimeout(this.cardLyricTimer);
      this.cardLyricTimer = -1;
    }
    this.currentLyricLine = '';
    this.currentNextLyric = '';
    this.lastCardLyricPushAt = 0;
    FormCardService.updateLyric(this.context, '', '');
  }

  /** 切后台再回前台时重新对齐播控中心状态。 */
  syncState(): void {
    this.metadataWriter.updateMetadata();
    this.updateSessionState();
  }

  private updateSessionPosition(): void {
    const now: number = Date.now();
    if (now - this.lastStateUpdate < STATE_UPDATE_THROTTLE_MS) {
      return;
    }
    this.lastStateUpdate = now;
    this.updateSessionState();
  }

  private updateSessionState(): void {
    this.syncFormCard(false);
    const session: avSession.AVSession | undefined = this.session;
    if (session === undefined) {
      return;
    }
    let stateValue: avSession.PlaybackState = avSession.PlaybackState.PLAYBACK_STATE_INITIAL;
    if (this.state === 'playing') {
      stateValue = avSession.PlaybackState.PLAYBACK_STATE_PLAY;
    } else if (this.state === 'paused' || this.state === 'completed') {
      stateValue = avSession.PlaybackState.PLAYBACK_STATE_PAUSE;
    } else if (this.state === 'prepared') {
      stateValue = avSession.PlaybackState.PLAYBACK_STATE_PREPARE;
    } else if (this.state === 'stopped') {
      stateValue = avSession.PlaybackState.PLAYBACK_STATE_STOP;
    }
    const position: avSession.PlaybackPosition = {
      elapsedTime: this.lastPosition,
      updateTime: Date.now()
    };
    const playbackState: avSession.AVPlaybackState = {
      state: stateValue,
      position: position,
      speed: this.currentSpeed,
      duration: this.lastDuration,
      loopMode: this.currentLoopMode,
      isFavorite: this.currentFavorite
    };
    session.setAVPlaybackState(playbackState)
      .catch((err: BusinessError) => Logger.warn('Audio', `state failed: ${err.message}`));
    this.syncDesktopLyricVisibility();
  }

  /** 播放/加载失败：隐藏歌词气泡并刷新播控/卡片，避免停留在播放中。 */
  private handlePlaybackFailure(): void {
    this.autoPlay = false;
    this.requestDesktopLyricVisibility(false);
    this.updateSessionState();
  }

  /** 切歌加载期间 autoPlay 已排队，卡片保持播放态，避免 prepared 前先闪暂停。 */
  private cardPlaying(): boolean {
    if (this.state === 'playing') {
      return true;
    }
    return this.autoPlay &&
      (this.state === 'idle' || this.state === 'initialized' || this.state === 'prepared');
  }

  private syncFormCard(force: boolean): void {
    const song: Song | undefined = this.currentSong;
    if (song === undefined && this.lastCardSongId.length === 0) {
      // 冷启动尚未播放过任何歌曲：保留上次卡片快照，避免清空
      return;
    }
    const songId: string = song !== undefined ? song.id : '';
    const playing: boolean = this.cardPlaying();
    const favorite: boolean = this.currentFavorite;
    const desktopLyric: boolean = this.desktopLyricEnabled;
    const loopMode: number = this.currentPlayMode;
    const lyric: string = this.currentLyricLine;
    const nextLyric: string = this.currentNextLyric;
    if (!force && songId === this.lastCardSongId && playing === this.lastCardPlaying &&
      favorite === this.lastCardFavorite && desktopLyric === this.lastCardDesktopLyric &&
      loopMode === this.lastCardLoopMode && lyric === this.lastCardLyric &&
      nextLyric === this.lastCardNextLyric) {
      return;
    }
    this.lastCardSongId = songId;
    this.lastCardPlaying = playing;
    this.lastCardFavorite = favorite;
    this.lastCardDesktopLyric = desktopLyric;
    this.lastCardLoopMode = loopMode;
    this.lastCardLyric = lyric;
    this.lastCardNextLyric = nextLyric;
    FormCardService.sync(this.context, song, playing, favorite, desktopLyric, loopMode, lyric, nextLyric);
  }

  private async startBackgroundTask(): Promise<void> {
    await backgroundTaskCoordinator.setAudioActive(true);
  }

  private async stopBackgroundTask(): Promise<void> {
    await backgroundTaskCoordinator.setAudioActive(false);
  }

  private async destroyPlayer(): Promise<void> {
    const player: media.AVPlayer | undefined = this.player;
    const fd: number = this.fd;
    this.player = undefined;
    this.fd = -1;
    this.state = 'idle';
    this.loudness.reset();
    if (player !== undefined) {
      try {
        player.off('stateChange');
        player.off('timeUpdate');
        player.off('durationUpdate');
        player.off('error');
        player.off('audioInterrupt');
        player.off('amplitudeUpdate');
      } catch (err) {
        Logger.warn('Audio', 'off listeners failed');
      }
      try {
        await player.release();
      } catch (err) {
        Logger.warn('Audio', `release failed: ${(err as BusinessError).message}`);
      }
    }
    if (fd >= 0) {
      try {
        fileIo.closeSync(fd);
      } catch (err) {
        Logger.warn('Audio', 'close fd failed');
      }
    }
  }

  private handleError(err: BusinessError): void {
    Logger.error('Audio', `player error: ${err.message}`);
    if (this.callbacks !== undefined) {
      this.callbacks.onError(I18n.t('playback_error'));
    }
  }

  /** 系统音频焦点：来电/其他应用播放时暂停，焦点恢复后按需续播。 */
  private handleAudioInterrupt(event: audio.InterruptEvent): void {
    const player: media.AVPlayer | undefined = this.player;
    if (event.hintType === audio.InterruptHint.INTERRUPT_HINT_PAUSE) {
      if (this.state === 'playing' && player !== undefined) {
        this.interruptedBySystem = true;
        player.pause().catch((err: BusinessError) => {
          Logger.warn('Audio', `interrupt pause failed: ${err.message}`);
        });
      }
      return;
    }
    if (event.hintType === audio.InterruptHint.INTERRUPT_HINT_STOP) {
      this.interruptedBySystem = false;
      if (this.state === 'playing' && player !== undefined) {
        player.pause().catch((err: BusinessError) => {
          Logger.warn('Audio', `interrupt stop failed: ${err.message}`);
        });
      }
      return;
    }
    if (event.hintType === audio.InterruptHint.INTERRUPT_HINT_RESUME) {
      const shouldResume: boolean = this.interruptedBySystem;
      this.interruptedBySystem = false;
      if (shouldResume && this.state === 'paused' && player !== undefined) {
        player.play().catch((err: BusinessError) => {
          Logger.warn('Audio', `interrupt resume failed: ${err.message}`);
        });
      }
    }
  }

  /** 页面销毁 / Ability 退出时释放全部资源。 */
  async release(): Promise<void> {
    this.token++;
    this.sessionToken++;
    this.desktopLyricDisplaySong = false;
    this.unbindDesktopLyricController();
    const lyricSession: avSession.AVSession | undefined = this.session;
    if (lyricSession !== undefined) {
      try {
        lyricSession.offDesktopLyricVisibilityChanged(this.desktopLyricVisibilityCallback);
      } catch (error) {
        const err = error as BusinessError;
        Logger.warn('Audio', `desktop lyric visibility unwatch failed: ${err.code} ${err.message}`);
      }
    }
    if (lyricSession !== undefined && this.desktopLyricApplied) {
      try {
        await lyricSession.setDesktopLyricVisible(false);
      } catch (error) {
        const err = error as BusinessError;
        Logger.warn('Audio', `desktop lyric hide on release failed: ${err.code} ${err.message}`);
      }
    }
    this.resetCardLyric();
    this.desktopLyricVisibilityToken++;
    this.desktopLyricVisibilityRequested = undefined;
    this.desktopLyricApplied = false;
    this.desktopLyricVisible = false;
    this.metadataWriter.destroy();
    this.sessionReady = false;
    this.interruptedBySystem = false;
    const cardSong: Song | undefined = this.currentSong;
    if (cardSong !== undefined) {
      this.state = 'idle';
      FormCardService.sync(this.context, cardSong, false, this.currentFavorite,
        this.desktopLyricEnabled, this.currentPlayMode, this.currentLyricLine,
        this.currentNextLyric);
    }
    await this.destroyPlayer();
    await this.stopBackgroundTask();
    const session: avSession.AVSession | undefined = this.session;
    this.session = undefined;
    if (session !== undefined) {
      try {
        await session.destroy();
      } catch (err) {
        Logger.warn('Audio', `destroy session failed: ${(err as BusinessError).message}`);
      }
    }
    this.callbacks = undefined;
    this.currentSong = undefined;
    this.sessionReady = false;
  }
}
