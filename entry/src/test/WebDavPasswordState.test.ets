import { describe, expect, it } from '@ohos/hypium';
import {
  resolveWebDavPasswordState,
  WebDavPasswordState,
  WebDavPasswordStatus
} from '../main/ets/service/webdav/WebDavPasswordState';

export default function webDavPasswordStateTest() {
  describe('webdav_password_state', () => {
    it('prioritizes_local_password', 0, () => {
      expect(resolveWebDavPasswordState(true, false)).assertEqual(WebDavPasswordState.LOCAL);
      expect(resolveWebDavPasswordState(true, true)).assertEqual(WebDavPasswordState.LOCAL);
    });

    it('marks_cloud_only_password_as_not_synced', 0, () => {
      expect(resolveWebDavPasswordState(false, true)).assertEqual(WebDavPasswordState.NOT_SYNCED);
    });

    it('marks_missing_local_and_cloud_password_as_empty', 0, () => {
      expect(resolveWebDavPasswordState(false, false)).assertEqual(WebDavPasswordState.EMPTY);
    });

    it('keeps_unknown_when_local_check_failed', 0, () => {
      expect(resolveWebDavPasswordState(undefined, true)).assertEqual(WebDavPasswordState.UNKNOWN);
      expect(resolveWebDavPasswordState(undefined, false)).assertEqual(WebDavPasswordState.UNKNOWN);
    });

    it('defaults_status_to_unknown', 0, () => {
      const status: WebDavPasswordStatus = new WebDavPasswordStatus();
      expect(status.connectionId).assertEqual('');
      expect(status.state).assertEqual(WebDavPasswordState.UNKNOWN);
    });
  });
}
