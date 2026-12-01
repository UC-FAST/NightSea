import { describe, expect, it } from '@ohos/hypium';
import {
  ALPHABET_BAR_LEFT, ALPHABET_BAR_RIGHT, ALPHABET_BAR_WIDTH
} from '../main/ets/common/library/LibraryConstants';
import { indexOffScreenOffset } from '../main/ets/common/library/AlphabetIndexGeometry';

export default function alphabetIndexGeometryTest() {
  describe('alphabet_index_geometry', () => {
    it('left_starts_off_screen', 0, () => {
      const offset: number = indexOffScreenOffset(true);
      expect(offset < 0).assertTrue();
      expect(offset + ALPHABET_BAR_WIDTH + ALPHABET_BAR_LEFT < 0).assertTrue();
    });
    it('right_starts_off_screen', 0, () => {
      const offset: number = indexOffScreenOffset(false);
      expect(offset > 0).assertTrue();
      expect(offset > ALPHABET_BAR_WIDTH + ALPHABET_BAR_RIGHT).assertTrue();
    });
    it('sides_are_symmetric', 0, () => {
      expect(indexOffScreenOffset(true)).assertEqual(-indexOffScreenOffset(false));
    });
  });
}
