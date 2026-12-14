import { common } from '@kit.AbilityKit';
import { avSession } from '@kit.AVSessionKit';
import { image } from '@kit.ImageKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { I18n } from '../../common/I18n';
import { Song } from '../../model/Song';
import { PlayModeType } from '../../model/PlayMode';
import { toAvPlaybackSpeed } from './AudioMappings';
import { AudioCastController, AudioCastHost } from './AudioCastController';

const CAST_SEEK_DONE_TIMEOUT_MS: number = 3000;
const CAST_SWITCH_SUPPRESS_LOCAL_MS: number = 1500;

/**
 * 投播状态机对 AudioService 的最小依赖。
 * 播放器状态（state/position/duration/token/currentSong）仍归 AudioService，投播分支经 host 读写。
 */
export interface CastSessionHost {
  getSession: () => avSession.AVSession | undefined;
  getContext: () => common.UIAbilityContext | undefined;
  getSong: () => Song | undefined;
  getState: () => string;
  setState: (state: string) => void;
  getPosition: () => number;
  setPosition: (positionMs: number) => void;
  getDuration: () => number;
  setDuration: (durationMs: number) => void;
  getToken: () => number;
  /** ++token 并返回新值，作废本地播放器的旧回调。 */
  advanceToken: () => number;
  getLoopMode: () => avSession.LoopMode;
  getSpeed: () => number;
  getLyric: () => string;
  getArtwork: (song: Song) => Promise<image.PixelMap | undefined>;
  getAlbumCoverUri: (song: Song) => string;
  updateMetadata: () => void;
  updateSessionState: () => void;
  updateSessionPosition: () => void;
  destroyPlayer: () => Promise<void>;
  loadLocal: (song: Song, autoPlay: boolean, startPosition: number) => Promise<void>;
  startBackgroundTask: () => Promise<void>;
  stopBackgroundTask: () => Promise<void>;
  requestAudioSessionUpdate: () => Promise<void>;
  /** 投播接管时释放本机混音会话。 */
  releaseAudioSession: () => Promise<void>;
  onOutputDeviceChanged: (deviceName: string, isRemote: boolean) => void;
  onCastError: (message: string) => void;
  onTime: (timeMs: number) => void;
  onDuration: (durationMs: number) => void;
  onPlayingChange: (playing: boolean) => void;
  onCompleted: () => void;
  onNextCommand: () => void;
  onPreviousCommand: () => void;
  onLoopModeCommand: (mode: PlayModeType, isTarget: boolean) => void;
}

/**
 * 投播状态机：输出设备变化串行队列、开始/切换/结束投播、失败回落本机、
 * 远端 seek/状态/完成回调。底层 AVCastController 交互由 AudioCastController 负责。
 */
export class CastSessionController {
  private host: CastSessionHost;
  private castActive: boolean = false;
  private castSeekPending: boolean = false;
  private castCompleted: boolean = false;
  private castDeviceId: string = '';
  private lastCastPlaybackState: avSession.PlaybackState | undefined = undefined;
  private castSeekTimer: number = -1;
  private suppressLocalDeviceUntil: number = 0;
  private castQueue: Promise<void> = Promise.resolve();
  private cast: AudioCastController;

  constructor(host: CastSessionHost) {
    this.host = host;
    this.cast = new AudioCastController(this.createCastHost());
  }

  isActive(): boolean {
    return this.castActive;
  }

  private createCastHost(): AudioCastHost {
    const host: AudioCastHost = {
      getSession: (): avSession.AVSession | undefined => this.host.getSession(),
      getContext: (): common.UIAbilityContext | undefined => this.host.getContext(),
      getPlaybackDuration: (): number => this.host.getDuration(),
      getLyric: (): string => this.host.getLyric(),
      getArtwork: (song: Song): Promise<image.PixelMap | undefined> =>
        this.host.getArtwork(song),
      getAlbumCoverUri: (song: Song): string => this.host.getAlbumCoverUri(song),
      beforePicker: (): void => {
        this.host.updateMetadata();
      },
      onOutputDeviceChanged: (deviceId: string, deviceName: string, isRemoteCast: boolean): void => {
        this.handleOutputDeviceChanged(deviceId, deviceName, isRemoteCast);
      },
      onCastPlaybackState: (state: avSession.AVPlaybackState): void => {
        this.handleCastPlaybackState(state);
      },
      onCastSeekDone: (positionMs: number): void => {
        this.handleCastSeekDone(positionMs);
      },
      onCastCompleted: (): void => {
        this.handleCastCompletedOnce();
      },
      onCastPlayNext: (): void => {
        this.host.onNextCommand();
      },
      onCastPlayPrevious: (): void => {
        this.host.onPreviousCommand();
      },
      onLoopCommand: (mode: PlayModeType, isTarget: boolean): void => {
        this.host.onLoopModeCommand(mode, isTarget);
      }
    };
    return host;
  }

  /** 当前设备是否支持 AVSession 投播能力。 */
  isCastSupported(): boolean {
    return this.cast.isCastSupported();
  }

  /** 拉起系统投播选择器；由系统负责设备发现与音频输出切换。 */
  async openCastPicker(): Promise<void> {
    return this.cast.openCastPicker();
  }

  /** initSession 开始时重置底层投播控制器。 */
  resetCast(): void {
    this.cast.reset();
  }

  installOutputDeviceWatcher(session: avSession.AVSession): void {
    this.cast.installOutputDeviceWatcher(session);
  }

  handleLoopCommand(mode: avSession.LoopMode, isTarget: boolean): void {
    this.cast.handleLoopCommand(mode, isTarget);
  }

  private handleOutputDeviceChanged(deviceId: string, deviceName: string, isRemoteCast: boolean): void {
    this.castQueue = this.castQueue
      .then(async (): Promise<void> => {
        if (isRemoteCast) {
          if (!this.castActive) {
            await this.beginCast(deviceId, deviceName);
            return;
          }
          if (this.castDeviceId !== deviceId) {
            await this.switchCastDevice(deviceId, deviceName);
            return;
          }
          this.host.onOutputDeviceChanged(deviceName, true);
          return;
        }
        if (Date.now() < this.suppressLocalDeviceUntil) {
          Logger.info('Cast', 'ignore local device during cast switch');
          return;
        }
        if (this.castActive) {
          await this.endCast(deviceName, true);
          return;
        }
        this.host.onOutputDeviceChanged(deviceName, false);
      })
      .catch((err: BusinessError): void => {
        Logger.warn('Cast', `cast transition failed: ${err.message}`);
      });
  }

  private async beginCast(deviceId: string, deviceName: string): Promise<void> {
    const position: number = this.host.getState() === 'completed' ? 0 : this.host.getPosition();
    const wasPlaying: boolean = this.host.getState() === 'playing';
    const song: Song | undefined = this.host.getSong();
    this.castActive = true;
    this.castDeviceId = deviceId;
    this.castCompleted = false;
    this.castSeekPending = false;
    this.lastCastPlaybackState = undefined;
    this.clearCastSeekTimer();
    const token: number = this.host.advanceToken();
    this.host.onOutputDeviceChanged(deviceName, true);
    void this.releaseAudioSessionForCast();
    await this.host.destroyPlayer();
    if (token !== this.host.getToken()) {
      return;
    }
    this.host.setPosition(position);
    this.host.setState(song !== undefined ? (wasPlaying ? 'playing' : 'paused') : 'idle');
    if (wasPlaying) {
      await this.host.startBackgroundTask();
    }
    if (token !== this.host.getToken()) {
      return;
    }
    this.host.updateSessionState();
    if (song !== undefined) {
      try {
        await this.cast.startItem(song, position, wasPlaying);
        await this.alignCastPlayState(wasPlaying);
        await this.applyCastSettings();
      } catch (error) {
        if (token === this.host.getToken()) {
          await this.handleCastFailure(error as BusinessError);
        }
      }
    }
  }

  private async switchCastDevice(deviceId: string, deviceName: string): Promise<void> {
    const song: Song | undefined = this.host.getSong();
    const position: number = this.host.getPosition();
    const wasPlaying: boolean = this.host.getState() === 'playing';
    this.suppressLocalDeviceUntil = Date.now() + CAST_SWITCH_SUPPRESS_LOCAL_MS;
    const token: number = this.host.getToken();
    await this.cast.stop();
    if (token !== this.host.getToken()) {
      return;
    }
    this.castDeviceId = deviceId;
    this.castCompleted = false;
    this.castSeekPending = false;
    this.lastCastPlaybackState = undefined;
    this.clearCastSeekTimer();
    this.host.setState(song !== undefined ? (wasPlaying ? 'playing' : 'paused') : 'idle');
    this.host.onOutputDeviceChanged(deviceName, true);
    this.host.updateSessionState();
    if (song !== undefined) {
      try {
        await this.cast.startItem(song, position, wasPlaying);
        await this.alignCastPlayState(wasPlaying);
        await this.applyCastSettings();
      } catch (error) {
        if (token === this.host.getToken()) {
          await this.handleCastFailure(error as BusinessError);
        }
      }
    }
  }

  private async endCast(deviceName: string, restoreLocal: boolean = true): Promise<void> {
    if (!this.castActive) {
      this.host.onOutputDeviceChanged(deviceName, false);
      return;
    }
    const position: number = this.host.getPosition();
    const wasPlaying: boolean = this.host.getState() === 'playing';
    const song: Song | undefined = this.host.getSong();
    this.castActive = false;
    this.castDeviceId = '';
    this.castCompleted = false;
    this.castSeekPending = false;
    this.lastCastPlaybackState = undefined;
    this.clearCastSeekTimer();
    const token: number = this.host.getToken();
    this.host.onOutputDeviceChanged(deviceName, false);
    await this.cast.stop();
    if (token !== this.host.getToken()) {
      return;
    }
    if (restoreLocal && song !== undefined) {
      await this.host.loadLocal(song, wasPlaying, position);
      if (!wasPlaying) {
        await this.host.stopBackgroundTask();
      }
    } else {
      this.host.setState('idle');
      this.host.setPosition(position);
      await this.host.stopBackgroundTask();
      this.host.updateSessionState();
    }
    void this.host.requestAudioSessionUpdate();
  }

  private async handleCastFailure(error: BusinessError): Promise<void> {
    Logger.warn('Cast', `cast failed: ${error.message}`);
    if (!this.castActive) {
      return;
    }
    const position: number = this.host.getPosition();
    const wasPlaying: boolean = this.host.getState() === 'playing';
    const song: Song | undefined = this.host.getSong();
    this.castActive = false;
    this.castDeviceId = '';
    this.castCompleted = false;
    this.castSeekPending = false;
    this.lastCastPlaybackState = undefined;
    this.clearCastSeekTimer();
    this.host.onCastError(I18n.t('cast_failed'));
    this.host.onOutputDeviceChanged('', false);
    const token: number = this.host.getToken();
    await this.cast.stop();
    if (token !== this.host.getToken()) {
      return;
    }
    await this.host.stopBackgroundTask();
    this.host.setState('idle');
    if (song !== undefined) {
      await this.host.loadLocal(song, wasPlaying, position);
    } else {
      this.host.updateSessionState();
    }
    void this.host.requestAudioSessionUpdate();
  }

  private handleCastCommandError(error: BusinessError): void {
    Logger.warn('Cast', `command failed: ${error.code} ${error.message}`);
    this.host.onCastError(I18n.t('cast_failed'));
    if (error.code === 6600109) {
      void this.endCast('', true);
    }
  }

  private async alignCastPlayState(autoPlay: boolean): Promise<void> {
    if (!autoPlay || !this.castActive || this.host.getState() === 'playing') {
      return;
    }
    try {
      await this.cast.pause();
    } catch (error) {
      Logger.warn('Cast', `pause after start failed: ${(error as BusinessError).message}`);
    }
  }

  private async applyCastSettings(): Promise<void> {
    try {
      await this.cast.setLoopMode(this.host.getLoopMode());
    } catch (error) {
      Logger.warn('Cast', `set cast loop failed: ${(error as BusinessError).message}`);
    }
    try {
      await this.cast.setSpeed(toAvPlaybackSpeed(this.host.getSpeed()));
    } catch (error) {
      Logger.warn('Cast', `set cast speed failed: ${(error as BusinessError).message}`);
    }
  }

  /** AudioService.load 在投播中：重置远端状态并在远端开始新歌曲（token 已由 load 递增）。 */
  async loadOnCast(song: Song, autoPlay: boolean, startPosition: number, token: number): Promise<void> {
    this.castCompleted = false;
    this.castSeekPending = false;
    this.lastCastPlaybackState = undefined;
    this.clearCastSeekTimer();
    this.host.setState(autoPlay ? 'playing' : 'paused');
    this.host.updateMetadata();
    this.host.updateSessionState();
    if (autoPlay) {
      await this.host.startBackgroundTask();
    }
    if (token !== this.host.getToken()) {
      return;
    }
    try {
      await this.cast.startItem(song, startPosition, autoPlay);
      await this.alignCastPlayState(autoPlay);
    } catch (error) {
      if (token === this.host.getToken()) {
        await this.handleCastFailure(error as BusinessError);
      }
    }
  }

  /** 在线播放只走本机：静默退出投播（不清 castDeviceId、不通知设备变化，与原实现一致）。 */
  async leaveForOnlinePlayback(): Promise<void> {
    this.castActive = false;
    this.castCompleted = false;
    this.castSeekPending = false;
    this.lastCastPlaybackState = undefined;
    this.clearCastSeekTimer();
    await this.cast.stop();
  }

  /** 投播中的播放指令。 */
  async play(): Promise<void> {
    const song: Song | undefined = this.host.getSong();
    if (song === undefined) {
      return;
    }
    if (this.castCompleted) {
      let start: number = this.host.getPosition();
      if (this.host.getDuration() > 0 && start >= this.host.getDuration()) {
        start = 0;
      }
      this.castCompleted = false;
      this.castSeekPending = false;
      this.clearCastSeekTimer();
      this.host.setPosition(start);
      this.host.setState('playing');
      this.host.onPlayingChange(true);
      this.host.updateSessionState();
      const token: number = this.host.getToken();
      await this.host.startBackgroundTask();
      if (token !== this.host.getToken()) {
        return;
      }
      try {
        await this.cast.startItem(song, start, true);
        await this.alignCastPlayState(true);
        await this.applyCastSettings();
      } catch (error) {
        if (token === this.host.getToken()) {
          await this.handleCastFailure(error as BusinessError);
        }
      }
      return;
    }
    const token: number = this.host.getToken();
    try {
      await this.cast.play();
      if (token !== this.host.getToken()) {
        return;
      }
      await this.applyCastSettings();
      if (token !== this.host.getToken()) {
        return;
      }
      this.host.setState('playing');
      this.host.onPlayingChange(true);
      this.host.updateSessionState();
      await this.host.startBackgroundTask();
    } catch (error) {
      if (token === this.host.getToken()) {
        this.handleCastCommandError(error as BusinessError);
      }
    }
  }

  /** 投播中的暂停指令。 */
  async pause(): Promise<void> {
    if (!this.cast.isItemStarted()) {
      this.host.setState('paused');
      this.host.onPlayingChange(false);
      this.host.updateSessionState();
      return;
    }
    const token: number = this.host.getToken();
    try {
      await this.cast.pause();
      if (token !== this.host.getToken()) {
        return;
      }
      this.host.setState('paused');
      this.host.onPlayingChange(false);
      this.host.updateSessionState();
    } catch (error) {
      if (token === this.host.getToken()) {
        this.handleCastCommandError(error as BusinessError);
      }
    }
  }

  /** AudioService.stop 在投播中：退出投播并回到 idle。 */
  async stopForPlayerStop(): Promise<void> {
    this.castActive = false;
    this.castDeviceId = '';
    this.castCompleted = false;
    this.castSeekPending = false;
    this.lastCastPlaybackState = undefined;
    this.clearCastSeekTimer();
    this.host.onOutputDeviceChanged('', false);
    await this.cast.stop();
    this.host.setState('idle');
  }

  /** release 第一步：清理 seek 超时计时器（同步，不让出）。 */
  beginRelease(): void {
    this.clearCastSeekTimer();
  }

  /** release 第二步：仅投播中由调用方 await，退出投播。 */
  async stopForRelease(): Promise<void> {
    this.castActive = false;
    this.castDeviceId = '';
    this.castCompleted = false;
    this.castSeekPending = false;
    this.lastCastPlaybackState = undefined;
    this.host.onOutputDeviceChanged('', false);
    await this.cast.stop();
  }

  /** release 第三步：重置底层控制器并卸下输出设备监听（同步）。 */
  finishRelease(): void {
    this.cast.reset();
    const castSession: avSession.AVSession | undefined = this.host.getSession();
    if (castSession !== undefined) {
      this.cast.uninstallOutputDeviceWatcher(castSession);
    }
  }

  /** 循环模式变化：远端条目已开始时同步。 */
  pushLoopMode(loopMode: avSession.LoopMode): void {
    if (this.castActive && this.cast.isItemStarted()) {
      void this.cast.setLoopMode(loopMode).catch((err: BusinessError): void => {
        this.handleCastCommandError(err);
      });
    }
  }

  /** 倍速变化：远端条目已开始时同步。 */
  pushSpeed(speed: number): void {
    if (this.castActive && this.cast.isItemStarted()) {
      void this.cast.setSpeed(toAvPlaybackSpeed(speed)).catch((err: BusinessError): void => {
        this.handleCastCommandError(err);
      });
    }
  }

  seekCast(timeMs: number): void {
    const song: Song | undefined = this.host.getSong();
    if (song === undefined) {
      return;
    }
    const max: number = this.host.getDuration() > 0 ? this.host.getDuration() : timeMs;
    const target: number = Math.max(0, Math.min(timeMs, max));
    this.host.setPosition(target);
    this.castCompleted = false;
    if (!this.cast.isItemStarted()) {
      this.cast.startItem(song, target, false).catch((err: BusinessError): void => {
        this.handleCastCommandError(err);
      });
      this.host.updateSessionState();
      return;
    }
    this.castSeekPending = true;
    this.scheduleCastSeekTimeout();
    this.applyCastSeek(target).catch((err: BusinessError): void => {
      this.castSeekPending = false;
      this.clearCastSeekTimer();
      this.handleCastCommandError(err);
    });
  }

  private async applyCastSeek(target: number): Promise<void> {
    if (!this.castActive) {
      return;
    }
    await this.cast.seek(target);
  }

  private scheduleCastSeekTimeout(): void {
    this.clearCastSeekTimer();
    this.castSeekTimer = setTimeout((): void => {
      this.castSeekTimer = -1;
      this.castSeekPending = false;
    }, CAST_SEEK_DONE_TIMEOUT_MS);
  }

  private clearCastSeekTimer(): void {
    if (this.castSeekTimer >= 0) {
      clearTimeout(this.castSeekTimer);
      this.castSeekTimer = -1;
    }
  }

  private handleCastPlaybackState(state: avSession.AVPlaybackState): void {
    if (!this.castActive) {
      return;
    }
    const position: avSession.PlaybackPosition | undefined = state.position;
    if (position !== undefined) {
      if (!this.castSeekPending) {
        this.host.setPosition(position.elapsedTime);
        this.host.onTime(position.elapsedTime);
        this.host.updateSessionPosition();
      }
    }
    const duration: number | undefined = state.duration;
    if (duration !== undefined && duration > 0) {
      this.host.setDuration(duration);
      this.host.onDuration(duration);
    }
    const playbackState: avSession.PlaybackState | undefined = state.state;
    if (playbackState === undefined) {
      return;
    }
    if (playbackState === this.lastCastPlaybackState) {
      return;
    }
    this.lastCastPlaybackState = playbackState;
    if (playbackState === avSession.PlaybackState.PLAYBACK_STATE_PLAY) {
      this.host.setState('playing');
      this.host.onPlayingChange(true);
      this.host.updateSessionState();
      void this.host.startBackgroundTask();
      return;
    }
    if (playbackState === avSession.PlaybackState.PLAYBACK_STATE_PAUSE ||
      playbackState === avSession.PlaybackState.PLAYBACK_STATE_STOP) {
      this.host.setState('paused');
      this.host.onPlayingChange(false);
      this.host.updateSessionState();
      return;
    }
    if (playbackState === avSession.PlaybackState.PLAYBACK_STATE_COMPLETED) {
      this.handleCastCompletedOnce();
      return;
    }
    if (playbackState === avSession.PlaybackState.PLAYBACK_STATE_PREPARE) {
      this.host.setState('paused');
      this.host.updateSessionState();
    }
  }

  private handleCastSeekDone(positionMs: number): void {
    if (!this.castActive) {
      return;
    }
    this.castSeekPending = false;
    this.clearCastSeekTimer();
    this.host.setPosition(positionMs);
    this.host.onTime(positionMs);
    this.host.updateSessionState();
  }

  private handleCastCompletedOnce(): void {
    if (!this.castActive || this.castCompleted) {
      return;
    }
    this.castCompleted = true;
    this.castSeekPending = false;
    this.clearCastSeekTimer();
    this.host.setState('paused');
    this.host.onPlayingChange(false);
    this.host.onCompleted();
    this.host.updateSessionState();
  }

  async syncCastState(): Promise<void> {
    const state: avSession.AVPlaybackState | undefined = await this.cast.getPlaybackState();
    if (state !== undefined && this.castActive) {
      this.handleCastPlaybackState(state);
    }
  }

  private async releaseAudioSessionForCast(): Promise<void> {
    await this.host.releaseAudioSession();
  }
}
