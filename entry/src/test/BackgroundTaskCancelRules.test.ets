import { describe, expect, it } from '@ohos/hypium';
import {
  isUserCanceledContinuousTask,
  shouldReacquireContinuousTask
} from '../main/ets/service/BackgroundTaskCancelRules';

export default function backgroundTaskCancelRulesTest() {
  describe('background_task_cancel_rules', () => {
    it('treats_user_cancel_as_user_canceled', 0, () => {
      expect(isUserCanceledContinuousTask(1, -1)).assertTrue();
      expect(shouldReacquireContinuousTask(1, -1)).assertFalse();
    });

    it('treats_remove_notification_reason_as_user_canceled', 0, () => {
      expect(isUserCanceledContinuousTask(3, -1)).assertTrue();
      expect(shouldReacquireContinuousTask(3, -1)).assertFalse();
    });

    it('treats_remove_notification_detail_as_user_canceled', 0, () => {
      expect(isUserCanceledContinuousTask(2, 3)).assertTrue();
      expect(shouldReacquireContinuousTask(2, 3)).assertFalse();
    });

    it('reacquires_on_system_cancel_without_update', 0, () => {
      expect(isUserCanceledContinuousTask(2, 12)).assertFalse();
      expect(shouldReacquireContinuousTask(2, 12)).assertTrue();
    });

    it('reacquires_on_system_cancel_without_detail', 0, () => {
      expect(isUserCanceledContinuousTask(2, -1)).assertFalse();
      expect(shouldReacquireContinuousTask(2, -1)).assertTrue();
    });

    it('treats_detailed_system_reason_as_system_even_when_reason_is_user', 0, () => {
      expect(isUserCanceledContinuousTask(1, 12)).assertFalse();
      expect(shouldReacquireContinuousTask(1, 12)).assertTrue();
    });
  });
}
