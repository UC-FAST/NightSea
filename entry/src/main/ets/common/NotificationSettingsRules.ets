/** 设置页「通知管理」入口可见性：系统通知已开启时隐藏，未开启或状态未知时保留。 */
export function shouldShowNotificationManagement(notificationEnabled: boolean): boolean {
  return !notificationEnabled;
}
