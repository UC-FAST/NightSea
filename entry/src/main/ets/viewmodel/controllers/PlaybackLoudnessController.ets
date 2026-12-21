import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { Song } from '../../model/Song';
import { LocalLoudnessResult } from '../../service/audio/LocalLoudnessResolver';
import { needsPlaybackLoudnessScan, playbackLoudnessScanKey } from '../../service/audio/LoudnessPlaybackRules';

/** 播放补扫控制器需要宿主提供的扫描、校验与结果应用能力。 */
export interface PlaybackLoudnessHost {
  scanLocal: (filePath: string) => Promise<LocalLoudnessResult | undefined>;
  isScanResultCurrent: (songId: string, key: string) => boolean;
  applyLoudness: (songId: string, result: LocalLoudnessResult) => void;
}

/**
 * 播放本地未校准/V2 歌曲时后台补扫响度：单飞扫描、最新待扫、会话内失败去重、迟到结果丢弃。
 */
export class PlaybackLoudnessController {
  private host: PlaybackLoudnessHost;
  private activeKey: string = '';
  private pendingSong: Song | undefined = undefined;
  private failedKeys: Set<string> = new Set<string>();
  private disposed: boolean = false;

  constructor(host: PlaybackLoudnessHost) {
    this.host = host;
  }

  onLocalPlaybackStarted(song: Song | undefined): void {
    if (this.disposed || song === undefined || !needsPlaybackLoudnessScan(song)) {
      return;
    }
    const key: string = playbackLoudnessScanKey(song);
    if (key === this.activeKey || this.failedKeys.has(key)) {
      return;
    }
    if (this.activeKey.length > 0) {
      this.pendingSong = song;
      return;
    }
    this.startScan(song, key);
  }

  dispose(): void {
    this.disposed = true;
    this.activeKey = '';
    this.pendingSong = undefined;
    this.failedKeys.clear();
  }

  private startScan(song: Song, key: string): void {
    this.activeKey = key;
    Logger.info('Loudness', `playback scan start: ${song.title}`);
    this.runScan(song.id, key, song.filePath).catch((err: BusinessError) => {
      Logger.warn('Loudness', `playback scan runner failed: ${err.message}`);
    });
  }

  private async runScan(songId: string, key: string, filePath: string): Promise<void> {
    let result: LocalLoudnessResult | undefined = undefined;
    try {
      result = await this.host.scanLocal(filePath);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Loudness', `playback scan failed: ${err.code} ${err.message}`);
      result = undefined;
    }
    if (this.disposed) {
      return;
    }
    this.activeKey = '';
    if (result === undefined) {
      this.failedKeys.add(key);
      Logger.warn('Loudness', `playback scan unavailable: ${filePath}`);
    } else if (this.host.isScanResultCurrent(songId, key)) {
      this.host.applyLoudness(songId, result);
      Logger.info('Loudness',
        `playback scan applied: id=${songId} source=${result.source} gain=${result.gainDb}dB`);
    }
    this.drainPending();
  }

  private drainPending(): void {
    const pendingSong: Song | undefined = this.pendingSong;
    this.pendingSong = undefined;
    if (this.disposed || pendingSong === undefined) {
      return;
    }
    if (!needsPlaybackLoudnessScan(pendingSong)) {
      return;
    }
    const key: string = playbackLoudnessScanKey(pendingSong);
    if (key === this.activeKey || this.failedKeys.has(key)) {
      return;
    }
    this.startScan(pendingSong, key);
  }
}
