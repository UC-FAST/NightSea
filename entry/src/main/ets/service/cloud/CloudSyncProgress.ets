import {
  CloudSyncPhase,
  CloudSyncSnapshot,
  CloudSyncTableResult
} from '../../model/CloudSyncState';

/** 单张表一次同步的计数，用于合并进度回调。 */
export class CloudSyncTableProgress {
  table: string;
  total: number;
  successful: number;
  failed: number;
  remained: number;

  constructor(table: string, total: number, successful: number, failed: number,
    remained: number) {
    this.table = table;
    this.total = total;
    this.successful = successful;
    this.failed = failed;
    this.remained = remained;
  }
}

/** 所有表合并后的总计数。 */
export class CloudSyncTotals {
  total: number;
  successful: number;
  failed: number;
  remained: number;

  constructor(total: number, successful: number, failed: number, remained: number) {
    this.total = total;
    this.successful = successful;
    this.failed = failed;
    this.remained = remained;
  }
}

/** 逐表合并进度：同表替换统计，新表追加，保留其他表结果。 */
export function mergeTableProgress(results: CloudSyncTableResult[],
  progress: CloudSyncTableProgress): void {
  const result: CloudSyncTableResult = new CloudSyncTableResult();
  result.table = progress.table;
  result.total = progress.total;
  result.successful = progress.successful;
  result.failed = progress.failed;
  result.remained = progress.remained;
  for (let i = 0; i < results.length; i++) {
    if (results[i].table === progress.table) {
      results[i] = result;
      return;
    }
  }
  results.push(result);
}

export function sumTableResults(results: CloudSyncTableResult[]): CloudSyncTotals {
  let total: number = 0;
  let successful: number = 0;
  let failed: number = 0;
  let remained: number = 0;
  for (const result of results) {
    total += result.total;
    successful += result.successful;
    failed += result.failed;
    remained += result.remained;
  }
  return new CloudSyncTotals(total, successful, failed, remained);
}

function copyTableResults(results: CloudSyncTableResult[]): CloudSyncTableResult[] {
  const copies: CloudSyncTableResult[] = [];
  for (const item of results) {
    const copy: CloudSyncTableResult = new CloudSyncTableResult();
    copy.table = item.table;
    copy.total = item.total;
    copy.successful = item.successful;
    copy.failed = item.failed;
    copy.remained = item.remained;
    copies.push(copy);
  }
  return copies;
}

export function buildSyncSnapshot(phase: CloudSyncPhase, tables: string[],
  tableResults: CloudSyncTableResult[], totals: CloudSyncTotals, message: string,
  code: number, lastSyncAt: number): CloudSyncSnapshot {
  const snapshot: CloudSyncSnapshot = new CloudSyncSnapshot();
  snapshot.phase = phase;
  snapshot.tables = tables.slice();
  snapshot.tableResults = copyTableResults(tableResults);
  snapshot.total = totals.total;
  snapshot.successful = totals.successful;
  snapshot.failed = totals.failed;
  snapshot.remained = totals.remained;
  snapshot.message = message;
  snapshot.code = code;
  snapshot.lastSyncAt = lastSyncAt;
  return snapshot;
}
