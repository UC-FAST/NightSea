import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from './Logger';

/**
 * 静默失败分级（新增代码必须遵守）：
 * A 允许静默：ResultSet.close、UI 清理、showAppToast 内部、关流失败
 *            -> catch 块所在行或上一行写 // silent-ok: <理由>
 * B 后台任务：云同步、上传、封面、文件夹扫描等自动流程
 *            -> noteFailure / settleBackground，只记录不打扰用户
 * C 用户主动触发：导入、手动同步、下载、保存
 *            -> 必须 Logger 记录；可见失败保留既有 host.showToast
 */

/** 后台失败统一格式：code/message 都保留，日志里可直接定位。 */
export function noteFailure(scope: string, action: string, error: BusinessError): void {
  Logger.warn(scope, `${action} failed: code=${error.code} message=${error.message}`);
}

/** 等待后台任务结束；失败只记录，不向调用方抛出。 */
export async function settleBackground(scope: string, action: string, task: Promise<void>): Promise<void> {
  try {
    await task;
  } catch (error) {
    const err: BusinessError = error as BusinessError;
    noteFailure(scope, action, err);
  }
}
