import { describe, expect, it } from '@ohos/hypium';
import { LibraryShuffle, pickShuffleStartIndex } from '../main/ets/viewmodel/LibraryShuffle';

export default function libraryShuffleTest() {
  describe('LibraryShuffle', () => {
    it('rebuilds_for_total_and_ignores_unplayable', 0, () => {
      const shuffle: LibraryShuffle = new LibraryShuffle();
      shuffle.rebuild(4, 1);
      const played: number = shuffle.stepIndex(1, 4, 1, (index: number): boolean => index !== 2);
      expect(played >= 0 && played !== 1).assertTrue();
    });

    it('peeks_without_moving_cursor', 0, () => {
      const shuffle: LibraryShuffle = new LibraryShuffle();
      shuffle.rebuild(3, 0);
      const first: number = shuffle.peekIndex(1, 3, 0, (index: number): boolean => true);
      const second: number = shuffle.peekIndex(1, 3, 0, (index: number): boolean => true);
      expect(first).assertEqual(second);
    });

    it('returns_minus_one_when_nothing_playable', 0, () => {
      const shuffle: LibraryShuffle = new LibraryShuffle();
      shuffle.rebuild(3, 0);
      expect(shuffle.stepIndex(1, 3, 0, (index: number): boolean => false)).assertEqual(-1);
      expect(shuffle.peekIndex(1, 3, 0, (index: number): boolean => false)).assertEqual(-1);
    });

    it('rebuilds_after_invalidate_or_total_change', 0, () => {
      const shuffle: LibraryShuffle = new LibraryShuffle();
      shuffle.rebuild(3, 0);
      shuffle.invalidate();
      const index: number = shuffle.stepIndex(1, 3, 0, (value: number): boolean => true);
      expect(index >= 0 && index < 3).assertTrue();
      const changed: number = shuffle.peekIndex(1, 2, 0, (value: number): boolean => true);
      expect(changed >= 0 && changed < 2).assertTrue();
    });

    it('stepping_from_no_current_matches_peek', 0, () => {
      const shuffle: LibraryShuffle = new LibraryShuffle();
      shuffle.rebuild(5, -1);
      const prevPeek: number = shuffle.peekIndex(-1, 5, -1, (value: number): boolean => true);
      const prevStep: number = shuffle.stepIndex(-1, 5, -1, (value: number): boolean => true);
      expect(prevStep).assertEqual(prevPeek);
      const nextPeek: number = shuffle.peekIndex(1, 5, -1, (value: number): boolean => true);
      const nextStep: number = shuffle.stepIndex(1, 5, -1, (value: number): boolean => true);
      expect(nextStep).assertEqual(nextPeek);
    });

    it('picks_shuffle_start_from_random_roll_and_wraps', 0, () => {
      expect(pickShuffleStartIndex([], 0.3)).assertEqual(-1);
      expect(pickShuffleStartIndex([false, false], 0.3)).assertEqual(-1);
      expect(pickShuffleStartIndex([false, true, true], 0)).assertEqual(1);
      expect(pickShuffleStartIndex([false, true, true], 0.4)).assertEqual(1);
      expect(pickShuffleStartIndex([false, true, true], 0.9)).assertEqual(2);
      expect(pickShuffleStartIndex([false, false, true], 0.2)).assertEqual(2);
      expect(pickShuffleStartIndex([true, true], 1)).assertEqual(0);
      expect(pickShuffleStartIndex([false, true], -1)).assertEqual(1);
    });

    it('peeks_relative_multiple_steps_without_moving_cursor', 0, () => {
      const shuffle: LibraryShuffle = new LibraryShuffle();
      shuffle.rebuild(5, 2);
      const all: (index: number) => boolean = (index: number): boolean => true;
      const nextOne: number = shuffle.peekRelativeIndex(2, 1, 5, all);
      const nextTwo: number = shuffle.peekRelativeIndex(2, 2, 5, all);
      const backOne: number = shuffle.peekRelativeIndex(2, -1, 5, all);
      expect(nextOne === shuffle.peekIndex(1, 5, 2, all)).assertTrue();
      expect(backOne === shuffle.peekIndex(-1, 5, 2, all)).assertTrue();
      expect(nextTwo === shuffle.peekRelativeIndex(nextOne, 1, 5, all)).assertTrue();
      expect(shuffle.peekRelativeIndex(2, 5, 5, all)).assertEqual(2);
      expect(shuffle.peekIndex(1, 5, 2, all)).assertEqual(nextOne);
      expect(shuffle.peekRelativeIndex(2, 0, 5, all)).assertEqual(-1);
    });

    it('peeks_relative_skipping_unplayable_indices', 0, () => {
      const shuffle: LibraryShuffle = new LibraryShuffle();
      shuffle.rebuild(4, 1);
      const playable: (index: number) => boolean = (index: number): boolean => index !== 2;
      const first: number = shuffle.peekRelativeIndex(1, 1, 4, playable);
      expect(first >= 0 && first !== 2).assertTrue();
      const second: number = shuffle.peekRelativeIndex(1, 2, 4, playable);
      expect(second >= 0 && second !== 2).assertTrue();
      expect(shuffle.peekRelativeIndex(1, 1, 4, (value: number): boolean => false)).assertEqual(-1);
    });
  });
}
