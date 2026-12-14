import { describe, expect, it } from '@ohos/hypium';
import {
  isLocalStorageShort,
  requiredDownloadBytes,
  shouldRecheckStorage,
  STORAGE_SAFETY_BYTES
} from '../main/ets/viewmodel/controllers/CloudTransferRules';

export default function cloudTransferRulesTest() {
  describe('cloud_transfer_rules', () => {
    it('required_bytes_adds_safety_margin', 0, () => {
      expect(requiredDownloadBytes(1000)).assertEqual(1000 + STORAGE_SAFETY_BYTES);
      expect(STORAGE_SAFETY_BYTES).assertEqual(32 * 1024 * 1024);
    });

    it('required_bytes_clamps_negative_size', 0, () => {
      expect(requiredDownloadBytes(-5)).assertEqual(STORAGE_SAFETY_BYTES);
    });

    it('storage_short_only_when_known_and_below_required', 0, () => {
      expect(isLocalStorageShort(99, 100)).assertTrue();
      expect(isLocalStorageShort(100, 100)).assertFalse();
      expect(isLocalStorageShort(0, 100)).assertTrue();
      expect(isLocalStorageShort(-1, 100)).assertFalse();
    });

    it('storage_recheck_every_fifth_attempt', 0, () => {
      expect(shouldRecheckStorage(0)).assertFalse();
      expect(shouldRecheckStorage(3)).assertFalse();
      expect(shouldRecheckStorage(4)).assertTrue();
      expect(shouldRecheckStorage(9)).assertTrue();
      expect(shouldRecheckStorage(10)).assertFalse();
    });
  });
}
