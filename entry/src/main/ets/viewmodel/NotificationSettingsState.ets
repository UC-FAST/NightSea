import { shouldShowNotificationManagement } from '../common/NotificationSettingsRules';
import { importSyncNotificationService } from '../service/ImportSyncNotificationService';

/** 应用级通知开关状态：设置页据此在系统通知已开启时隐藏「通知管理」入口。 */
@ObservedV2
export class NotificationSettingsState {
  private static instance: NotificationSettingsState | undefined = undefined;

  static getInstance(): NotificationSettingsState {
    if (NotificationSettingsState.instance === undefined) {
      NotificationSettingsState.instance = new NotificationSettingsState();
    }
    return NotificationSettingsState.instance;
  }

  @Trace enabled: boolean = false;

  /** 同步刷新系统通知开关；读取失败按未开启处理，保留设置入口。 */
  refresh(): void {
    this.enabled = importSyncNotificationService.isNotificationEnabledSync();
  }

  showManagement(): boolean {
    return shouldShowNotificationManagement(this.enabled);
  }
}

export const notificationSettingsState: NotificationSettingsState = NotificationSettingsState.getInstance();
