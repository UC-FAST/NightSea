import { describe, expect, it } from '@ohos/hypium';
import { isMassMissing } from '../main/ets/common/MissingSongPolicy';

const MIN_COUNT: number = 5;
const RATIO: number = 0.9;

export default function missingSongsTest() {
  describe('isMassMissing', () => {
    it('requires_min_count_and_ratio', 0, () => {
      const missing: number[] = [4, 0, 4, 5, 9];
      const total: number[] = [4, 0, 10, 6, 10];
      const expected: boolean[] = [true, true, false, false, true];
      for (let i = 0; i < missing.length; i++) {
        expect(isMassMissing(missing[i], total[i], MIN_COUNT, RATIO)).assertEqual(expected[i]);
      }
    });
  });
}
