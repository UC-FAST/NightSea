import { describe, expect, it } from '@ohos/hypium';
import {
  isRemovingCurrent, nextIndexAfterRemoval, splitSongsByIds, SongRemovalSplit
} from '../main/ets/common/SongRemovalMath';
import { Song } from '../main/ets/model/Song';

function song(id: string): Song {
  const value: Song = new Song();
  value.id = id;
  return value;
}

function songIds(songs: Song[]): string {
  const ids: string[] = [];
  for (let i = 0; i < songs.length; i++) {
    ids.push(songs[i].id);
  }
  return ids.join(',');
}

export default function songRemovalMathTest() {
  describe('splitSongsByIds', () => {
    it('splits_partial_removal_in_order', 0, () => {
      const split: SongRemovalSplit = splitSongsByIds([song('a'), song('b'), song('c')], ['b']);
      expect(songIds(split.removed)).assertEqual('b');
      expect(songIds(split.remaining)).assertEqual('a,c');
    });

    it('keeps_all_for_empty_ids', 0, () => {
      const split: SongRemovalSplit = splitSongsByIds([song('a'), song('b')], []);
      expect(split.removed.length).assertEqual(0);
      expect(songIds(split.remaining)).assertEqual('a,b');
    });

    it('removes_all_when_every_id_matches', 0, () => {
      const split: SongRemovalSplit = splitSongsByIds([song('a'), song('b')], ['b', 'a']);
      expect(songIds(split.removed)).assertEqual('a,b');
      expect(split.remaining.length).assertEqual(0);
    });

    it('handles_duplicate_and_unordered_ids_without_mutating_inputs', 0, () => {
      const songs: Song[] = [song('a'), song('b'), song('c'), song('d')];
      const ids: string[] = ['c', 'b', 'c', 'missing'];
      const split: SongRemovalSplit = splitSongsByIds(songs, ids);
      expect(songIds(split.removed)).assertEqual('b,c');
      expect(songIds(split.remaining)).assertEqual('a,d');
      expect(songs.length).assertEqual(4);
      expect(ids.length).assertEqual(4);
      expect(ids[0]).assertEqual('c');
      expect(ids[2]).assertEqual('c');
    });

    it('handles_empty_song_list', 0, () => {
      const split: SongRemovalSplit = splitSongsByIds([], ['a']);
      expect(split.removed.length).assertEqual(0);
      expect(split.remaining.length).assertEqual(0);
    });
  });

  describe('isRemovingCurrent', () => {
    it('matches_current_id', 0, () => {
      expect(isRemovingCurrent('a', ['a', 'b'])).assertTrue();
    });

    it('ignores_empty_or_absent_current', 0, () => {
      expect(isRemovingCurrent('', ['a'])).assertFalse();
      expect(isRemovingCurrent('c', ['a', 'b'])).assertFalse();
    });
  });

  describe('nextIndexAfterRemoval', () => {
    it('keeps_index_when_in_range', 0, () => {
      expect(nextIndexAfterRemoval(2, 5)).assertEqual(2);
    });

    it('clamps_to_last_remaining_index', 0, () => {
      expect(nextIndexAfterRemoval(4, 3)).assertEqual(2);
      expect(nextIndexAfterRemoval(5, 1)).assertEqual(0);
    });

    it('uses_zero_for_negative_index', 0, () => {
      expect(nextIndexAfterRemoval(-1, 3)).assertEqual(0);
    });

    it('returns_minus_one_when_empty', 0, () => {
      expect(nextIndexAfterRemoval(0, 0)).assertEqual(-1);
    });
  });
}
