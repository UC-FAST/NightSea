import { describe, expect, it } from '@ohos/hypium';
import { addToSizeBucket, findMissingByHash } from '../main/ets/common/ImportDedupe';
import { Song } from '../main/ets/model/Song';

function song(id: string, size: number, contentHash: string): Song {
  const value: Song = new Song();
  value.id = id;
  value.size = size;
  value.contentHash = contentHash;
  return value;
}

function alwaysInLibrary(id: string): boolean {
  return id.length > 0;
}

export default function importDedupeTest() {
  describe('addToSizeBucket', () => {
    it('ignores_unknown_size_and_appends_same_size_candidates', 0, () => {
      const ignored: Map<number, Song[]> = new Map<number, Song[]>();
      addToSizeBucket(song('a', 0, ''), ignored);
      expect(ignored.size).assertEqual(0);

      const bySize: Map<number, Song[]> = new Map<number, Song[]>();
      addToSizeBucket(song('a', 10, ''), bySize);
      addToSizeBucket(song('b', 10, ''), bySize);
      expect(bySize.get(10)?.length).assertEqual(2);
    });
  });

  describe('findMissingByHash', () => {
    it('matches_only_unclaimed_in_library_hash_candidates', 0, () => {
      const candidates: Song[] = [song('a', 10, 'h1'), song('b', 10, 'h2')];
      const match: Song | undefined = findMissingByHash(candidates, 'h2', new Set<string>(), alwaysInLibrary);
      expect(match !== undefined).assertTrue();
      expect(match?.id).assertEqual('b');

      const claimed: Set<string> = new Set<string>();
      claimed.add('a');
      expect(findMissingByHash([song('a', 10, 'h1')], 'h1', claimed, alwaysInLibrary) === undefined).assertTrue();
      expect(findMissingByHash([song('a', 10, 'h1')], 'h1', new Set<string>(),
        (id: string): boolean => false) === undefined).assertTrue();
      expect(findMissingByHash([song('a', 10, 'h1')], 'h2', new Set<string>(), alwaysInLibrary) === undefined)
        .assertTrue();
    });
  });
}
