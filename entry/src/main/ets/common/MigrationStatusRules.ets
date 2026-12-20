/** 设备迁移状态诊断入口：连续点击歌曲名的触发次数。 */
export const MIGRATION_STATUS_TAP_COUNT: number = 5;
/** 相邻两次点击的最大间隔（毫秒），超过则重新计数。 */
export const MIGRATION_STATUS_TAP_INTERVAL_MS: number = 1500;

export class MigrationTapResult {
  count: number = 0;
  triggered: boolean = false;
}

/** 连击计数：首次/超时/非法输入重新计 1；相邻间隔内累加，达到 5 次触发并清零。 */
export function advanceMigrationTapCount(currentCount: number, lastTapAt: number, now: number,
  intervalMs: number = MIGRATION_STATUS_TAP_INTERVAL_MS): MigrationTapResult {
  const result: MigrationTapResult = new MigrationTapResult();
  const effectiveInterval: number =
    Number.isFinite(intervalMs) && intervalMs >= 0 ? intervalMs : MIGRATION_STATUS_TAP_INTERVAL_MS;
  const validCount: boolean = Number.isFinite(currentCount) && currentCount > 0;
  const validLast: boolean = Number.isFinite(lastTapAt) && lastTapAt > 0;
  const validNow: boolean = Number.isFinite(now) && now > 0;
  const withinInterval: boolean = validLast && validNow && now >= lastTapAt &&
    now - lastTapAt <= effectiveInterval;
  const next: number = validCount && withinInterval ? currentCount + 1 : 1;
  if (next >= MIGRATION_STATUS_TAP_COUNT) {
    result.count = 0;
    result.triggered = true;
  } else {
    result.count = next;
    result.triggered = false;
  }
  return result;
}

export enum MigrationSummaryState {
  COMPLETE = 0,
  PENDING = 1,
  UNKNOWN = 2
}

/** 迁移状态总结的输入（由 DeviceMigrationStatus 转换，纯数据便于单测）。 */
export class MigrationSummaryInput {
  localSchemaVersion: number = 0;
  storedSchemaVersion: number = -1;
  legacySongRows: number = -1;
  backupRows: number = -1;
  folderUrisNew: boolean = false;
  folderUrisLegacy: boolean = false;
  folderUriLegacy: boolean = false;
  autoSyncKeysNew: boolean = false;
  autoSyncKeysLegacy: boolean = false;
  secretLegacyOnly: number = 0;
  legacyTempExists: boolean = false;
  legacyTabTempExists: boolean = false;
}

export class MigrationSummary {
  state: MigrationSummaryState = MigrationSummaryState.UNKNOWN;
  schemaPending: boolean = false;
  legacySongRows: number = 0;
  folderPending: boolean = false;
  autoSyncPending: boolean = false;
  secretLegacyOnly: number = 0;
  legacyCachePresent: boolean = false;
  legacyKeysRetained: boolean = false;
}

/** 归纳迁移状态：DB 读取失败为无法确认；旧前缀/旧键未写新键/仅旧别名未处理为未完成；其余为已完成。 */
export function summarizeMigrationStatus(input: MigrationSummaryInput): MigrationSummary {
  const summary: MigrationSummary = new MigrationSummary();
  summary.legacyCachePresent = input.legacyTempExists || input.legacyTabTempExists;
  summary.legacyKeysRetained =
    (input.folderUrisNew && input.folderUrisLegacy) ||
      (input.autoSyncKeysNew && input.autoSyncKeysLegacy);
  if (input.storedSchemaVersion < 0 || input.legacySongRows < 0 || input.backupRows < 0) {
    summary.state = MigrationSummaryState.UNKNOWN;
    return summary;
  }
  summary.schemaPending = input.storedSchemaVersion !== input.localSchemaVersion;
  summary.legacySongRows = input.legacySongRows > 0 ? input.legacySongRows : 0;
  summary.folderPending = !input.folderUrisNew && (input.folderUrisLegacy || input.folderUriLegacy);
  summary.autoSyncPending = !input.autoSyncKeysNew && input.autoSyncKeysLegacy;
  summary.secretLegacyOnly = input.secretLegacyOnly > 0 ? input.secretLegacyOnly : 0;
  if (summary.schemaPending || summary.legacySongRows > 0 || summary.folderPending ||
    summary.autoSyncPending || summary.secretLegacyOnly > 0) {
    summary.state = MigrationSummaryState.PENDING;
  } else {
    summary.state = MigrationSummaryState.COMPLETE;
  }
  return summary;
}
