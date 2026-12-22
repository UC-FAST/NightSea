import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { Song } from '../../model/Song';
import { LocalLoudnessResult } from '../../service/audio/LocalLoudnessResolver';
import { needsPlaybackLoudnessScan, playbackLoudnessScanKey } from '../../service/audio/LoudnessPlaybackRules';

/** 批量校准控制器需要宿主提供的扫描、校验、应用与状态回调能力。 */
export interface LoudnessCalibrationHost {
  scanLocal: (filePath: string) => Promise<LocalLoudnessResult | undefined>;
  isScanResultCurrent: (songId: string, key: string) => boolean;
  applyLoudness: (songId: string, result: LocalLoudnessResult) => void;
  onProgress: (processed: number, total: number, running: boolean) => void;
  onFinished: () => void;
}

class LoudnessCalibrationTarget {
  songId: string = '';
  filePath: string = '';
  key: string = '';
}

/**
 * 设置页批量校准：顺序扫描曲库内所有未校准本地歌曲，单飞执行、记录已尝试键、过期结果丢弃。
 * 扫描失败/不支持的歌曲保持未校准，但本次控制器生命周期内不再计入待校准数量。
 */
export class LoudnessCalibrationController {
  private host: LoudnessCalibrationHost;
  private attemptedKeys: Set<string> = new Set<string>();
  private running: boolean = false;
  private disposed: boolean = false;
  private runToken: number = 0;

  constructor(host: LoudnessCalibrationHost) {
    this.host = host;
  }

  pendingCount(songs: Song[]): number {
    let count: number = 0;
    for (let i = 0; i < songs.length; i++) {
      const song: Song = songs[i];
      if (!needsPlaybackLoudnessScan(song)) {
        continue;
      }
      if (this.attemptedKeys.has(playbackLoudnessScanKey(song))) {
        continue;
      }
      count++;
    }
    return count;
  }

  isRunning(): boolean {
    return this.running;
  }

  start(songs: Song[]): boolean {
    if (this.disposed || this.running) {
      return false;
    }
    const targets: LoudnessCalibrationTarget[] = [];
    for (let i = 0; i < songs.length; i++) {
      const song: Song = songs[i];
      if (!needsPlaybackLoudnessScan(song)) {
        continue;
      }
      const key: string = playbackLoudnessScanKey(song);
      if (this.attemptedKeys.has(key)) {
        continue;
      }
      const target: LoudnessCalibrationTarget = new LoudnessCalibrationTarget();
      target.songId = song.id;
      target.filePath = song.filePath;
      target.key = key;
      targets.push(target);
    }
    if (targets.length === 0) {
      return false;
    }
    this.running = true;
    const token: number = ++this.runToken;
    Logger.info('Loudness', `calibration start: ${targets.length} song(s)`);
    this.host.onProgress(0, targets.length, true);
    this.run(token, targets).catch((error: BusinessError) => {
      Logger.warn('Loudness', `calibration runner failed: ${error.message}`);
    });
    return true;
  }

  dispose(): void {
    this.disposed = true;
    this.runToken++;
    if (this.running) {
      this.running = false;
      this.host.onProgress(0, 0, false);
    }
  }

  private async run(token: number, targets: LoudnessCalibrationTarget[]): Promise<void> {
    let processed: number = 0;
    try {
      for (let i = 0; i < targets.length; i++) {
        if (this.disposed || token !== this.runToken) {
          return;
        }
        const target: LoudnessCalibrationTarget = targets[i];
        let result: LocalLoudnessResult | undefined = undefined;
        try {
          if (this.host.isScanResultCurrent(target.songId, target.key)) {
            try {
              result = await this.host.scanLocal(target.filePath);
            } catch (error) {
              const err = error as BusinessError;
              Logger.warn('Loudness',
                `calibration scan failed id=${target.songId}: ${err.code} ${err.message}`);
              result = undefined;
            }
          }
          if (this.disposed || token !== this.runToken) {
            return;
          }
          if (result !== undefined && this.host.isScanResultCurrent(target.songId, target.key)) {
            this.host.applyLoudness(target.songId, result);
          }
        } catch (error) {
          const err = error as BusinessError;
          Logger.warn('Loudness',
            `calibration apply failed id=${target.songId}: ${err.code} ${err.message}`);
        }
        this.attemptedKeys.add(target.key);
        processed++;
        this.host.onProgress(processed, targets.length, true);
      }
    } finally {
      if (!this.disposed && token === this.runToken) {
        this.running = false;
        this.host.onProgress(targets.length, targets.length, false);
        this.host.onFinished();
      }
    }
  }
}
