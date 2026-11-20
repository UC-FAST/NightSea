import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { UIContext } from '@kit.ArkUI';
import { Logger } from './Logger';
import { showAppToast } from './Toast';

/** 将纯文本写入系统剪贴板，并给出统一的成功/失败提示。 */
export function copyPlainText(ui: UIContext | undefined, text: string,
  successMessage: string, failureMessage: string): void {
  if (text.length === 0) {
    return;
  }
  try {
    const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    pasteboard.getSystemPasteboard().setData(data).then(() => {
      showAppToast(ui, successMessage);
    }).catch((err: BusinessError) => {
      Logger.warn('Clipboard', `copy failed: ${err.message}`);
      showAppToast(ui, failureMessage);
    });
  } catch (err) {
    Logger.warn('Clipboard', `copy failed: ${(err as BusinessError).message}`);
    showAppToast(ui, failureMessage);
  }
}
