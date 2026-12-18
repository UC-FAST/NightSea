import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { UIContext } from '@kit.ArkUI';
import { Logger } from './Logger';
import { showAppToast } from './Toast';

/** 将纯文本写入系统剪贴板，并给出统一的成功/失败提示；onResult 可选，用于同步界面成功态。 */
export function copyPlainText(ui: UIContext | undefined, text: string,
  successMessage: string, failureMessage: string,
  onResult?: (copied: boolean) => void): void {
  if (text.length === 0) {
    return;
  }
  try {
    const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    pasteboard.getSystemPasteboard().setData(data).then(() => {
      showAppToast(ui, successMessage);
      if (onResult !== undefined) {
        onResult(true);
      }
    }).catch((err: BusinessError) => {
      Logger.warn('Clipboard', `copy failed: ${err.message}`);
      showAppToast(ui, failureMessage);
      if (onResult !== undefined) {
        onResult(false);
      }
    });
  } catch (err) {
    Logger.warn('Clipboard', `copy failed: ${(err as BusinessError).message}`);
    showAppToast(ui, failureMessage);
    if (onResult !== undefined) {
      onResult(false);
    }
  }
}
