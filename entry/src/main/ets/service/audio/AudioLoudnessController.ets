import { media } from '@kit.MediaKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { Song } from '../../model/Song';
import {
  appliedGain,
  isCalibratedSource,
  loudnessRampStepMs,
  loudnessRampSteps,
  LOUDNESS_CANONICAL_TARGET_LUFS
} from './AudioLoudnessMath';
import { LoudnessRampHost, runLoudnessGainRamp } from './LoudnessRampRunner';

/** 响度平衡：标签/全曲测量/云端增益换算、峰值保护与增益渐变。 */
export class AudioLoudnessController {
  private getPlayer: () => media.AVPlayer | undefined;
  private getSong: () => Song | undefined;
  private getState: () => string;
  private getToken: () => number;

  private volumeBalance: boolean = false;
  private currentGainDb: number = 0;
  private gainRampToken: number = 0;

  constructor(getPlayer: () => media.AVPlayer | undefined,
    getSong: () => Song | undefined,
    getState: () => string,
    getToken: () => number) {
    this.getPlayer = getPlayer;
    this.getSong = getSong;
    this.getState = getState;
    this.getToken = getToken;
  }

  isEnabled(): boolean {
    return this.volumeBalance;
  }

  getCurrentGainDb(): number {
    return this.currentGainDb;
  }

  isCalibratedSong(song: Song): boolean {
    return song.loudnessReady && isCalibratedSource(song.loudnessSource);
  }

  /** 当前标准目标下该歌曲应应用的增益。 */
  gainForSong(song: Song): number {
    return appliedGain(song.loudnessGainDb, song.loudnessSource, song.loudnessPeak,
      LOUDNESS_CANONICAL_TARGET_LUFS);
  }

  setVolumeBalance(enabled: boolean, song: Song | undefined): void {
    if (this.volumeBalance === enabled) {
      if (enabled) {
        this.syncForSong(song);
      }
      return;
    }
    this.volumeBalance = enabled;
    if (!enabled) {
      if (this.getPlayer() === undefined) {
        this.resetGain();
      } else {
        this.applyGainRamp(0);
      }
      return;
    }
    this.syncForSong(song);
  }

  private syncForSong(song: Song | undefined): void {
    if (!this.volumeBalance || song === undefined) {
      return;
    }
    if (this.isCalibratedSong(song)) {
      this.applyGainRamp(this.gainForSong(song));
    }
  }

  applyGainRamp(target: number): void {
    const player: media.AVPlayer | undefined = this.getPlayer();
    if (player === undefined || !this.canSetGain()) {
      return;
    }
    const song: Song | undefined = this.getSong();
    Logger.info('Audio', `ramp loudness gain to ${target}dB for ${song !== undefined ? song.title : ''}`);
    const token: number = this.getToken();
    const rampToken: number = ++this.gainRampToken;
    const start: number = this.currentGainDb;
    this.rampGain(player, token, rampToken, start, target).catch((err: BusinessError) => {
      Logger.warn('Audio', `loudness ramp failed: ${err.message}`);
    });
  }

  reset(): void {
    this.currentGainDb = 0;
    this.gainRampToken++;
  }

  resetGain(): void {
    this.currentGainDb = 0;
    this.gainRampToken++;
  }

  applyGainDirect(player: media.AVPlayer, target: number): void {
    if (!this.canSetGain()) {
      return;
    }
    this.gainRampToken++;
    this.currentGainDb = target;
    try {
      const song: Song | undefined = this.getSong();
      Logger.info('Audio', `apply loudness gain ${target}dB for ${song !== undefined ? song.title : ''}`);
      player.setLoudnessGain(target).catch((err: BusinessError) => {
        Logger.warn('Audio', `set loudness gain failed: ${err.message}`);
      });
    } catch (err) {
      Logger.warn('Audio', `set loudness gain failed: ${(err as BusinessError).message}`);
    }
  }

  private canSetGain(): boolean {
    const state: string = this.getState();
    return state === 'prepared' || state === 'playing' ||
      state === 'paused' || state === 'completed' || state === 'stopped';
  }

  private async rampGain(player: media.AVPlayer, token: number, rampToken: number,
    start: number, target: number): Promise<void> {
    const delta: number = Math.abs(target - start);
    if (delta >= 0.05) {
      const steps: number = loudnessRampSteps(delta);
      const stepMs: number = loudnessRampStepMs(delta, steps);
      Logger.info('Audio',
        `loudness ramp ${start.toFixed(1)} -> ${target.toFixed(1)}dB, ${steps} steps x ${Math.round(stepMs)}ms`);
    }
    const host: LoudnessRampHost = {
      isActive: (): boolean =>
        player === this.getPlayer() && token === this.getToken() && rampToken === this.gainRampToken,
      applyGain: (gainDb: number): Promise<void> => player.setLoudnessGain(gainDb),
      onGainApplied: (gainDb: number): void => {
        this.currentGainDb = gainDb;
      },
      onGainFailed: (message: string): void => {
        Logger.warn('Audio', `set loudness gain failed: ${message}`);
      }
    };
    await runLoudnessGainRamp(start, target, host);
  }

}
