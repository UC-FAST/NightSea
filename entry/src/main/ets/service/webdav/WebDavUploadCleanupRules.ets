/** 仅当 PUT 已开始发送、未成功完成且尚未调度清理时，取消后才 best-effort DELETE 远端残留文件。 */
export function shouldCleanupCancelledPut(requestStarted: boolean, completed: boolean,
  cleanupScheduled: boolean): boolean {
  return requestStarted && !completed && !cleanupScheduled;
}
