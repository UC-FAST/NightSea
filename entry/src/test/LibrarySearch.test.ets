import { describe, expect, it } from '@ohos/hypium';
import { Song } from '../main/ets/model/Song';
import { PinyinHelper } from '../main/ets/common/PinyinHelper';
import { filterUnblockedSongs } from '../main/ets/common/library/LibraryData';

function makeSong(id: string, title: string, artist: string = '', album: string = ''): Song {
  const song: Song = new Song();
  song.id = id;
  song.title = title;
  song.artist = artist;
  song.album = album;
  return song;
}

function idsOf(songs: Song[]): string {
  const ids: string[] = [];
  for (let i = 0; i < songs.length; i++) {
    ids.push(songs[i].id);
  }
  return ids.join(',');
}

export default function librarySearchTest() {
  describe('library_search', () => {
    it('normalizes_query_and_matches_case_spaces_and_fields', 0, () => {
      expect(PinyinHelper.normalizeQuery('  A B  ')).assertEqual('ab');
      expect(PinyinHelper.matches('Alpha Song', ' a l ')).assertTrue();
      expect(PinyinHelper.matches('Alpha Song', 'x')).assertFalse();
      expect(PinyinHelper.matchesNormalized('Alpha Song', '')).assertTrue();
    });

    it('filters_by_query_blocked_and_empty_search', 0, () => {
      const songs: Song[] = [
        makeSong('s1', 'Alpha', 'A', 'X'),
        makeSong('s2', 'Beta', 'B', 'Y'),
        makeSong('s3', 'Alpha Live', 'A', 'Z')
      ];
      expect(idsOf(filterUnblockedSongs(songs, '', []))).assertEqual('s1,s2,s3');
      expect(idsOf(filterUnblockedSongs(songs, '  ', []))).assertEqual('s1,s2,s3');
      expect(idsOf(filterUnblockedSongs(songs, 'alpha', []))).assertEqual('s1,s3');
      expect(idsOf(filterUnblockedSongs(songs, 'alpha', ['s3']))).assertEqual('s1');
      expect(idsOf(filterUnblockedSongs(songs, 'beta', ['s2']))).assertEqual('');
    });
  });
}
