import { describe, expect, it } from '@ohos/hypium';
import { SongSortMode } from '../main/ets/model/Song';
import {
  dedupeFolderKeys,
  statsSortApplies,
  toggleFolderKey
} from '../main/ets/viewmodel/controllers/PlayerPreferenceRules';

export default function playerPreferenceRulesTest() {
  describe('player_preference_rules', () => {
    it('stats_sort_applies_by_mode_and_change', 0, () => {
      const modes: SongSortMode[] = [
        SongSortMode.PLAY_COUNT, SongSortMode.PLAY_COUNT, SongSortMode.RECENT, SongSortMode.RECENT,
        SongSortMode.TITLE, SongSortMode.ADDED_AT, SongSortMode.TRACK_NO
      ];
      const changed: boolean[] = [true, false, true, false, true, true, false];
      const expected: boolean[] = [true, false, true, true, false, false, false];
      for (let i = 0; i < modes.length; i++) {
        expect(statsSortApplies(modes[i], changed[i])).assertEqual(expected[i]);
      }
    });

    it('toggle_folder_key_handles_noop_add_remove_without_mutating', 0, () => {
      expect(toggleFolderKey(['a'], 'a', true) === undefined).assertTrue();
      expect(toggleFolderKey(['a'], 'b', false) === undefined).assertTrue();

      const keys: string[] = ['a', 'b'];
      const added: string[] | undefined = toggleFolderKey(keys, 'c', true);
      expect(added !== undefined && added.join(',') === 'a,b,c').assertTrue();
      const removed: string[] | undefined = toggleFolderKey(keys, 'a', false);
      expect(removed !== undefined && removed.join(',') === 'b').assertTrue();
      expect(keys.join(',')).assertEqual('a,b');
    });

    it('dedupe_folder_keys_drops_empty_and_duplicates', 0, () => {
      expect(dedupeFolderKeys(['a', '', 'b', 'a', 'c', 'b']).join(',')).assertEqual('a,b,c');
      expect(dedupeFolderKeys([]).length).assertEqual(0);
    });
  });
}
