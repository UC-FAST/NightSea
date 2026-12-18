export const MAX_CLEANUP_DELETE_ATTEMPTS: number = 6;
export const CLEANUP_CONFIRM_DELAY_MS: number = 800;

export enum WebDavCleanupOutcome {
  DONE = 0,
  RETRY = 1,
  STOP = 2
}

/**
 * 已开始发送的 PUT 在取消（即便刚收到 2xx，临时文件不会被 MOVE）或未完成即失败时，
 * 需要 best-effort 清理远端文件；正常成功不清理。
 */
export function shouldCleanupPut(requestStarted: boolean, completed: boolean, cancelled: boolean,
  cleanupScheduled: boolean): boolean {
  return requestStarted && !cleanupScheduled && (cancelled || !completed);
}

/** 清理 DELETE 重试前等待：300ms → 1000ms → 2500ms → 之后每次 5000ms。 */
export function cleanupDeleteDelayMs(attempt: number): number {
  if (attempt <= 0) {
    return 300;
  }
  if (attempt === 1) {
    return 1000;
  }
  if (attempt === 2) {
    return 2500;
  }
  return 5000;
}

/**
 * DELETE 状态分类：2xx/404 视为已删除或不存在；409/423/429/5xx 与 403（部分 NAS 文件仍被占用时返回 403）
 * 可重试；其余状态停止。
 */
export function cleanupDeleteOutcome(status: number): WebDavCleanupOutcome {
  if ((status >= 200 && status < 300) || status === 404) {
    return WebDavCleanupOutcome.DONE;
  }
  if (status === 403 || status === 409 || status === 423 || status === 429 || status >= 500) {
    return WebDavCleanupOutcome.RETRY;
  }
  return WebDavCleanupOutcome.STOP;
}
