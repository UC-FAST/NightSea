import { describe, expect, it } from '@ohos/hypium';
import { NasErrorKind } from '../main/ets/model/NasConnection';
import {
  CLEANUP_CONFIRM_DELAY_MS,
  cleanupDeleteDelayMs,
  cleanupDeleteOutcome,
  MAX_CLEANUP_DELETE_ATTEMPTS,
  shouldCleanupPut,
  WebDavCleanupOutcome
} from '../main/ets/service/nas/WebDavUploadCleanupRules';
import {
  isRetryableNasUploadErrorKind,
  shouldRetryNasUpload,
  nasUploadRetryDelayMs
} from '../main/ets/service/nas/NasUploadRetryRules';
import {
  isRetryableWebDavMoveStatus,
  MAX_WEBDAV_MOVE_RETRIES,
  webDavMoveRetryDelayMs
} from '../main/ets/service/nas/WebDavMoveRetryRules';
import {
  isFollowablePutRedirect,
  MAX_WEBDAV_PUT_REDIRECTS,
  resolveSameOriginRedirect
} from '../main/ets/service/nas/WebDavRedirectRules';

export default function webDavUploadResilienceRulesTest() {
  describe('webdav_upload_resilience_rules', () => {
    it('decides_cleanup_for_started_incomplete_or_cancelled_put', 0, () => {
      expect(shouldCleanupPut(true, false, false, false)).assertTrue();
      expect(shouldCleanupPut(true, false, true, false)).assertTrue();
      expect(shouldCleanupPut(true, true, true, false)).assertTrue();
      expect(shouldCleanupPut(true, true, false, false)).assertFalse();
      expect(shouldCleanupPut(false, false, false, false)).assertFalse();
      expect(shouldCleanupPut(false, false, true, false)).assertFalse();
      expect(shouldCleanupPut(true, false, false, true)).assertFalse();
      expect(shouldCleanupPut(true, true, true, true)).assertFalse();
    });

    it('classifies_cleanup_delete_outcomes_and_delays', 0, () => {
      expect(MAX_CLEANUP_DELETE_ATTEMPTS).assertEqual(6);
      expect(CLEANUP_CONFIRM_DELAY_MS).assertEqual(800);
      expect(cleanupDeleteDelayMs(0)).assertEqual(300);
      expect(cleanupDeleteDelayMs(1)).assertEqual(1000);
      expect(cleanupDeleteDelayMs(2)).assertEqual(2500);
      expect(cleanupDeleteDelayMs(3)).assertEqual(5000);
      expect(cleanupDeleteDelayMs(9)).assertEqual(5000);

      expect(cleanupDeleteOutcome(200) === WebDavCleanupOutcome.DONE).assertTrue();
      expect(cleanupDeleteOutcome(204) === WebDavCleanupOutcome.DONE).assertTrue();
      expect(cleanupDeleteOutcome(404) === WebDavCleanupOutcome.DONE).assertTrue();
      expect(cleanupDeleteOutcome(409) === WebDavCleanupOutcome.RETRY).assertTrue();
      expect(cleanupDeleteOutcome(423) === WebDavCleanupOutcome.RETRY).assertTrue();
      expect(cleanupDeleteOutcome(429) === WebDavCleanupOutcome.RETRY).assertTrue();
      expect(cleanupDeleteOutcome(500) === WebDavCleanupOutcome.RETRY).assertTrue();
      expect(cleanupDeleteOutcome(503) === WebDavCleanupOutcome.RETRY).assertTrue();
      expect(cleanupDeleteOutcome(403) === WebDavCleanupOutcome.RETRY).assertTrue();
      expect(cleanupDeleteOutcome(401) === WebDavCleanupOutcome.STOP).assertTrue();
      expect(cleanupDeleteOutcome(405) === WebDavCleanupOutcome.STOP).assertTrue();
      expect(cleanupDeleteOutcome(412) === WebDavCleanupOutcome.STOP).assertTrue();
    });

    it('retries_transient_move_occupied_statuses', 0, () => {
      expect(MAX_WEBDAV_MOVE_RETRIES).assertEqual(2);
      expect(isRetryableWebDavMoveStatus(403)).assertTrue();
      expect(isRetryableWebDavMoveStatus(409)).assertTrue();
      expect(isRetryableWebDavMoveStatus(423)).assertTrue();
      expect(isRetryableWebDavMoveStatus(429)).assertTrue();
      expect(isRetryableWebDavMoveStatus(500)).assertTrue();
      expect(isRetryableWebDavMoveStatus(401)).assertFalse();
      expect(isRetryableWebDavMoveStatus(404)).assertFalse();
      expect(isRetryableWebDavMoveStatus(405)).assertFalse();
      expect(isRetryableWebDavMoveStatus(412)).assertFalse();
      expect(isRetryableWebDavMoveStatus(201)).assertFalse();
      expect(webDavMoveRetryDelayMs(0)).assertEqual(300);
      expect(webDavMoveRetryDelayMs(1)).assertEqual(1000);
    });

    it('retries_only_transient_errors_with_limited_attempts', 0, () => {
      expect(isRetryableNasUploadErrorKind(NasErrorKind.NETWORK)).assertTrue();
      expect(isRetryableNasUploadErrorKind(NasErrorKind.TIMEOUT)).assertTrue();
      expect(isRetryableNasUploadErrorKind(NasErrorKind.AUTH)).assertFalse();
      expect(isRetryableNasUploadErrorKind(NasErrorKind.TLS)).assertFalse();
      expect(isRetryableNasUploadErrorKind(NasErrorKind.CANCELLED)).assertFalse();
      expect(isRetryableNasUploadErrorKind(NasErrorKind.PROTOCOL)).assertFalse();
      expect(shouldRetryNasUpload(NasErrorKind.NETWORK, 0, 2)).assertTrue();
      expect(shouldRetryNasUpload(NasErrorKind.NETWORK, 1, 2)).assertTrue();
      expect(shouldRetryNasUpload(NasErrorKind.NETWORK, 2, 2)).assertFalse();
      expect(shouldRetryNasUpload(NasErrorKind.AUTH, 0, 2)).assertFalse();
      expect(nasUploadRetryDelayMs(0)).assertEqual(500);
      expect(nasUploadRetryDelayMs(1)).assertEqual(1500);
      expect(nasUploadRetryDelayMs(2)).assertEqual(1500);
    });

    it('follows_only_same_origin_307_308_redirects', 0, () => {
      expect(MAX_WEBDAV_PUT_REDIRECTS).assertEqual(3);
      expect(isFollowablePutRedirect(307)).assertTrue();
      expect(isFollowablePutRedirect(308)).assertTrue();
      expect(isFollowablePutRedirect(301)).assertFalse();
      expect(isFollowablePutRedirect(302)).assertFalse();
      expect(isFollowablePutRedirect(303)).assertFalse();
      expect(isFollowablePutRedirect(200)).assertFalse();

      const base: string = 'http://192.168.3.14:18081/dir/song%20a.flac';
      expect(resolveSameOriginRedirect(base, '/stored/a.flac'))
        .assertEqual('http://192.168.3.14:18081/stored/a.flac');
      expect(resolveSameOriginRedirect(base, 'moved.flac'))
        .assertEqual('http://192.168.3.14:18081/dir/moved.flac');
      expect(resolveSameOriginRedirect(base, '../moved/a.flac'))
        .assertEqual('http://192.168.3.14:18081/moved/a.flac');
      expect(resolveSameOriginRedirect(base, 'http://192.168.3.14:18081/abs/a.flac'))
        .assertEqual('http://192.168.3.14:18081/abs/a.flac');
      expect(resolveSameOriginRedirect(base, '//192.168.3.14:18081/net/a.flac'))
        .assertEqual('http://192.168.3.14:18081/net/a.flac');
      expect(resolveSameOriginRedirect(base, '?token=1'))
        .assertEqual('http://192.168.3.14:18081/dir/song%20a.flac?token=1');
      expect(resolveSameOriginRedirect(base, 'https://192.168.3.14:18081/a.flac')).assertEqual('');
      expect(resolveSameOriginRedirect(base, 'http://192.168.3.14:18082/a.flac')).assertEqual('');
      expect(resolveSameOriginRedirect(base, 'http://localhost:18081/a.flac')).assertEqual('');
      expect(resolveSameOriginRedirect(base, '')).assertEqual('');
      expect(resolveSameOriginRedirect(base, 'javascript:alert(1)')).assertEqual('');
      expect(resolveSameOriginRedirect('not-a-url', '/a')).assertEqual('');
      expect(resolveSameOriginRedirect('http://example.com/a', 'http://example.com:80/b'))
        .assertEqual('http://example.com:80/b');
    });
  });
}
