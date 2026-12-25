import { common } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { I18n } from '../common/I18n';
import { Logger } from '../common/Logger';
import { NOTIFICATION_PROGRESS_INTERVAL_MS } from '../common/CloudSyncTiming';
import { notificationProgressPercent } from '../common/NotificationProgressRules';
import { publishProgressOrText } from './NotificationRequest';

const IMPORT_SYNC_NOTIFICATION_ID: number = 1001;
/** 导入/同步进度通知使用低优先级静默渠道：无横幅、无提示音、无状态栏图标。 */
const TASK_NOTIFICATION_SLOT: notificationManager.SlotType =
  notificationManager.SlotType.CONTENT_INFORMATION;

/** 导入/文件夹同步进度通知：同一 ID 更新，不堆叠。 */
class ImportSyncNotificationService {
  private context: common.UIAbilityContext | undefined = undefined;
  private enabled: boolean = false;
  private lastUpdateAt: number = 0;
  private session: number = 0;
  private slotResetDone: boolean = false;

  init(context: common.UIAbilityContext): void {
    this.context = context;
  }

  /** 检查通知权限，不主动弹系统权限框。 */
  async checkNotificationPermission(): Promise<boolean> {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined) {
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

  /** 直接打开本应用的系统通知设置页。 */
  async openSettings(): Promise<boolean> {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined) {
      return false;
    }
    try {
      await notificationManager.openNotificationSettings(context);
      this.enabled = await notificationManager.isNotificationEnabled();
      return true;
    } catch (err) {
      Logger.warn('Notification', `open notification settings failed: ${(err as BusinessError).message}`);
      return false;
    }
  }

  /** 同步读取系统通知开关；异常按未开启处理，保留设置入口。 */
  isNotificationEnabledSync(): boolean {
    try {
      return notificationManager.isNotificationEnabledSync();
    } catch (err) {
      Logger.warn('Notification', `notification enabled sync check failed: ${(err as BusinessError).message}`);
      return false;
    }
  }

  /** 打开本应用的系统通知管理页：窗口关闭后返回是否成功，不支持带结果接口时回退旧打开方式。 */
  async openSettingsAndWait(): Promise<boolean> {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined) {
      return false;
    }
    try {
      const setting: notificationManager.NotificationSetting =
        await notificationManager.openNotificationSettingsWithResult(context);
      const result: boolean | undefined = setting.notificationEnabled;
      this.enabled = result !== undefined ? result : this.isNotificationEnabledSync();
      return true;
    } catch (err) {
      Logger.warn('Notification',
        `open notification settings with result failed: ${(err as BusinessError).message}`);
      return this.openSettings();
    }
  }

  /** 系统权限请求，作为设置页不可用时的兜底。 */
  async requestEnable(): Promise<boolean> {
    const context: common.UIAbilityContext | undefined = this.context;
    if (context === undefined) {
      return false;
    }
    try {
      const request: Promise<void> = notificationManager.requestEnableNotification(context);
      await request;
      this.enabled = await notificationManager.isNotificationEnabled();
    } catch (err) {
      this.enabled = false;
      Logger.warn('Notification', `request notification permission failed: ${(err as BusinessError).message}`);
    }
    return this.enabled;
  }

  async start(total: number): Promise<void> {
    const session: number = ++this.session;
    await this.checkNotificationPermission();
    if (session !== this.session || !this.enabled) {
      return;
    }
    this.lastUpdateAt = Date.now();
    await this.publish(I18n.t('import_notification_title'),
      I18n.t('import_notification_progress', 0, total), 0);
  }

  async update(processed: number, total: number): Promise<void> {
    if (!this.enabled) {
      return;
    }
    const now: number = Date.now();
    if (processed < total && now - this.lastUpdateAt < NOTIFICATION_PROGRESS_INTERVAL_MS) {
      return;
    }
    this.lastUpdateAt = now;
    await this.publish(I18n.t('import_notification_title'),
      I18n.t('import_notification_progress', processed, total),
      notificationProgressPercent(processed, total));
  }

  async finish(added: number, noNewReason: string = ''): Promise<void> {
    this.session++;
    if (!this.enabled) {
      return;
    }
    let text: string = I18n.t('import_notification_done', added);
    if (added === 0 && noNewReason.length > 0) {
      text += I18n.t('sync_reason_suffix', noNewReason);
    }
    await this.publish(I18n.t('import_notification_title'), text);
  }

  async fail(): Promise<void> {
    this.session++;
    if (!this.enabled) {
      return;
    }
    await this.publish(I18n.t('import_notification_title'),
      I18n.t('import_notification_failed'));
  }

  async startFolderSync(totalFolders: number): Promise<void> {
    const session: number = ++this.session;
    await this.checkNotificationPermission();
    if (session !== this.session || !this.enabled) {
      return;
    }
    this.lastUpdateAt = Date.now();
    await this.publish(I18n.t('sync_notification_title'),
      I18n.t('sync_notification_progress', 1, Math.max(1, totalFolders)));
  }

  async updateFolderSync(index: number, totalFolders: number,
    processed: number, scanned: number): Promise<void> {
    if (!this.enabled) {
      return;
    }
    const now: number = Date.now();
    if (processed < scanned && now - this.lastUpdateAt < NOTIFICATION_PROGRESS_INTERVAL_MS) {
      return;
    }
    this.lastUpdateAt = now;
    if (scanned > 0) {
      await this.publish(I18n.t('sync_notification_title'),
        `${I18n.t('sync_notification_progress', index, Math.max(1, totalFolders))} · ` +
        `${I18n.t('sync_song_progress', processed, scanned)}`);
    } else {
      await this.publish(I18n.t('sync_notification_title'),
        I18n.t('sync_notification_progress', index, Math.max(1, totalFolders)));
    }
  }

  async finishFolderSync(added: number, blocked: number = 0,
    noNewReason: string = ''): Promise<void> {
    this.session++;
    if (!this.enabled) {
      return;
    }
    let text: string = I18n.t('sync_notification_done', added);
    if (added === 0) {
      if (noNewReason.length > 0) {
        text += I18n.t('sync_reason_suffix', noNewReason);
      }
    } else if (blocked > 0) {
      text += `${I18n.t('clause_separator')}${I18n.t('sync_blocked', blocked)}`;
    }
    await this.publish(I18n.t('sync_notification_title'), text);
  }

  async failFolderSync(): Promise<void> {
    this.session++;
    if (!this.enabled) {
      return;
    }
    await this.publish(I18n.t('sync_notification_title'),
      I18n.t('sync_notification_failed'));
  }

  async cancel(): Promise<void> {
    this.session++;
    try {
      await notificationManager.cancel(IMPORT_SYNC_NOTIFICATION_ID);
    } catch (err) {
      Logger.warn('Notification', `cancel import/sync notification failed: ${(err as BusinessError).message}`);
    }
  }

  /** 升级后旧通知可能仍挂在“服务提醒”渠道，首次发布前清理一次。 */
  private async resetStaleNotification(): Promise<void> {
    if (this.slotResetDone) {
      return;
    }
    this.slotResetDone = true;
    try {
      await notificationManager.cancel(IMPORT_SYNC_NOTIFICATION_ID);
    } catch (err) {
      Logger.warn('Notification', `reset stale task notification failed: ${(err as BusinessError).message}`);
    }
  }

  private async publish(title: string, text: string, progressValue?: number): Promise<void> {
    if (!this.enabled) {
      return;
    }
    await this.resetStaleNotification();
    try {
      await publishProgressOrText(IMPORT_SYNC_NOTIFICATION_ID, TASK_NOTIFICATION_SLOT,
        title, text, progressValue);
      const active: number = await notificationManager.getActiveNotificationCount();
      Logger.info('Notification', `import/sync notification published: ${IMPORT_SYNC_NOTIFICATION_ID}, active=${active}`);
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      Logger.warn('Notification', `publish import/sync notification failed: code=${error.code}, message=${error.message}`);
    }
  }
}

export const importSyncNotificationService: ImportSyncNotificationService = new ImportSyncNotificationService();
