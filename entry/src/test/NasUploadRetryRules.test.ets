import { describe, expect, it } from '@ohos/hypium';
import { NasErrorKind } from '../main/ets/model/NasConnection';
import {
  isRetryableNasUploadErrorKind,
  shouldRetryNasUpload,
  nasUploadRetryDelayMs
} from '../main/ets/service/nas/NasUploadRetryRules';

export default function nasUploadRetryRulesTest() {
  describe('nas_upload_retry_rules', () => {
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
  });
}
