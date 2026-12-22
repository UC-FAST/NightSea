import { describe, expect, it } from '@ohos/hypium';
import {
  isPuraXInnerDisplay,
  shouldAutoRotateOrientation
} from '../main/ets/common/OrientationPolicy';

export default function orientationPolicyTest() {
  describe('orientation_policy', () => {
    it('identifies_purax_inner_display_in_both_orientations', 0, () => {
      expect(isPuraXInnerDisplay(1320, 2120, 480)).assertTrue();
      expect(isPuraXInnerDisplay(2120, 1320, 480)).assertTrue();
    });

    it('rejects_non_purax_screen_sizes', 0, () => {
      expect(isPuraXInnerDisplay(980, 980, 480)).assertFalse();
      expect(isPuraXInnerDisplay(2880, 1920, 480)).assertFalse();
      expect(isPuraXInnerDisplay(2496, 2224, 480)).assertFalse();
    });

    it('disables_rotation_when_purax_screen_size_matches', 0, () => {
      expect(shouldAutoRotateOrientation('phone', true, 1320, 2120, 480)).assertFalse();
      expect(shouldAutoRotateOrientation('phone', false, 1320, 2120, 480)).assertFalse();
      expect(shouldAutoRotateOrientation('tablet', true, 1320, 2120, 480)).assertFalse();
      expect(shouldAutoRotateOrientation('tablet', false, 2120, 1320, 480)).assertFalse();
    });

    it('keeps_tablet_auto_rotation', 0, () => {
      expect(shouldAutoRotateOrientation('tablet', false, 2880, 1920, 320)).assertTrue();
    });

    it('keeps_other_foldables_rotating_only_when_expanded', 0, () => {
      expect(shouldAutoRotateOrientation('phone', true, 2496, 2224, 480)).assertTrue();
      expect(shouldAutoRotateOrientation('phone', false, 2496, 2224, 480)).assertFalse();
    });

    it('keeps_regular_phone_portrait', 0, () => {
      expect(shouldAutoRotateOrientation('phone', false, 1080, 2400, 480)).assertFalse();
    });

    it('falls_back_when_display_metrics_invalid', 0, () => {
      expect(isPuraXInnerDisplay(0, 0, 480)).assertFalse();
      expect(isPuraXInnerDisplay(-1320, 2120, 480)).assertFalse();
      expect(isPuraXInnerDisplay(1320, 2120, 0)).assertFalse();
      expect(isPuraXInnerDisplay(Number.NaN, 2120, 480)).assertFalse();
      expect(shouldAutoRotateOrientation('tablet', false, 0, 0, 0)).assertTrue();
      expect(shouldAutoRotateOrientation('phone', true, 0, 0, 0)).assertTrue();
      expect(shouldAutoRotateOrientation('phone', false, 0, 0, 0)).assertFalse();
    });
  });
}
