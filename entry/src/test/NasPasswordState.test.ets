import { describe, expect, it } from '@ohos/hypium';
import {
  resolveNasPasswordState,
  NasPasswordState,
  NasPasswordStatus
} from '../main/ets/service/nas/NasPasswordState';

export default function nasPasswordStateTest() {
  describe('nas_password_state', () => {
    it('resolves_local_cloud_password_states', 0, () => {
      const localPresent: boolean[] = [true, true, false, false];
      const cloudPresent: boolean[] = [false, true, true, false];
      const expected: NasPasswordState[] = [
        NasPasswordState.LOCAL,
        NasPasswordState.LOCAL,
        NasPasswordState.NOT_SYNCED,
        NasPasswordState.EMPTY
      ];
      for (let i = 0; i < localPresent.length; i++) {
        expect(resolveNasPasswordState(localPresent[i], cloudPresent[i])).assertEqual(expected[i]);
      }
    });

    it('handles_local_check_failure_and_defaults_status', 0, () => {
      expect(resolveNasPasswordState(undefined, true)).assertEqual(NasPasswordState.UNKNOWN);
      expect(resolveNasPasswordState(undefined, false)).assertEqual(NasPasswordState.UNKNOWN);
      const status: NasPasswordStatus = new NasPasswordStatus();
      expect(status.connectionId).assertEqual('');
      expect(status.state).assertEqual(NasPasswordState.UNKNOWN);
    });
  });
}
