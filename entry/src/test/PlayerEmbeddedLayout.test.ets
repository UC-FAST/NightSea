import { describe, expect, it } from '@ohos/hypium';
import { embeddedPlayerCoverVp } from '../main/ets/common/DisplaySize';

export default function playerEmbeddedLayoutTest() {
  describe('player_embedded_layout', () => {
    it('purax_max_uses_full_area_below_topbar', 0, () => {
      expect(embeddedPlayerCoverVp(960, 640, 36, 480, 204)).assertEqual(256);
    });

    it('medium_tablet_uses_scale_limit_instead_of_double_topbar', 0, () => {
      const cover: number = embeddedPlayerCoverVp(1152, 768, 32, 576, 204);
      expect(Math.abs(cover - 339.456) < 0.01).assertTrue();
    });

    it('tall_tablet_keeps_scale_bound_cover', 0, () => {
      const cover: number = embeddedPlayerCoverVp(1440, 960, 32, 720, 204);
      expect(Math.abs(cover - 424.32) < 0.01).assertTrue();
    });

    it('narrow_column_limits_cover', 0, () => {
      expect(embeddedPlayerCoverVp(1200, 640, 36, 220, 204)).assertEqual(188);
    });

    it('minimum_cover_and_zero_column_width_fallback', 0, () => {
      expect(embeddedPlayerCoverVp(960, 300, 36, 480, 204)).assertEqual(120);
      expect(embeddedPlayerCoverVp(960, 640, 36, 0, 204)).assertEqual(256);
    });
  });
}
