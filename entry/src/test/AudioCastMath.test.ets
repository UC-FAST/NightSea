import { describe, expect, it } from '@ohos/hypium';
import {
  CAST_CATEGORY_REMOTE, clampCastStartPosition, isRemoteCastCategory
} from '../main/ets/model/CastMath';

export default function audioCastMathTest() {
  describe('audio_cast_math', () => {
    it('detects_remote_cast_category', 0, () => {
      expect(isRemoteCastCategory(CAST_CATEGORY_REMOTE)).assertTrue();
      expect(isRemoteCastCategory(0)).assertFalse();
      expect(isRemoteCastCategory(8)).assertFalse();
      expect(isRemoteCastCategory(-1)).assertFalse();
    });

    it('clamps_cast_start_position', 0, () => {
      expect(clampCastStartPosition(0, 1000)).assertEqual(0);
      expect(clampCastStartPosition(-5, 1000)).assertEqual(0);
      expect(clampCastStartPosition(500, 1000)).assertEqual(500);
      expect(clampCastStartPosition(1500, 1000)).assertEqual(1000);
      expect(clampCastStartPosition(500, 0)).assertEqual(500);
      expect(clampCastStartPosition(Number.NaN, 1000)).assertEqual(0);
    });
  });
}
