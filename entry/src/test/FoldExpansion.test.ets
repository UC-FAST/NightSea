import { describe, expect, it } from '@ohos/hypium';
import { isFoldFullyExpanded } from '../main/ets/common/FoldExpansion';

export default function foldExpansionTest() {
  describe('fold_expansion', () => {
    it('treats_expanded_and_triple_expanded_as_fully_expanded', 0, () => {
      expect(isFoldFullyExpanded(1)).assertTrue();
      expect(isFoldFullyExpanded(11)).assertTrue();
    });

    it('treats_folded_and_half_folded_as_not_expanded', 0, () => {
      expect(isFoldFullyExpanded(0)).assertFalse();
      expect(isFoldFullyExpanded(2)).assertFalse();
      expect(isFoldFullyExpanded(3)).assertFalse();
      expect(isFoldFullyExpanded(12)).assertFalse();
      expect(isFoldFullyExpanded(13)).assertFalse();
      expect(isFoldFullyExpanded(21)).assertFalse();
      expect(isFoldFullyExpanded(22)).assertFalse();
      expect(isFoldFullyExpanded(23)).assertFalse();
    });
  });
}
