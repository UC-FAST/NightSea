import { NasErrorKind } from '../../model/NasConnection';

export const MAX_NAS_UPLOAD_RETRIES: number = 2;

/** 仅瞬时网络/超时错误适合自动重试；认证、TLS、协议、取消等错误不重试。 */
export function isRetryableNasUploadErrorKind(kind: NasErrorKind): boolean {
  return kind === NasErrorKind.NETWORK || kind === NasErrorKind.TIMEOUT;
}

export function shouldRetryNasUpload(kind: NasErrorKind, failedAttempt: number,
  maxRetries: number): boolean {
  return failedAttempt < maxRetries && isRetryableNasUploadErrorKind(kind);
}

/** 第 1 次失败等 500ms，第 2 次失败等 1500ms；failedAttempt 从 0 开始。 */
export function nasUploadRetryDelayMs(failedAttempt: number): number {
  return failedAttempt <= 0 ? 500 : 1500;
}
