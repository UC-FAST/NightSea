import { describe, expect, it } from '@ohos/hypium';
import { canOfferForceSync, failedSyncTables } from '../main/ets/common/CloudSyncPresentation';
import {
  CloudSyncPhase, CloudSyncSnapshot, CloudSyncTableResult
} from '../main/ets/model/CloudSyncState';

function buildSnapshot(phase: CloudSyncPhase, code: number, failed: number): CloudSyncSnapshot {
  const snapshot: CloudSyncSnapshot = new CloudSyncSnapshot();
  snapshot.phase = phase;
  snapshot.code = code;
  snapshot.failed = failed;
  const playlists: CloudSyncTableResult = new CloudSyncTableResult();
  playlists.table = 'playlists';
  playlists.failed = 1;
  const songMeta: CloudSyncTableResult = new CloudSyncTableResult();
  songMeta.table = 'songmeta';
  songMeta.failed = 2;
  const covers: CloudSyncTableResult = new CloudSyncTableResult();
  covers.table = 'songcovers';
  covers.failed = 0;
  snapshot.tableResults = [playlists, songMeta, covers];
  return snapshot;
}

export default function cloudSyncPresentationTest() {
  describe('failedSyncTables', () => {
    it('lists_only_failed_tables', 0, () => {
      const snapshot: CloudSyncSnapshot = buildSnapshot(CloudSyncPhase.FAILED, 1, 3);
      expect(failedSyncTables(snapshot)).assertEqual('playlists,songmeta');
    });
  });

  describe('canOfferForceSync', () => {
    it('offers_on_playlist_retry', 0, () => {
      expect(canOfferForceSync(buildSnapshot(CloudSyncPhase.FAILED, 1, 3))).assertTrue();
    });

    it('offers_on_other_failures', 0, () => {
      expect(canOfferForceSync(buildSnapshot(CloudSyncPhase.FAILED, 0, 1))).assertTrue();
    });

    it('rejects_disabled_and_no_tables', 0, () => {
      expect(canOfferForceSync(buildSnapshot(CloudSyncPhase.FAILED, 2, 3))).assertFalse();
      expect(canOfferForceSync(buildSnapshot(CloudSyncPhase.FAILED, 3, 3))).assertFalse();
    });

    it('rejects_non_failed_phase', 0, () => {
      expect(canOfferForceSync(buildSnapshot(CloudSyncPhase.SUCCESS, 1, 3))).assertFalse();
    });

    it('rejects_no_failure', 0, () => {
      expect(canOfferForceSync(buildSnapshot(CloudSyncPhase.FAILED, 0, 0))).assertFalse();
    });
  });
}
