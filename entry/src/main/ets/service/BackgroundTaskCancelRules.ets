/** 长时任务用户取消原因：ContinuousTaskCancelReason.USER_CANCEL。 */
const CANCEL_REASON_USER: number = 1;
/** 用户移除通知：USER_CANCEL_REMOVE_NOTIFICATION（reason 与 detailedReason 同值 3）。 */
const CANCEL_REASON_USER_REMOVE_NOTIFICATION: number = 3;

/**
 * 是否为用户主动删除通知/取消任务（不应自动恢复保活）。
 * 设备实测系统超时取消可能同时上报 reason=1 与 detailedReason=12（进度未更新），
 * 因此存在详细原因时以 detailedReason 为准，只有明确为用户移除通知（3）才算用户取消。
 */
export function isUserCanceledContinuousTask(reason: number, detailedReason: number): boolean {
  if (detailedReason === CANCEL_REASON_USER_REMOVE_NOTIFICATION) {
    return true;
  }
  if (detailedReason >= 0) {
    return false;
  }
  return reason === CANCEL_REASON_USER || reason === CANCEL_REASON_USER_REMOVE_NOTIFICATION;
}

/** 系统原因取消（含 DATA_TRANSFER 超时未更新进度）时允许自动恢复保活。 */
export function shouldReacquireContinuousTask(reason: number, detailedReason: number): boolean {
  return !isUserCanceledContinuousTask(reason, detailedReason);
}
