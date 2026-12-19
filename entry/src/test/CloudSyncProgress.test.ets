import { describe, expect, it } from '@ohos/hypium';
import { CloudSyncPhase, CloudSyncTableResult } from '../main/ets/model/CloudSyncState';
import {
  buildSyncSnapshot,
  cloudSyncLogTableName,
  CloudSyncTableProgress,
  CloudTableSyncOutcome,
  failedSyncTable,
  hasCloudSyncFinishTimedOut,
  mergeTableProgress,
  resolveSyncRunOutcome,
  sumTableResults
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
      expect(hasCloudSyncFinishTimedOut(1000, 4000, 5000)).assertFalse();
      expect(hasCloudSyncFinishTimedOut(1000, 5999, 5000)).assertFalse();
      expect(hasCloudSyncFinishTimedOut(1000, 6000, 5000)).assertTrue();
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
  });
}
