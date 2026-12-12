import { describe, expect, it } from '@ohos/hypium';
import {
  exceedsRangeLimit, isRangeStatusAccepted, rangeLength
} from '../main/ets/service/webdav/RangeReadPolicy';

export default function rangeReadPolicyTest() {
  describe('range_read_policy', () => {
    it('computes_inclusive_range_length', 0, () => {
      expect(rangeLength(0, 524287)).assertEqual(524288);
      expect(rangeLength(10, 10)).assertEqual(1);
      expect(rangeLength(5, 4)).assertEqual(0);
      expect(rangeLength(-1, 10)).assertEqual(0);
    });

    it('accepts_partial_content_or_start_zero_full_response', 0, () => {
      expect(isRangeStatusAccepted(206, 10)).assertTrue();
      expect(isRangeStatusAccepted(200, 0)).assertTrue();
      expect(isRangeStatusAccepted(200, 10)).assertFalse();
      expect(isRangeStatusAccepted(416, 0)).assertFalse();
    });

    it('detects_chunk_overflow', 0, () => {
      expect(exceedsRangeLimit(100, 100, 200)).assertFalse();
      expect(exceedsRangeLimit(101, 100, 200)).assertTrue();
      expect(exceedsRangeLimit(0, 1, 0)).assertTrue();
    });
  });
}
