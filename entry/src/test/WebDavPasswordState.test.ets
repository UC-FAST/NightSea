import { describe, expect, it } from '@ohos/hypium';
import {
  resolveWebDavPasswordState,
  WebDavPasswordState,
  WebDavPasswordStatus
} from '../main/ets/service/webdav/WebDavPasswordState';

export default function webDavPasswordStateTest() {
  describe('webdav_password_state', () => {
    it('resolves_local_cloud_password_states', 0, () => {
      const localPresent: boolean[] = [true, true, false, false];
      const cloudPresent: boolean[] = [false, true, true, false];
      const expected: WebDavPasswordState[] = [
        WebDavPasswordState.LOCAL,
        WebDavPasswordState.LOCAL,
        WebDavPasswordState.NOT_SYNCED,
        WebDavPasswordState.EMPTY
      ];
      for (let i = 0; i < localPresent.length; i++) {
        expect(resolveWebDavPasswordState(localPresent[i], cloudPresent[i])).assertEqual(expected[i]);
      }
    });

    it('handles_local_check_failure_and_defaults_status', 0, () => {
      expect(resolveWebDavPasswordState(undefined, true)).assertEqual(WebDavPasswordState.UNKNOWN);
      expect(resolveWebDavPasswordState(undefined, false)).assertEqual(WebDavPasswordState.UNKNOWN);
      const status: WebDavPasswordStatus = new WebDavPasswordStatus();
      expect(status.connectionId).assertEqual('');
      expect(status.state).assertEqual(WebDavPasswordState.UNKNOWN);
    });
  });
}
