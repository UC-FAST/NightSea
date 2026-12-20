import { describe, expect, it } from '@ohos/hypium';
import {
  PLAYER_DISMISS_SWIPE_CLOSE_DISTANCE_VP, PLAYER_DISMISS_SWIPE_CLOSE_VELOCITY_VP_S, resolvePlayerDismissSwipe
} from '../main/ets/common/PlayerDismissRules';

export default function playerDismissRulesTest() {
  describe('player_dismiss_rules', () => {
    it('commits_by_distance_or_velocity', 0, () => {
      expect(resolvePlayerDismissSwipe(PLAYER_DISMISS_SWIPE_CLOSE_DISTANCE_VP, 0)).assertTrue();
      expect(resolvePlayerDismissSwipe(PLAYER_DISMISS_SWIPE_CLOSE_DISTANCE_VP - 1, 0)).assertFalse();
      expect(resolvePlayerDismissSwipe(10, PLAYER_DISMISS_SWIPE_CLOSE_VELOCITY_VP_S)).assertTrue();
      expect(resolvePlayerDismissSwipe(10, PLAYER_DISMISS_SWIPE_CLOSE_VELOCITY_VP_S - 1)).assertFalse();
      expect(resolvePlayerDismissSwipe(120, 0)).assertTrue();
      expect(resolvePlayerDismissSwipe(0, 0)).assertFalse();
    });

    it('ignores_invalid_values_and_small_swipe', 0, () => {
      expect(resolvePlayerDismissSwipe(Number.NaN, Number.NaN)).assertFalse();
      expect(resolvePlayerDismissSwipe(20, 500)).assertFalse();
      expect(resolvePlayerDismissSwipe(63.9, 999)).assertFalse();
      expect(resolvePlayerDismissSwipe(100, Number.NaN)).assertTrue();
    });
  });
}
