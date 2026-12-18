import { describe, expect, it } from '@ohos/hypium';
import { progressRatio } from '../main/ets/common/ProgressRatio';

export default function progressRatioTest() {
  describe('progress_ratio', () => {
    it('invalid_total_returns_zero', 0, () => {
      expect(progressRatio(500, 0)).assertEqual(0);
      expect(progressRatio(500, -1)).assertEqual(0);
      expect(progressRatio(500, NaN)).assertEqual(0);
    });

    it('invalid_value_returns_zero', 0, () => {
      expect(progressRatio(NaN, 1000)).assertEqual(0);
      expect(progressRatio(-50, 1000)).assertEqual(0);
    });

    it('clamps_and_scales', 0, () => {
      expect(progressRatio(0, 1000)).assertEqual(0);
      expect(progressRatio(500, 1000)).assertEqual(0.5);
      expect(progressRatio(1000, 1000)).assertEqual(1);
      expect(progressRatio(2000, 1000)).assertEqual(1);
      expect(progressRatio(0, 0)).assertEqual(0);
    });
  });
}
