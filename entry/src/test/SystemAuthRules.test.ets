import { describe, expect, it } from '@ohos/hypium';
import {
  mapUserAuthResultCode,
  systemAuthToastResKey,
  systemAuthWireError,
  SystemAuthOutcome,
  USER_AUTH_RESULT_BUSY,
  USER_AUTH_RESULT_CANCELED,
  USER_AUTH_RESULT_CANCELED_FROM_WIDGET,
  USER_AUTH_RESULT_FAIL,
  USER_AUTH_RESULT_GENERAL_ERROR,
  USER_AUTH_RESULT_LOCKED,
  USER_AUTH_RESULT_NOT_ENROLLED,
  USER_AUTH_RESULT_PIN_EXPIRED,
  USER_AUTH_RESULT_SUCCESS,
  USER_AUTH_RESULT_TIMEOUT,
  USER_AUTH_RESULT_TRUST_LEVEL_NOT_SUPPORT,
  USER_AUTH_RESULT_TYPE_NOT_SUPPORT
} from '../main/ets/service/musicweb/SystemAuthRules';

export default function systemAuthRulesTest() {
  describe('system_auth_rules', () => {
    it('maps_user_auth_result_codes_to_outcomes', 0, () => {
      expect(mapUserAuthResultCode(USER_AUTH_RESULT_SUCCESS)).assertEqual(SystemAuthOutcome.SUCCESS);
      expect(mapUserAuthResultCode(USER_AUTH_RESULT_FAIL)).assertEqual(SystemAuthOutcome.FAILED);
      expect(mapUserAuthResultCode(USER_AUTH_RESULT_CANCELED)).assertEqual(SystemAuthOutcome.CANCELED);
      expect(mapUserAuthResultCode(USER_AUTH_RESULT_CANCELED_FROM_WIDGET)).assertEqual(SystemAuthOutcome.CANCELED);
      expect(mapUserAuthResultCode(USER_AUTH_RESULT_TIMEOUT)).assertEqual(SystemAuthOutcome.TIMEOUT);
      expect(mapUserAuthResultCode(USER_AUTH_RESULT_NOT_ENROLLED)).assertEqual(SystemAuthOutcome.NOT_ENROLLED);
      expect(mapUserAuthResultCode(USER_AUTH_RESULT_LOCKED)).assertEqual(SystemAuthOutcome.LOCKED);
      expect(mapUserAuthResultCode(USER_AUTH_RESULT_BUSY)).assertEqual(SystemAuthOutcome.BUSY);
      expect(mapUserAuthResultCode(USER_AUTH_RESULT_TYPE_NOT_SUPPORT)).assertEqual(SystemAuthOutcome.UNSUPPORTED);
      expect(mapUserAuthResultCode(USER_AUTH_RESULT_TRUST_LEVEL_NOT_SUPPORT))
        .assertEqual(SystemAuthOutcome.UNSUPPORTED);
      expect(mapUserAuthResultCode(USER_AUTH_RESULT_PIN_EXPIRED)).assertEqual(SystemAuthOutcome.PIN_EXPIRED);
      expect(mapUserAuthResultCode(USER_AUTH_RESULT_GENERAL_ERROR)).assertEqual(SystemAuthOutcome.ERROR);
      expect(mapUserAuthResultCode(201)).assertEqual(SystemAuthOutcome.ERROR);
      expect(mapUserAuthResultCode(0)).assertEqual(SystemAuthOutcome.ERROR);
    });

    it('maps_outcomes_to_wire_errors', 0, () => {
      expect(systemAuthWireError(SystemAuthOutcome.FAILED)).assertEqual('failed');
      expect(systemAuthWireError(SystemAuthOutcome.CANCELED)).assertEqual('canceled');
      expect(systemAuthWireError(SystemAuthOutcome.TIMEOUT)).assertEqual('timeout');
      expect(systemAuthWireError(SystemAuthOutcome.NOT_ENROLLED)).assertEqual('not_enrolled');
      expect(systemAuthWireError(SystemAuthOutcome.LOCKED)).assertEqual('locked');
      expect(systemAuthWireError(SystemAuthOutcome.BUSY)).assertEqual('busy');
      expect(systemAuthWireError(SystemAuthOutcome.UNSUPPORTED)).assertEqual('unsupported');
      expect(systemAuthWireError(SystemAuthOutcome.PIN_EXPIRED)).assertEqual('pin_expired');
      expect(systemAuthWireError(SystemAuthOutcome.ERROR)).assertEqual('error');
      expect(systemAuthWireError(SystemAuthOutcome.SUCCESS)).assertEqual('error');
    });

    it('maps_outcomes_to_toast_resource_keys', 0, () => {
      expect(systemAuthToastResKey(SystemAuthOutcome.SUCCESS)).assertEqual('web_auth_verified');
      expect(systemAuthToastResKey(SystemAuthOutcome.FAILED)).assertEqual('web_auth_failed');
      expect(systemAuthToastResKey(SystemAuthOutcome.CANCELED)).assertEqual('web_auth_canceled');
      expect(systemAuthToastResKey(SystemAuthOutcome.TIMEOUT)).assertEqual('web_auth_timeout');
      expect(systemAuthToastResKey(SystemAuthOutcome.NOT_ENROLLED)).assertEqual('web_auth_not_enrolled');
      expect(systemAuthToastResKey(SystemAuthOutcome.LOCKED)).assertEqual('web_auth_locked');
      expect(systemAuthToastResKey(SystemAuthOutcome.BUSY)).assertEqual('web_auth_busy');
      expect(systemAuthToastResKey(SystemAuthOutcome.UNSUPPORTED)).assertEqual('web_auth_unsupported');
      expect(systemAuthToastResKey(SystemAuthOutcome.PIN_EXPIRED)).assertEqual('web_auth_pin_expired');
      expect(systemAuthToastResKey(SystemAuthOutcome.ERROR)).assertEqual('web_auth_failed');
    });
  });
}
