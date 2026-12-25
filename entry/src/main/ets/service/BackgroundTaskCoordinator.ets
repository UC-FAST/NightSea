import { common, WantAgent, wantAgent } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { isUserCanceledContinuousTask } from './BackgroundTaskCancelRules';

const BACKGROUND_REQUEST_CODE: number = 1001;
/** 系统取消后重建 DATA_TRANSFER 任务的冷却，避免异常场景高频重建。 */
const TRANSFER_RECOVER_COOLDOWN_MS: number = 60000;
/** 系统取消后延迟重建 DATA_TRANSFER 任务，等待系统完成取消流程。 */
const TRANSFER_RECOVER_DELAY_MS: number = 1000;

/**
 * 统一管理音频播放、导入和云文件传输的后台连续任务。
 * 音频优先使用 AUDIO_PLAYBACK；未播放音频时导入/同步/云传输使用 DATA_TRANSFER（系统默认通知）。
 * 系统取消任务时由控制器或协调器恢复；用户删除通知则本轮传输期间不再自动重建。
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
  private queue: Promise<boolean> = Promise.resolve(true);
  private transferUserCanceled: boolean = false;
  private lastTransferRecoverAt: number = 0;
  private recoverTimer: number = -1;
  private cancelListenerRegistered: boolean = false;
  private cancelListener: ((info: backgroundTaskManager.ContinuousTaskCancelInfo) => boolean) | undefined =
    undefined;

  init(context: common.UIAbilityContext): void {
    this.context = context;
    this.registerCancelListener();
  }

  /** 系统取消 DATA_TRANSFER 长时任务（用户删除通知/系统回收）时回调上层；返回 true 表示已接管处理。 */
  setContinuousTaskCancelListener(
    listener: ((info: backgroundTaskManager.ContinuousTaskCancelInfo) => boolean) | undefined): void {
    this.cancelListener = listener;
  }

  private registerCancelListener(): void {
    if (this.cancelListenerRegistered) {
      return;
    }
    try {
      backgroundTaskManager.on('continuousTaskCancel',
        (info: backgroundTaskManager.ContinuousTaskCancelInfo): void => {
          this.handleContinuousTaskCancel(info);
        });
      this.cancelListenerRegistered = true;
    } catch (err) {
      Logger.warn('Background', `register cancel listener failed: ${(err as BusinessError).message}`);
    }
  }

  private handleContinuousTaskCancel(info: backgroundTaskManager.ContinuousTaskCancelInfo): void {
    const wasTransfer: boolean = this.activeMode === backgroundTaskManager.BackgroundMode.DATA_TRANSFER;
    const detail: number = info.detailedReason === undefined ? -1 : info.detailedReason;
    Logger.warn('Background',
      `continuous task canceled: reason=${info.reason} detailed=${detail} id=${info.id}`);
    this.activeMode = undefined;
    if (!wasTransfer) {
      return;
    }
    const listener: ((info: backgroundTaskManager.ContinuousTaskCancelInfo) => boolean) | undefined =
      this.cancelListener;
    if (isUserCanceledContinuousTask(info.reason, detail)) {
      this.transferUserCanceled = true;
      if (listener !== undefined) {
        listener(info);
      }
      return;
    }
    const handled: boolean = listener === undefined ? false : listener(info);
    if (handled) {
      return;
    }
    this.scheduleTransferRecovery();
  }

  private hasTransferDemand(): boolean {
    return this.importActive || this.syncActive || this.cloudTransferActive || this.onDemandTransferCount > 0;
  }

  private scheduleTransferRecovery(): void {
    if (!this.hasTransferDemand() || this.transferUserCanceled) {
      return;
    }
    if (this.recoverTimer >= 0) {
      return;
    }
    const now: number = Date.now();
    if (now - this.lastTransferRecoverAt < TRANSFER_RECOVER_COOLDOWN_MS) {
      Logger.info('Background', 'data transfer recovery skipped by cooldown');
      return;
    }
    this.lastTransferRecoverAt = now;
    Logger.info('Background', 'scheduling data transfer task recovery');
    this.recoverTimer = setTimeout((): void => {
      this.recoverTimer = -1;
      if (!this.hasTransferDemand() || this.transferUserCanceled) {
        return;
      }
      void this.requestSync();
    }, TRANSFER_RECOVER_DELAY_MS);
  }

  private clearTransferRecovery(): void {
    if (this.recoverTimer >= 0) {
      clearTimeout(this.recoverTimer);
      this.recoverTimer = -1;
    }
  }

  async setAudioActive(active: boolean): Promise<void> {
    this.audioActive = active;
    await this.requestSync();
  }

  async setImportActive(active: boolean): Promise<void> {
    this.importActive = active;
    await this.requestSync();
  }

  async setSyncActive(active: boolean): Promise<void> {
    this.syncActive = active;
    await this.requestSync();
  }

  async setCloudTransferActive(active: boolean): Promise<void> {
    this.cloudTransferActive = active;
    await this.requestSync();
  }

  /** 单曲按需下载：持有期间保持 DATA_TRANSFER，可并发。 */
  retainOnDemandTransfer(): Promise<boolean> {
    this.onDemandTransferCount++;
    return this.requestSync();
  }

  async releaseOnDemandTransfer(): Promise<void> {
    if (this.onDemandTransferCount > 0) {
      this.onDemandTransferCount--;
    }
    await this.requestSync();
  }

  /** 退出/释放时清空所有按需下载计数。 */
  async resetOnDemandTransfers(): Promise<void> {
    this.onDemandTransferCount = 0;
    await this.requestSync();
  }

  private requestSync(): Promise<boolean> {
    this.queue = this.queue.then((): Promise<boolean> => this.apply()).catch((err: BusinessError): boolean => {
      Logger.warn('Background', `task sync failed: ${err.message}`);
      return false;
    });
    return this.queue;
  }

  private async apply(): Promise<boolean> {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined) {
      return false;
    }
    const transferNeeded: boolean = this.hasTransferDemand();
    if (!transferNeeded) {
      this.transferUserCanceled = false;
      this.clearTransferRecovery();
    }
    const desired: backgroundTaskManager.BackgroundMode | undefined = this.audioActive
      ? backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK
      : (transferNeeded ? backgroundTaskManager.BackgroundMode.DATA_TRANSFER : undefined);
    if (desired === this.activeMode) {
      if (desired === backgroundTaskManager.BackgroundMode.DATA_TRANSFER && this.transferUserCanceled) {
        return false;
      }
      return true;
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
      return true;
    }
    if (desired === backgroundTaskManager.BackgroundMode.DATA_TRANSFER && this.transferUserCanceled) {
      return false;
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
      const agent: WantAgent = await wantAgent.getWantAgent(info);
      await backgroundTaskManager.startBackgroundRunning(context, desired, agent);
      this.activeMode = desired;
      Logger.info('Background', `continuous task started: mode=${desired}`);
      return true;
    } catch (err) {
      this.activeMode = undefined;
      const error: BusinessError = err as BusinessError;
      Logger.warn('Background', `start task failed: ${error.code} ${error.message}`);
      return false;
    }
  }
}

export const backgroundTaskCoordinator: BackgroundTaskCoordinator = new BackgroundTaskCoordinator();
