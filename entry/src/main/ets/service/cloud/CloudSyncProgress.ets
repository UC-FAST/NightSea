import {
  CLOUD_SYNC_CODE_PLAYLIST_RETRY,
  CloudSyncPhase,
  CloudSyncSnapshot,
  CloudSyncTableResult
} from '../../model/CloudSyncState';
import {
  TABLE_BLOCKED_STATES,
  TABLE_NAS_CONNECTIONS,
  TABLE_PLAYLIST_MEMBERS,
  TABLE_PLAYLISTS,
  TABLE_SONG_COVERS,
  TABLE_SONG_FILES,
  TABLE_SONG_LYRICS,
  TABLE_SONG_META
} from './CloudTableDefinitions';

const CLOUD_SYNC_TABLES: string[] = [
  TABLE_PLAYLISTS,
  TABLE_PLAYLIST_MEMBERS,
  TABLE_SONG_META,
  TABLE_SONG_FILES,
  TABLE_SONG_COVERS,
  TABLE_SONG_LYRICS,
  TABLE_BLOCKED_STATES,
  TABLE_NAS_CONNECTIONS
];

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

/** 单张表一次同步调用的结果（供逐表隔离同步汇总）。 */
export class CloudTableSyncOutcome {
  table: string;
  code: number;
  message: string;
  failed: boolean;

  constructor(table: string, code: number, message: string, failed: boolean) {
    this.table = table;
    this.code = code;
    this.message = message;
    this.failed = failed;
  }
}

/** 一轮逐表同步的汇总结果。 */
export class CloudSyncRunOutcome {
  code: number = 0;
  message: string = '';
  succeededTables: string[] = [];
  failedTables: string[] = [];
}

/** 汇总逐表结果：单表失败不影响其它表计入成功表；整体码取首个失败码。 */
export function resolveSyncRunOutcome(outcomes: CloudTableSyncOutcome[]): CloudSyncRunOutcome {
  const result: CloudSyncRunOutcome = new CloudSyncRunOutcome();
  let firstFailureCode: number = 0;
  let firstFailureMessage: string = '';
  for (const outcome of outcomes) {
    const failed: boolean = outcome.failed || outcome.code !== 0;
    if (failed) {
      result.failedTables.push(outcome.table);
      if (firstFailureCode === 0) {
        firstFailureCode = outcome.code !== 0 ? outcome.code : 1;
        firstFailureMessage = outcome.message;
      }
    } else {
      result.succeededTables.push(outcome.table);
    }
  }
  result.code = firstFailureCode;
  if (result.failedTables.length > 0 && firstFailureMessage.length === 0) {
    result.message = `failed items: ${result.failedTables.length}`;
  } else {
    result.message = firstFailureMessage;
  }
  return result;
}

/**
 * 完成回调超时判定：按最近一次同步进度与 Promise 落定时间计算空闲时间。
 * Promise 落定后至少保留一个完整空闲窗口，避免 Promise 耗时超过窗口时在落定瞬间误判超时。
 */
export function hasCloudSyncFinishTimedOut(lastActivityAt: number, finishWaitStartedAt: number,
  now: number, idleTimeoutMs: number): boolean {
  return now - Math.max(lastActivityAt, finishWaitStartedAt) >= idleTimeoutMs;
}

/** 进度已完成判定：仅当进度回调证明所有请求表均无失败/剩余且已完成。 */
export function syncProgressComplete(tables: string[], results: CloudSyncTableResult[],
  sawProgress: boolean, failed: number, remained: number): boolean {
  if (!sawProgress || failed > 0 || remained > 0 || tables.length === 0) {
    return false;
  }
  for (const table of tables) {
    let found: boolean = false;
    for (const result of results) {
      if (result.table !== table) {
        continue;
      }
      found = true;
      if (result.failed > 0 || result.remained > 0 ||
        (result.total > 0 && result.successful < result.total)) {
        return false;
      }
      break;
    }
    if (!found) {
      return false;
    }
  }
  return true;
}

/** 多表批量同步结果分类：成功直接汇总、可隔离失败逐表回退、全局失败不再回退。 */
export enum CloudSyncBatchAction {
  SUCCESS = 0,
  FALLBACK = 1,
  FAIL_ALL = 2
}

export class CloudSyncBatchDecision {
  action: CloudSyncBatchAction = CloudSyncBatchAction.FAIL_ALL;
  code: number = 0;
  message: string = '';
}

export function resolveBatchSyncDecision(tables: string[], results: CloudSyncTableResult[],
  code: number, message: string): CloudSyncBatchDecision {
  const decision: CloudSyncBatchDecision = new CloudSyncBatchDecision();
  decision.code = code;
  decision.message = message;
  if (code === 0) {
    let hasFailed: boolean = false;
    for (const result of results) {
      if (tables.indexOf(result.table) >= 0 && result.failed > 0) {
        hasFailed = true;
        break;
      }
    }
    decision.action = hasFailed ? CloudSyncBatchAction.FALLBACK : CloudSyncBatchAction.SUCCESS;
    return decision;
  }
  if (code === CLOUD_SYNC_CODE_PLAYLIST_RETRY) {
    decision.action = CloudSyncBatchAction.FALLBACK;
    return decision;
  }
  decision.action = CloudSyncBatchAction.FAIL_ALL;
  return decision;
}

/** 返回唯一失败表名：仅 code=1、总操作数=1、失败数=1 且只有一张表失败时有效。 */
export function failedSyncTable(results: CloudSyncTableResult[], code: number,
  total: number, failed: number): string | undefined {
  if (code !== 1 || failed !== 1 || total !== 1) {
    return undefined;
  }
  let failedTable: string | undefined = undefined;
  for (const result of results) {
    if (result.failed > 0) {
      if (failedTable !== undefined) {
        return undefined;
      }
      failedTable = result.table;
    }
  }
  return failedTable;
}

/** 仅允许已知云同步表映射到其 RDB 端云同步日志表，避免拼接任意表名。 */
export function cloudSyncLogTableName(table: string): string | undefined {
  if (CLOUD_SYNC_TABLES.indexOf(table) < 0) {
    return undefined;
  }
  return `naturalbase_rdb_aux_${table}_log`;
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

/** 进度展示点：单张表自己的完成数/总数（不跨表合计）。 */
export class CloudSyncProgressPoint {
  table: string = '';
  done: number = 0;
  total: number = 0;
}

/**
 * 从一次进度回调涉及的各表中选出一张表用于 UI 展示：
 * 优先仍有剩余或未完成的表中 total 最大者，其次 total>0 中 total 最大者；
 * 全部 total=0 时沿用最后一张表名并返回 0/0；total 并列取先出现者，done 裁剪到 total。
 */
export function selectCloudSyncProgress(
  entries: CloudSyncTableProgress[]): CloudSyncProgressPoint | undefined {
  if (entries.length === 0) {
    return undefined;
  }
  let activeIndex: number = -1;
  let activeTotal: number = 0;
  let countedIndex: number = -1;
  let countedTotal: number = 0;
  for (let i = 0; i < entries.length; i++) {
    const entry: CloudSyncTableProgress = entries[i];
    if (entry.total <= 0) {
      continue;
    }
    const done: number = Math.min(entry.successful + entry.failed, entry.total);
    if (countedIndex < 0 || entry.total > countedTotal) {
      countedIndex = i;
      countedTotal = entry.total;
    }
    const active: boolean = entry.remained > 0 || done < entry.total;
    if (active && (activeIndex < 0 || entry.total > activeTotal)) {
      activeIndex = i;
      activeTotal = entry.total;
    }
  }
  const point: CloudSyncProgressPoint = new CloudSyncProgressPoint();
  const chosenIndex: number = activeIndex >= 0 ? activeIndex : countedIndex;
  if (chosenIndex < 0) {
    point.table = entries[entries.length - 1].table;
    return point;
  }
  const chosen: CloudSyncTableProgress = entries[chosenIndex];
  point.table = chosen.table;
  point.done = Math.min(chosen.successful + chosen.failed, chosen.total);
  point.total = chosen.total;
  return point;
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
