import { describe, expect, it } from '@ohos/hypium';
import { durationScore } from '../main/ets/common/MatchScoring';

export default function matchScoringTest() {
  describe('durationScore', () => {
    it('scores_exact_window', 0, () => {
      expect(durationScore(-1)).assertEqual(30);
      expect(durationScore(0)).assertEqual(30);
      expect(durationScore(2)).assertEqual(30);
    });

    it('scores_close_window', 0, () => {
      expect(durationScore(3)).assertEqual(15);
      expect(durationScore(5)).assertEqual(15);
    });

    it('scores_loose_window', 0, () => {
      expect(durationScore(6)).assertEqual(5);
      expect(durationScore(10)).assertEqual(5);
    });

    it('scores_neutral_window', 0, () => {
      expect(durationScore(11)).assertEqual(0);
      expect(durationScore(30)).assertEqual(0);
    });

    it('penalizes_far_window', 0, () => {
      expect(durationScore(31)).assertEqual(-20);
    });
  });
}
