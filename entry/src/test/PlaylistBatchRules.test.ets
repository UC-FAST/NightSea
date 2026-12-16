import { describe, expect, it } from '@ohos/hypium';
import {
  collectAddableSongIds,
  partitionSongIds,
  SongIdPartition
} from '../main/ets/viewmodel/controllers/PlaylistBatchRules';

export default function playlistBatchRulesTest() {
  describe('collectAddableSongIds', () => {
    it('keeps_candidate_order_and_skips_existing_duplicates_and_unknown', 0, () => {
      const existing: string[] = ['a', 'c'];
      const candidates: string[] = ['d', 'a', 'b', 'd', 'unknown', 'b'];
      const result: string[] = collectAddableSongIds(existing, candidates,
        (id: string): boolean => id !== 'unknown');
      expect(result.join(',')).assertEqual('d,b');
      expect(existing.join(',')).assertEqual('a,c');
      expect(candidates.length).assertEqual(6);
    });

    it('returns_empty_when_no_known_new_ids', 0, () => {
      const result: string[] = collectAddableSongIds(['a'], ['a', 'x'],
        (id: string): boolean => id === 'a');
      expect(result.length).assertEqual(0);
    });
  });

  describe('partitionSongIds', () => {
    it('splits_existing_ids_preserving_order', 0, () => {
      const partition: SongIdPartition = partitionSongIds(['a', 'b', 'c', 'd'], ['d', 'b', 'd']);
      expect(partition.next.join(',')).assertEqual('a,c');
      expect(partition.removed.join(',')).assertEqual('b,d');
    });

    it('keeps_all_when_nothing_removed', 0, () => {
      const partition: SongIdPartition = partitionSongIds(['a', 'b'], ['x']);
      expect(partition.next.join(',')).assertEqual('a,b');
      expect(partition.removed.length).assertEqual(0);
    });

    it('removes_all_when_every_id_matches', 0, () => {
      const partition: SongIdPartition = partitionSongIds(['a', 'b'], ['b', 'a']);
      expect(partition.next.length).assertEqual(0);
      expect(partition.removed.join(',')).assertEqual('a,b');
    });
  });
}
