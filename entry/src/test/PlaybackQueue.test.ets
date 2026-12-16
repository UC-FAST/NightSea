import { describe, expect, it } from '@ohos/hypium';
import { PlaybackQueue } from '../main/ets/viewmodel/PlaybackQueue';

export default function playbackQueueTest() {
  describe('PlaybackQueue', () => {
    it('clears_and_resets_state', 0, () => {
      const queue: PlaybackQueue = new PlaybackQueue();
      queue.setIds(['a', 'b']);
      queue.removedAt = 1;
      queue.clear();
      expect(queue.ids.length).assertEqual(0);
      expect(queue.clearedByUser).assertFalse();
      expect(queue.removedAt).assertEqual(-1);
    });

    it('clear_by_user_keeps_empty_state', 0, () => {
      const queue: PlaybackQueue = new PlaybackQueue();
      queue.setIds(['a']);
      queue.clearByUser();
      expect(queue.ids.length).assertEqual(0);
      expect(queue.clearedByUser).assertTrue();
    });

    it('ensure_materializes_once_and_releases_cleared_flag', 0, () => {
      const queue: PlaybackQueue = new PlaybackQueue();
      expect(queue.ensure(['a', 'b'])).assertTrue();
      expect(queue.ids.join(',')).assertEqual('a,b');
      expect(queue.ensure(['c'])).assertFalse();
      queue.clearByUser();
      expect(queue.ensure(['c'])).assertFalse();
      expect(queue.clearedByUser).assertFalse();
      expect(queue.ids.length).assertEqual(0);
    });

    it('remove_tracks_current_position_and_empty_state', 0, () => {
      const queue: PlaybackQueue = new PlaybackQueue();
      queue.setIds(['a', 'b', 'c']);
      expect(queue.remove('b', 'b')).assertTrue();
      expect(queue.ids.join(',')).assertEqual('a,c');
      expect(queue.removedAt).assertEqual(1);
      expect(queue.remove('a', 'a')).assertTrue();
      expect(queue.remove('c', 'c')).assertTrue();
      expect(queue.clearedByUser).assertTrue();
      expect(queue.remove('missing', 'missing')).assertFalse();
    });

    it('insert_next_removes_duplicate_and_positions_after_current', 0, () => {
      const queue: PlaybackQueue = new PlaybackQueue();
      queue.setIds(['a', 'b', 'c']);
      queue.insertNext('c', 'a');
      expect(queue.ids.join(',')).assertEqual('a,c,b');
      expect(queue.removedAt).assertEqual(-1);
    });

    it('add_end_skips_duplicates', 0, () => {
      const queue: PlaybackQueue = new PlaybackQueue();
      queue.setIds(['a']);
      expect(queue.addEnd('a')).assertFalse();
      expect(queue.addEnd('b')).assertTrue();
      expect(queue.ids.join(',')).assertEqual('a,b');
    });

    it('releases_cleared_flag_only_once', 0, () => {
      const queue: PlaybackQueue = new PlaybackQueue();
      queue.clearByUser();
      expect(queue.releaseCleared()).assertTrue();
      expect(queue.releaseCleared()).assertFalse();
    });

    it('rebuilds_shuffle_for_current_version', 0, () => {
      const queue: PlaybackQueue = new PlaybackQueue();
      queue.setIds(['a', 'b', 'c']);
      expect(queue.shuffleReady('sig')).assertFalse();
      queue.rebuildShuffle('sig');
      expect(queue.shuffleOrder.length).assertEqual(3);
      expect(queue.shuffleOrder.sort().join(',')).assertEqual('a,b,c');
      expect(queue.shuffleReady('sig')).assertTrue();
      expect(queue.shuffleReady('other')).assertFalse();
      queue.setIds(['a', 'b']);
      expect(queue.shuffleReady('sig')).assertFalse();
    });

    it('invalidates_cached_shuffle_on_set_ids_and_clear', 0, () => {
      const queue: PlaybackQueue = new PlaybackQueue();
      queue.setIds(['a', 'b', 'c']);
      queue.rebuildShuffle('sig');
      expect(queue.shuffleReady('sig')).assertTrue();
      queue.setIds(['a', 'b', 'c']);
      expect(queue.shuffleReady('sig')).assertFalse();
      expect(queue.shuffleOrder.length).assertEqual(0);
      expect(queue.shuffleVersion).assertEqual('');
      queue.rebuildShuffle('sig');
      queue.invalidateShuffle();
      expect(queue.shuffleReady('sig')).assertFalse();
      queue.rebuildShuffle('sig');
      queue.clear();
      expect(queue.shuffleReady('sig')).assertFalse();
      queue.setIds(['a']);
      queue.rebuildShuffle('sig');
      queue.clearByUser();
      expect(queue.shuffleReady('sig')).assertFalse();
    });

    it('steps_sequential_ids_with_wrap_and_sequence_start', 0, () => {
      const queue: PlaybackQueue = new PlaybackQueue();
      queue.setIds(['a', 'b', 'c']);
      const allPlayable = (id: string): boolean => true;
      expect(queue.nextId(1, 'a', false, allPlayable)).assertEqual('b');
      expect(queue.nextId(1, 'c', false, allPlayable)).assertEqual('a');
      expect(queue.nextId(-1, 'b', false, allPlayable)).assertEqual('a');
      expect(queue.nextId(-1, 'a', true, allPlayable)).assertEqual('a');
      expect(queue.nextId(1, 'a', false, (id: string): boolean => id !== 'b')).assertEqual('c');
    });

    it('steps_from_removed_position', 0, () => {
      const queue: PlaybackQueue = new PlaybackQueue();
      queue.setIds(['a', 'b', 'c']);
      queue.removedAt = 2;
      expect(queue.nextId(1, 'missing', false, (id: string): boolean => true)).assertEqual('c');
    });

    it('steps_shuffle_order', 0, () => {
      const queue: PlaybackQueue = new PlaybackQueue();
      queue.setIds(['a', 'b', 'c']);
      queue.shuffleOrder = ['b', 'c', 'a'];
      queue.shuffleVersion = 'sig';
      const allPlayable = (id: string): boolean => true;
      expect(queue.nextShuffleId(1, 'b', 'sig', allPlayable)).assertEqual('c');
      expect(queue.nextShuffleId(-1, 'b', 'sig', allPlayable)).assertEqual('a');
      expect(queue.nextShuffleId(1, 'b', 'sig', (id: string): boolean => id !== 'c')).assertEqual('a');
    });

    it('prefetches_sequential_next', 0, () => {
      const queue: PlaybackQueue = new PlaybackQueue();
      queue.setIds(['a', 'b', 'c']);
      const allPlayable = (id: string): boolean => true;
      expect(queue.prefetchNextId('b', false, false, '', allPlayable)).assertEqual('c');
      expect(queue.prefetchNextId('c', false, false, '', allPlayable)).assertEqual('a');
      expect(queue.prefetchNextId('c', true, false, '', allPlayable) === undefined).assertTrue();
    });

    it('prefetches_shuffle_next_and_skips', 0, () => {
      const queue: PlaybackQueue = new PlaybackQueue();
      queue.setIds(['a', 'b', 'c']);
      queue.shuffleOrder = ['b', 'a', 'c'];
      queue.shuffleVersion = 'sig';
      expect(queue.prefetchNextId('b', false, true, 'sig', (id: string): boolean => true)).assertEqual('a');
      expect(queue.prefetchNextId('b', false, true, 'sig', (id: string): boolean => id !== 'a'))
        .assertEqual('c');
    });
  });
}
