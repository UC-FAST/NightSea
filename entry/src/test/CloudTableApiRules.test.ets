import { describe, expect, it } from '@ohos/hypium';
import { BlockedState } from '../main/ets/model/BlockedState';
import { selectWritableBlockedStates } from '../main/ets/service/cloud/CloudTableApiRules';

function blocked(songKey: string, isBlocked: boolean): BlockedState {
  const state: BlockedState = new BlockedState();
  state.songKey = songKey;
  state.blocked = isBlocked;
  return state;
}

export default function cloudTableApiRulesTest() {
  describe('CloudTableApiRules', () => {
    it('skips_blocked_states_without_song_key', 0, () => {
      const rows: BlockedState[] = selectWritableBlockedStates(
        [blocked('k1', true), blocked('', true), blocked('k2', false)]);
      expect(rows.length).assertEqual(2);
      expect(rows[0].songKey).assertEqual('k1');
      expect(rows[1].songKey).assertEqual('k2');
      expect(rows[1].blocked).assertFalse();
    });

    it('keeps_order_of_writable_blocked_states', 0, () => {
      const rows: BlockedState[] = selectWritableBlockedStates(
        [blocked('b', false), blocked('a', true), blocked('c', true)]);
      expect(rows.length).assertEqual(3);
      expect(rows[0].songKey).assertEqual('b');
      expect(rows[1].songKey).assertEqual('a');
      expect(rows[2].songKey).assertEqual('c');
    });

    it('empty_input_yields_empty_rows', 0, () => {
      expect(selectWritableBlockedStates([]).length).assertEqual(0);
    });

    it('all_empty_keys_yield_empty_rows', 0, () => {
      expect(selectWritableBlockedStates([blocked('', true), blocked('', false)]).length).assertEqual(0);
    });
  });
}
