import { UIContext } from '@kit.ArkUI';
import { Theme } from './Theme';

/** 二次确认弹窗参数；取消按钮在左、确认按钮在右，默认危险操作样式。 */
export interface ConfirmDialogOptions {
  title: ResourceStr;
  message: ResourceStr;
  confirmLabel: ResourceStr;
  cancelLabel?: ResourceStr;
  danger?: boolean;
  autoCancel?: boolean;
  onConfirm: () => void;
  onCancel?: () => void;
  onWillDismiss?: (action: DismissDialogAction) => void;
}

export function showConfirmDialog(ui: UIContext, options: ConfirmDialogOptions): void {
  const cancelLabel: ResourceStr = options.cancelLabel !== undefined
    ? options.cancelLabel : $r('app.string.cancel');
  const danger: boolean = options.danger !== undefined ? options.danger : true;
  const autoCancel: boolean = options.autoCancel !== undefined ? options.autoCancel : true;
  const onCancel: (() => void) | undefined = options.onCancel;
  const onWillDismiss: ((action: DismissDialogAction) => void) | undefined = options.onWillDismiss;
  ui.showAlertDialog({
    title: options.title,
    message: options.message,
    autoCancel: autoCancel,
    onWillDismiss: (action: DismissDialogAction) => {
      if (onWillDismiss !== undefined) {
        onWillDismiss(action);
      } else {
        action.dismiss();
      }
    },
    primaryButton: {
      value: cancelLabel,
      action: () => {
        if (onCancel !== undefined) {
          onCancel();
        }
      }
    },
    secondaryButton: {
      value: options.confirmLabel,
      fontColor: danger ? Theme.DANGER : Theme.ACCENT,
      action: () => {
        options.onConfirm();
      }
    }
  });
}
