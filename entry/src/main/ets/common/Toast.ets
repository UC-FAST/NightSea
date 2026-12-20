import { UIContext } from '@kit.ArkUI';
import { TOAST_DEFAULT_MS } from './UiTiming';

/** 统一 Toast 提示；无 UIContext 时静默忽略。 */
export function showAppToast(ui: UIContext | undefined, message: string, duration: number = TOAST_DEFAULT_MS): void {
  if (ui === undefined) {
    return;
  }
  try {
    ui.getPromptAction().showToast({ message, duration });
  } catch (err) { // silent-ok: Toast 本身失败时无法再提示用户
  }
}
