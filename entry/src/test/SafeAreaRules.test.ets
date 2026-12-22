import { describe, expect, it } from '@ohos/hypium';
import { safeAreaEdgeVp } from '../main/ets/common/SafeAreaRules';

export default function safeAreaRulesTest() {
  describe('safe_area_rules', () => {
    it('uses_visible_positive_edge_in_vp', 0, () => {
      expect(safeAreaEdgeVp(true, 132, (px: number): number => px / 3)).assertEqual(44);
      expect(safeAreaEdgeVp(true, 24, (px: number): number => px)).assertEqual(24);
    });

    it('ignores_invisible_zero_or_negative_edges', 0, () => {
      expect(safeAreaEdgeVp(false, 132, (px: number): number => px / 3)).assertEqual(0);
      expect(safeAreaEdgeVp(true, 0, (px: number): number => px)).assertEqual(0);
      expect(safeAreaEdgeVp(true, -10, (px: number): number => px)).assertEqual(0);
    });

    it('falls_back_zero_on_invalid_conversion', 0, () => {
      expect(safeAreaEdgeVp(true, 10, (_px: number): number => Number.NaN)).assertEqual(0);
      expect(safeAreaEdgeVp(true, 10, (_px: number): number => 0)).assertEqual(0);
      expect(safeAreaEdgeVp(true, 10, (_px: number): number => -2)).assertEqual(0);
      expect(safeAreaEdgeVp(true, 10, (_px: number): number => {
        throw new Error('convert failed');
      })).assertEqual(0);
    });
  });
}
