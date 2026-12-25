import { describe, expect, it } from '@ohos/hypium';
import { notificationProgressPercent } from '../main/ets/common/NotificationProgressRules';

export default function notificationProgressRulesTest() {
  describe('notification_progress_rules', () => {
    it('returns_zero_for_non_positive_total', 0, () => {
      expect(notificationProgressPercent(5, 0)).assertEqual(0);
      expect(notificationProgressPercent(5, -1)).assertEqual(0);
      expect(notificationProgressPercent(0, 0)).assertEqual(0);
    });

    it('clamps_completed_and_rounds_percent', 0, () => {
      expect(notificationProgressPercent(-3, 10)).assertEqual(0);
      expect(notificationProgressPercent(1, 3)).assertEqual(33);
      expect(notificationProgressPercent(2, 3)).assertEqual(67);
      expect(notificationProgressPercent(10, 10)).assertEqual(100);
      expect(notificationProgressPercent(15, 10)).assertEqual(100);
    });

    it('returns_zero_for_non_finite_values', 0, () => {
      expect(notificationProgressPercent(Number.NaN, 10)).assertEqual(0);
      expect(notificationProgressPercent(5, Number.NaN)).assertEqual(0);
      expect(notificationProgressPercent(Number.POSITIVE_INFINITY, 10)).assertEqual(0);
    });
  });
}
