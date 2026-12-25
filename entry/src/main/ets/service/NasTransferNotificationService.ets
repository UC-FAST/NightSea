import { common } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { I18n } from '../common/I18n';
import { Logger } from '../common/Logger';
import { NOTIFICATION_PROGRESS_INTERVAL_MS } from '../common/CloudSyncTiming';
import { notificationProgressPercent } from '../common/NotificationProgressRules';
import { publishProgressOrText } from './NotificationRequest';
import { NasTransferKind, NasTransferResult } from './NasTransferRules';

const NAS_UPLOAD_NOTIFICATION_ID: number = 3001;
const NAS_DOWNLOAD_NOTIFICATION_ID: number = 3002;
const FINISH_NOTIFICATION_LINGER_MS: number = 2500;
const TRANSFER_NOTIFICATION_SLOT: notificationManager.SlotType =
  notificationManager.SlotType.CONTENT_INFORMATION;

class NasTransferChannel {
  readonly notificationId: number;
  session: number = 0;
  active: boolean = false;
  lastUpdateAt: number = 0;

  constructor(notificationId: number) {
    this.notificationId = notificationId;
  }
}

/** NAS 上传/下载静默进度通知：同一方向复用同一通知 ID，不堆叠。 */
class NasTransferNotificationService {
  private context: common.UIAbilityContext | undefined = undefined;
  private enabled: boolean = false;
  private readonly uploadChannel: NasTransferChannel = new NasTransferChannel(NAS_UPLOAD_NOTIFICATION_ID);
  private readonly downloadChannel: NasTransferChannel = new NasTransferChannel(NAS_DOWNLOAD_NOTIFICATION_ID);

  init(context: common.UIAbilityContext): void {
    this.context = context;
  }

  /** 返回本次传输的会话令牌；迟到更新/结束按令牌忽略。 */
  start(kind: NasTransferKind, total: number): number {
    const channel: NasTransferChannel = this.channelOf(kind);
    const session: number = ++channel.session;
    channel.active = false;
    this.beginStart(kind, total, session, channel).catch((err: BusinessError) => {
      Logger.warn('Notification', `nas transfer notification start failed: ${err.message}`);
    });
    return session;
  }

  update(kind: NasTransferKind, session: number, completed: number, total: number): void {
    const channel: NasTransferChannel = this.channelOf(kind);
    if (!this.enabled || !channel.active || session !== channel.session) {
      return;
    }
    const normalizedTotal: number = Math.max(1, total);
    const normalizedCompleted: number = Math.max(0, Math.min(normalizedTotal, completed));
    const now: number = Date.now();
    if (normalizedCompleted < normalizedTotal &&
      now - channel.lastUpdateAt < NOTIFICATION_PROGRESS_INTERVAL_MS) {
      return;
    }
    channel.lastUpdateAt = now;
    this.publishText(channel, I18n.t('nas_transfer_title'),
      I18n.t('nas_transfer_progress', normalizedCompleted, normalizedTotal),
      notificationProgressPercent(normalizedCompleted, normalizedTotal));
  }

  finish(kind: NasTransferKind, session: number, result: NasTransferResult): void {
    const channel: NasTransferChannel = this.channelOf(kind);
    if (session !== channel.session) {
      return;
    }
    const finishSession: number = ++channel.session;
    channel.active = false;
    if (!this.enabled) {
      return;
    }
    this.publishText(channel, I18n.t('nas_transfer_title'), this.resultText(result));
    setTimeout(() => {
      if (finishSession !== channel.session) {
        return;
      }
      notificationManager.cancel(channel.notificationId).catch((err: BusinessError) => {
        Logger.warn('Notification',
          `cancel nas transfer notification failed: ${channel.notificationId} ${err.message}`);
      });
    }, FINISH_NOTIFICATION_LINGER_MS);
  }

  /** session >= 0 时仅当令牌匹配才清理；不传表示无条件清理该方向。 */
  cancel(kind: NasTransferKind, session: number = -1): void {
    const channel: NasTransferChannel = this.channelOf(kind);
    if (session >= 0 && session !== channel.session) {
      return;
    }
    channel.session++;
    channel.active = false;
    this.cancelChannel(channel);
  }

  cancelAll(): void {
    this.cancel(NasTransferKind.UPLOAD);
    this.cancel(NasTransferKind.DOWNLOAD);
  }

  private channelOf(kind: NasTransferKind): NasTransferChannel {
    return kind === NasTransferKind.UPLOAD ? this.uploadChannel : this.downloadChannel;
  }

  private async beginStart(kind: NasTransferKind, total: number, session: number,
    channel: NasTransferChannel): Promise<void> {
    const enabled: boolean = await this.prepare();
    if (session !== channel.session || !enabled) {
      return;
    }
    channel.active = true;
    channel.lastUpdateAt = Date.now();
    const count: number = Math.max(1, total);
    const text: string = kind === NasTransferKind.UPLOAD
      ? I18n.t('nas_transfer_uploading', count)
      : I18n.t('nas_transfer_downloading', count);
    await this.publish(channel, I18n.t('nas_transfer_title'), text, 0);
  }

  private resultText(result: NasTransferResult): string {
    if (result === NasTransferResult.PARTIAL) {
      return I18n.t('nas_transfer_partial');
    }
    if (result === NasTransferResult.FAILED) {
      return I18n.t('nas_transfer_failed');
    }
    if (result === NasTransferResult.CANCELLED) {
      return I18n.t('nas_transfer_cancelled');
    }
    return I18n.t('nas_transfer_done');
  }

  private async prepare(): Promise<boolean> {
    if (this.context === undefined) {
      this.enabled = false;
      return false;
    }
    try {
      this.enabled = await notificationManager.isNotificationEnabled();
    } catch (err) {
      this.enabled = false;
      Logger.warn('Notification', `notification permission check failed: ${(err as BusinessError).message}`);
    }
    return this.enabled;
  }

  private cancelChannel(channel: NasTransferChannel): void {
    notificationManager.cancel(channel.notificationId).catch((err: BusinessError) => {
      Logger.warn('Notification',
        `cancel nas transfer notification failed: ${channel.notificationId} ${err.message}`);
    });
  }

  private publishText(channel: NasTransferChannel, title: string, text: string,
    progressValue?: number): void {
    this.publish(channel, title, text, progressValue).catch((err: BusinessError) => {
      Logger.warn('Notification', `nas transfer notification publish failed: ${err.message}`);
    });
  }

  private async publish(channel: NasTransferChannel, title: string, text: string,
    progressValue?: number): Promise<void> {
    if (!this.enabled) {
      return;
    }
    try {
      await publishProgressOrText(channel.notificationId, TRANSFER_NOTIFICATION_SLOT,
        title, text, progressValue);
      Logger.info('Notification', `nas transfer notification published: ${channel.notificationId}`);
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      Logger.warn('Notification',
        `publish nas transfer notification failed: code=${error.code}, message=${error.message}`);
    }
  }
}

export const nasTransferNotificationService: NasTransferNotificationService =
  new NasTransferNotificationService();
