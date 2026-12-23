import { describe, expect, it } from '@ohos/hypium';
import { LyricsFollowState } from '../main/ets/common/LyricsFollowState';

export default function lyricsFollowRulesTest() {
  describe('lyrics_follow_state', () => {
    it('becomes_active_recenters_only_on_false_to_true', 0, () => {
      const state: LyricsFollowState = new LyricsFollowState(false);
      expect(state.isActive()).assertFalse();
      expect(state.setActive(true)).assertTrue();
      expect(state.isActive()).assertTrue();
      expect(state.setActive(true)).assertFalse();
      expect(state.setActive(false)).assertFalse();
      expect(state.isActive()).assertFalse();
      expect(state.setActive(true)).assertTrue();
    });

    it('programmatic_scroll_start_without_touch_is_ignored', 0, () => {
      const state: LyricsFollowState = new LyricsFollowState(true);
      expect(state.scrollStart()).assertFalse();
      expect(state.canFollow()).assertTrue();
      expect(state.isUserScrolling()).assertFalse();
      expect(state.scrollStop()).assertFalse();
      expect(state.canFollow()).assertTrue();
    });

    it('deferred_scroll_start_after_touch_release_is_ignored', 0, () => {
      const state: LyricsFollowState = new LyricsFollowState(true);
      state.touchDown();
      expect(state.touchUp()).assertTrue();
      state.resumeFollow();
      expect(state.canFollow()).assertTrue();
      expect(state.scrollStart()).assertFalse();
      expect(state.canFollow()).assertTrue();
      expect(state.isUserScrolling()).assertFalse();
      expect(state.scrollStop()).assertFalse();
    });

    it('touch_scroll_pauses_follow_and_requests_resume', 0, () => {
      const state: LyricsFollowState = new LyricsFollowState(true);
      state.touchDown();
      expect(state.canFollow()).assertFalse();
      expect(state.isUserScrolling()).assertTrue();
      expect(state.scrollStart()).assertTrue();
      expect(state.scrollStop()).assertTrue();
      expect(state.touchUp()).assertTrue();
      state.resumeFollow();
      expect(state.canFollow()).assertTrue();
      expect(state.touchUp()).assertFalse();
    });

    it('inactive_page_never_follows_and_activation_clears_stale_state', 0, () => {
      const inactive: LyricsFollowState = new LyricsFollowState(false);
      expect(inactive.canFollow()).assertFalse();
      inactive.touchDown();
      expect(inactive.isUserScrolling()).assertFalse();
      expect(inactive.scrollStart()).assertFalse();
      expect(inactive.touchUp()).assertFalse();
      expect(inactive.scrollStop()).assertFalse();

      const stale: LyricsFollowState = new LyricsFollowState(true);
      stale.touchDown();
      expect(stale.canFollow()).assertFalse();
      expect(stale.setActive(false)).assertFalse();
      expect(stale.setActive(true)).assertTrue();
      expect(stale.canFollow()).assertTrue();
      expect(stale.isUserScrolling()).assertFalse();
      expect(stale.touchUp()).assertFalse();
    });
  });
}
