import { describe, expect, it } from '@ohos/hypium';
import {
  clampSwipeOffset, CoverSwipeScrubState, PLAYER_COVER_SWIPE_COMMIT_RATIO, resolveCoverSwipeScrub,
  resolveSwipeStep, SWIPE_COMMIT_RATIO, SWIPE_MIN_THRESHOLD, swipeCommitThreshold, swipeDirectionFor
} from '../main/ets/common/SwipeCommitRules';

export default function swipeCommitRulesTest() {
  describe('swipe_commit_rules', () => {
    it('uses_minimum_threshold_for_small_or_invalid_span', 0, () => {
      expect(swipeCommitThreshold(0)).assertEqual(SWIPE_MIN_THRESHOLD);
      expect(swipeCommitThreshold(-10)).assertEqual(SWIPE_MIN_THRESHOLD);
      expect(swipeCommitThreshold(Number.NaN)).assertEqual(SWIPE_MIN_THRESHOLD);
      expect(swipeCommitThreshold(40)).assertEqual(SWIPE_MIN_THRESHOLD);
    });

    it('applies_mini_player_ratio_to_cover_span', 0, () => {
      const threshold: number = swipeCommitThreshold(300);
      expect(Math.abs(threshold - 117) < 0.000001).assertTrue();
      expect(swipeCommitThreshold(60)).assertEqual(SWIPE_MIN_THRESHOLD);
      const hundred: number = swipeCommitThreshold(100);
      expect(hundred > 38.99 && hundred < 39.01).assertTrue();
    });

    it('clamps_offsets_and_resolves_direction_and_step', 0, () => {
      expect(clampSwipeOffset(-500, 300)).assertEqual(-300);
      expect(clampSwipeOffset(500, 300)).assertEqual(300);
      expect(clampSwipeOffset(-80, 300)).assertEqual(-80);
      expect(clampSwipeOffset(20, 0)).assertEqual(0);
      expect(clampSwipeOffset(Number.NaN, 300)).assertEqual(0);
      expect(swipeDirectionFor(-10)).assertEqual(1);
      expect(swipeDirectionFor(10)).assertEqual(-1);
      expect(swipeDirectionFor(0)).assertEqual(0);
      const threshold: number = swipeCommitThreshold(300);
      expect(resolveSwipeStep(-threshold, 300)).assertEqual(1);
      expect(resolveSwipeStep(threshold, 300)).assertEqual(-1);
      expect(resolveSwipeStep(-threshold + 0.01, 300)).assertEqual(0);
      expect(resolveSwipeStep(threshold - 0.01, 300)).assertEqual(0);
      expect(resolveSwipeStep(-500, 0)).assertEqual(0);
    });

    it('applies_player_cover_ratio_to_cover_span', 0, () => {
      const ratio: number = PLAYER_COVER_SWIPE_COMMIT_RATIO;
      const threshold: number = swipeCommitThreshold(300, ratio);
      expect(Math.abs(threshold - 78) < 0.000001).assertTrue();
      expect(swipeCommitThreshold(90, ratio)).assertEqual(SWIPE_MIN_THRESHOLD);
      expect(swipeCommitThreshold(0, ratio)).assertEqual(SWIPE_MIN_THRESHOLD);
      const fallbackZero: number = swipeCommitThreshold(300, 0);
      expect(Math.abs(fallbackZero - 117) < 0.000001).assertTrue();
      const fallbackNaN: number = swipeCommitThreshold(300, Number.NaN);
      expect(Math.abs(fallbackNaN - 117) < 0.000001).assertTrue();
      const defaultThreshold: number = swipeCommitThreshold(300);
      expect(Math.abs(defaultThreshold - 117) < 0.000001).assertTrue();
    });

    it('resolves_player_cover_swipe_step_at_26_percent', 0, () => {
      const ratio: number = PLAYER_COVER_SWIPE_COMMIT_RATIO;
      expect(resolveSwipeStep(-78, 300, ratio)).assertEqual(1);
      expect(resolveSwipeStep(78, 300, ratio)).assertEqual(-1);
      expect(resolveSwipeStep(-77.99, 300, ratio)).assertEqual(0);
      expect(resolveSwipeStep(77.99, 300, ratio)).assertEqual(0);
      expect(resolveSwipeStep(Number.NaN, 300, ratio)).assertEqual(0);
      expect(resolveSwipeStep(78, 0, ratio)).assertEqual(0);
    });

    it('resolves_infinite_cover_scrub_with_1to1_offset', 0, () => {
      const ratio: number = PLAYER_COVER_SWIPE_COMMIT_RATIO;
      const empty: CoverSwipeScrubState = resolveCoverSwipeScrub(0, 300, ratio);
      expect(empty.direction).assertEqual(0);
      expect(empty.passedSteps).assertEqual(0);
      expect(empty.visualOffsetX).assertEqual(0);
      expect(empty.commitSteps).assertEqual(0);
      expect(resolveCoverSwipeScrub(Number.NaN, 300, ratio).commitSteps).assertEqual(0);
      expect(resolveCoverSwipeScrub(-120, 0, ratio).commitSteps).assertEqual(0);
      expect(resolveCoverSwipeScrub(-120, -10, ratio).commitSteps).assertEqual(0);

      const below: CoverSwipeScrubState = resolveCoverSwipeScrub(-77.99, 300, ratio);
      expect(below.direction).assertEqual(1);
      expect(below.passedSteps).assertEqual(0);
      expect(below.previewSelected).assertFalse();
      expect(below.commitSteps).assertEqual(0);
      expect(Math.abs(below.visualOffsetX + 77.99) < 0.000001).assertTrue();

      const selected: CoverSwipeScrubState = resolveCoverSwipeScrub(-78, 300, ratio);
      expect(selected.passedSteps).assertEqual(0);
      expect(selected.previewSelected).assertTrue();
      expect(selected.commitSteps).assertEqual(1);
      expect(Math.abs(selected.visualOffsetX + 78) < 0.000001).assertTrue();

      const oneFull: CoverSwipeScrubState = resolveCoverSwipeScrub(-300, 300, ratio);
      expect(oneFull.direction).assertEqual(1);
      expect(oneFull.passedSteps).assertEqual(1);
      expect(oneFull.remainder).assertEqual(0);
      expect(oneFull.previewSelected).assertFalse();
      expect(oneFull.visualOffsetX).assertEqual(0);
      expect(oneFull.commitSteps).assertEqual(1);

      const second: CoverSwipeScrubState = resolveCoverSwipeScrub(-378, 300, ratio);
      expect(second.passedSteps).assertEqual(1);
      expect(second.previewSelected).assertTrue();
      expect(second.commitSteps).assertEqual(2);

      const third: CoverSwipeScrubState = resolveCoverSwipeScrub(-690, 300, ratio);
      expect(third.passedSteps).assertEqual(2);
      expect(third.previewSelected).assertTrue();
      expect(third.commitSteps).assertEqual(3);
      expect(Math.abs(third.visualOffsetX + 90) < 0.000001).assertTrue();

      const prev: CoverSwipeScrubState = resolveCoverSwipeScrub(378, 300, ratio);
      expect(prev.direction).assertEqual(-1);
      expect(prev.passedSteps).assertEqual(1);
      expect(prev.previewSelected).assertTrue();
      expect(prev.commitSteps).assertEqual(-2);
      expect(Math.abs(prev.visualOffsetX - 78) < 0.000001).assertTrue();
    });

    it('resolves_mini_cover_scrub_threshold_and_multi_steps', 0, () => {
      const span: number = 44;
      const ratio: number = SWIPE_COMMIT_RATIO;
      expect(resolveCoverSwipeScrub(-23.9, span, ratio).previewSelected).assertFalse();
      expect(resolveCoverSwipeScrub(-23.9, span, ratio).commitSteps).assertEqual(0);
      const first: CoverSwipeScrubState = resolveCoverSwipeScrub(-24, span, ratio);
      expect(first.previewSelected).assertTrue();
      expect(first.commitSteps).assertEqual(1);
      const full: CoverSwipeScrubState = resolveCoverSwipeScrub(-44, span, ratio);
      expect(full.passedSteps).assertEqual(1);
      expect(full.previewSelected).assertFalse();
      expect(full.commitSteps).assertEqual(1);
      const second: CoverSwipeScrubState = resolveCoverSwipeScrub(-68, span, ratio);
      expect(second.passedSteps).assertEqual(1);
      expect(second.previewSelected).assertTrue();
      expect(second.commitSteps).assertEqual(2);
    });
  });
}
