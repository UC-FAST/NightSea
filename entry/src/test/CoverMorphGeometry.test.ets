import { describe, expect, it } from '@ohos/hypium';
import {
  clampHeroProgress,
  heroCoverRadius,
  heroLerp
} from '../main/ets/pages/index/CoverMorphGeometry';

export default function coverMorphGeometryTest() {
  describe('cover_morph_geometry', () => {
    it('clamps_hero_progress_to_unit_range', 0, () => {
      expect(clampHeroProgress(-0.4)).assertEqual(0);
      expect(clampHeroProgress(0.5)).assertEqual(0.5);
      expect(clampHeroProgress(1.7)).assertEqual(1);
    });

    it('interpolates_hero_value_between_endpoints', 0, () => {
      expect(heroLerp(700, 120, 0)).assertEqual(700);
      expect(heroLerp(700, 120, 1)).assertEqual(120);
      expect(heroLerp(700, 120, 0.5)).assertEqual(410);
      expect(heroLerp(700, 120, -0.5)).assertEqual(700);
      expect(heroLerp(700, 120, 1.5)).assertEqual(120);
    });

    it('interpolates_cover_radius_ratio_and_size', 0, () => {
      const fromRatio: number = 22 / 44;
      const toRatio: number = 16 / 300;
      expect(Math.abs(heroCoverRadius(fromRatio, toRatio, 44, 300, 0) - 22) < 1e-9).assertTrue();
      expect(Math.abs(heroCoverRadius(fromRatio, toRatio, 44, 300, 1) - 16) < 1e-9).assertTrue();
      const middleSize: number = 44 + (300 - 44) * 0.5;
      const middleRatio: number = fromRatio + (toRatio - fromRatio) * 0.5;
      expect(Math.abs(heroCoverRadius(fromRatio, toRatio, 44, 300, 0.5) -
        middleRatio * middleSize) < 1e-9).assertTrue();
      expect(Math.abs(heroCoverRadius(fromRatio, toRatio, 44, 300, -1) - 22) < 1e-9).assertTrue();
      expect(Math.abs(heroCoverRadius(fromRatio, toRatio, 44, 300, 2) - 16) < 1e-9).assertTrue();
    });
  });
}
