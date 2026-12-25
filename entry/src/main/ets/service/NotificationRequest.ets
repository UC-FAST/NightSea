import { notificationManager } from '@kit.NotificationKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';

const DOWNLOAD_TEMPLATE_NAME: string = 'downloadTemplate';
let templateSupported: boolean | undefined = undefined;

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

export function clampNotificationProgress(value: number): number {
  if (!Number.isFinite(value) || value <= 0) {
    return 0;
  }
  if (value >= 100) {
    return 100;
  }
  return Math.round(value);
}

export async function supportsDownloadTemplate(): Promise<boolean> {
  if (templateSupported !== undefined) {
    return templateSupported;
  }
  try {
    templateSupported = await notificationManager.isSupportTemplate(DOWNLOAD_TEMPLATE_NAME);
  } catch (err) {
    templateSupported = false;
    const error: BusinessError = err as BusinessError;
    Logger.warn('Notification', `check download template failed: ${error.message}`);
  }
  return templateSupported;
}

export function buildProgressTemplateRequest(id: number, slot: notificationManager.SlotType,
  title: string, text: string, progressValue: number): notificationManager.NotificationRequest {
  const data: Record<string, Object> = {
    'title': title,
    'fileName': text,
    'progressValue': clampNotificationProgress(progressValue)
  };
  const template: notificationManager.NotificationTemplate = {
    name: DOWNLOAD_TEMPLATE_NAME,
    data: data
  };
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
    },
    template: template
  };
  return request;
}

/** 有进度值时优先发布 downloadTemplate 进度通知；模板不支持或失败时回退纯文本通知。 */
export async function publishProgressOrText(id: number, slot: notificationManager.SlotType,
  title: string, text: string, progressValue?: number): Promise<boolean> {
  const useTemplate: boolean = progressValue !== undefined && await supportsDownloadTemplate();
  if (useTemplate) {
    try {
      await notificationManager.publish(
        buildProgressTemplateRequest(id, slot, title, text, progressValue === undefined ? 0 : progressValue));
      return true;
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      Logger.warn('Notification',
        `progress template publish failed, falling back: code=${error.code} message=${error.message}`);
    }
  }
  await notificationManager.publish(buildBasicTextRequest(id, slot, title, text));
  return false;
}
