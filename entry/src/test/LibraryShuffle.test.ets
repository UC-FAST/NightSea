import { describe, expect, it } from '@ohos/hypium';
import { LibraryShuffle } from '../main/ets/viewmodel/LibraryShuffle';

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
  });
}
