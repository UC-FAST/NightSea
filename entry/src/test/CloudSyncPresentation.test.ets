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

  describe('syncFailureMessageKey', () => {
    it('maps_progress_codes', 0, () => {
      expect(syncFailureMessageKey(CLOUD_SYNC_CODE_NETWORK_ERROR, ''))
        .assertEqual('cloud_sync_network_error');
      expect(syncFailureMessageKey(CLOUD_SYNC_CODE_LOCKED_BY_OTHERS, ''))
        .assertEqual('cloud_sync_locked_by_others');
      expect(syncFailureMessageKey(CLOUD_SYNC_CODE_RECORD_LIMIT_EXCEEDED, ''))
        .assertEqual('cloud_sync_record_limit');
      expect(syncFailureMessageKey(CLOUD_SYNC_CODE_NO_SPACE_FOR_ASSET, ''))
        .assertEqual('cloud_sync_no_space');
      expect(syncFailureMessageKey(CLOUD_SYNC_CODE_BLOCKED_BY_NETWORK_STRATEGY, ''))
        .assertEqual('cloud_sync_network_policy');
      expect(syncFailureMessageKey(CLOUD_SYNC_CODE_TIMEOUT, ''))
        .assertEqual('cloud_sync_timeout');
    });

    it('keeps_playlist_conflict', 0, () => {
      expect(syncFailureMessageKey(CLOUD_SYNC_CODE_PLAYLIST_RETRY, 'playlists,songmeta'))
        .assertEqual('cloud_sync_playlist_conflict');
      expect(syncFailureMessageKey(CLOUD_SYNC_CODE_PLAYLIST_RETRY, 'songmeta'))
        .assertEqual('');
    });

    it('returns_empty_for_unmapped_codes', 0, () => {
      expect(syncFailureMessageKey(CLOUD_SYNC_CODE_SUCCESS, '')).assertEqual('');
      expect(syncFailureMessageKey(CLOUD_SYNC_CODE_DISABLED, '')).assertEqual('');
      expect(syncFailureMessageKey(99, '')).assertEqual('');
    });
  });

  describe('isSyntheticSyncMessage', () => {
    it('detects_internal_messages', 0, () => {
      expect(isSyntheticSyncMessage('batch: 4')).assertTrue();
      expect(isSyntheticSyncMessage('playlists: 4')).assertTrue();
      expect(isSyntheticSyncMessage('batch: finish timeout')).assertTrue();
      expect(isSyntheticSyncMessage('failed items: 3')).assertTrue();
    });

    it('keeps_real_messages', 0, () => {
      expect(isSyntheticSyncMessage('Network unavailable')).assertFalse();
      expect(isSyntheticSyncMessage('sync failed: need login')).assertFalse();
      expect(isSyntheticSyncMessage('')).assertFalse();
    });
  });

  describe('cloudSyncBadgeHasCloudData', () => {
    it('treats_cloud_states_as_synced', 0, () => {
      expect(cloudSyncBadgeHasCloudData(CloudSyncBadgeState.UPLOADED)).assertTrue();
      expect(cloudSyncBadgeHasCloudData(CloudSyncBadgeState.CLOUD_AND_LOCAL)).assertTrue();
      expect(cloudSyncBadgeHasCloudData(CloudSyncBadgeState.UPLOADING)).assertTrue();
      expect(cloudSyncBadgeHasCloudData(CloudSyncBadgeState.DOWNLOADING)).assertTrue();
      expect(cloudSyncBadgeHasCloudData(CloudSyncBadgeState.LOADING)).assertTrue();
    });

    it('treats_local_states_as_not_synced', 0, () => {
      expect(cloudSyncBadgeHasCloudData(CloudSyncBadgeState.NOT_UPLOADED)).assertFalse();
      expect(cloudSyncBadgeHasCloudData(CloudSyncBadgeState.HIDDEN)).assertFalse();
    });
  });
}
