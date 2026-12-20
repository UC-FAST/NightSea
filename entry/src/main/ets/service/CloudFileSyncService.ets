import { cloudSync } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { SyncOperationError } from '../common/SyncOperationError';
import { Logger } from '../common/Logger';
import { noteFailure } from '../common/BackgroundFailure';

export enum CloudFileSyncOutcome {
  SUCCESS = 0,
  CLOUD_STORAGE_FULL = 1,
  FAILED = 2,
  TIMEOUT = 3
}

/** 主动触发系统云文件同步；用于上传歌曲音频和拉取其他设备的音频。 */
export class CloudFileSyncService {
  private static readonly instance: CloudFileSyncService = new CloudFileSyncService();

  static getInstance(): CloudFileSyncService {
    return CloudFileSyncService.instance;
  }

  private fileSync: cloudSync.FileSync = new cloudSync.FileSync();
  private listening: boolean = false;
  private enabled: boolean = false;
  private waitResolve: ((outcome: CloudFileSyncOutcome) => void) | undefined = undefined;
  private waitTimer: number = 0;

  setEnabled(enabled: boolean): void {
    this.enabled = enabled;
    if (!enabled) {
      this.stop().catch((err: BusinessError) => {
        noteFailure('CloudFileSync', 'stop', err);
      });
    }
  }

  private ensureListener(): void {
    if (this.listening) {
      return;
    }
    try {
      this.fileSync.on('progress', (progress: cloudSync.SyncProgress) => {
        Logger.info('CloudFileSync', `state=${progress.state} error=${progress.error}`);
        this.handleProgress(progress);
      });
      this.listening = true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudFileSync', `sync listener failed: ${err.code} ${err.message}`);
      throw new SyncOperationError(err.code, err.message);
    }
  }

  async start(): Promise<void> {
    try {
      await this.startInternal();
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudFileSync', `sync start failed: ${err.code} ${err.message}`);
    }
  }

  async startAndWait(timeoutMs: number): Promise<CloudFileSyncOutcome> {
    if (!this.enabled || this.waitResolve !== undefined) {
      return CloudFileSyncOutcome.FAILED;
    }
    const result: Promise<CloudFileSyncOutcome> = new Promise<CloudFileSyncOutcome>(
      (resolve: (outcome: CloudFileSyncOutcome) => void) => {
        this.waitResolve = resolve;
      });
    this.waitTimer = setTimeout(() => {
      this.finishWait(CloudFileSyncOutcome.TIMEOUT);
    }, Math.max(1000, timeoutMs));
    try {
      await this.startInternal();
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudFileSync', `sync start failed: ${err.code} ${err.message}`);
      this.finishWait(CloudFileSyncOutcome.FAILED);
    }
    return result;
  }

  async stop(): Promise<void> {
    try {
      await this.fileSync.stop();
      Logger.info('CloudFileSync', 'sync stopped');
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudFileSync', `sync stop failed: ${err.code} ${err.message}`);
    }
  }

  private async startInternal(): Promise<void> {
    if (!this.enabled) {
      return;
    }
    this.ensureListener();
    try {
      await this.fileSync.start();
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudFileSync', `sync start internal failed: ${err.code} ${err.message}`);
      throw new SyncOperationError(err.code, err.message);
    }
    Logger.info('CloudFileSync', 'sync started');
  }

  private handleProgress(progress: cloudSync.SyncProgress): void {
    if (this.waitResolve === undefined) {
      return;
    }
    if (progress.error === cloudSync.ErrorType.CLOUD_STORAGE_FULL) {
      this.finishWait(CloudFileSyncOutcome.CLOUD_STORAGE_FULL);
      return;
    }
    if (progress.state === cloudSync.SyncState.COMPLETED) {
      this.finishWait(progress.error === cloudSync.ErrorType.NO_ERROR
        ? CloudFileSyncOutcome.SUCCESS : CloudFileSyncOutcome.FAILED);
      return;
    }
    if (progress.state === cloudSync.SyncState.UPLOAD_FAILED ||
      progress.state === cloudSync.SyncState.DOWNLOAD_FAILED ||
      progress.state === cloudSync.SyncState.STOPPED) {
      this.finishWait(CloudFileSyncOutcome.FAILED);
      return;
    }
    if (progress.error !== cloudSync.ErrorType.NO_ERROR) {
      this.finishWait(CloudFileSyncOutcome.FAILED);
    }
  }

  private finishWait(outcome: CloudFileSyncOutcome): void {
    const resolve: ((outcome: CloudFileSyncOutcome) => void) | undefined = this.waitResolve;
    if (resolve === undefined) {
      return;
    }
    this.waitResolve = undefined;
    if (this.waitTimer !== 0) {
      clearTimeout(this.waitTimer);
      this.waitTimer = 0;
    }
    resolve(outcome);
  }
}

export const cloudFileSyncService: CloudFileSyncService = CloudFileSyncService.getInstance();
