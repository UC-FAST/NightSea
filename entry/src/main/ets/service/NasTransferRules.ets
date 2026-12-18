/** NAS 上传/下载方向：通知分通道独立管理，互不覆盖。 */
export enum NasTransferKind {
  UPLOAD = 0,
  DOWNLOAD = 1
}

/** NAS 传输结束结果，用于通知收尾文案。 */
export enum NasTransferResult {
  DONE = 0,
  PARTIAL = 1,
  FAILED = 2,
  CANCELLED = 3
}

/** 上传已完成数：包含续传前批次与当前批次，限制在 [0, total]。 */
export function nasUploadCompletedCount(carriedSucceeded: number, carriedFailed: number,
  batchCompleted: number, total: number): number {
  const sum: number = carriedSucceeded + carriedFailed + batchCompleted;
  return Math.max(0, Math.min(Math.max(0, total), sum));
}

export function resolveNasUploadResult(succeeded: number, failed: number,
  cancelled: boolean): NasTransferResult {
  if (cancelled) {
    return NasTransferResult.CANCELLED;
  }
  if (failed > 0) {
    return succeeded > 0 ? NasTransferResult.PARTIAL : NasTransferResult.FAILED;
  }
  return NasTransferResult.DONE;
}

export function resolveNasDownloadResult(downloaded: number, failed: number,
  cancelled: boolean): NasTransferResult {
  if (cancelled) {
    return NasTransferResult.CANCELLED;
  }
  if (failed > 0) {
    return downloaded > 0 ? NasTransferResult.PARTIAL : NasTransferResult.FAILED;
  }
  return NasTransferResult.DONE;
}
