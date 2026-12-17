import { describe, expect, it } from '@ohos/hypium';
import { pendingIdsWithoutFlushed } from '../main/ets/service/cloud/CloudPlaylistDeleteQueue';

export default function cloudPlaylistDeleteQueueTest() {
  describe('CloudPlaylistDeleteQueue', () => {
    it('removes_only_flushed_ids_and_keeps_order', 0, () => {
      const remaining: string[] = pendingIdsWithoutFlushed(['a', 'b', 'c'], ['a', 'c']);
      expect(remaining.length).assertEqual(1);
      expect(remaining[0]).assertEqual('b');

      const kept: string[] = pendingIdsWithoutFlushed(['a', 'b', 'c'], ['a']);
      expect(kept.length).assertEqual(2);
      expect(kept[0]).assertEqual('b');
      expect(kept[1]).assertEqual('c');

      expect(pendingIdsWithoutFlushed([], []).length).assertEqual(0);
      expect(pendingIdsWithoutFlushed(['a'], ['a']).length).assertEqual(0);
    });
  });
}
