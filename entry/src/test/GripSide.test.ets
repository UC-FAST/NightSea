import { describe, expect, it } from '@ohos/hypium';
import { GripSide, gripSideFromStatus } from '../main/ets/common/GripSide';

export default function gripSideTest() {
  describe('grip_side', () => {
    it('maps_holding_hand_status', 0, () => {
      expect(gripSideFromStatus(1)).assertEqual(GripSide.LEFT);
      expect(gripSideFromStatus(2)).assertEqual(GripSide.RIGHT);
      expect(gripSideFromStatus(0)).assertEqual(GripSide.NONE);
      expect(gripSideFromStatus(3)).assertEqual(GripSide.NONE);
      expect(gripSideFromStatus(16)).assertEqual(GripSide.NONE);
    });
  });
}
