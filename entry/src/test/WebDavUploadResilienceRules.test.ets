import { describe, expect, it } from '@ohos/hypium';
import { WebDavErrorKind } from '../main/ets/model/WebDavConnection';
import { shouldCleanupCancelledPut } from '../main/ets/service/webdav/WebDavUploadCleanupRules';
import {
  isRetryableWebDavUploadKind,
  shouldRetryWebDavUpload,
  webDavUploadRetryDelayMs
} from '../main/ets/service/webdav/WebDavRetryRules';
import {
  isFollowablePutRedirect,
  MAX_WEBDAV_PUT_REDIRECTS,
  resolveSameOriginRedirect
} from '../main/ets/service/webdav/WebDavRedirectRules';

export default function webDavUploadResilienceRulesTest() {
  describe('webdav_upload_resilience_rules', () => {
    it('decides_cleanup_only_for_started_incomplete_cancelled_put', 0, () => {
      expect(shouldCleanupCancelledPut(true, false, false)).assertTrue();
      expect(shouldCleanupCancelledPut(false, false, false)).assertFalse();
      expect(shouldCleanupCancelledPut(true, true, false)).assertFalse();
      expect(shouldCleanupCancelledPut(true, false, true)).assertFalse();
    });

    it('retries_only_transient_errors_with_limited_attempts', 0, () => {
      expect(isRetryableWebDavUploadKind(WebDavErrorKind.NETWORK)).assertTrue();
      expect(isRetryableWebDavUploadKind(WebDavErrorKind.TIMEOUT)).assertTrue();
      expect(isRetryableWebDavUploadKind(WebDavErrorKind.AUTH)).assertFalse();
      expect(isRetryableWebDavUploadKind(WebDavErrorKind.TLS)).assertFalse();
      expect(isRetryableWebDavUploadKind(WebDavErrorKind.CANCELLED)).assertFalse();
      expect(isRetryableWebDavUploadKind(WebDavErrorKind.PROTOCOL)).assertFalse();
      expect(shouldRetryWebDavUpload(WebDavErrorKind.NETWORK, 0, 2)).assertTrue();
      expect(shouldRetryWebDavUpload(WebDavErrorKind.NETWORK, 1, 2)).assertTrue();
      expect(shouldRetryWebDavUpload(WebDavErrorKind.NETWORK, 2, 2)).assertFalse();
      expect(shouldRetryWebDavUpload(WebDavErrorKind.AUTH, 0, 2)).assertFalse();
      expect(webDavUploadRetryDelayMs(0)).assertEqual(500);
      expect(webDavUploadRetryDelayMs(1)).assertEqual(1500);
      expect(webDavUploadRetryDelayMs(2)).assertEqual(1500);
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
