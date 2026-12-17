import { describe, expect, it } from '@ohos/hypium';
import {
  canOfferForceSync, failedSyncTables, isSyntheticSyncMessage, syncFailureMessageKey
} from '../main/ets/common/CloudSyncPresentation';
import {
  CLOUD_SYNC_CODE_BLOCKED_BY_NETWORK_STRATEGY, CLOUD_SYNC_CODE_DISABLED,
  CLOUD_SYNC_CODE_LOCKED_BY_OTHERS, CLOUD_SYNC_CODE_NETWORK_ERROR,
  CLOUD_SYNC_CODE_NO_SPACE_FOR_ASSET, CLOUD_SYNC_CODE_PLAYLIST_RETRY,
  CLOUD_SYNC_CODE_RECORD_LIMIT_EXCEEDED, CLOUD_SYNC_CODE_SUCCESS,
  CLOUD_SYNC_CODE_TIMEOUT, CloudSyncPhase, CloudSyncSnapshot, CloudSyncTableResult
} from '../main/ets/model/CloudSyncState';
import { CloudSyncBadgeState, cloudSyncBadgeHasCloudData } from '../main/ets/model/CloudSyncBadgeState';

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
    it('offers_on_playlist_retry_and_other_failures', 0, () => {
      expect(canOfferForceSync(buildSnapshot(CloudSyncPhase.FAILED, 1, 3))).assertTrue();
      expect(canOfferForceSync(buildSnapshot(CloudSyncPhase.FAILED, 0, 1))).assertTrue();
    });

    it('rejects_disabled_no_tables_non_failed_and_no_failure', 0, () => {
      expect(canOfferForceSync(buildSnapshot(CloudSyncPhase.FAILED, 2, 3))).assertFalse();
      expect(canOfferForceSync(buildSnapshot(CloudSyncPhase.FAILED, 3, 3))).assertFalse();
      expect(canOfferForceSync(buildSnapshot(CloudSyncPhase.SUCCESS, 1, 3))).assertFalse();
      expect(canOfferForceSync(buildSnapshot(CloudSyncPhase.FAILED, 0, 0))).assertFalse();
    });
  });

  describe('syncFailureMessageKey', () => {
    it('maps_progress_playlist_conflict_and_unmapped_codes', 0, () => {
      const codes: number[] = [
        CLOUD_SYNC_CODE_NETWORK_ERROR,
        CLOUD_SYNC_CODE_LOCKED_BY_OTHERS,
        CLOUD_SYNC_CODE_RECORD_LIMIT_EXCEEDED,
        CLOUD_SYNC_CODE_NO_SPACE_FOR_ASSET,
        CLOUD_SYNC_CODE_BLOCKED_BY_NETWORK_STRATEGY,
        CLOUD_SYNC_CODE_TIMEOUT,
        CLOUD_SYNC_CODE_PLAYLIST_RETRY,
        CLOUD_SYNC_CODE_PLAYLIST_RETRY,
        CLOUD_SYNC_CODE_SUCCESS,
        CLOUD_SYNC_CODE_DISABLED,
        99
      ];
      const failedTables: string[] = [
        '', '', '', '', '', '',
        'playlists,songmeta', 'songmeta',
        '', '', ''
      ];
      const keys: string[] = [
        'cloud_sync_network_error',
        'cloud_sync_locked_by_others',
        'cloud_sync_record_limit',
        'cloud_sync_no_space',
        'cloud_sync_network_policy',
        'cloud_sync_timeout',
        'cloud_sync_playlist_conflict',
        '',
        '', '', ''
      ];
      for (let i = 0; i < codes.length; i++) {
        expect(syncFailureMessageKey(codes[i], failedTables[i])).assertEqual(keys[i]);
      }
    });
  });

  describe('isSyntheticSyncMessage', () => {
    it('classifies_internal_and_real_messages', 0, () => {
      const messages: string[] = [
        'batch: 4',
        'playlists: 4',
        'batch: finish timeout',
        'failed items: 3',
        'Network unavailable',
        'sync failed: need login',
        ''
      ];
      const expected: boolean[] = [true, true, true, true, false, false, false];
      for (let i = 0; i < messages.length; i++) {
        expect(isSyntheticSyncMessage(messages[i])).assertEqual(expected[i]);
      }
    });
  });

  describe('cloudSyncBadgeHasCloudData', () => {
    it('classifies_cloud_and_local_badge_states', 0, () => {
      const states: CloudSyncBadgeState[] = [
        CloudSyncBadgeState.UPLOADED,
        CloudSyncBadgeState.CLOUD_AND_LOCAL,
        CloudSyncBadgeState.UPLOADING,
        CloudSyncBadgeState.DOWNLOADING,
        CloudSyncBadgeState.LOADING,
        CloudSyncBadgeState.NOT_UPLOADED,
        CloudSyncBadgeState.HIDDEN
      ];
      const expected: boolean[] = [true, true, true, true, true, false, false];
      for (let i = 0; i < states.length; i++) {
        expect(cloudSyncBadgeHasCloudData(states[i])).assertEqual(expected[i]);
      }
    });
  });
}
