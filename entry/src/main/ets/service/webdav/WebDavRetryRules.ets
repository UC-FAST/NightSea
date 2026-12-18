import { WebDavErrorKind } from '../../model/WebDavConnection';

export const MAX_WEBDAV_UPLOAD_RETRIES: number = 2;

/** 仅瞬时网络/超时错误适合自动重试；认证、TLS、协议、取消等错误不重试。 */
export function isRetryableWebDavUploadKind(kind: WebDavErrorKind): boolean {
  return kind === WebDavErrorKind.NETWORK || kind === WebDavErrorKind.TIMEOUT;
}

export function shouldRetryWebDavUpload(kind: WebDavErrorKind, failedAttempt: number,
  maxRetries: number): boolean {
  return failedAttempt < maxRetries && isRetryableWebDavUploadKind(kind);
}

/** 第 1 次失败等 500ms，第 2 次失败等 1500ms；failedAttempt 从 0 开始。 */
export function webDavUploadRetryDelayMs(failedAttempt: number): number {
  return failedAttempt <= 0 ? 500 : 1500;
}

export const MAX_WEBDAV_MOVE_RETRIES: number = 2;

/** MOVE 紧跟 PUT 后执行，文件可能被服务端短暂占用（部分 NAS 返回 403/423）：这些状态可短重试。 */
export function isRetryableWebDavMoveStatus(status: number): boolean {
  return status === 403 || status === 409 || status === 423 || status === 429 || status >= 500;
}

/** 第 1 次失败等 300ms，第 2 次失败等 1000ms；failedAttempt 从 0 开始。 */
export function webDavMoveRetryDelayMs(failedAttempt: number): number {
  return failedAttempt <= 0 ? 300 : 1000;
}
