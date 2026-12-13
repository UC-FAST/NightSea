import { describe, expect, it } from '@ohos/hypium';
import { quantizeCoverDecodeSize } from '../main/ets/common/CoverSizes';

export default function coverSizesTest() {
  describe('cover_sizes', () => {
    it('rounds_up_to_fixed_tiers', 0, () => {
      expect(quantizeCoverDecodeSize(96)).assertEqual(96);
      expect(quantizeCoverDecodeSize(97)).assertEqual(128);
      expect(quantizeCoverDecodeSize(144)).assertEqual(192);
      expect(quantizeCoverDecodeSize(300)).assertEqual(320);
      expect(quantizeCoverDecodeSize(397)).assertEqual(512);
      expect(quantizeCoverDecodeSize(540)).assertEqual(640);
    });

    it('supports_large_cover_tiers', 0, () => {
      expect(quantizeCoverDecodeSize(1024)).assertEqual(1024);
      expect(quantizeCoverDecodeSize(1025)).assertEqual(1280);
      expect(quantizeCoverDecodeSize(1536)).assertEqual(1536);
      expect(quantizeCoverDecodeSize(2048)).assertEqual(2048);
    });

    it('clamps_invalid_and_oversized_values', 0, () => {
      expect(quantizeCoverDecodeSize(0)).assertEqual(96);
      expect(quantizeCoverDecodeSize(-1)).assertEqual(96);
      expect(quantizeCoverDecodeSize(Number.NaN)).assertEqual(96);
      expect(quantizeCoverDecodeSize(4096)).assertEqual(2048);
    });
  });
}
