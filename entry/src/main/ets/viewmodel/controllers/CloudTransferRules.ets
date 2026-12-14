/** 下载前要求的本地剩余空间余量（字节）。 */
export const STORAGE_SAFETY_BYTES: number = 32 * 1024 * 1024;
/** 下载重试过程中每隔多少次重新检查本地剩余空间。 */
export const STORAGE_RECHECK_EVERY_ATTEMPTS: number = 5;

/** 下载一首歌所需的本地空间：文件大小（负数按 0）加安全余量。 */
export function requiredDownloadBytes(songSize: number): number {
  return Math.max(0, songSize) + STORAGE_SAFETY_BYTES;
}

/** 本地空间是否不足；freeBytes 为负表示查询失败，此时不拦截。 */
export function isLocalStorageShort(freeBytes: number, requiredBytes: number): boolean {
  return freeBytes >= 0 && freeBytes < requiredBytes;
}

/** 第 attempt 次（从 0 起）重试失败后是否需要重新检查本地空间。 */
export function shouldRecheckStorage(attempt: number): boolean {
  return (attempt + 1) % STORAGE_RECHECK_EVERY_ATTEMPTS === 0;
}
