import { media } from '@kit.MediaKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { delay } from '../../common/Delay';
import { Song } from '../../model/Song';
import { clampLoudnessTarget } from '../../model/LoudnessTarget';
import {
  appliedGain,
  computeCanonicalGain,
  isCalibratedSource,
  loudnessRampStepMs,
  loudnessRampSteps,
  peakLimitedGain,
  LOUDNESS_CANONICAL_TARGET_LUFS,
  LOUDNESS_MAX_WAIT_MS,
  LOUDNESS_MIN_PLAY_MS,
  LOUDNESS_MIN_SAMPLES,
  LOUDNESS_SAMPLE_LIMIT,
  LOUDNESS_SILENCE_DB
} from './AudioLoudnessMath';

/** 响度平衡：标签增益换算、已测增益复用、播放中采样学习、峰值保护与增益渐变。 */
export class AudioLoudnessController {
  private getPlayer: () => media.AVPlayer | undefined;
  private getSong: () => Song | undefined;
  private getState: () => string;
  private getToken: () => number;
  private onLearned: (id: string, gain: number, peak: number) => void;

  private volumeBalance: boolean = false;
  private targetLufs: number = LOUDNESS_CANONICAL_TARGET_LUFS;
  private currentGainDb: number = 0;
  private gainRampToken: number = 0;
  private loudnessMeasuring: boolean = false;
  private loudnessMeasureSongId: string = '';
  private loudnessMeasuredSongId: string = '';
  private loudnessSamples: number[] = [];
  private maxPeakLinear: number = 0;
  private loudnessMeasureToken: number = 0;
  private loudnessMeasureStartedAt: number = 0;
  private loudnessMeasureTimer: number = -1;

  constructor(getPlayer: () => media.AVPlayer | undefined,
    getSong: () => Song | undefined,
    getState: () => string,
    getToken: () => number,
    onLearned: (id: string, gain: number, peak: number) => void) {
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

  isCalibratedSong(song: Song): boolean {
    return song.loudnessReady && isCalibratedSource(song.loudnessSource);
  }

  /** 当前目标下该歌曲应应用的增益。 */
  gainForSong(song: Song): number {
    return appliedGain(song.loudnessGainDb, song.loudnessSource, song.loudnessPeak, this.targetLufs);
  }

  setVolumeBalance(enabled: boolean, song: Song | undefined, targetLufs: number): void {
    this.targetLufs = clampLoudnessTarget(targetLufs);
    if (this.volumeBalance === enabled) {
      if (enabled) {
        this.syncForSong(song);
      }
      return;
    }
    this.volumeBalance = enabled;
    if (!enabled) {
      this.stop();
      if (this.getPlayer() === undefined) {
        this.resetGain();
      } else {
        this.applyGainRamp(0);
      }
      return;
    }
    this.syncForSong(song);
  }

  setTargetLufs(targetLufs: number, song: Song | undefined): void {
    const target: number = clampLoudnessTarget(targetLufs);
    if (this.targetLufs === target) {
      return;
    }
    this.targetLufs = target;
    if (this.volumeBalance && song !== undefined && this.isCalibratedSong(song)) {
      this.applyGainRamp(this.gainForSong(song));
    }
  }

  private syncForSong(song: Song | undefined): void {
    if (!this.volumeBalance || song === undefined) {
      return;
    }
    if (this.isCalibratedSong(song)) {
      this.applyGainRamp(this.gainForSong(song));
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
    if (peak > this.maxPeakLinear) {
      this.maxPeakLinear = peak;
    }
    const levelDb: number = 20 * Math.log10(peak);
    if (levelDb < LOUDNESS_SILENCE_DB) {
      return;
    }
    this.loudnessSamples.push(levelDb);
    if (this.loudnessSamples.length >= LOUDNESS_SAMPLE_LIMIT) {
      this.finishMeasure();
      return;
    }
    if (this.loudnessSamples.length >= LOUDNESS_MIN_SAMPLES &&
      Date.now() - this.loudnessMeasureStartedAt >= LOUDNESS_MIN_PLAY_MS) {
      this.finishMeasure();
    }
  }

  stop(): void {
    const wasMeasuring: boolean = this.loudnessMeasuring;
    this.loudnessMeasuring = false;
    this.loudnessMeasureSongId = '';
    this.loudnessSamples = [];
    this.maxPeakLinear = 0;
    this.loudnessMeasureToken++;
    if (wasMeasuring) {
      // 中断的测量不能阻止下次播放重试。
      this.loudnessMeasuredSongId = '';
    }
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
    if (!this.volumeBalance || song === undefined || this.isCalibratedSong(song) ||
      this.loudnessMeasuring || this.loudnessMeasuredSongId === song.id) {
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
    this.maxPeakLinear = 0;
    this.loudnessMeasureStartedAt = Date.now();
    Logger.info('Audio', `loudness measure start: ${song.title}`);
    this.loudnessMeasureTimer = setTimeout(() => {
      this.loudnessMeasureTimer = -1;
      if (token !== this.loudnessMeasureToken) {
        return;
      }
      this.finishMeasure();
    }, LOUDNESS_MAX_WAIT_MS);
    if (Math.abs(this.currentGainDb) > 0.05) {
      // 测量期间尽量以 0dB 为基准；未校准新歌通常已经是 0dB。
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
    const peak: number = this.maxPeakLinear;
    this.loudnessSamples = [];
    this.maxPeakLinear = 0;
    this.loudnessMeasureToken++;
    if (song === undefined || song.id !== this.loudnessMeasureSongId ||
      samples.length < LOUDNESS_MIN_SAMPLES) {
      Logger.warn('Audio', `loudness measure insufficient samples: ${samples.length}`);
      this.loudnessMeasureSongId = '';
      this.loudnessMeasuredSongId = '';
      return;
    }
    const canonicalGain: number | undefined = computeCanonicalGain(samples);
    this.loudnessMeasureSongId = '';
    if (canonicalGain === undefined) {
      this.loudnessMeasuredSongId = '';
      Logger.warn('Audio', 'loudness measure produced no gain');
      return;
    }
    if (this.volumeBalance) {
      const targetGain: number = peakLimitedGain(
        this.targetLufs - (LOUDNESS_CANONICAL_TARGET_LUFS - canonicalGain), peak);
      this.applyGainRamp(targetGain);
    }
    this.onLearned(song.id, canonicalGain, peak);
    Logger.info('Audio',
      `loudness learned: ${song.title} gain=${canonicalGain}dB peak=${peak} samples=${samples.length}`);
  }
}
