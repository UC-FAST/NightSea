import { describe, expect, it } from '@ohos/hypium';
import { durationScore } from '../main/ets/common/LyricsMatchScoring';

export default function matchScoringTest() {
  describe('durationScore', () => {
    it('scores_every_duration_window', 0, () => {
      const diffs: number[] = [-1, 0, 2, 3, 5, 6, 10, 11, 30, 31];
      const scores: number[] = [30, 30, 30, 15, 15, 5, 5, 0, 0, -20];
      for (let i = 0; i < diffs.length; i++) {
        expect(durationScore(diffs[i])).assertEqual(scores[i]);
      }
    });
  });
}
