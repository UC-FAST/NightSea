import { describe, expect, it } from '@ohos/hypium';
import { shouldShowNotificationManagement } from '../main/ets/common/NotificationSettingsRules';

export default function notificationSettingsRulesTest() {
  describe('notification_settings_rules', () => {
    it('hides_entry_when_notification_enabled', 0, () => {
      expect(shouldShowNotificationManagement(true)).assertFalse();
    });

    it('shows_entry_when_notification_disabled', 0, () => {
      expect(shouldShowNotificationManagement(false)).assertTrue();
    });
  });
}
