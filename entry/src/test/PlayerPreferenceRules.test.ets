import { describe, expect, it } from '@ohos/hypium';
import { SongSortMode } from '../main/ets/model/Song';
import {
  dedupeFolderKeys,
  statsSortApplies,
  toggleFolderKey
} from '../main/ets/viewmodel/controllers/PlayerPreferenceRules';

export default function playerPreferenceRulesTest() {
  describe('player_preference_rules', () => {
    it('stats_sort_play_count_only_when_count_changed', 0, () => {
      expect(statsSortApplies(SongSortMode.PLAY_COUNT, true)).assertTrue();
      expect(statsSortApplies(SongSortMode.PLAY_COUNT, false)).assertFalse();
    });

    it('stats_sort_recent_always', 0, () => {
      expect(statsSortApplies(SongSortMode.RECENT, true)).assertTrue();
      expect(statsSortApplies(SongSortMode.RECENT, false)).assertTrue();
    });

    it('stats_sort_ignored_for_other_modes', 0, () => {
      expect(statsSortApplies(SongSortMode.TITLE, true)).assertFalse();
      expect(statsSortApplies(SongSortMode.ADDED_AT, true)).assertFalse();
      expect(statsSortApplies(SongSortMode.TRACK_NO, false)).assertFalse();
    });

    it('toggle_folder_key_unchanged_returns_undefined', 0, () => {
      expect(toggleFolderKey(['a'], 'a', true) === undefined).assertTrue();
      expect(toggleFolderKey(['a'], 'b', false) === undefined).assertTrue();
    });

    it('toggle_folder_key_adds_and_removes_without_mutating', 0, () => {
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
