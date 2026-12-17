import { describe, expect, it } from '@ohos/hypium';
import { mergeOwnedSongKeys } from '../main/ets/service/cloud/CloudOwnedKeysRules';

function keysOf(set: Set<string>): string {
  const list: string[] = [];
  set.forEach((key: string) => {
    list.push(key);
  });
  list.sort();
  return list.join(',');
}

export default function cloudOwnedKeysRulesTest() {
  describe('mergeOwnedSongKeys', () => {
    it('unions_keys_without_mutating_and_skips_empty_keys', 0, () => {
      const existing: Set<string> = new Set<string>(['a', 'b']);
      const desired: Set<string> = new Set<string>(['b', 'c']);
      expect(keysOf(mergeOwnedSongKeys(existing, desired))).assertEqual('a,b,c');
      expect(keysOf(existing)).assertEqual('a,b');
      expect(keysOf(desired)).assertEqual('b,c');

      const kept: Set<string> = new Set<string>(['a']);
      expect(keysOf(mergeOwnedSongKeys(kept, new Set<string>()))).assertEqual('a');
      expect(keysOf(mergeOwnedSongKeys(new Set<string>(), new Set<string>(['', 'x'])))).assertEqual('x');
    });
  });
}
