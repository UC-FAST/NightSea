import { describe, expect, it } from '@ohos/hypium';
import { pendingIdsWithoutFlushed } from '../main/ets/service/cloud/CloudPlaylistDeleteQueue';

export default function cloudPlaylistDeleteQueueTest() {
  describe('CloudPlaylistDeleteQueue', () => {
    it('removes_only_flushed_ids', 0, () => {
      const remaining: string[] = pendingIdsWithoutFlushed(['a', 'b', 'c'], ['a', 'c']);
      expect(remaining.length).assertEqual(1);
      expect(remaining[0]).assertEqual('b');
    });

    it('keeps_new_ids_enqueued_during_flush_in_order', 0, () => {
      const remaining: string[] = pendingIdsWithoutFlushed(['a', 'b', 'c'], ['a']);
      expect(remaining.length).assertEqual(2);
      expect(remaining[0]).assertEqual('b');
      expect(remaining[1]).assertEqual('c');
    });

    it('handles_empty_lists', 0, () => {
      expect(pendingIdsWithoutFlushed([], []).length).assertEqual(0);
      expect(pendingIdsWithoutFlushed(['a'], ['a']).length).assertEqual(0);
    });
  });
}
