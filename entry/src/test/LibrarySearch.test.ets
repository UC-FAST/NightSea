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

    it('matches_simplified_and_traditional_queries_both_directions', 0, () => {
      const map: Map<string, string> = new Map<string, string>();
      map.set('後', '后');
      map.set('來', '来');
      map.set('劉', '刘');
      PinyinHelper.setSimplifierForTest((text: string): string => {
        let out: string = '';
        for (let i = 0; i < text.length; i++) {
          const ch: string = text.charAt(i);
          const mapped: string | undefined = map.get(ch);
          out += mapped !== undefined ? mapped : ch;
        }
        return out;
      });
      try {
        expect(PinyinHelper.simplified('後來')).assertEqual('后来');
        expect(PinyinHelper.normalizeQuery(' 後來 ')).assertEqual('后来');
        expect(PinyinHelper.matches('後來', '后来')).assertTrue();
        expect(PinyinHelper.matches('後來', '後')).assertTrue();
        expect(PinyinHelper.matches('后来', '後來')).assertTrue();
        expect(PinyinHelper.matches('刘若英', '劉若英')).assertTrue();
        expect(PinyinHelper.matches('後來', '以后')).assertFalse();

        const songs: Song[] = [makeSong('t1', '後來', '劉若英', '我等你')];
        expect(idsOf(filterUnblockedSongs(songs, '后来', []))).assertEqual('t1');
        expect(idsOf(filterUnblockedSongs(songs, '刘若英', []))).assertEqual('t1');
        expect(idsOf(filterUnblockedSongs(songs, '不存在', []))).assertEqual('');
      } finally {
        PinyinHelper.setSimplifierForTest(undefined);
      }
    });

    it('skips_simplification_for_latin_text', 0, () => {
      expect(PinyinHelper.simplified('Alpha Song')).assertEqual('Alpha Song');
      expect(PinyinHelper.normalizeQuery('  A B  ')).assertEqual('ab');
      expect(PinyinHelper.matches('Alpha Song', ' a l ')).assertTrue();
    });

    it('reports_match_tiers_from_exact_to_initials', 0, () => {
      expect(PinyinHelper.matchTier('Alpha', 'alpha')).assertEqual(4);
      expect(PinyinHelper.matchTier('Alpha Song', 'alpha')).assertEqual(3);
      expect(PinyinHelper.matchTier('Alpha Song', 'lpha')).assertEqual(2);
      expect(PinyinHelper.matchTier('Alpha Song', 'asong')).assertEqual(1);
      expect(PinyinHelper.matchTier('Alpha Song', 'x')).assertEqual(0);
      expect(PinyinHelper.matchTier('Alpha Song', '')).assertEqual(0);
      expect(PinyinHelper.matchTier('', 'alpha')).assertEqual(0);
    });

    it('matches_unordered_han_for_japanese_titles', 0, () => {
      const map: Map<string, string> = new Map<string, string>();
      map.set('銀', '银');
      map.set('龍', '龙');
      PinyinHelper.setSimplifierForTest((text: string): string => {
        let out: string = '';
        for (let i = 0; i < text.length; i++) {
          const ch: string = text.charAt(i);
          const mapped: string | undefined = map.get(ch);
          out += mapped !== undefined ? mapped : ch;
        }
        return out;
      });
      try {
        expect(PinyinHelper.matches('銀の龍の背に乗って', '银龙')).assertTrue();
        expect(PinyinHelper.matchTier('銀の龍の背に乗って', '银龙')).assertEqual(1);
        expect(PinyinHelper.matchTier('銀の龍の背に乗って', '银龙背')).assertEqual(1);
        expect(PinyinHelper.matchTier('銀の龍の背に乗って', '龙银')).assertEqual(1);
        expect(PinyinHelper.matchTier('銀の龍の背に乗って', '银龙龙')).assertEqual(0);
        expect(PinyinHelper.matchTier('一二三', '三一')).assertEqual(1);
        expect(PinyinHelper.matchTier('一二三', '三二一')).assertEqual(1);
        expect(PinyinHelper.matchTier('一二三', '三三')).assertEqual(0);
        expect(PinyinHelper.matchTier('一二三', '四一')).assertEqual(0);

        const jp: Song = makeSong('jp1', '銀の龍の背に乗って', '歌手', '专辑');
        expect(idsOf(filterUnblockedSongs([jp], '银龙', []))).assertEqual('jp1');
        expect(idsOf(filterUnblockedSongs([jp], '龙银', []))).assertEqual('jp1');
        expect(idsOf(filterUnblockedSongs([jp], '银龙龙', []))).assertEqual('');
        const dash: Song = makeSong('jp2', '银-龙', '歌手', '专辑');
        expect(idsOf(filterUnblockedSongs([dash], '银龙', []))).assertEqual('jp2');
      } finally {
        PinyinHelper.setSimplifierForTest(undefined);
      }
    });
  });
}
