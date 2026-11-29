import { notificationManager } from '@kit.NotificationKit';

export function buildBasicTextRequest(id: number, slot: notificationManager.SlotType,
  title: string, text: string): notificationManager.NotificationRequest {
  const request: notificationManager.NotificationRequest = {
    id: id,
    notificationSlotType: slot,
    isAlertOnce: true,
    content: {
      notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
      normal: {
        title: title,
        text: text
      }
    }
  };
  return request;
}
