import { UIContext } from '@kit.ArkUI';
import { Theme } from './Theme';

/** 二次确认弹窗参数；取消按钮在左、确认按钮在右，确认按钮使用危险操作样式。 */
export interface ConfirmDialogOptions {
  title: ResourceStr;
  message: ResourceStr;
  confirmLabel: ResourceStr;
  cancelLabel: ResourceStr;
  onConfirm: () => void;
  onCancel?: () => void;
  onWillDismiss?: (action: DismissDialogAction) => void;
}

export function showConfirmDialog(ui: UIContext, options: ConfirmDialogOptions): void {
  const onCancel: (() => void) | undefined = options.onCancel;
  const onWillDismiss: ((action: DismissDialogAction) => void) | undefined = options.onWillDismiss;
  ui.showAlertDialog({
    title: options.title,
    message: options.message,
    autoCancel: true,
    onWillDismiss: (action: DismissDialogAction) => {
      if (onWillDismiss !== undefined) {
        onWillDismiss(action);
      } else {
        action.dismiss();
      }
    },
    primaryButton: {
      value: options.cancelLabel,
      action: () => {
        if (onCancel !== undefined) {
          onCancel();
        }
      }
    },
    secondaryButton: {
      value: options.confirmLabel,
      fontColor: Theme.DANGER,
      action: () => {
        options.onConfirm();
      }
    }
  });
}
