import { describe, expect, it } from '@ohos/hypium';
import {
  locateFadeGeometry, LocateFadeGeometry
} from '../main/ets/common/library/LibraryLocateGeometry';

export default function libraryLocateGeometryTest() {
  describe('library_locate_geometry', () => {
    it('right_to_left_builds_union', 0, () => {
      const geometry: LocateFadeGeometry = locateFadeGeometry(300, 800, 32, 800, 48);
      expect(geometry.rootX).assertEqual(32);
      expect(geometry.rootY).assertEqual(800);
      expect(geometry.width).assertEqual(316);
      expect(geometry.height).assertEqual(48);
      expect(geometry.mainX).assertEqual(0);
      expect(geometry.mainY).assertEqual(0);
      expect(geometry.ghostX).assertEqual(268);
      expect(geometry.ghostY).assertEqual(0);
    });

    it('left_to_right_builds_union', 0, () => {
      const geometry: LocateFadeGeometry = locateFadeGeometry(32, 800, 300, 800, 48);
      expect(geometry.rootX).assertEqual(32);
      expect(geometry.rootY).assertEqual(800);
      expect(geometry.width).assertEqual(316);
      expect(geometry.height).assertEqual(48);
      expect(geometry.mainX).assertEqual(268);
      expect(geometry.mainY).assertEqual(0);
      expect(geometry.ghostX).assertEqual(0);
      expect(geometry.ghostY).assertEqual(0);
    });

    it('same_position_collapses_to_button', 0, () => {
      const geometry: LocateFadeGeometry = locateFadeGeometry(100, 800, 100, 800, 48);
      expect(geometry.rootX).assertEqual(100);
      expect(geometry.rootY).assertEqual(800);
      expect(geometry.width).assertEqual(48);
      expect(geometry.height).assertEqual(48);
      expect(geometry.mainX).assertEqual(0);
      expect(geometry.mainY).assertEqual(0);
      expect(geometry.ghostX).assertEqual(0);
      expect(geometry.ghostY).assertEqual(0);
    });
  });
}
