import { describe, expect, it } from '@ohos/hypium';
import { collectNewBlockedIds } from '../main/ets/viewmodel/controllers/BlocklistBatchRules';

export default function blocklistBatchRulesTest() {
  describe('collectNewBlockedIds', () => {
    it('keeps_order_and_skips_existing_duplicates_and_empty', 0, () => {
      const current: string[] = ['a', 'b'];
      const candidates: string[] = ['', 'c', 'a', 'd', 'c', '', 'b'];
      const result: string[] = collectNewBlockedIds(current, candidates);
      expect(result.join(',')).assertEqual('c,d');
      expect(current.join(',')).assertEqual('a,b');
    });

    it('returns_empty_when_all_blocked_or_empty', 0, () => {
      expect(collectNewBlockedIds(['a'], ['a', '']).length).assertEqual(0);
      expect(collectNewBlockedIds([], []).length).assertEqual(0);
    });

    it('dedupes_candidates_when_current_is_empty', 0, () => {
      const result: string[] = collectNewBlockedIds([], ['x', 'x', 'y']);
      expect(result.join(',')).assertEqual('x,y');
    });
  });
}
