import { describe, expect, it } from '@ohos/hypium';
import {
  NasTransferResult,
  nasUploadCompletedCount,
  resolveNasDownloadResult,
  resolveNasUploadResult
} from '../main/ets/service/NasTransferRules';

export default function nasTransferRulesTest() {
  describe('nas_transfer_rules', () => {
    it('upload_completed_count_adds_carried_and_clamps', 0, () => {
      expect(nasUploadCompletedCount(2, 1, 1, 5)).assertEqual(4);
      expect(nasUploadCompletedCount(4, 4, 5, 5)).assertEqual(5);
      expect(nasUploadCompletedCount(0, 0, -1, 3)).assertEqual(0);
    });

    it('upload_result_maps_done_partial_failed_cancelled', 0, () => {
      expect(resolveNasUploadResult(2, 0, false)).assertEqual(NasTransferResult.DONE);
      expect(resolveNasUploadResult(2, 1, false)).assertEqual(NasTransferResult.PARTIAL);
      expect(resolveNasUploadResult(0, 1, false)).assertEqual(NasTransferResult.FAILED);
      expect(resolveNasUploadResult(2, 1, true)).assertEqual(NasTransferResult.CANCELLED);
    });

    it('download_result_maps_done_partial_failed_cancelled', 0, () => {
      expect(resolveNasDownloadResult(2, 0, false)).assertEqual(NasTransferResult.DONE);
      expect(resolveNasDownloadResult(2, 1, false)).assertEqual(NasTransferResult.PARTIAL);
      expect(resolveNasDownloadResult(0, 1, false)).assertEqual(NasTransferResult.FAILED);
      expect(resolveNasDownloadResult(1, 2, true)).assertEqual(NasTransferResult.CANCELLED);
    });
  });
}
