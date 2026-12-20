import { common } from '@kit.AbilityKit';
import { audio } from '@kit.AudioKit';
import { avSession } from '@kit.AVSessionKit';
import { image } from '@kit.ImageKit';
import { media } from '@kit.MediaKit';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { I18n } from '../common/I18n';
import { Song } from '../model/Song';
import { PlayModeType } from '../model/PlayMode';
import { DEFAULT_PLAYBACK_SPEED, isPlaybackSpeedSupported } from '../model/PlaybackSpeed';
import { backgroundTaskCoordinator } from './BackgroundTaskCoordinator';
import {
  decideOnInterruptHint,
  decideOnPlayerPaused,
  InterruptAction,
  InterruptDecision,
  InterruptHintKind,
  InterruptWaitPhase
} from './audio/AudioInterruptRules';
import { toAvLoopMode, toAvPlaybackSpeed } from './audio/AudioMappings';
import { AudioLoudnessController } from './audio/AudioLoudnessController';
import { CastSessionController, CastSessionHost } from './audio/CastSessionController';
import { DesktopLyricController, DesktopLyricHost } from './audio/DesktopLyricController';
import { PlaybackSessionBinder, PlaybackSessionHost } from './audio/PlaybackSessionBinder';
import { SongSourceService } from './SongSourceService';
import { NasStreamSource } from './nas/NasStreamSource';
import { smbHttpBridge } from './smb/SmbHttpBridge';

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
  /** 输出设备变化：deviceName 为空表示本机，isRemote 表示 AVSession 远端投播设备（蓝牙 A2DP 仍为本机）。 */
  onOutputDeviceChanged: (deviceName: string, isRemote: boolean) => void;
  /** 投播失败提示；message 为可直接展示的文案。 */
  onCastError: (message: string) => void;
  /** 播放采样得到歌曲响度增益与峰值后回调，由 ViewModel 持久化到歌曲。 */
  onLoudnessLearned: (songId: string, gainDb: number, peak: number) => void;
  /** 系统侧桌面歌词 enabled 状态变化，由 ViewModel 同步开关。 */
  onDesktopLyricEnabledChanged: (enabled: boolean) => void;
  /** 桌面歌词开关应用失败；targetEnabled 为本次尝试的目标状态。 */
  onDesktopLyricApplyFailed: (targetEnabled: boolean) => void;
}

/**
 * AVPlayer 封装 + 音频焦点/混音会话 + 长时任务。
 * AVSession/元数据/卡片由 PlaybackSessionBinder，桌面歌词由 DesktopLyricController，
 * 投播状态机由 CastSessionController 负责；三者经各自 Host 接口读写本类的播放器状态。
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
  private smbMediaLoader: media.MediaSourceLoader | undefined = undefined;
  private nasMediaSource: media.MediaSource | undefined = undefined;
  private fd: number = -1;
  private state: string = 'idle';
  private token: number = 0;
  private autoPlay: boolean = false;
  private pendingSeek: number = 0;
  private currentSong: Song | undefined = undefined;
  private lastPosition: number = 0;
  private lastDuration: number = 0;
  private binder: PlaybackSessionBinder = new PlaybackSessionBinder(this.createSessionHost());
  private desktopLyric: DesktopLyricController = new DesktopLyricController(this.createDesktopLyricHost());
  private playWithOtherApps: boolean = false;
  private appForeground: boolean = true;
  private audioSessionManager: audio.AudioSessionManager | undefined = undefined;
  private audioSessionActive: boolean = false;
  private audioSessionMixActive: boolean = false;
  private audioSessionCallbackBound: boolean = false;
  private audioSessionQueue: Promise<void> = Promise.resolve();
  private audioSessionDeactivatedCallback: (event: audio.AudioSessionDeactivatedEvent) => void =
    (event: audio.AudioSessionDeactivatedEvent): void => {
      this.audioSessionActive = false;
      this.audioSessionMixActive = false;
      Logger.info('Audio', `audio session deactivated reason=${event.reason}`);
    };
  private interruptPhase: InterruptWaitPhase = InterruptWaitPhase.NONE;
  private currentLoopMode: avSession.LoopMode = avSession.LoopMode.LOOP_MODE_LIST;
  private currentPlayMode: PlayModeType = PlayModeType.LIST;
  private currentSpeed: number = DEFAULT_PLAYBACK_SPEED;
  private castSession: CastSessionController = new CastSessionController(this.createCastSessionHost());
  private loudness: AudioLoudnessController = new AudioLoudnessController(
    () => this.player,
    () => this.currentSong,
    () => this.state,
    () => this.token,
    (id: string, gain: number, peak: number) => {
      if (this.callbacks !== undefined) {
        this.callbacks.onLoudnessLearned(id, gain, peak);
      }
    });

  init(context: common.UIAbilityContext, callbacks: AudioCallbacks): void {
    this.context = context;
    backgroundTaskCoordinator.init(context);
    this.callbacks = callbacks;
    void this.requestAudioSessionUpdate();
    this.binder.ensureSession();
  }

  private createSessionHost(): PlaybackSessionHost {
    const host: PlaybackSessionHost = {
      getContext: (): common.UIAbilityContext | undefined => this.context,
      getSong: (): Song | undefined => this.currentSong,
      getState: (): string => this.state,
      isAutoPlay: (): boolean => this.autoPlay,
      getPosition: (): number => this.lastPosition,
      getDuration: (): number => this.lastDuration,
      getSpeed: (): number => this.currentSpeed,
      getLoopMode: (): avSession.LoopMode => this.currentLoopMode,
      getPlayMode: (): number => this.currentPlayMode,
      isDesktopLyricEnabled: (): boolean => this.desktopLyric.isEnabled(),
      syncDesktopLyricVisibility: (): void => {
        this.desktopLyric.syncVisibility();
      },
      onSessionInitStart: (): void => {
        this.castSession.resetCast();
        this.desktopLyric.resetForSessionInit();
      },
      onSessionReady: (session: avSession.AVSession): void => {
        this.castSession.installOutputDeviceWatcher(session);
        this.desktopLyric.attachSession(session);
      },
      onPlayCommand: (): void => {
        if (this.callbacks !== undefined) {
          this.callbacks.onPlayCommand();
        }
      },
      onPauseCommand: (): void => {
        if (this.callbacks !== undefined) {
          this.callbacks.onPauseCommand();
        }
      },
      onNextCommand: (): void => {
        if (this.callbacks !== undefined) {
          this.callbacks.onNextCommand();
        }
      },
      onPreviousCommand: (): void => {
        if (this.callbacks !== undefined) {
          this.callbacks.onPreviousCommand();
        }
      },
      onSeekCommand: (timeMs: number): void => {
        if (this.callbacks !== undefined) {
          this.callbacks.onSeekCommand(timeMs);
        }
      },
      onLoopCommand: (mode: avSession.LoopMode, isTarget: boolean): void => {
        this.castSession.handleLoopCommand(mode, isTarget);
      },
      onFavoriteCommand: (assetId: string): void => {
        if (this.callbacks !== undefined) {
          this.callbacks.onFavoriteCommand(assetId);
        }
      }
    };
    return host;
  }

  private createDesktopLyricHost(): DesktopLyricHost {
    const host: DesktopLyricHost = {
      getSession: (): avSession.AVSession | undefined => this.binder.getSession(),
      isSessionReady: (): boolean => this.binder.isReady(),
      hasSong: (): boolean => this.currentSong !== undefined,
      getState: (): string => this.state,
      syncFormCard: (force: boolean): void => {
        this.binder.syncFormCard(force);
      },
      onEnabledChanged: (enabled: boolean): void => {
        if (this.callbacks !== undefined) {
          this.callbacks.onDesktopLyricEnabledChanged(enabled);
        }
      },
      onApplyFailed: (targetEnabled: boolean): void => {
        if (this.callbacks !== undefined) {
          this.callbacks.onDesktopLyricApplyFailed(targetEnabled);
        }
      }
    };
    return host;
  }

  private createCastSessionHost(): CastSessionHost {
    const host: CastSessionHost = {
      getSession: (): avSession.AVSession | undefined => this.binder.getSession(),
      getContext: (): common.UIAbilityContext | undefined => this.context,
      getSong: (): Song | undefined => this.currentSong,
      getState: (): string => this.state,
      setState: (state: string): void => {
        this.state = state;
      },
      getPosition: (): number => this.lastPosition,
      setPosition: (positionMs: number): void => {
        this.lastPosition = positionMs;
      },
      getDuration: (): number => this.lastDuration,
      setDuration: (durationMs: number): void => {
        this.lastDuration = durationMs;
      },
      getToken: (): number => this.token,
      advanceToken: (): number => ++this.token,
      getLoopMode: (): avSession.LoopMode => this.currentLoopMode,
      getSpeed: (): number => this.currentSpeed,
      getLyric: (): string => this.binder.avSessionMetadataWriter.getLyricText(),
      getArtwork: (song: Song): Promise<image.PixelMap | undefined> =>
        this.binder.avSessionMetadataWriter.getArtworkForSong(song),
      getAlbumCoverUri: (song: Song): string => this.binder.avSessionMetadataWriter.getAlbumCoverUri(song),
      updateMetadata: (): void => {
        this.binder.avSessionMetadataWriter.updateMetadata();
      },
      updateSessionState: (): void => {
        this.binder.updateSessionState();
      },
      updateSessionPosition: (): void => {
        this.binder.updateSessionPosition();
      },
      destroyPlayer: (): Promise<void> => this.destroyPlayer(),
      loadLocal: (song: Song, autoPlay: boolean, startPosition: number): Promise<void> =>
        this.load(song, autoPlay, startPosition),
      startBackgroundTask: (): Promise<void> => this.startBackgroundTask(),
      stopBackgroundTask: (): Promise<void> => this.stopBackgroundTask(),
      requestAudioSessionUpdate: (): Promise<void> => this.requestAudioSessionUpdate(),
      releaseAudioSession: (): Promise<void> => this.releaseAudioSessionForCast(),
      onOutputDeviceChanged: (deviceName: string, isRemote: boolean): void => {
        if (this.callbacks !== undefined) {
          this.callbacks.onOutputDeviceChanged(deviceName, isRemote);
        }
      },
      onCastError: (message: string): void => {
        if (this.callbacks !== undefined) {
          this.callbacks.onCastError(message);
        }
      },
      onTime: (timeMs: number): void => {
        if (this.callbacks !== undefined) {
          this.callbacks.onTime(timeMs);
        }
      },
      onDuration: (durationMs: number): void => {
        if (this.callbacks !== undefined) {
          this.callbacks.onDuration(durationMs);
        }
      },
      onPlayingChange: (playing: boolean): void => {
        if (this.callbacks !== undefined) {
          this.callbacks.onPlayingChange(playing);
        }
      },
      onCompleted: (): void => {
        if (this.callbacks !== undefined) {
          this.callbacks.onCompleted();
        }
      },
      onNextCommand: (): void => {
        if (this.callbacks !== undefined) {
          this.callbacks.onNextCommand();
        }
      },
      onPreviousCommand: (): void => {
        if (this.callbacks !== undefined) {
          this.callbacks.onPreviousCommand();
        }
      },
      onLoopModeCommand: (mode: PlayModeType, isTarget: boolean): void => {
        if (this.callbacks !== undefined) {
          this.callbacks.onLoopModeCommand(mode, isTarget);
        }
      }
    };
    return host;
  }

  /** 语言变化后刷新播控中心标题/歌手/专辑等本地化兜底文案。 */
  refreshLocale(): void {
    this.binder.avSessionMetadataWriter.updateMetadata();
  }

  /** 当前设备是否支持 AVSession 投播能力。 */
  isCastSupported(): boolean {
    return this.castSession.isCastSupported();
  }

  /** 当前设备是否支持系统桌面歌词；undefined 表示查询失败。 */
  async isDesktopLyricSupported(): Promise<boolean | undefined> {
    return this.desktopLyric.isSupported();
  }

  /** 应用前后台变化；桌面歌词在后台保持显示，回前台先校正开关再补可见性同步。 */
  setAppForeground(visible: boolean): void {
    this.appForeground = visible;
    this.desktopLyric.setAppForeground(visible);
    this.cancelInterruptWaitForBackground();
  }

  /** 设置桌面歌词开关；会话未就绪时先记录，initSession 完成后应用。 */
  setDesktopLyricEnabled(enabled: boolean): void {
    this.desktopLyric.setEnabled(enabled);
  }

  /** 拉起系统投播选择器；由系统负责设备发现与音频输出切换。 */
  async openCastPicker(): Promise<void> {
    return this.castSession.openCastPicker();
  }

  private async releaseAudioSessionForCast(): Promise<void> {
    const manager: audio.AudioSessionManager | undefined = this.getAudioSessionManager();
    if (manager === undefined) {
      return;
    }
    await this.releasePlayWithOtherAppsSession(manager);
  }

  async load(song: Song, autoPlay: boolean, startPosition: number): Promise<void> {
    const token: number = ++this.token;
    const wasWaitingInterrupt: boolean = this.interruptPhase !== InterruptWaitPhase.NONE;
    this.interruptPhase = InterruptWaitPhase.NONE;
    this.desktopLyric.setDisplaySongAllowed(false);
    this.currentSong = song;
    this.binder.resetCardLyric();
    this.loudness.reset();
    this.binder.avSessionMetadataWriter.resetForLoad();
    this.autoPlay = autoPlay;
    this.pendingSeek = startPosition > 0 ? startPosition : 0;
    this.lastPosition = this.pendingSeek;
    this.lastDuration = song.durationMs;

    await this.destroyPlayer();
    if (token !== this.token) {
      return;
    }
    if (wasWaitingInterrupt && !autoPlay && !this.castSession.isActive()) {
      await this.stopBackgroundTask();
    }

    if (this.castSession.isActive()) {
      this.pendingSeek = 0;
      await this.castSession.loadOnCast(song, autoPlay, startPosition, token);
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
        await this.binder.avSessionMetadataWriter.prepareEmptyArtwork();
        if (token !== this.token) {
          return;
        }
      }
      this.binder.avSessionMetadataWriter.updateMetadata();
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

  /** 在线播放 NAS（WebDAV/SMB/DLNA）音频：使用 createMediaSourceWithUrl + setMediaSource，不打开本地 fd。 */
  async loadNasStream(song: Song, source: NasStreamSource, autoPlay: boolean,
    startPosition: number): Promise<void> {
    const token: number = ++this.token;
    const wasWaitingInterrupt: boolean = this.interruptPhase !== InterruptWaitPhase.NONE;
    this.interruptPhase = InterruptWaitPhase.NONE;
    this.desktopLyric.setDisplaySongAllowed(false);
    this.currentSong = song;
    this.binder.resetCardLyric();
    this.loudness.reset();
    this.binder.avSessionMetadataWriter.resetForLoad();
    this.autoPlay = autoPlay;
    this.pendingSeek = startPosition > 0 ? startPosition : 0;
    this.lastPosition = this.pendingSeek;
    this.lastDuration = song.durationMs;

    await this.destroyPlayer();
    if (token !== this.token) {
      return;
    }
    if (wasWaitingInterrupt && !autoPlay && !this.castSession.isActive()) {
      await this.stopBackgroundTask();
    }
    if (this.castSession.isActive()) {
      await this.castSession.leaveForNasPlayback();
      if (token !== this.token) {
        return;
      }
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
      const mediaSource: media.MediaSource =
        media.createMediaSourceWithUrl(source.url, source.headers);
      this.nasMediaSource = mediaSource;
      const smbLoader: media.MediaSourceLoader | undefined =
        smbHttpBridge.createMediaSourceLoader(source.url);
      if (smbLoader !== undefined) {
        this.smbMediaLoader = smbLoader;
        mediaSource.setMediaResourceLoaderDelegate(smbLoader);
      }
      await player.setMediaSource(mediaSource);
      if (token !== this.token) {
        return;
      }
      if (song.coverPath.length === 0) {
        await this.binder.avSessionMetadataWriter.prepareEmptyArtwork();
        if (token !== this.token) {
          return;
        }
      }
      this.binder.avSessionMetadataWriter.updateMetadata();
    } catch (err) {
      if (token === this.token) {
        await this.destroyPlayer();
        await this.stopBackgroundTask();
        this.handlePlaybackFailure();
        if (this.callbacks !== undefined) {
          this.callbacks.onError(I18n.t('online_playback_failed'));
        }
        Logger.error('Audio', `load nas stream failed: ${(err as BusinessError).message}`);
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
        if (this.loudness.isEnabled() && song !== undefined && this.loudness.isCalibratedSong(song)) {
          this.loudness.applyGainDirect(player, this.loudness.gainForSong(song));
        }
        this.applyPlayerSpeed(player);
        if (this.pendingSeek > 0) {
          const target: number = this.pendingSeek;
          try {
            player.seek(target, media.SeekMode.SEEK_CLOSEST);
            this.lastPosition = target;
            this.binder.updateSessionState();
          } catch (err) {
            Logger.warn('Audio', `restore seek failed: ${(err as BusinessError).message}`);
          }
        }
        this.pendingSeek = 0;
        this.binder.updateSessionState();
        if (this.autoPlay) {
          this.autoPlay = false;
          this.startPlayer(player, token).catch((err: BusinessError) => this.handleError(err));
        }
      } else if (state === 'playing') {
        this.interruptPhase = InterruptWaitPhase.NONE;
        if (this.callbacks !== undefined) {
          this.callbacks.onPlayingChange(true);
        }
        this.binder.updateSessionState();
        this.startBackgroundTask();
        const song: Song | undefined = this.currentSong;
        if (song !== undefined) {
          if (this.loudness.isCalibratedSong(song)) {
            if (this.loudness.isEnabled()) {
              const targetGain: number = this.loudness.gainForSong(song);
              if (Math.abs(this.loudness.getCurrentGainDb() - targetGain) > 0.05) {
                this.loudness.applyGainRamp(targetGain);
              }
            }
          } else if (!this.loudness.isMeasuring()) {
            this.loudness.startMeasure();
          }
        }
      } else if (state === 'paused') {
        const pausedDecision: InterruptDecision = decideOnPlayerPaused(this.interruptPhase);
        this.interruptPhase = pausedDecision.phase;
        if (this.callbacks !== undefined) {
          this.callbacks.onPlayingChange(false);
        }
        this.binder.updateSessionState();
        if (!this.castSession.isActive() && !pausedDecision.keepBackgroundTask) {
          this.stopBackgroundTask();
        }
        this.requestIdleAudioSessionRelease();
        if (pausedDecision.action === InterruptAction.RESUME && player !== undefined) {
          this.startPlayer(player, token).catch((err: BusinessError) => {
            Logger.warn('Audio', `interrupt resume failed: ${err.message}`);
          });
        }
      } else if (state === 'completed') {
        this.interruptPhase = InterruptWaitPhase.NONE;
        this.loudness.stop();
        if (this.callbacks !== undefined) {
          this.callbacks.onPlayingChange(false);
          this.callbacks.onCompleted();
        }
        this.binder.updateSessionState();
        if (!this.castSession.isActive()) {
          this.stopBackgroundTask();
        }
        this.requestIdleAudioSessionRelease();
      } else if (state === 'error') {
        this.interruptPhase = InterruptWaitPhase.NONE;
        if (this.callbacks !== undefined) {
          this.callbacks.onError(I18n.t('playback_failed'));
        }
        if (!this.castSession.isActive()) {
          this.stopBackgroundTask();
        }
        // 错误状态不可恢复；释放后让 hasPlayer() 为 false，下次播放重新加载。
        this.destroyPlayer().catch((err: BusinessError) => {
          Logger.warn('Audio', `destroy failed player failed: ${err.message}`);
        });
        this.handlePlaybackFailure();
        this.requestIdleAudioSessionRelease();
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
      this.binder.updateSessionPosition();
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
        const current: Song | undefined = this.currentSong;
        if (current !== undefined && current.nasOnly) {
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
    if (this.castSession.isActive()) {
      await this.castSession.play();
      return;
    }
    this.interruptPhase = InterruptWaitPhase.NONE;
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
            this.startPlayer(player, this.token).catch((err: BusinessError) => this.handleError(err));
          }
        }, 120);
        return;
      }
      if (this.state === 'prepared' || this.state === 'paused') {
        await this.startPlayer(player, this.token);
      }
    } catch (err) {
      this.handleError(err);
    }
  }

  async pause(): Promise<void> {
    if (this.castSession.isActive()) {
      await this.castSession.pause();
      return;
    }
    // 用户/播控中心主动暂停后，焦点恢复时不再自动续播
    const wasWaitingInterrupt: boolean = this.interruptPhase !== InterruptWaitPhase.NONE;
    this.interruptPhase = InterruptWaitPhase.NONE;
    const player: media.AVPlayer | undefined = this.player;
    if (player === undefined || this.state !== 'playing') {
      if (wasWaitingInterrupt && !this.castSession.isActive()) {
        void this.stopBackgroundTask();
      }
      return;
    }
    try {
      await player.pause();
    } catch (err) {
      this.handleError(err);
    }
  }

  /** 删除当前歌曲时彻底释放播放器，避免文件句柄占用。 */
  async stop(): Promise<void> {
    await this.unloadAndReleasePlayer();
  }

  private async unloadAndReleasePlayer(): Promise<void> {
    const token: number = ++this.token;
    this.interruptPhase = InterruptWaitPhase.NONE;
    this.desktopLyric.setDisplaySongAllowed(false);
    this.desktopLyric.requestVisibility(false);
    if (this.castSession.isActive()) {
      await this.castSession.stopForPlayerStop();
    }
    if (token !== this.token) {
      return;
    }
    await this.destroyPlayer();
    if (token !== this.token) {
      return;
    }
    this.currentSong = undefined;
    this.binder.resetCardLyric();
    this.autoPlay = false;
    this.pendingSeek = 0;
    this.lastPosition = 0;
    this.lastDuration = 0;
    await this.stopBackgroundTask();
    this.requestIdleAudioSessionRelease();
    this.binder.updateSessionState();
  }

  seek(timeMs: number): void {
    if (this.castSession.isActive()) {
      this.castSession.seekCast(timeMs);
      return;
    }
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
      this.binder.updateSessionState();
    } catch (err) {
      this.handleError(err);
    }
  }

  hasPlayer(): boolean {
    return this.player !== undefined || this.castSession.isActive();
  }

  /** 立即作废旧播放器的进度/状态回调；在线切歌异步解析新地址前调用，避免旧曲 timeUpdate 回写新曲进度。 */
  invalidatePlayerCallbacks(): void {
    this.token++;
  }

  setVolumeBalance(enabled: boolean, song: Song | undefined, targetLufs: number): void {
    this.loudness.setVolumeBalance(enabled, song, targetLufs);
  }

  setVolumeBalanceTarget(targetLufs: number, song: Song | undefined): void {
    this.loudness.setTargetLufs(targetLufs, song);
  }

  /** 同步当前歌曲收藏状态到播控中心，并刷新爱心按钮。 */
  setFavoriteState(favorite: boolean): void {
    this.binder.setFavoriteState(favorite);
  }

  /** 封面异步补齐后刷新播控中心/卡片元数据。 */
  refreshMetadata(): void {
    this.binder.refreshMetadata();
  }

  /** 展示歌曲的空闲态元数据：删除当前歌曲后的替身展示，或冷启动未播放时的当前歌曲。 */
  setDisplaySong(song: Song, favorite: boolean, allowDesktopLyric: boolean = false,
    displayPositionMs: number = 0): void {
    const wasWaitingInterrupt: boolean = this.interruptPhase !== InterruptWaitPhase.NONE;
    this.interruptPhase = InterruptWaitPhase.NONE;
    if (this.castSession.isActive()) {
      this.currentSong = song;
      this.binder.setFavorite(favorite);
      this.binder.avSessionMetadataWriter.updateMetadata();
      return;
    }
    if (wasWaitingInterrupt) {
      void this.stopBackgroundTask();
    }
    this.desktopLyric.setDisplaySongAllowed(allowDesktopLyric);
    this.currentSong = song;
    this.binder.setFavorite(favorite);
    this.autoPlay = false;
    this.state = 'idle';
    this.lastPosition = Math.max(0, displayPositionMs);
    this.lastDuration = song.durationMs;
    this.binder.avSessionMetadataWriter.clearForDisplaySong();
    this.binder.avSessionMetadataWriter.updateMetadata();
    this.binder.updateSessionState();
  }

  setLoopMode(mode: PlayModeType): void {
    this.currentPlayMode = mode;
    this.currentLoopMode = toAvLoopMode(mode);
    this.binder.syncFormCard(true);
    const session: avSession.AVSession | undefined = this.binder.getSession();
    if (session === undefined) {
      return;
    }
    session.setAVPlaybackState({ loopMode: this.currentLoopMode })
      .catch((err: BusinessError) => Logger.warn('Audio', `loop failed: ${err.message}`));
    this.castSession.pushLoopMode(this.currentLoopMode);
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
    this.castSession.pushSpeed(speed);
    if (this.binder.getSession() !== undefined) {
      this.binder.updateSessionState();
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
  setLyrics(lyric: string, singleLine: string, nextLine: string = '', translation: string = '',
    romaji: string = '', desktopText: string = ''): void {
    this.binder.setLyrics(lyric, singleLine, nextLine, translation, romaji, desktopText);
  }

  /** 歌词行变化时只更新当前行，避免重复加载封面。 */
  updateLyricLine(singleLine: string, nextLine: string = '', translation: string = '',
    romaji: string = '', desktopText: string = ''): void {
    this.binder.updateLyricLine(singleLine, nextLine, translation, romaji, desktopText);
  }

  /** 切后台再回前台时重新对齐播控中心状态。 */
  syncState(): void {
    this.binder.syncState();
    if (this.castSession.isActive()) {
      void this.castSession.syncCastState();
    }
  }

  /** 播放/加载失败：隐藏歌词气泡并刷新播控/卡片，避免停留在播放中。 */
  private handlePlaybackFailure(): void {
    this.autoPlay = false;
    this.desktopLyric.requestVisibility(false);
    this.binder.updateSessionState();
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
    this.smbMediaLoader = undefined;
    this.nasMediaSource = undefined;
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

  private toInterruptHintKind(hintType: audio.InterruptHint): InterruptHintKind {
    if (hintType === audio.InterruptHint.INTERRUPT_HINT_PAUSE) {
      return InterruptHintKind.PAUSE;
    }
    if (hintType === audio.InterruptHint.INTERRUPT_HINT_STOP) {
      return InterruptHintKind.STOP;
    }
    if (hintType === audio.InterruptHint.INTERRUPT_HINT_RESUME) {
      return InterruptHintKind.RESUME;
    }
    return InterruptHintKind.OTHER;
  }

  /** 后台且未开启“同时播放”时取消等待续播并释放长时任务，避免悬挂持有音频任务。 */
  private cancelInterruptWaitForBackground(): void {
    if (this.playWithOtherApps || this.appForeground ||
      this.interruptPhase === InterruptWaitPhase.NONE) {
      return;
    }
    this.interruptPhase = InterruptWaitPhase.NONE;
    if (this.state !== 'playing' && !this.castSession.isActive()) {
      void this.stopBackgroundTask();
    }
  }

  /**
   * 系统音频焦点：来电/其他应用播放时暂停；仅前台或开启“同时播放”时在焦点恢复后自动续播。
   * 后台且关闭“同时播放”时按普通暂停处理，不保留长时任务，后续 RESUME hint 一律忽略。
   */
  private handleAudioInterrupt(event: audio.InterruptEvent): void {
    if (this.castSession.isActive()) {
      return;
    }
    const player: media.AVPlayer | undefined = this.player;
    const hint: InterruptHintKind = this.toInterruptHintKind(event.hintType);
    const allowAutoResume: boolean = this.appForeground || this.playWithOtherApps;
    const decision: InterruptDecision = decideOnInterruptHint(this.interruptPhase, hint, this.state,
      allowAutoResume);
    this.interruptPhase = decision.phase;
    Logger.info('Audio',
      `interrupt hint=${event.hintType} force=${event.forceType} state=${this.state} ` +
        `fg=${this.appForeground} mix=${this.playWithOtherApps} ` +
        `action=${decision.action} phase=${decision.phase}`);
    if (decision.action === InterruptAction.PAUSE) {
      if (player !== undefined) {
        player.pause().catch((err: BusinessError) => {
          Logger.warn('Audio', `interrupt pause failed: ${err.message}`);
          this.handleInterruptPauseFailed(player);
        });
      }
      return;
    }
    if (decision.action === InterruptAction.RESUME) {
      if (player !== undefined) {
        this.startPlayer(player, this.token).catch((err: BusinessError) => {
          Logger.warn('Audio', `interrupt resume failed: ${err.message}`);
        });
      } else {
        void this.stopBackgroundTask();
      }
      return;
    }
    if (!decision.keepBackgroundTask && this.state !== 'playing') {
      void this.stopBackgroundTask();
    }
  }

  /** 打断暂停失败时清理等待状态，避免等待续播悬挂。 */
  private handleInterruptPauseFailed(player: media.AVPlayer): void {
    if (this.player !== player) {
      return;
    }
    if (this.state === 'playing') {
      this.interruptPhase = InterruptWaitPhase.NONE;
      return;
    }
    if (this.state === 'paused' && this.interruptPhase === InterruptWaitPhase.RESUME_PENDING) {
      this.interruptPhase = InterruptWaitPhase.NONE;
      this.startPlayer(player, this.token).catch((err: BusinessError) => {
        Logger.warn('Audio', `interrupt resume failed: ${err.message}`);
      });
      return;
    }
    this.interruptPhase = InterruptWaitPhase.NONE;
    if (this.state !== 'playing' && !this.castSession.isActive()) {
      void this.stopBackgroundTask();
    }
  }

  /** 设置是否允许和其他应用同时播放；实际会话更新串行执行。 */
  setPlayWithOtherApps(enabled: boolean): void {
    if (this.playWithOtherApps === enabled) {
      return;
    }
    this.playWithOtherApps = enabled;
    this.cancelInterruptWaitForBackground();
    if (this.castSession.isActive()) {
      return;
    }
    void this.requestAudioSessionUpdate();
  }

  /** 串行更新音频会话，避免快速开关时激活/停用交错。 */
  private requestAudioSessionUpdate(): Promise<void> {
    this.audioSessionQueue = this.audioSessionQueue
      .then(() => this.applyPlayWithOtherAppsSession())
      .catch((err: BusinessError) => {
        Logger.warn('Audio', `audio session update failed: ${err.code} ${err.message}`);
      });
    return this.audioSessionQueue;
  }

  private async applyPlayWithOtherAppsSession(): Promise<void> {
    if (this.castSession.isActive()) {
      return;
    }
    const manager: audio.AudioSessionManager | undefined = this.getAudioSessionManager();
    if (manager === undefined) {
      return;
    }
    if (!this.playWithOtherApps) {
      await this.restoreDefaultAudioSession(manager);
      return;
    }
    if (this.audioSessionMixActive && manager.isAudioSessionActivated()) {
      return;
    }
    this.bindAudioSessionCallback(manager);
    try {
      this.setMixSessionScene(manager);
      await manager.activateAudioSession({
        concurrencyMode: audio.AudioConcurrencyMode.CONCURRENCY_MIX_WITH_OTHERS
      });
      this.audioSessionActive = true;
      this.audioSessionMixActive = true;
      Logger.info('Audio', 'play with other apps enabled');
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Audio', `audio session mix enable failed: ${err.code} ${err.message}`);
      await this.retryMixSessionActivation(manager);
    }
  }

  /** 会话已被系统以其他策略激活时，先释放再以混音策略重新激活一次。 */
  private async retryMixSessionActivation(manager: audio.AudioSessionManager): Promise<void> {
    if (!this.playWithOtherApps || this.audioSessionMixActive) {
      return;
    }
    try {
      if (manager.isAudioSessionActivated()) {
        await manager.deactivateAudioSession();
      }
      this.setMixSessionScene(manager);
      await manager.activateAudioSession({
        concurrencyMode: audio.AudioConcurrencyMode.CONCURRENCY_MIX_WITH_OTHERS
      });
      this.audioSessionActive = true;
      this.audioSessionMixActive = true;
      Logger.info('Audio', 'play with other apps enabled after retry');
    } catch (error) {
      const err = error as BusinessError;
      this.audioSessionActive = false;
      this.audioSessionMixActive = false;
      Logger.warn('Audio', `audio session mix retry failed: ${err.code} ${err.message}`);
    }
  }

  private setMixSessionScene(manager: audio.AudioSessionManager): void {
    try {
      manager.setAudioSessionScene(audio.AudioSessionScene.AUDIO_SESSION_SCENE_MEDIA);
    } catch (error) {
      // 会话已激活时设置场景会失败；不影响后续 activate 尝试。
      const err = error as BusinessError;
      Logger.warn('Audio', `audio session scene failed: ${err.code} ${err.message}`);
    }
  }

  private async releasePlayWithOtherAppsSession(manager: audio.AudioSessionManager): Promise<void> {
    if (!this.audioSessionActive) {
      return;
    }
    try {
      if (manager.isAudioSessionActivated()) {
        await manager.deactivateAudioSession();
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Audio', `audio session mix disable failed: ${err.code} ${err.message}`);
    }
    this.audioSessionActive = false;
    this.audioSessionMixActive = false;
  }

  /** 关闭开关时恢复系统默认焦点策略；播放中不释放会话，避免 AVPlayer 被暂停。 */
  private async restoreDefaultAudioSession(manager: audio.AudioSessionManager): Promise<void> {
    if (!this.audioSessionActive) {
      return;
    }
    if (this.state !== 'playing') {
      await this.releasePlayWithOtherAppsSession(manager);
      return;
    }
    try {
      await manager.activateAudioSession({
        concurrencyMode: audio.AudioConcurrencyMode.CONCURRENCY_DEFAULT
      });
      this.audioSessionActive = true;
      this.audioSessionMixActive = false;
      Logger.info('Audio', 'play with other apps disabled, default focus restored');
    } catch (error) {
      // 保留当前会话，优先保证正在播放的音频不断；暂停/结束后再释放。
      const err = error as BusinessError;
      Logger.warn('Audio', `audio session default restore failed: ${err.code} ${err.message}`);
    }
  }

  /** 非播放状态下释放关闭开关遗留的默认会话。 */
  private requestIdleAudioSessionRelease(): void {
    if (this.playWithOtherApps) {
      return;
    }
    this.audioSessionQueue = this.audioSessionQueue
      .then(() => this.releaseIdleAudioSession())
      .catch((err: BusinessError) => {
        Logger.warn('Audio', `audio session idle release failed: ${err.code} ${err.message}`);
      });
  }

  private async releaseIdleAudioSession(): Promise<void> {
    if (this.playWithOtherApps || this.state === 'playing') {
      return;
    }
    const manager: audio.AudioSessionManager | undefined = this.audioSessionManager;
    if (manager !== undefined) {
      await this.releasePlayWithOtherAppsSession(manager);
    }
  }

  private getAudioSessionManager(): audio.AudioSessionManager | undefined {
    if (this.audioSessionManager !== undefined) {
      return this.audioSessionManager;
    }
    try {
      this.audioSessionManager = audio.getAudioManager().getSessionManager();
      return this.audioSessionManager;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Audio', `audio session manager unavailable: ${err.code} ${err.message}`);
      return undefined;
    }
  }

  private bindAudioSessionCallback(manager: audio.AudioSessionManager): void {
    if (this.audioSessionCallbackBound) {
      return;
    }
    try {
      manager.on('audioSessionDeactivated', this.audioSessionDeactivatedCallback);
      this.audioSessionCallbackBound = true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Audio', `audio session deactivated watch failed: ${err.code} ${err.message}`);
    }
  }

  /** 播放前确保混音会话与音频长时任务有效；系统停用后由下一次播放自动恢复。 */
  private async startPlayer(player: media.AVPlayer, token: number): Promise<void> {
    await this.requestAudioSessionUpdate();
    if (token !== this.token || this.player !== player) {
      return;
    }
    // 后台续播（打断 RESUME、播控/耳机 play 命令）前先持有音频长时任务。
    await this.startBackgroundTask();
    if (token !== this.token || this.player !== player) {
      return;
    }
    try {
      await player.play();
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Audio', `player play failed: ${err.code} ${err.message}`);
      this.handleError(err);
      if (this.state !== 'playing' && !this.castSession.isActive()) {
        void this.stopBackgroundTask();
      }
    }
  }

  private async cleanupAudioSessionOnRelease(): Promise<void> {
    const manager: audio.AudioSessionManager | undefined = this.audioSessionManager;
    if (manager === undefined) {
      return;
    }
    if (this.audioSessionCallbackBound) {
      try {
        manager.off('audioSessionDeactivated', this.audioSessionDeactivatedCallback);
      } catch (error) {
        const err = error as BusinessError;
        Logger.warn('Audio', `audio session deactivated unwatch failed: ${err.code} ${err.message}`);
      }
      this.audioSessionCallbackBound = false;
    }
    if (this.audioSessionActive || this.playWithOtherApps) {
      try {
        if (manager.isAudioSessionActivated()) {
          await manager.deactivateAudioSession();
        }
      } catch (error) {
        const err = error as BusinessError;
        Logger.warn('Audio', `audio session release failed: ${err.code} ${err.message}`);
      }
      this.audioSessionActive = false;
      this.audioSessionMixActive = false;
    }
  }

  /** 页面销毁 / Ability 退出时释放全部资源。 */
  async release(): Promise<void> {
    this.token++;
    this.binder.invalidateSessionToken();
    this.desktopLyric.setDisplaySongAllowed(false);
    this.castSession.beginRelease();
    if (this.castSession.isActive()) {
      await this.castSession.stopForRelease();
    }
    this.castSession.finishRelease();
    this.desktopLyric.unbindController();
    this.audioSessionQueue = this.audioSessionQueue
      .then(() => this.cleanupAudioSessionOnRelease())
      .catch((err: BusinessError) => {
        Logger.warn('Audio', `audio session cleanup failed: ${err.code} ${err.message}`);
      });
    await this.audioSessionQueue;
    const lyricSession: avSession.AVSession | undefined = this.binder.getSession();
    if (lyricSession !== undefined) {
      this.desktopLyric.unwatchVisibility(lyricSession);
    }
    if (lyricSession !== undefined && this.desktopLyric.isApplied()) {
      await this.desktopLyric.hideForRelease(lyricSession);
    }
    this.binder.resetCardLyric();
    this.desktopLyric.resetAfterRelease();
    this.binder.avSessionMetadataWriter.destroy();
    this.binder.markNotReady();
    this.interruptPhase = InterruptWaitPhase.NONE;
    const cardSong: Song | undefined = this.currentSong;
    if (cardSong !== undefined) {
      this.state = 'idle';
      this.binder.syncReleasedCard(cardSong);
    }
    await this.destroyPlayer();
    await this.stopBackgroundTask();
    const session: avSession.AVSession | undefined = this.binder.takeSession();
    if (session !== undefined) {
      await this.binder.destroyTakenSession(session);
    }
    this.callbacks = undefined;
    this.currentSong = undefined;
    this.binder.markNotReady();
  }
}
