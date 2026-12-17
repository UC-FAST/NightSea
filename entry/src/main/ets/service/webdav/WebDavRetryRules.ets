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
