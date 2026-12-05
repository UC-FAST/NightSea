import { describe, expect, it } from '@ohos/hypium';
import { gripIndexFromMode, GripMode, gripModeFromIndex } from '../main/ets/common/GripMode';

export default function gripModeTest() {
  describe('grip_mode', () => {
    it('maps_mode_to_index_with_auto', 0, () => {
      expect(gripIndexFromMode(GripMode.AUTO, true)).assertEqual(0);
      expect(gripIndexFromMode(GripMode.LEFT, true)).assertEqual(1);
      expect(gripIndexFromMode(GripMode.RIGHT, true)).assertEqual(2);
    });

    it('maps_mode_to_index_without_auto', 0, () => {
      expect(gripIndexFromMode(GripMode.LEFT, false)).assertEqual(0);
      expect(gripIndexFromMode(GripMode.RIGHT, false)).assertEqual(1);
      expect(gripIndexFromMode(GripMode.AUTO, false)).assertEqual(1);
    });

    it('maps_index_to_mode', 0, () => {
      expect(gripModeFromIndex(0, true)).assertEqual(GripMode.AUTO);
      expect(gripModeFromIndex(1, true)).assertEqual(GripMode.LEFT);
      expect(gripModeFromIndex(2, true)).assertEqual(GripMode.RIGHT);
      expect(gripModeFromIndex(0, false)).assertEqual(GripMode.LEFT);
      expect(gripModeFromIndex(1, false)).assertEqual(GripMode.RIGHT);
      expect(gripModeFromIndex(9, true)).assertEqual(GripMode.AUTO);
      expect(gripModeFromIndex(9, false)).assertEqual(GripMode.RIGHT);
    });
  });
}
