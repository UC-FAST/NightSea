import { cloudSync } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';

/** 主动触发系统云文件同步；用于上传歌曲音频和拉取其他设备的音频。 */
export class CloudFileSyncService {
  private static readonly instance: CloudFileSyncService = new CloudFileSyncService();

  static getInstance(): CloudFileSyncService {
    return CloudFileSyncService.instance;
  }

  private fileSync: cloudSync.FileSync = new cloudSync.FileSync();
  private listening: boolean = false;
  private enabled: boolean = false;

  setEnabled(enabled: boolean): void {
    this.enabled = enabled;
    if (!enabled) {
      this.stop().catch(() => {
      });
    }
  }

  private ensureListener(): void {
    if (this.listening) {
      return;
    }
    this.fileSync.on('progress', (progress: cloudSync.SyncProgress) => {
      Logger.info('CloudFileSync', `state=${progress.state} error=${progress.error}`);
    });
    this.listening = true;
  }

  async start(): Promise<void> {
    if (!this.enabled) {
      return;
    }
    try {
      this.ensureListener();
      await this.fileSync.start();
      Logger.info('CloudFileSync', 'sync started');
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudFileSync', `sync start failed: ${err.code} ${err.message}`);
    }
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
}

export const cloudFileSyncService: CloudFileSyncService = CloudFileSyncService.getInstance();
