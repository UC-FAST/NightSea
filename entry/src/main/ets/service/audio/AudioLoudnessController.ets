import { media } from '@kit.MediaKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { delay } from '../../common/Delay';
import { Song } from '../../model/Song';
import {
  computeLoudnessGain,
  hasLoudnessTagGain,
  loudnessRampStepMs,
  loudnessRampSteps,
  LOUDNESS_MAX_WAIT_MS,
  LOUDNESS_MIN_PLAY_MS,
  LOUDNESS_MIN_SAMPLES,
  LOUDNESS_SAMPLE_LIMIT,
  LOUDNESS_SILENCE_DB
} from './AudioLoudnessMath';

/** 响度平衡：标签增益直用、已测增益复用、播放中采样学习、增益渐变。 */
export class AudioLoudnessController {
  private getPlayer: () => media.AVPlayer | undefined;
  private getSong: () => Song | undefined;
  private getState: () => string;
  private getToken: () => number;
  private onLearned: (id: string, gain: number) => void;

  private volumeBalance: boolean = false;
  private currentGainDb: number = 0;
  private gainRampToken: number = 0;
  private loudnessMeasuring: boolean = false;
  private loudnessMeasureSongId: string = '';
  private loudnessMeasuredSongId: string = '';
  private loudnessSamples: number[] = [];
  private loudnessMeasureToken: number = 0;
  private loudnessMeasureStartedAt: number = 0;
  private loudnessMeasureTimer: number = -1;

  constructor(getPlayer: () => media.AVPlayer | undefined,
    getSong: () => Song | undefined,
    getState: () => string,
    getToken: () => number,
    onLearned: (id: string, gain: number) => void) {
    this.getPlayer = getPlayer;
    this.getSong = getSong;
    this.getState = getState;
    this.getToken = getToken;
    this.onLearned = onLearned;
  }

  isEnabled(): boolean {
    return this.volumeBalance;
  }

  getCurrentGainDb(): number {
    return this.currentGainDb;
  }

  getMeasuredSongId(): string {
    return this.loudnessMeasuredSongId;
  }

  isMeasuring(): boolean {
    return this.loudnessMeasuring;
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
      this.applyGainRamp(0);
      return;
    }
    this.syncForSong(song);
  }

  private syncForSong(song: Song | undefined): void {
    if (!this.volumeBalance || song === undefined) {
      return;
    }
    if (hasLoudnessTagGain(song)) {
      this.applyGainRamp(song.loudnessGainDb);
      return;
    }
    if (this.loudnessMeasuredSongId === song.id) {
      if (!this.loudnessMeasuring && song.loudnessReady) {
        this.applyGainRamp(song.loudnessGainDb);
      }
      return;
    }
    if (this.getState() === 'playing' && !this.loudnessMeasuring) {
      this.startMeasure();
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

  onAmplitude(levels: Array<number>): void {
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
      this.finishMeasure();
    }
  }

  stop(): void {
    this.loudnessMeasuring = false;
    this.loudnessMeasureSongId = '';
    this.loudnessSamples = [];
    this.loudnessMeasureToken++;
    if (this.loudnessMeasureTimer >= 0) {
      clearTimeout(this.loudnessMeasureTimer);
      this.loudnessMeasureTimer = -1;
    }
  }

  reset(): void {
    this.stop();
    this.loudnessMeasuredSongId = '';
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
    if (delta < 0.05) {
      try {
        await player.setLoudnessGain(target);
        this.currentGainDb = target;
      } catch (err) {
        Logger.warn('Audio', `set loudness gain failed: ${(err as BusinessError).message}`);
      }
      return;
    }
    const steps: number = loudnessRampSteps(delta);
    const stepMs: number = loudnessRampStepMs(delta, steps);
    Logger.info('Audio',
      `loudness ramp ${start.toFixed(1)} -> ${target.toFixed(1)}dB, ${steps} steps x ${Math.round(stepMs)}ms`);
    for (let i = 1; i <= steps; i++) {
      if (player !== this.getPlayer() || token !== this.getToken() || rampToken !== this.gainRampToken) {
        return;
      }
      const value: number = start + (target - start) * i / steps;
      try {
        await player.setLoudnessGain(value);
      } catch (err) {
        Logger.warn('Audio', `set loudness gain failed: ${(err as BusinessError).message}`);
        return;
      }
      if (player !== this.getPlayer() || token !== this.getToken() || rampToken !== this.gainRampToken) {
        return;
      }
      this.currentGainDb = value;
      if (i < steps) {
        await delay(stepMs);
      }
    }
  }

  startMeasure(): void {
    const song: Song | undefined = this.getSong();
    if (song === undefined || hasLoudnessTagGain(song) || this.loudnessMeasuring ||
      this.loudnessMeasuredSongId === song.id) {
      return;
    }
    if (this.getState() !== 'playing') {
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
      this.finishMeasure();
    }, LOUDNESS_MAX_WAIT_MS);
    if (this.volumeBalance && Math.abs(this.currentGainDb) > 0.05) {
      this.applyGainRamp(0);
    }
  }

  private finishMeasure(): void {
    if (!this.loudnessMeasuring) {
      return;
    }
    this.loudnessMeasuring = false;
    if (this.loudnessMeasureTimer >= 0) {
      clearTimeout(this.loudnessMeasureTimer);
      this.loudnessMeasureTimer = -1;
    }
    const song: Song | undefined = this.getSong();
    const samples: number[] = this.loudnessSamples;
    this.loudnessSamples = [];
    this.loudnessMeasureToken++;
    if (song === undefined || song.id !== this.loudnessMeasureSongId ||
      samples.length < LOUDNESS_MIN_SAMPLES) {
      Logger.warn('Audio', `loudness measure insufficient samples: ${samples.length}`);
      this.loudnessMeasureSongId = '';
      return;
    }
    const gain: number = computeLoudnessGain(samples);
    this.loudnessMeasureSongId = '';
    if (this.volumeBalance) {
      this.applyGainRamp(gain);
    }
    this.onLearned(song.id, gain);
    Logger.info('Audio', `loudness learned: ${song.title} gain=${gain}dB samples=${samples.length}`);
  }
}
