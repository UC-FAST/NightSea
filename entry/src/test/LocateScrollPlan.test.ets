import { describe, expect, it } from '@ohos/hypium';
import { LOCATE_MIN_SPAN, LocateScrollPlan, planLocateScroll } from '../main/ets/common/library/LocateScrollPlan';
import { sameStringArray } from '../main/ets/common/library/LibraryIndexLetters';

export default function locateScrollPlanTest() {
  describe('locate_scroll_plan', () => {
    it('nearby_target_scrolls_smoothly_without_pre_jump', 0, () => {
      expect(planLocateScroll(30, 0, 23, 150).preJumpIndex).assertEqual(-1);
      expect(planLocateScroll(47, 0, 23, 150).preJumpIndex).assertEqual(-1);
      expect(planLocateScroll(10, 30, 53, 150).preJumpIndex).assertEqual(-1);
      expect(planLocateScroll(6, 30, 53, 150).preJumpIndex).assertEqual(-1);
    });

    it('far_below_pre_jumps_one_screen_before_target', 0, () => {
      const plan: LocateScrollPlan = planLocateScroll(140, 0, 23, 150);
      expect(plan.preJumpIndex).assertEqual(116);
      expect(plan.preJumpAlignEnd).assertFalse();
      expect(planLocateScroll(48, 0, 23, 150).preJumpIndex).assertEqual(24);
    });

    it('far_above_pre_jumps_one_screen_after_target', 0, () => {
      const plan: LocateScrollPlan = planLocateScroll(5, 120, 143, 150);
      expect(plan.preJumpIndex).assertEqual(29);
      expect(plan.preJumpAlignEnd).assertTrue();
    });

    it('clamps_pre_jump_to_list_bounds', 0, () => {
      const up: LocateScrollPlan = planLocateScroll(145, 400, 403, 150);
      expect(up.preJumpIndex).assertEqual(149);
      expect(up.preJumpAlignEnd).assertTrue();
    });

    it('unknown_or_tiny_range_uses_min_span', 0, () => {
      expect(planLocateScroll(LOCATE_MIN_SPAN * 2 - 1, -1, -1, 100).preJumpIndex).assertEqual(-1);
      expect(planLocateScroll(LOCATE_MIN_SPAN * 2, -1, -1, 100).preJumpIndex).assertEqual(LOCATE_MIN_SPAN);
      expect(planLocateScroll(30, 0, 0, 100).preJumpIndex).assertEqual(30 - LOCATE_MIN_SPAN);
    });

    it('same_string_array_compares_content_in_order', 0, () => {
      const letters: string[] = ['A', 'B'];
      expect(sameStringArray(letters, letters)).assertTrue();
      expect(sameStringArray(['A', 'B'], ['A', 'B'])).assertTrue();
      expect(sameStringArray(['A', 'B'], ['B', 'A'])).assertFalse();
      expect(sameStringArray(['A'], ['A', 'B'])).assertFalse();
      expect(sameStringArray([], [])).assertTrue();
    });

    it('invalid_target_has_no_pre_jump', 0, () => {
      expect(planLocateScroll(-1, 0, 23, 150).preJumpIndex).assertEqual(-1);
      expect(planLocateScroll(150, 0, 23, 150).preJumpIndex).assertEqual(-1);
      expect(planLocateScroll(3, 0, 23, 0).preJumpIndex).assertEqual(-1);
    });
  });
}
