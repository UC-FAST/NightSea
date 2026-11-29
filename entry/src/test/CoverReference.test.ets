import { describe, expect, it } from '@ohos/hypium';
import { isCoverStillReferenced } from '../main/ets/common/CoverReference';
import { Song } from '../main/ets/model/Song';

function song(id: string, coverPath: string): Song {
  const value: Song = new Song();
  value.id = id;
  value.coverPath = coverPath;
  return value;
}

export default function coverReferenceTest() {
  describe('isCoverStillReferenced', () => {
    it('ignores_empty_path', 0, () => {
      expect(isCoverStillReferenced('', 'a', [song('b', '')])).assertFalse();
    });

    it('detects_unique_reference', 0, () => {
      expect(isCoverStillReferenced('/covers/a.png', 'a', [song('b', '/covers/a.png')])).assertTrue();
    });

    it('detects_shared_reference', 0, () => {
      expect(isCoverStillReferenced('/covers/a.png', 'a',
        [song('a', '/covers/a.png'), song('b', '/covers/a.png')])).assertTrue();
    });

    it('ignores_reference_from_deleted_song', 0, () => {
      expect(isCoverStillReferenced('/covers/a.png', 'a', [song('a', '/covers/a.png')])).assertFalse();
    });

    it('ignores_other_cover_paths', 0, () => {
      expect(isCoverStillReferenced('/covers/a.png', 'a', [song('b', '/covers/b.png')])).assertFalse();
    });
  });
}
