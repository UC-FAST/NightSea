import { describe, expect, it } from '@ohos/hypium';
import { sameArrayItems, shuffledCopy } from '../main/ets/common/ArrayUtils';

export default function arrayUtilsTest() {
  describe('array_utils', () => {
    it('shuffles_deterministically_with_injected_random', 0, () => {
      const source: number[] = [1, 2, 3, 4];
      const result: number[] = shuffledCopy(source, (): number => 0);
      expect(source).assertDeepEquals([1, 2, 3, 4]);
      expect(result).assertDeepEquals([2, 3, 4, 1]);
    });

    it('handles_empty_and_single_item_shuffle', 0, () => {
      expect(shuffledCopy([], (): number => 0)).assertDeepEquals([]);
      expect(shuffledCopy([7], (): number => 0)).assertDeepEquals([7]);
    });

    it('compares_arrays_in_order', 0, () => {
      const shared: string[] = ['a', 'b'];
      expect(sameArrayItems(shared, shared)).assertTrue();
      expect(sameArrayItems(['a', 'b'], ['a', 'b'])).assertTrue();
      expect(sameArrayItems(['a', 'b'], ['b', 'a'])).assertFalse();
      expect(sameArrayItems(['a'], ['a', 'b'])).assertFalse();
    });
  });
}
