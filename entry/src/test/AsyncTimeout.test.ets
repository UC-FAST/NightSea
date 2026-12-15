import { describe, expect, it } from '@ohos/hypium';
import { isTimeoutError, withTimeout } from '../main/ets/common/AsyncTimeout';

export default function asyncTimeoutTest() {
  describe('AsyncTimeout', () => {
    it('flags_timeout_errors', 0, async () => {
      const pending: Promise<string> = new Promise<string>(
        (resolve: (value: string) => void): void => {
        });
      let timedOut: boolean = false;
      try {
        await withTimeout(pending, 5, 'test timeout');
      } catch (err) {
        timedOut = isTimeoutError(err as Error);
      }
      expect(timedOut).assertTrue();
      expect(isTimeoutError(new Error('other'))).assertFalse();
    });

    it('returns_value_before_timeout', 0, async () => {
      const value: string = await withTimeout(Promise.resolve('ok'), 1000, 'fast');
      expect(value).assertEqual('ok');
    });
  });
}
