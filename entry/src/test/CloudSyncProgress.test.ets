import { describe, expect, it } from '@ohos/hypium';
import { CloudSyncPhase, CloudSyncTableResult } from '../main/ets/model/CloudSyncState';
import {
  buildSyncSnapshot,
  cloudSyncLogTableName,
  CloudSyncBatchAction,
  CloudSyncBatchDecision,
  CloudSyncProgressPoint,
  CloudSyncTableProgress,
  CloudTableSyncOutcome,
  failedSyncTable,
  hasCloudSyncFinishTimedOut,
  mergeTableProgress,
  resolveBatchSyncDecision,
  resolveSyncRunOutcome,
  selectCloudSyncProgress,
  sumTableResults,
  syncProgressComplete
} from '../main/ets/service/cloud/CloudSyncProgress';

function tableResult(table: string, total: number, successful: number,
  failed: number, remained: number): CloudSyncTableResult {
  const result: CloudSyncTableResult = new CloudSyncTableResult();
  result.table = table;
  result.total = total;
  result.successful = successful;
  result.failed = failed;
  result.remained = remained;
  return result;
}

function progressEntry(table: string, total: number, successful: number,
  failed: number, remained: number): CloudSyncTableProgress {
  return new CloudSyncTableProgress(table, total, successful, failed, remained);
}

function expectProgress(point: CloudSyncProgressPoint | undefined, table: string,
  done: number, total: number): void {
  expect(point !== undefined).assertTrue();
  if (point === undefined) {
    return;
  }
  expect(point.table).assertEqual(table);
  expect(point.done).assertEqual(done);
  expect(point.total).assertEqual(total);
}

export default function cloudSyncProgressTest() {
  describe('CloudSyncProgress', () => {
    it('replaces_existing_table_result_in_place', 0, () => {
      const results: CloudSyncTableResult[] = [
        tableResult('playlists', 1, 1, 0, 0),
        tableResult('songmeta', 2, 1, 1, 0)
      ];
      mergeTableProgress(results, new CloudSyncTableProgress('songmeta', 5, 3, 2, 1));
      expect(results.length).assertEqual(2);
      expect(results[1].total).assertEqual(5);
      expect(results[1].successful).assertEqual(3);
      expect(results[1].failed).assertEqual(2);
      expect(results[1].remained).assertEqual(1);
    });

    it('appends_new_table_result', 0, () => {
      const results: CloudSyncTableResult[] = [tableResult('playlists', 1, 1, 0, 0)];
      mergeTableProgress(results, new CloudSyncTableProgress('songfiles', 4, 2, 1, 1));
      expect(results.length).assertEqual(2);
      expect(results[1].table).assertEqual('songfiles');
    });

    it('sums_all_table_results', 0, () => {
      const totals = sumTableResults([
        tableResult('a', 1, 1, 0, 0),
        tableResult('b', 2, 1, 1, 0)
      ]);
      expect(totals.total).assertEqual(3);
      expect(totals.successful).assertEqual(2);
      expect(totals.failed).assertEqual(1);
      expect(totals.remained).assertEqual(0);
    });

    it('finish_timeout_tracks_last_progress_activity', 0, () => {
      expect(hasCloudSyncFinishTimedOut(1000, 1000, 4000, 5000)).assertFalse();
      expect(hasCloudSyncFinishTimedOut(1000, 1000, 5999, 5000)).assertFalse();
      expect(hasCloudSyncFinishTimedOut(1000, 1000, 6000, 5000)).assertTrue();
    });

    it('finish_timeout_waits_after_promise_settles', 0, () => {
      expect(hasCloudSyncFinishTimedOut(1000, 9000, 10000, 5000)).assertFalse();
      expect(hasCloudSyncFinishTimedOut(1000, 9000, 13999, 5000)).assertFalse();
      expect(hasCloudSyncFinishTimedOut(1000, 9000, 14000, 5000)).assertTrue();
      expect(hasCloudSyncFinishTimedOut(12000, 9000, 15000, 5000)).assertFalse();
      expect(hasCloudSyncFinishTimedOut(12000, 9000, 17000, 5000)).assertTrue();
    });

    it('requires_all_requested_tables_progress_complete', 0, () => {
      const results: CloudSyncTableResult[] = [
        tableResult('playlists', 2, 2, 0, 0),
        tableResult('songmeta', 3, 3, 0, 0)
      ];
      expect(syncProgressComplete(['playlists', 'songmeta'], results, true, 0, 0)).assertTrue();
      expect(syncProgressComplete(['playlists', 'songmeta'], results, false, 0, 0)).assertFalse();
      expect(syncProgressComplete(['playlists', 'songmeta', 'nasconnections'], results, true, 0, 0))
        .assertFalse();
      expect(syncProgressComplete(['playlists'], [tableResult('playlists', 2, 1, 0, 1)], true, 0, 1))
        .assertFalse();
      expect(syncProgressComplete(['playlists'], [tableResult('playlists', 2, 1, 1, 0)], true, 1, 0))
        .assertFalse();
      expect(syncProgressComplete(['playlists'], [tableResult('playlists', 0, 0, 0, 0)], true, 0, 0))
        .assertTrue();
    });

    it('classifies_batch_sync_success_fallback_and_fail_all', 0, () => {
      const ok: CloudSyncBatchDecision = resolveBatchSyncDecision(['playlists', 'songmeta'],
        [tableResult('playlists', 1, 1, 0, 0)], 0, '');
      expect(ok.action).assertEqual(CloudSyncBatchAction.SUCCESS);
      const fallbackByCode: CloudSyncBatchDecision =
        resolveBatchSyncDecision(['playlists', 'songmeta'], [], 1, 'batch: 1');
      expect(fallbackByCode.action).assertEqual(CloudSyncBatchAction.FALLBACK);
      const fallbackByFailed: CloudSyncBatchDecision = resolveBatchSyncDecision(['playlists', 'songmeta'],
        [tableResult('songmeta', 1, 0, 1, 0)], 0, '');
      expect(fallbackByFailed.action).assertEqual(CloudSyncBatchAction.FALLBACK);
      const timeout: CloudSyncBatchDecision = resolveBatchSyncDecision(['playlists', 'songmeta'], [],
        -2, 'batch: finish timeout');
      expect(timeout.action).assertEqual(CloudSyncBatchAction.FAIL_ALL);
      expect(timeout.code).assertEqual(-2);
      expect(timeout.message).assertEqual('batch: finish timeout');
      const network: CloudSyncBatchDecision = resolveBatchSyncDecision(['playlists'], [], 2, 'network');
      expect(network.action).assertEqual(CloudSyncBatchAction.FAIL_ALL);
      const disabled: CloudSyncBatchDecision = resolveBatchSyncDecision(['playlists'], [], 3, 'disabled');
      expect(disabled.action).assertEqual(CloudSyncBatchAction.FAIL_ALL);
      expect(disabled.code).assertEqual(3);
    });

    it('detects_single_failed_table_for_code_one', 0, () => {
      const results: CloudSyncTableResult[] = [
        tableResult('playlists', 0, 0, 0, 0),
        tableResult('nasconnections', 1, 0, 1, 0)
      ];
      expect(failedSyncTable(results, 1, 1, 1)).assertEqual('nasconnections');
      expect(failedSyncTable(results, 2, 1, 1)).assertUndefined();
      expect(failedSyncTable(results, 1, 2, 1)).assertUndefined();
      expect(failedSyncTable([
        tableResult('playlists', 1, 0, 1, 0),
        tableResult('songmeta', 1, 0, 1, 0)
      ], 1, 2, 2)).assertUndefined();
    });

    it('maps_only_known_sync_tables_to_log_tables', 0, () => {
      expect(cloudSyncLogTableName('playlists')).assertEqual('naturalbase_rdb_aux_playlists_log');
      expect(cloudSyncLogTableName('songmeta')).assertEqual('naturalbase_rdb_aux_songmeta_log');
      expect(cloudSyncLogTableName('nasconnections'))
        .assertEqual('naturalbase_rdb_aux_nasconnections_log');
      expect(cloudSyncLogTableName('songs')).assertUndefined();
      expect(cloudSyncLogTableName('')).assertUndefined();
      expect(cloudSyncLogTableName('playlists; DROP TABLE playlists')).assertUndefined();
    });

    it('resolves_all_success_outcomes', 0, () => {
      const outcome = resolveSyncRunOutcome([
        new CloudTableSyncOutcome('playlists', 0, '', false),
        new CloudTableSyncOutcome('nasconnections', 0, '', false)
      ]);
      expect(outcome.code).assertEqual(0);
      expect(outcome.message).assertEqual('');
      expect(outcome.failedTables.length).assertEqual(0);
      expect(outcome.succeededTables.length).assertEqual(2);
      expect(outcome.succeededTables[0]).assertEqual('playlists');
      expect(outcome.succeededTables[1]).assertEqual('nasconnections');
    });

    it('isolates_single_table_failure_from_succeeded_tables', 0, () => {
      const outcome = resolveSyncRunOutcome([
        new CloudTableSyncOutcome('playlists', 0, '', false),
        new CloudTableSyncOutcome('nasconnections', 1, 'batch: 1', true),
        new CloudTableSyncOutcome('songfiles', 0, '', false)
      ]);
      expect(outcome.code).assertEqual(1);
      expect(outcome.message).assertEqual('batch: 1');
      expect(outcome.failedTables.length).assertEqual(1);
      expect(outcome.failedTables[0]).assertEqual('nasconnections');
      expect(outcome.succeededTables.length).assertEqual(2);
      expect(outcome.succeededTables[0]).assertEqual('playlists');
      expect(outcome.succeededTables[1]).assertEqual('songfiles');
    });

    it('treats_failed_flag_or_nonzero_code_as_failure', 0, () => {
      const outcome = resolveSyncRunOutcome([
        new CloudTableSyncOutcome('playlists', 0, '', true),
        new CloudTableSyncOutcome('nasconnections', 3, 'disabled', false)
      ]);
      expect(outcome.code).assertEqual(1);
      expect(outcome.message).assertEqual('failed items: 2');
      expect(outcome.failedTables.length).assertEqual(2);
      expect(outcome.succeededTables.length).assertEqual(0);
    });

    it('keeps_first_failure_code_and_disabled_code', 0, () => {
      const mixed = resolveSyncRunOutcome([
        new CloudTableSyncOutcome('nasconnections', 1, 'batch: 1', true),
        new CloudTableSyncOutcome('songfiles', 2, 'network', true)
      ]);
      expect(mixed.code).assertEqual(1);
      expect(mixed.message).assertEqual('batch: 1');
      const disabled = resolveSyncRunOutcome([
        new CloudTableSyncOutcome('playlists', 3, 'disabled', true)
      ]);
      expect(disabled.code).assertEqual(3);
      expect(disabled.message).assertEqual('disabled');
      expect(disabled.failedTables[0]).assertEqual('playlists');
    });

    it('snapshot_copies_tables_and_results', 0, () => {
      const results: CloudSyncTableResult[] = [tableResult('a', 1, 1, 0, 0)];
      const snapshot = buildSyncSnapshot(CloudSyncPhase.SUCCESS, ['a'], results,
        sumTableResults(results), 'ok', 0, 100);
      results[0].total = 9;
      expect(snapshot.phase).assertEqual(CloudSyncPhase.SUCCESS);
      expect(snapshot.tableResults[0].total).assertEqual(1);
      expect(snapshot.tables[0]).assertEqual('a');
      expect(snapshot.total).assertEqual(1);
      expect(snapshot.message).assertEqual('ok');
      expect(snapshot.lastSyncAt).assertEqual(100);
    });

    it('selects_single_table_progress', 0, () => {
      expectProgress(selectCloudSyncProgress([progressEntry('songmeta', 97, 97, 0, 0)]),
        'songmeta', 97, 97);
    });

    it('does_not_sum_multiple_tables_for_display', 0, () => {
      expectProgress(selectCloudSyncProgress([
        progressEntry('playlists', 10, 10, 0, 0),
        progressEntry('songmeta', 97, 60, 0, 37),
        progressEntry('songfiles', 20, 20, 0, 0)
      ]), 'songmeta', 60, 97);
    });

    it('prefers_active_table_over_larger_finished_table', 0, () => {
      expectProgress(selectCloudSyncProgress([
        progressEntry('playlists', 5, 5, 0, 0),
        progressEntry('songmeta', 4, 1, 0, 3)
      ]), 'songmeta', 1, 4);
    });

    it('prefers_active_table_with_largest_total', 0, () => {
      expectProgress(selectCloudSyncProgress([
        progressEntry('songmeta', 97, 40, 0, 57),
        progressEntry('songfiles', 20, 5, 0, 15)
      ]), 'songmeta', 40, 97);
      expectProgress(selectCloudSyncProgress([
        progressEntry('songfiles', 20, 5, 0, 15),
        progressEntry('songmeta', 97, 40, 0, 57)
      ]), 'songmeta', 40, 97);
    });

    it('falls_back_to_largest_finished_table', 0, () => {
      expectProgress(selectCloudSyncProgress([
        progressEntry('playlists', 10, 10, 0, 0),
        progressEntry('songmeta', 97, 97, 0, 0)
      ]), 'songmeta', 97, 97);
    });

    it('breaks_total_ties_by_first_entry', 0, () => {
      expectProgress(selectCloudSyncProgress([
        progressEntry('playlists', 10, 10, 0, 0),
        progressEntry('songmeta', 10, 10, 0, 0)
      ]), 'playlists', 10, 10);
    });

    it('keeps_last_table_when_all_totals_zero', 0, () => {
      expectProgress(selectCloudSyncProgress([
        progressEntry('playlists', 0, 0, 0, 0),
        progressEntry('songmeta', 0, 0, 0, 0)
      ]), 'songmeta', 0, 0);
    });

    it('clamps_done_to_total', 0, () => {
      expectProgress(selectCloudSyncProgress([progressEntry('songmeta', 5, 4, 3, 0)]),
        'songmeta', 5, 5);
    });

    it('empty_progress_returns_undefined', 0, () => {
      expect(selectCloudSyncProgress([])).assertUndefined();
    });
  });
}
