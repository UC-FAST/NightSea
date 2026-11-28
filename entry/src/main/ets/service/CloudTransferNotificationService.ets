import { common } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { I18n } from '../common/I18n';
import { Logger } from '../common/Logger';

const CLOUD_TRANSFER_NOTIFICATION_ID: number = 2001;
const NOTIFICATION_UPDATE_INTERVAL_MS: number = 200;
const FINISH_NOTIFICATION_LINGER_MS: number = 2500;
const TRANSFER_NOTIFICATION_SLOT: notificationManager.SlotType =
  notificationManager.SlotType.CONTENT_INFORMATION;

export enum CloudTransferKind {
  UPLOAD = 0,
  DOWNLOAD = 1
}

class CloudTransferNotificationService {
  private context: common.UIAbilityContext | undefined = undefined;
  private enabled: boolean = false;
  private active: boolean = false;
  private session: number = 0;
  private lastUpdateAt: number = 0;

  init(context: common.UIAbilityContext): void {
    this.context = context;
  }

  async start(kind: CloudTransferKind, total: number): Promise<void> {
    const session: number = ++this.session;
    this.active = false;
    await this.prepare();
    if (session !== this.session || !this.enabled) {
      return;
    }
    this.active = true;
    this.lastUpdateAt = Date.now();
    await this.publish(I18n.t('cloud_transfer_notification_title'),
      kind === CloudTransferKind.UPLOAD
        ? I18n.t('cloud_transfer_uploading', Math.max(1, total))
        : I18n.t('cloud_transfer_downloading', Math.max(1, total)));
  }

  async update(completed: number, total: number): Promise<void> {
    if (!this.enabled || !this.active) {
      return;
    }
    const now: number = Date.now();
    if (completed < total && now - this.lastUpdateAt < NOTIFICATION_UPDATE_INTERVAL_MS) {
      return;
    }
    this.lastUpdateAt = now;
    await this.publish(I18n.t('cloud_transfer_notification_title'),
      I18n.t('cloud_transfer_progress', completed, Math.max(1, total)));
  }

  async finish(success: boolean, storageFull: boolean = false,
    localStorageFull: boolean = false): Promise<void> {
    const session: number = ++this.session;
    this.active = false;
    if (!this.enabled) {
      return;
    }
    const text: string = localStorageFull
      ? I18n.t('cloud_transfer_local_no_space')
      : (storageFull
        ? I18n.t('cloud_transfer_no_space')
        : (success ? I18n.t('cloud_transfer_done') : I18n.t('cloud_transfer_failed')));
    await this.publish(I18n.t('cloud_transfer_notification_title'), text);
    setTimeout(() => {
      if (session !== this.session) {
        return;
      }
      notificationManager.cancel(CLOUD_TRANSFER_NOTIFICATION_ID).catch((err: BusinessError) => {
        Logger.warn('Notification', `cancel cloud transfer notification failed: ${err.message}`);
      });
    }, FINISH_NOTIFICATION_LINGER_MS);
  }

  async cancel(): Promise<void> {
    this.session++;
    this.active = false;
    try {
      await notificationManager.cancel(CLOUD_TRANSFER_NOTIFICATION_ID);
    } catch (err) {
      Logger.warn('Notification', `cancel cloud transfer notification failed: ${(err as BusinessError).message}`);
    }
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

  private async publish(title: string, text: string): Promise<void> {
    if (!this.enabled) {
      return;
    }
    const request: notificationManager.NotificationRequest = {
      id: CLOUD_TRANSFER_NOTIFICATION_ID,
      notificationSlotType: TRANSFER_NOTIFICATION_SLOT,
      isAlertOnce: true,
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: {
          title: title,
          text: text
        }
      }
    };
    try {
      await notificationManager.publish(request);
      Logger.info('Notification', `cloud transfer notification published: ${CLOUD_TRANSFER_NOTIFICATION_ID}`);
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      Logger.warn('Notification',
        `publish cloud transfer notification failed: code=${error.code}, message=${error.message}`);
    }
  }
}

export const cloudTransferNotificationService: CloudTransferNotificationService =
  new CloudTransferNotificationService();
