import { describe, expect, it } from '@ohos/hypium';
import { BoundedStringCache } from '../main/ets/common/BoundedStringCache';

export default function boundedStringCacheTest() {
  describe('BoundedStringCache', () => {
    it('evicts_oldest_insertion_order', 0, () => {
      const cache: BoundedStringCache = new BoundedStringCache(2);
      cache.set('a', '1');
      cache.set('b', '2');
      cache.set('c', '3');
      expect(cache.size()).assertEqual(2);
      expect(cache.get('a')).assertEqual(undefined);
      expect(cache.get('b')).assertEqual('2');
      expect(cache.get('c')).assertEqual('3');
    });

    it('updates_existing_key_without_evicting_others', 0, () => {
      const cache: BoundedStringCache = new BoundedStringCache(2);
      cache.set('a', '1');
      cache.set('b', '2');
      cache.set('a', '11');
      expect(cache.size()).assertEqual(2);
      expect(cache.get('a')).assertEqual('11');
      expect(cache.get('b')).assertEqual('2');
      cache.set('c', '3');
      expect(cache.get('a')).assertEqual(undefined);
      expect(cache.get('b')).assertEqual('2');
      expect(cache.get('c')).assertEqual('3');
    });

    it('clears_and_clamps_limit', 0, () => {
      const cache: BoundedStringCache = new BoundedStringCache(0);
      cache.set('a', '1');
      cache.set('b', '2');
      expect(cache.size()).assertEqual(1);
      expect(cache.get('b')).assertEqual('2');
      cache.clear();
      expect(cache.size()).assertEqual(0);
      expect(cache.get('b')).assertEqual(undefined);
    });
  });
}
