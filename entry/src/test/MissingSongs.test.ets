import { describe, expect, it } from '@ohos/hypium';
import { isMassMissing } from '../main/ets/common/MissingSongs';

const MIN_COUNT: number = 5;
const RATIO: number = 0.9;

export default function missingSongsTest() {
  describe('isMassMissing', () => {
    it('treats_all_missing_as_mass', 0, () => {
      expect(isMassMissing(4, 4, MIN_COUNT, RATIO)).assertTrue();
    });

    it('treats_zero_total_as_mass', 0, () => {
      expect(isMassMissing(0, 0, MIN_COUNT, RATIO)).assertTrue();
    });

    it('requires_min_count_and_ratio', 0, () => {
      expect(isMassMissing(4, 10, MIN_COUNT, RATIO)).assertFalse();
      expect(isMassMissing(5, 6, MIN_COUNT, RATIO)).assertFalse();
      expect(isMassMissing(9, 10, MIN_COUNT, RATIO)).assertTrue();
    });
  });
}
