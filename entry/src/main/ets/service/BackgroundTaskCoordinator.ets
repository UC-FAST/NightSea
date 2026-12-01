import { common, wantAgent } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';

const BACKGROUND_REQUEST_CODE: number = 1001;

/**
 * 统一管理音频播放、导入和云文件传输的后台连续任务。
 * 音频优先使用 AUDIO_PLAYBACK；未播放音频时导入/同步/云传输使用 DATA_TRANSFER。
 */
class BackgroundTaskCoordinator {
  private context: common.UIAbilityContext | undefined = undefined;
  private audioActive: boolean = false;
  private importActive: boolean = false;
  private syncActive: boolean = false;
  private cloudTransferActive: boolean = false;
  /** 单曲按需下载的并发计数：多个下载同时存在时只释放最后一个任务。 */
  private onDemandTransferCount: number = 0;
  private activeMode: backgroundTaskManager.BackgroundMode | undefined = undefined;
  private queue: Promise<void> = Promise.resolve();

  init(context: common.UIAbilityContext): void {
    this.context = context;
  }

  setAudioActive(active: boolean): Promise<void> {
    this.audioActive = active;
    return this.requestSync();
  }

  setImportActive(active: boolean): Promise<void> {
    this.importActive = active;
    return this.requestSync();
  }

  setSyncActive(active: boolean): Promise<void> {
    this.syncActive = active;
    return this.requestSync();
  }

  setCloudTransferActive(active: boolean): Promise<void> {
    this.cloudTransferActive = active;
    return this.requestSync();
  }

  /** 单曲按需下载：持有期间保持 DATA_TRANSFER，可并发。 */
  retainOnDemandTransfer(): Promise<void> {
    this.onDemandTransferCount++;
    return this.requestSync();
  }

  releaseOnDemandTransfer(): Promise<void> {
    if (this.onDemandTransferCount > 0) {
      this.onDemandTransferCount--;
    }
    return this.requestSync();
  }

  /** 退出/释放时清空所有按需下载计数。 */
  resetOnDemandTransfers(): Promise<void> {
    this.onDemandTransferCount = 0;
    return this.requestSync();
  }

  private requestSync(): Promise<void> {
    this.queue = this.queue.then(() => this.apply()).catch((err: BusinessError) => {
      Logger.warn('Background', `task sync failed: ${err.message}`);
    });
    return this.queue;
  }

  private async apply(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined) {
      return;
    }
    const desired: backgroundTaskManager.BackgroundMode | undefined = this.audioActive
      ? backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK
      : ((this.importActive || this.syncActive || this.cloudTransferActive ||
        this.onDemandTransferCount > 0)
        ? backgroundTaskManager.BackgroundMode.DATA_TRANSFER : undefined);
    if (desired === this.activeMode) {
      return;
    }
    if (this.activeMode !== undefined) {
      try {
        await backgroundTaskManager.stopBackgroundRunning(context);
      } catch (err) {
        Logger.warn('Background', `stop task failed: ${(err as BusinessError).message}`);
      }
      this.activeMode = undefined;
    }
    if (desired === undefined) {
      return;
    }
    try {
      const info: wantAgent.WantAgentInfo = {
        wants: [{
          bundleName: context.abilityInfo.bundleName,
          abilityName: context.abilityInfo.name
        }],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: BACKGROUND_REQUEST_CODE,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      const agent = await wantAgent.getWantAgent(info);
      await backgroundTaskManager.startBackgroundRunning(context, desired, agent);
      this.activeMode = desired;
    } catch (err) {
      this.activeMode = undefined;
      Logger.warn('Background', `start task failed: ${(err as BusinessError).message}`);
    }
  }
}

export const backgroundTaskCoordinator: BackgroundTaskCoordinator = new BackgroundTaskCoordinator();
