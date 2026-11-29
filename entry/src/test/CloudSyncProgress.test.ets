import { describe, expect, it } from '@ohos/hypium';
import { CloudSyncPhase, CloudSyncTableResult } from '../main/ets/model/CloudSyncState';
import {
  buildSyncSnapshot,
  CloudSyncTableProgress,
  mergeTableProgress,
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
