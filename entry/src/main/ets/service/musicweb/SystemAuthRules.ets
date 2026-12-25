/**
 * 音乐服务器系统身份验证的纯规则：UserAuthenticationKit 结果码/错误码 → 内部结果 →
 * 网页 wire 错误码与 App Toast 文案 key。无 Kit 依赖，可直接单测。
 */

export enum SystemAuthOutcome {
  SUCCESS = 0,
  FAILED = 1,
  CANCELED = 2,
  TIMEOUT = 3,
  NOT_ENROLLED = 4,
  LOCKED = 5,
  BUSY = 6,
  UNSUPPORTED = 7,
  PIN_EXPIRED = 8,
  ERROR = 9
}

export const USER_AUTH_RESULT_SUCCESS: number = 12500000;
export const USER_AUTH_RESULT_FAIL: number = 12500001;
export const USER_AUTH_RESULT_GENERAL_ERROR: number = 12500002;
export const USER_AUTH_RESULT_CANCELED: number = 12500003;
export const USER_AUTH_RESULT_TIMEOUT: number = 12500004;
export const USER_AUTH_RESULT_TYPE_NOT_SUPPORT: number = 12500005;
export const USER_AUTH_RESULT_TRUST_LEVEL_NOT_SUPPORT: number = 12500006;
export const USER_AUTH_RESULT_BUSY: number = 12500007;
export const USER_AUTH_RESULT_LOCKED: number = 12500009;
export const USER_AUTH_RESULT_NOT_ENROLLED: number = 12500010;
export const USER_AUTH_RESULT_CANCELED_FROM_WIDGET: number = 12500011;
export const USER_AUTH_RESULT_PIN_EXPIRED: number = 12500013;

/** 将 userAuth 的回调结果码或同步抛出的 BusinessError.code 映射为内部结果。 */
export function mapUserAuthResultCode(code: number): SystemAuthOutcome {
  if (code === USER_AUTH_RESULT_SUCCESS) {
    return SystemAuthOutcome.SUCCESS;
  }
  if (code === USER_AUTH_RESULT_FAIL) {
    return SystemAuthOutcome.FAILED;
  }
  if (code === USER_AUTH_RESULT_CANCELED || code === USER_AUTH_RESULT_CANCELED_FROM_WIDGET) {
    return SystemAuthOutcome.CANCELED;
  }
  if (code === USER_AUTH_RESULT_TIMEOUT) {
    return SystemAuthOutcome.TIMEOUT;
  }
  if (code === USER_AUTH_RESULT_NOT_ENROLLED) {
    return SystemAuthOutcome.NOT_ENROLLED;
  }
  if (code === USER_AUTH_RESULT_LOCKED) {
    return SystemAuthOutcome.LOCKED;
  }
  if (code === USER_AUTH_RESULT_BUSY) {
    return SystemAuthOutcome.BUSY;
  }
  if (code === USER_AUTH_RESULT_TYPE_NOT_SUPPORT || code === USER_AUTH_RESULT_TRUST_LEVEL_NOT_SUPPORT) {
    return SystemAuthOutcome.UNSUPPORTED;
  }
  if (code === USER_AUTH_RESULT_PIN_EXPIRED) {
    return SystemAuthOutcome.PIN_EXPIRED;
  }
  return SystemAuthOutcome.ERROR;
}

/** 网页端 `denied` 响应中的 error 字段（用户主动点「拒绝」时使用 'denied'）。 */
export function systemAuthWireError(outcome: SystemAuthOutcome): string {
  switch (outcome) {
    case SystemAuthOutcome.FAILED:
      return 'failed';
    case SystemAuthOutcome.CANCELED:
      return 'canceled';
    case SystemAuthOutcome.TIMEOUT:
      return 'timeout';
    case SystemAuthOutcome.NOT_ENROLLED:
      return 'not_enrolled';
    case SystemAuthOutcome.LOCKED:
      return 'locked';
    case SystemAuthOutcome.BUSY:
      return 'busy';
    case SystemAuthOutcome.UNSUPPORTED:
      return 'unsupported';
    case SystemAuthOutcome.PIN_EXPIRED:
      return 'pin_expired';
    default:
      return 'error';
  }
}

/** App 内 Toast 使用的文案资源 key。 */
export function systemAuthToastResKey(outcome: SystemAuthOutcome): string {
  switch (outcome) {
    case SystemAuthOutcome.SUCCESS:
      return 'web_auth_verified';
    case SystemAuthOutcome.CANCELED:
      return 'web_auth_canceled';
    case SystemAuthOutcome.TIMEOUT:
      return 'web_auth_timeout';
    case SystemAuthOutcome.NOT_ENROLLED:
      return 'web_auth_not_enrolled';
    case SystemAuthOutcome.LOCKED:
      return 'web_auth_locked';
    case SystemAuthOutcome.BUSY:
      return 'web_auth_busy';
    case SystemAuthOutcome.UNSUPPORTED:
      return 'web_auth_unsupported';
    case SystemAuthOutcome.PIN_EXPIRED:
      return 'web_auth_pin_expired';
    case SystemAuthOutcome.FAILED:
    default:
      return 'web_auth_failed';
  }
}
