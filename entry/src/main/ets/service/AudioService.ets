import { common } from '@kit.AbilityKit';
import { audio } from '@kit.AudioKit';
import { avSession } from '@kit.AVSessionKit';
import { media } from '@kit.MediaKit';
import { fileIo } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { I18n } from '../common/I18n';
import { delay } from '../common/Delay';
import { Song } from '../model/Song';
import { PlayModeType } from '../model/PlayMode';
import { CacheService } from './CacheService';
import { FormCardService } from './FormCardService';
import { backgroundTaskCoordinator } from './BackgroundTaskCoordinator';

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
}

const LOOP_COMMAND_DEBOUNCE_MS: number = 300;
const STATE_UPDATE_THROTTLE_MS: number = 1000;
/** 无本地封面时承接上一张封面的最长时间；超时仍无封面则落到默认封面。 */
const ARTWORK_FALLBACK_MS: number = 1500;

/** 自适应响度目标：峰值电平的 75 分位，单位 dBFS。 */
const LOUDNESS_TARGET_PEAK_DB: number = -9;
const LOUDNESS_GAIN_MIN_DB: number = -18;
const LOUDNESS_GAIN_MAX_DB: number = 12;
const LOUDNESS_MIN_SAMPLES: number = 8;
const LOUDNESS_MIN_PLAY_MS: number = 6000;
const LOUDNESS_MAX_WAIT_MS: number = 20000;
const LOUDNESS_SILENCE_DB: number = -50;
const LOUDNESS_SAMPLE_LIMIT: number = 120;
const LOUDNESS_RAMP_MAX_STEPS: number = 10;
const LOUDNESS_RAMP_MIN_STEPS: number = 3;
/** 每步最多改变多少 dB；差值越大，步数越多。 */
const LOUDNESS_RAMP_DB_PER_STEP: number = 0.5;
/** 目标过渡速率（dB/秒）与时长/间隔的上下限。 */
const LOUDNESS_RAMP_DB_PER_SECOND: number = 6;
const LOUDNESS_RAMP_MIN_MS: number = 240;
const LOUDNESS_RAMP_MIN_STEP_MS: number = 80;
const LOUDNESS_RAMP_MAX_STEP_MS: number = 200;

function toPlayMode(mode: avSession.LoopMode): PlayModeType {
  if (mode === avSession.LoopMode.LOOP_MODE_SEQUENCE) {
    return PlayModeType.SEQUENCE;
  }
  if (mode === avSession.LoopMode.LOOP_MODE_SINGLE) {
    return PlayModeType.SINGLE;
  }
  if (mode === avSession.LoopMode.LOOP_MODE_SHUFFLE) {
    return PlayModeType.SHUFFLE;
  }
  return PlayModeType.LIST;
}

function toAvLoopMode(mode: PlayModeType): avSession.LoopMode {
  if (mode === PlayModeType.SEQUENCE) {
    return avSession.LoopMode.LOOP_MODE_SEQUENCE;
  }
  if (mode === PlayModeType.SINGLE) {
    return avSession.LoopMode.LOOP_MODE_SINGLE;
  }
  if (mode === PlayModeType.SHUFFLE) {
    return avSession.LoopMode.LOOP_MODE_SHUFFLE;
  }
  return avSession.LoopMode.LOOP_MODE_LIST;
}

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
  private lastLyric: string = '';
  private lastSingleLyric: string = '';
  private lastCardSongId: string = '';
  private lastCardPlaying: boolean = false;
  private lastCardFavorite: boolean = false;
  private metadata: avSession.AVMetadata | undefined = undefined;
  /** 无封面歌曲使用的占位图，避免播控中心保留上一首封面。 */
  private emptyArtwork: image.PixelMap | undefined = undefined;
  /** 最近一次真正写入播控中心的封面；切歌时先用它承接，避免默认封面闪现。 */
  private lastArtwork: image.PixelMap | undefined = undefined;
  /** lastArtwork 对应的封面路径；切回同一首歌时直接复用，避免重复解码。 */
  private lastArtworkPath: string = '';
  /** 元数据写入令牌：只有最新一次刷新允许真正写入，避免旧异步回调覆盖新状态。 */
  private metadataToken: number = 0;
  /** 无本地封面时的兜底定时器句柄；-1 表示未启动。 */
  private artworkFallbackTimer: number = -1;

  private session: avSession.AVSession | undefined = undefined;
  private sessionReady: boolean = false;
  private sessionInitializing: boolean = false;
  private sessionToken: number = 0;
  private castPicker: avSession.AVCastPickerHelper | undefined = undefined;
  private interruptedBySystem: boolean = false;
  /** 播控中心同一次点击可能先后下发 setLoopMode / setTargetLoopMode，300ms 内只处理一次。 */
  private lastLoopCommandAt: number = 0;
  private currentLoopMode: avSession.LoopMode = avSession.LoopMode.LOOP_MODE_LIST;
  private currentFavorite: boolean = false;
  private volumeBalance: boolean = false;
  private currentGainDb: number = 0;
  private gainRampToken: number = 0;
  private loudnessMeasuring: boolean = false;
  private loudnessMeasureSongId: string = '';
  /** 本次 load 已尝试测量的歌曲 ID；暂停/恢复不重复测量。 */
  private loudnessMeasuredSongId: string = '';
  private loudnessSamples: number[] = [];
  private loudnessMeasureToken: number = 0;
  private loudnessMeasureStartedAt: number = 0;
  private loudnessMeasureTimer: number = -1;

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
    this.updateMetadata();
  }

  private async initSession(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined) {
      this.sessionInitializing = false;
      return;
    }
    const token: number = ++this.sessionToken;
    try {
      const session: avSession.AVSession = await avSession.createAVSession(
        context, I18n.t('app_name_short'), 'audio');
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
      await this.prepareEmptyArtwork();
      if (token !== this.sessionToken) {
        return;
      }
      this.sessionReady = true;
      this.updateMetadata();
      this.updateSessionState();
      this.installOutputDeviceWatcher(session);
    } catch (err) {
      this.sessionReady = false;
      this.session = undefined;
      Logger.error('Audio', `create session failed: ${(err as BusinessError).message}`);
    } finally {
      this.sessionInitializing = false;
    }
  }

  /** 当前设备是否支持 AVSession 投播能力。 */
  isCastSupported(): boolean {
    try {
      return canIUse('SystemCapability.Multimedia.AVSession.AVCast');
    } catch (err) {
      return false;
    }
  }

  /** 拉起系统投播选择器；由系统负责设备发现与音频输出切换。 */
  async openCastPicker(): Promise<void> {
    if (this.session === undefined) {
      throw new Error('audio session not ready');
    }
    if (!this.isCastSupported()) {
      throw new Error('cast unsupported');
    }
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined) {
      throw new Error('context unavailable');
    }
    if (this.castPicker === undefined) {
      this.castPicker = new avSession.AVCastPickerHelper(context);
    }
    this.updateMetadata();
    await this.castPicker.select({ sessionType: 'audio' });
  }

  private installOutputDeviceWatcher(session: avSession.AVSession): void {
    try {
      session.on('outputDeviceChange', (state: avSession.ConnectionState,
        device: avSession.OutputDeviceInfo) => {
        this.notifyOutputDevice(device);
      });
    } catch (err) {
      Logger.warn('Audio', `watch output device failed: ${(err as BusinessError).message}`);
    }
    try {
      session.getOutputDevice().then((device: avSession.OutputDeviceInfo) => {
        this.notifyOutputDevice(device);
      }).catch((err: BusinessError) => {
        Logger.warn('Audio', `get output device failed: ${err.message}`);
      });
    } catch (err) {
      Logger.warn('Audio', `get output device failed: ${(err as BusinessError).message}`);
    }
  }

  private notifyOutputDevice(info: avSession.OutputDeviceInfo): void {
    if (this.callbacks === undefined || info.devices.length === 0) {
      return;
    }
    const device: avSession.DeviceInfo = info.devices[0];
    this.callbacks.onOutputDeviceChanged(device.deviceName ?? '', this.isRemoteAudioDevice(device));
  }

  /** 非 0 的投播协议表示声音被路由到远端设备（音频投播/Cast+/DLNA）。 */
  private isRemoteAudioDevice(device: avSession.DeviceInfo): boolean {
    const protocols: number = device.supportedProtocols ?? 0;
    return protocols !== 0;
  }

  async load(song: Song, autoPlay: boolean, startPosition: number): Promise<void> {
    const token: number = ++this.token;
    this.currentSong = song;
    this.stopLoudnessMeasure();
    this.loudnessMeasuredSongId = '';
    this.currentGainDb = 0;
    this.lastLyric = '';
    this.lastSingleLyric = '';
    this.metadata = undefined;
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

      const file = fileIo.openSync(song.filePath, fileIo.OpenMode.READ_ONLY);
      this.fd = file.fd;
      const stat: fileIo.Stat = fileIo.statSync(song.filePath);
      player.fdSrc = { fd: file.fd, offset: 0, length: stat.size };
      if (song.coverPath.length === 0) {
        await this.prepareEmptyArtwork();
        if (token !== this.token) {
          return;
        }
      }
      this.updateMetadata();
    } catch (err) {
      if (token === this.token) {
        await this.destroyPlayer();
        await this.stopBackgroundTask();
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
        this.currentGainDb = 0;
        const song: Song | undefined = this.currentSong;
        if (this.volumeBalance && song !== undefined) {
          if (this.hasTagGain(song)) {
            this.applyGainDirect(player, song.loudnessGainDb);
          } else if (!this.loudnessMeasuring && this.loudnessMeasuredSongId === song.id &&
            song.loudnessReady) {
            this.applyGainDirect(player, song.loudnessGainDb);
          }
        }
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
          if (this.hasTagGain(song)) {
            if (this.volumeBalance && Math.abs(this.currentGainDb - song.loudnessGainDb) > 0.05) {
              this.applyGainRamp(song.loudnessGainDb);
            }
          } else if (this.loudnessMeasuredSongId === song.id) {
            if (!this.loudnessMeasuring && this.volumeBalance && song.loudnessReady &&
              Math.abs(this.currentGainDb - song.loudnessGainDb) > 0.05) {
              this.applyGainRamp(song.loudnessGainDb);
            }
          } else if (!this.loudnessMeasuring) {
            this.startLoudnessMeasure();
          }
        }
      } else if (state === 'paused') {
        if (this.callbacks !== undefined) {
          this.callbacks.onPlayingChange(false);
        }
        this.updateSessionState();
        this.stopBackgroundTask();
      } else if (state === 'completed') {
        this.stopLoudnessMeasure();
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
        this.onAmplitudeUpdate(levels);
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
    await this.destroyPlayer();
    if (token !== this.token) {
      return;
    }
    this.currentSong = undefined;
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

  /** 设置页“平衡歌曲音量”开关：开启后应用已记录增益，或开始播放采样。 */
  setVolumeBalance(enabled: boolean, song: Song | undefined): void {
    if (this.volumeBalance === enabled) {
      if (enabled) {
        this.syncLoudnessForSong(song);
      }
      return;
    }
    this.volumeBalance = enabled;
    if (!enabled) {
      this.applyGainRamp(0);
      return;
    }
    this.syncLoudnessForSong(song);
  }

  /** 只有已校准且来源为 ReplayGain/R128 标签的歌曲才跳过重新测量。 */
  private hasTagGain(song: Song): boolean {
    if (!song.loudnessReady) {
      return false;
    }
    const source: string = song.loudnessSource.toUpperCase();
    return source.startsWith('REPLAYGAIN') || source.startsWith('R128');
  }

  private syncLoudnessForSong(song: Song | undefined): void {
    if (!this.volumeBalance || song === undefined) {
      return;
    }
    if (this.hasTagGain(song)) {
      this.applyGainRamp(song.loudnessGainDb);
      return;
    }
    if (this.loudnessMeasuredSongId === song.id) {
      if (!this.loudnessMeasuring && song.loudnessReady) {
        this.applyGainRamp(song.loudnessGainDb);
      }
      return;
    }
    if (this.state === 'playing' && !this.loudnessMeasuring) {
      this.startLoudnessMeasure();
    }
  }

  private canSetGain(): boolean {
    return this.state === 'prepared' || this.state === 'playing' ||
      this.state === 'paused' || this.state === 'completed' || this.state === 'stopped';
  }

  private applyGainDirect(player: media.AVPlayer, target: number): void {
    if (!this.canSetGain()) {
      return;
    }
    this.gainRampToken++;
    this.currentGainDb = target;
    try {
      const song: Song | undefined = this.currentSong;
      Logger.info('Audio', `apply loudness gain ${target}dB for ${song !== undefined ? song.title : ''}`);
      player.setLoudnessGain(target).catch((err: BusinessError) => {
        Logger.warn('Audio', `set loudness gain failed: ${err.message}`);
      });
    } catch (err) {
      Logger.warn('Audio', `set loudness gain failed: ${(err as BusinessError).message}`);
    }
  }

  private applyGainRamp(target: number): void {
    const player: media.AVPlayer | undefined = this.player;
    if (player === undefined || !this.canSetGain()) {
      return;
    }
    const song: Song | undefined = this.currentSong;
    Logger.info('Audio', `ramp loudness gain to ${target}dB for ${song !== undefined ? song.title : ''}`);
    const token: number = this.token;
    const rampToken: number = ++this.gainRampToken;
    const start: number = this.currentGainDb;
    this.rampGain(player, token, rampToken, start, target).catch((err: BusinessError) => {
      Logger.warn('Audio', `loudness ramp failed: ${err.message}`);
    });
  }

  private async rampGain(player: media.AVPlayer, token: number, rampToken: number,
    start: number, target: number): Promise<void> {
    const delta: number = Math.abs(target - start);
    if (delta < 0.05) {
      try {
        await player.setLoudnessGain(target);
        this.currentGainDb = target;
      } catch (err) {
        Logger.warn('Audio', `set loudness gain failed: ${(err as BusinessError).message}`);
      }
      return;
    }
    const steps: number = Math.max(LOUDNESS_RAMP_MIN_STEPS,
      Math.min(LOUDNESS_RAMP_MAX_STEPS, Math.ceil(delta / LOUDNESS_RAMP_DB_PER_STEP)));
    const targetDurationMs: number = Math.max(LOUDNESS_RAMP_MIN_MS,
      delta / LOUDNESS_RAMP_DB_PER_SECOND * 1000);
    const stepMs: number = Math.max(LOUDNESS_RAMP_MIN_STEP_MS,
      Math.min(LOUDNESS_RAMP_MAX_STEP_MS, targetDurationMs / Math.max(1, steps - 1)));
    Logger.info('Audio',
      `loudness ramp ${start.toFixed(1)} -> ${target.toFixed(1)}dB, ${steps} steps x ${Math.round(stepMs)}ms`);
    for (let i = 1; i <= steps; i++) {
      if (player !== this.player || token !== this.token || rampToken !== this.gainRampToken) {
        return;
      }
      const value: number = start + (target - start) * i / steps;
      try {
        await player.setLoudnessGain(value);
      } catch (err) {
        Logger.warn('Audio', `set loudness gain failed: ${(err as BusinessError).message}`);
        return;
      }
      if (player !== this.player || token !== this.token || rampToken !== this.gainRampToken) {
        return;
      }
      this.currentGainDb = value;
      if (i < steps) {
        await delay(stepMs);
      }
    }
  }

  private startLoudnessMeasure(): void {
    const song: Song | undefined = this.currentSong;
    if (song === undefined || this.hasTagGain(song) || this.loudnessMeasuring ||
      this.loudnessMeasuredSongId === song.id) {
      return;
    }
    if (this.state !== 'playing') {
      return;
    }
    this.loudnessMeasureToken++;
    const token: number = this.loudnessMeasureToken;
    this.loudnessMeasuring = true;
    this.loudnessMeasuredSongId = song.id;
    this.loudnessMeasureSongId = song.id;
    this.loudnessSamples = [];
    this.loudnessMeasureStartedAt = Date.now();
    Logger.info('Audio', `loudness measure start: ${song.title}`);
    this.loudnessMeasureTimer = setTimeout(() => {
      this.loudnessMeasureTimer = -1;
      if (token !== this.loudnessMeasureToken) {
        return;
      }
      this.finishLoudnessMeasure();
    }, LOUDNESS_MAX_WAIT_MS);
    if (this.volumeBalance && Math.abs(this.currentGainDb) > 0.05) {
      this.applyGainRamp(0);
    }
  }

  private onAmplitudeUpdate(levels: Array<number>): void {
    if (!this.loudnessMeasuring) {
      return;
    }
    let peak: number = 0;
    for (let i = 0; i < levels.length; i++) {
      const value: number = levels[i];
      if (value > peak) {
        peak = value;
      }
    }
    if (peak <= 0.0001) {
      return;
    }
    if (peak > 1) {
      peak = 1;
    }
    const levelDb: number = 20 * Math.log10(peak);
    if (levelDb < LOUDNESS_SILENCE_DB || this.loudnessSamples.length >= LOUDNESS_SAMPLE_LIMIT) {
      return;
    }
    this.loudnessSamples.push(levelDb);
    if (this.loudnessSamples.length >= LOUDNESS_MIN_SAMPLES &&
      Date.now() - this.loudnessMeasureStartedAt >= LOUDNESS_MIN_PLAY_MS) {
      this.finishLoudnessMeasure();
    }
  }

  private finishLoudnessMeasure(): void {
    if (!this.loudnessMeasuring) {
      return;
    }
    this.loudnessMeasuring = false;
    if (this.loudnessMeasureTimer >= 0) {
      clearTimeout(this.loudnessMeasureTimer);
      this.loudnessMeasureTimer = -1;
    }
    const song: Song | undefined = this.currentSong;
    const samples: number[] = this.loudnessSamples;
    this.loudnessSamples = [];
    this.loudnessMeasureToken++;
    if (song === undefined || song.id !== this.loudnessMeasureSongId ||
      samples.length < LOUDNESS_MIN_SAMPLES) {
      Logger.warn('Audio', `loudness measure insufficient samples: ${samples.length}`);
      this.loudnessMeasureSongId = '';
      return;
    }
    samples.sort((a: number, b: number) => a - b);
    const index: number = Math.floor((samples.length - 1) * 0.75);
    const levelDb: number = samples[index];
    let gain: number = LOUDNESS_TARGET_PEAK_DB - levelDb;
    if (gain < LOUDNESS_GAIN_MIN_DB) {
      gain = LOUDNESS_GAIN_MIN_DB;
    } else if (gain > LOUDNESS_GAIN_MAX_DB) {
      gain = LOUDNESS_GAIN_MAX_DB;
    }
    gain = Math.round(gain * 10) / 10;
    this.loudnessMeasureSongId = '';
    if (this.volumeBalance) {
      this.applyGainRamp(gain);
    }
    if (this.callbacks !== undefined) {
      this.callbacks.onLoudnessLearned(song.id, gain);
    }
    Logger.info('Audio', `loudness learned: ${song.title} gain=${gain}dB level=${levelDb} samples=${samples.length}`);
  }

  private stopLoudnessMeasure(): void {
    this.loudnessMeasuring = false;
    this.loudnessMeasureSongId = '';
    this.loudnessSamples = [];
    this.loudnessMeasureToken++;
    if (this.loudnessMeasureTimer >= 0) {
      clearTimeout(this.loudnessMeasureTimer);
      this.loudnessMeasureTimer = -1;
    }
  }

  private handleLoopCommand(mode: avSession.LoopMode, isTarget: boolean): void {
    const now: number = Date.now();
    if (now - this.lastLoopCommandAt < LOOP_COMMAND_DEBOUNCE_MS) {
      return;
    }
    this.lastLoopCommandAt = now;
    if (this.callbacks !== undefined) {
      this.callbacks.onLoopModeCommand(toPlayMode(mode), isTarget);
    }
  }

  /** 同步当前歌曲收藏状态到播控中心，并刷新爱心按钮。 */
  setFavoriteState(favorite: boolean): void {
    this.currentFavorite = favorite;
    this.updateSessionState();
    this.syncFormCard(false);
  }

  /** 封面异步补齐后刷新播控中心/卡片元数据。 */
  refreshMetadata(): void {
    this.updateMetadata();
  }

  /** 展示歌曲的空闲态元数据：删除当前歌曲后的替身展示，或冷启动未播放时的当前歌曲。 */
  setDisplaySong(song: Song, favorite: boolean): void {
    this.currentSong = song;
    this.currentFavorite = favorite;
    this.state = 'idle';
    this.lastPosition = 0;
    this.lastDuration = song.durationMs;
    this.lastLyric = '';
    this.lastSingleLyric = '';
    this.lastArtwork = undefined;
    this.lastArtworkPath = '';
    this.metadata = undefined;
    this.updateMetadata();
    this.updateSessionState();
  }

  setLoopMode(mode: PlayModeType): void {
    this.currentLoopMode = toAvLoopMode(mode);
    const session: avSession.AVSession | undefined = this.session;
    if (session === undefined) {
      return;
    }
    session.setAVPlaybackState({ loopMode: this.currentLoopMode })
      .catch((err: BusinessError) => Logger.warn('Audio', `loop failed: ${err.message}`));
  }

  /** 同步完整 LRC 与当前行到播控中心（任务栏下拉菜单）。 */
  setLyrics(lyric: string, singleLine: string): void {
    this.lastLyric = lyric;
    this.lastSingleLyric = singleLine;
    this.pushLyricMetadata();
  }

  /** 歌词行变化时只更新当前行，避免重复加载封面。 */
  updateLyricLine(singleLine: string): void {
    if (singleLine === this.lastSingleLyric) {
      return;
    }
    this.lastSingleLyric = singleLine;
    this.pushLyricMetadata();
  }

  private pushLyricMetadata(): void {
    const session: avSession.AVSession | undefined = this.session;
    const metadata: avSession.AVMetadata | undefined = this.metadata;
    const song: Song | undefined = this.currentSong;
    if (session === undefined || metadata === undefined || song === undefined ||
      metadata.assetId !== song.id) {
      return;
    }
    metadata.lyric = this.lastLyric;
    metadata.singleLyricText = this.lastSingleLyric;
    session.setAVMetadata(metadata)
      .catch((err: BusinessError) => Logger.warn('Audio', `lyric metadata failed: ${err.message}`));
  }

  /** 切后台再回前台时重新对齐播控中心状态。 */
  syncState(): void {
    this.updateMetadata();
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
      speed: 1,
      duration: this.lastDuration,
      loopMode: this.currentLoopMode,
      isFavorite: this.currentFavorite
    };
    session.setAVPlaybackState(playbackState)
      .catch((err: BusinessError) => Logger.warn('Audio', `state failed: ${err.message}`));
  }

  /** 播控中心缺少封面时写入默认封面，显式覆盖上一首的媒体图。 */
  private async prepareEmptyArtwork(): Promise<void> {
    if (this.emptyArtwork !== undefined) {
      return;
    }
    const generated: image.PixelMap | undefined =
      await CacheService.getInstance().loadDefaultArtwork();
    if (generated !== undefined) {
      this.emptyArtwork = generated;
      return;
    }
    const side: number = 256;
    const buffer: ArrayBuffer = new ArrayBuffer(side * side * 4);
    const pixels: Uint8Array = new Uint8Array(buffer);
    for (let i = 0; i < pixels.length; i += 4) {
      pixels[i] = 28;
      pixels[i + 1] = 28;
      pixels[i + 2] = 30;
      pixels[i + 3] = 255;
    }
    const imageSize: image.Size = { width: side, height: side };
    const options: image.InitializationOptions = {
      size: imageSize,
      pixelFormat: image.PixelMapFormat.RGBA_8888,
      editable: false,
      alphaType: image.AlphaType.UNPREMUL
    };
    try {
      this.emptyArtwork = await image.createPixelMap(buffer, options);
    } catch (err) {
      Logger.warn('Audio', `empty artwork fallback failed: ${(err as BusinessError).message}`);
    }
  }

  /**
   * 刷新播控中心元数据。
   * 同一首歌只写一次 setAVMetadata（封面就绪后再整体写入），避免切歌时
   * 系统封面切换动效被第二次写入打断，出现「当前封面消失 → 动效 → 新封面」。
   */
  private updateMetadata(): void {
    this.syncFormCard(false);
    const session: avSession.AVSession | undefined = this.session;
    const song: Song | undefined = this.currentSong;
    if (session === undefined || song === undefined) {
      return;
    }
    const token: number = ++this.metadataToken;
    this.clearArtworkFallback();
    const songId: string = song.id;

    // 无本地封面：已确认补不到就直接默认封面；否则先承接上一张，等在线补全
    if (song.coverPath.length === 0) {
      if (CacheService.getInstance().isCoverMissed(songId)) {
        this.lastArtwork = this.emptyArtwork;
        this.lastArtworkPath = '';
        this.writeMetadata(song, this.emptyArtwork, 'default');
        return;
      }
      this.writeMetadata(song, this.lastArtwork ?? this.emptyArtwork,
        this.lastArtwork !== undefined ? 'previous' : 'default');
      this.scheduleArtworkFallback(songId, token);
      return;
    }

    // 切回同一首歌：直接复用已解码封面，跳过重复解码
    if (song.coverPath === this.lastArtworkPath && this.lastArtwork !== undefined) {
      this.writeMetadata(song, this.lastArtwork, 'reuse');
      this.syncFormCard(true);
      return;
    }

    // 有本地封面：解码完成后一次性写入 assetId + 标题 + 新封面
    const startedAt: number = Date.now();
    CacheService.getInstance().loadCover(song.coverPath).then((pixelMap: image.PixelMap | undefined) => {
      if (token !== this.metadataToken) {
        return;
      }
      const current: Song | undefined = this.currentSong;
      if (current === undefined || current.id !== songId) {
        return;
      }
      if (pixelMap === undefined) {
        // 解码失败：先承接上一张，等 ensureCover 的在线补全或兜底超时
        this.writeMetadata(current, this.lastArtwork ?? this.emptyArtwork,
          this.lastArtwork !== undefined ? 'previous' : 'default');
        this.scheduleArtworkFallback(songId, token);
        return;
      }
      Logger.info('Audio', `artwork ready id=${songId} cost=${Date.now() - startedAt}ms`);
      this.lastArtwork = pixelMap;
      this.lastArtworkPath = current.coverPath;
      this.writeMetadata(current, pixelMap, 'cover');
      this.syncFormCard(true);
    });
  }

  /** 播控中心元数据唯一写入口；同一首歌只写一次，避免打断系统封面切换动效。 */
  private writeMetadata(song: Song, artwork: image.PixelMap | undefined, source: string): void {
    const session: avSession.AVSession | undefined = this.session;
    if (session === undefined) {
      return;
    }
    const metadata: avSession.AVMetadata = {
      assetId: song.id,
      title: I18n.displaySongTitle(song.title),
      artist: I18n.displayArtist(song.artist),
      album: I18n.displayAlbum(song.album),
      duration: this.lastDuration,
      lyric: this.lastLyric,
      singleLyricText: this.lastSingleLyric
    };
    if (artwork !== undefined) {
      metadata.mediaImage = artwork;
    }
    this.metadata = metadata;
    Logger.info('Audio', `metadata write id=${song.id} artwork=${source}`);
    session.setAVMetadata(metadata)
      .catch((err: BusinessError) => Logger.warn('Audio', `metadata failed: ${err.message}`));
  }

  private clearArtworkFallback(): void {
    if (this.artworkFallbackTimer >= 0) {
      clearTimeout(this.artworkFallbackTimer);
      this.artworkFallbackTimer = -1;
    }
  }

  /** 在线封面迟迟未就绪时，超时后落到默认封面，避免长期显示上一首封面。 */
  private scheduleArtworkFallback(songId: string, token: number): void {
    this.clearArtworkFallback();
    this.artworkFallbackTimer = setTimeout(() => {
      this.artworkFallbackTimer = -1;
      if (token !== this.metadataToken) {
        return;
      }
      const current: Song | undefined = this.currentSong;
      if (current === undefined || current.id !== songId) {
        return;
      }
      if (current.coverPath.length > 0 && CacheService.getInstance().hasFile(current.coverPath)) {
        return;
      }
      this.lastArtwork = this.emptyArtwork;
      this.lastArtworkPath = '';
      this.writeMetadata(current, this.emptyArtwork, 'default-timeout');
      this.syncFormCard(true);
    }, ARTWORK_FALLBACK_MS);
  }

  /** 同步桌面「正在播放」卡片；歌曲与播放状态都没变时跳过写入。 */
  private syncFormCard(force: boolean): void {
    const song: Song | undefined = this.currentSong;
    if (song === undefined && this.lastCardSongId.length === 0) {
      // 冷启动尚未播放过任何歌曲：保留上次卡片快照，避免清空
      return;
    }
    const songId: string = song !== undefined ? song.id : '';
    const playing: boolean = this.state === 'playing';
    const favorite: boolean = this.currentFavorite;
    if (!force && songId === this.lastCardSongId && playing === this.lastCardPlaying &&
      favorite === this.lastCardFavorite) {
      return;
    }
    this.lastCardSongId = songId;
    this.lastCardPlaying = playing;
    this.lastCardFavorite = favorite;
    FormCardService.sync(this.context, song, playing, favorite);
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
    this.stopLoudnessMeasure();
    this.currentGainDb = 0;
    this.gainRampToken++;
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
    this.metadataToken++;
    this.clearArtworkFallback();
    this.sessionReady = false;
    this.interruptedBySystem = false;
    const cardSong: Song | undefined = this.currentSong;
    if (cardSong !== undefined) {
      this.state = 'idle';
      FormCardService.sync(this.context, cardSong, false, this.currentFavorite);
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
    this.lastArtwork = undefined;
    this.lastArtworkPath = '';
    this.sessionReady = false;
  }
}
