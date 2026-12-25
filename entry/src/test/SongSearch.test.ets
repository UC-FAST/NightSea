import { describe, expect, it } from '@ohos/hypium';
import { Song } from '../main/ets/model/Song';
import { PinyinHelper } from '../main/ets/common/PinyinHelper';
import {
  rankSongsBySearch, songFileName, songMatchesSearchQuery, songSearchScore, songSearchSubtitleOverride
} from '../main/ets/common/library/SongSearch';
import {
  SearchHighlightSegment, searchHighlightSegments
} from '../main/ets/common/SearchHighlight';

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

function flagText(segments: SearchHighlightSegment[]): string {
  const parts: string[] = [];
  for (let i = 0; i < segments.length; i++) {
    parts.push(`${segments[i].highlighted ? '1' : '0'}:${segments[i].text}`);
  }
  return parts.join('|');
}

export default function songSearchTest() {
  describe('song_search', () => {
    it('extracts_file_name_from_source_file_and_cloud_paths', 0, () => {
      const a: Song = makeSong('a', 'A');
      a.sourcePath = 'file://docs/storage/Users/currentUser/Music/My%20Song.mp3';
      a.filePath = '/data/x/other.mp3';
      expect(songFileName(a)).assertEqual('My Song.mp3');

      const b: Song = makeSong('b', 'B');
      b.filePath = 'file://docs/storage/Users/currentUser/Download/beta.flac?token=1#frag';
      expect(songFileName(b)).assertEqual('beta.flac');

      const c: Song = makeSong('c', 'C');
      c.cloudPath = 'audio/cloud-track.m4a';
      expect(songFileName(c)).assertEqual('cloud-track.m4a');

      const d: Song = makeSong('d', 'D');
      expect(songFileName(d)).assertEqual('');
    });

    it('scores_fields_by_weight_and_match_tier', 0, () => {
      const exact: Song = makeSong('exact', 'moon');
      expect(songSearchScore(exact, 'moon')).assertEqual(1004);
      const prefix: Song = makeSong('prefix', 'moonlight');
      expect(songSearchScore(prefix, 'moon')).assertEqual(1003);
      const sub: Song = makeSong('sub', 'blue moon');
      expect(songSearchScore(sub, 'moon')).assertEqual(1002);
      expect(songSearchScore(sub, 'moonie')).assertEqual(0);

      const artist: Song = makeSong('artist', 'x', 'moon');
      expect(songSearchScore(artist, 'moon')).assertEqual(404);
      const album: Song = makeSong('album', 'x', 'y', 'moon');
      expect(songSearchScore(album, 'moon')).assertEqual(204);

      const file: Song = makeSong('file', 'x', 'y', 'z');
      file.sourcePath = 'file://docs/storage/Users/currentUser/Music/moon.mp3';
      expect(songSearchScore(file, 'moon')).assertEqual(603);
      expect(songSearchScore(file, '')).assertEqual(0);
    });

    it('ranks_matches_by_relevance_and_keeps_stable_ties', 0, () => {
      const albumMatch: Song = makeSong('album', 'Other', 'X', 'moon');
      const artistMatch: Song = makeSong('artist', 'Other', 'moon', 'Y');
      const prefix1: Song = makeSong('prefix1', 'moon a');
      const exact: Song = makeSong('exact', 'Moon');
      const fileMatch: Song = makeSong('file', 'Other', 'X', 'Y');
      fileMatch.sourcePath = 'file://docs/storage/Users/currentUser/Music/moon.mp3';
      const sub: Song = makeSong('sub', 'Blue Moon');
      const prefix2: Song = makeSong('prefix2', 'moon b');
      const nonMatch: Song = makeSong('none', 'Other', 'X', 'Y');
      const songs: Song[] = [albumMatch, artistMatch, prefix1, exact, fileMatch, sub, prefix2, nonMatch];

      const ranked: Song[] = rankSongsBySearch(songs, 'moon');
      expect(idsOf(ranked)).assertEqual('exact,prefix1,prefix2,sub,file,artist,album');
      expect(idsOf(rankSongsBySearch(songs, 'zzz'))).assertEqual('');
      const all: Song[] = rankSongsBySearch(songs, '');
      expect(idsOf(all)).assertEqual('album,artist,prefix1,exact,file,sub,prefix2,none');
      expect(all.length === songs.length).assertTrue();
    });

    it('matches_japanese_title_and_file_name_by_unordered_han', 0, () => {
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
        const titleMatch: Song = makeSong('jp1', '銀の龍の背に乗って');
        expect(songMatchesSearchQuery(titleMatch, '银龙')).assertTrue();
        expect(songSearchScore(titleMatch, '银龙')).assertEqual(1001);

        const fileNameOnly: Song = makeSong('jp2', 'Other');
        fileNameOnly.sourcePath =
          'file://docs/storage/Users/currentUser/Music/銀の龍の背に乗って.mp3';
        expect(songMatchesSearchQuery(fileNameOnly, '银龙')).assertTrue();
        expect(songSearchSubtitleOverride(fileNameOnly, '银龙')).assertEqual('銀の龍の背に乗って.mp3');
        expect(songSearchScore(fileNameOnly, '银龙')).assertEqual(601);
      } finally {
        PinyinHelper.setSimplifierForTest(undefined);
      }
    });

    it('matches_query_against_file_name_and_builds_subtitle_override', 0, () => {
      const fileNameOnly: Song = makeSong('f1', 'Night', 'Singer', 'Album');
      fileNameOnly.sourcePath = 'file://docs/storage/Users/currentUser/Music/night_track.mp3';
      expect(songMatchesSearchQuery(fileNameOnly, 'night_track')).assertTrue();
      expect(songSearchSubtitleOverride(fileNameOnly, 'night_track')).assertEqual('night_track.mp3');
      expect(songSearchSubtitleOverride(fileNameOnly, '')).assertEqual('');
      expect(songSearchSubtitleOverride(fileNameOnly, 'singer')).assertEqual('');
      expect(songMatchesSearchQuery(fileNameOnly, '')).assertTrue();

      const titleAndFile: Song = makeSong('f2', 'Night Track');
      titleAndFile.sourcePath = 'file://docs/storage/Users/currentUser/Music/night.mp3';
      expect(songMatchesSearchQuery(titleAndFile, 'night')).assertTrue();
      expect(songSearchSubtitleOverride(titleAndFile, 'night')).assertEqual('');
      expect(songSearchScore(titleAndFile, 'night')).assertEqual(1003);
      expect(songSearchScore(titleAndFile, 'night.mp3')).assertEqual(604);

      const chineseFile: Song = makeSong('f3', 'Quiet');
      chineseFile.sourcePath = 'file://docs/storage/Users/currentUser/Music/晴天.mp3';
      expect(songMatchesSearchQuery(chineseFile, '晴天')).assertTrue();
      expect(songSearchSubtitleOverride(chineseFile, '晴天')).assertEqual('晴天.mp3');
    });
  });

  describe('search_highlight', () => {
    it('highlights_literal_matches_case_insensitive', 0, () => {
      expect(flagText(searchHighlightSegments('Alpha ALPHA alpha', 'alpha')))
        .assertEqual('1:Alpha|0: |1:ALPHA|0: |1:alpha');
      expect(flagText(searchHighlightSegments('ababa', 'aba'))).assertEqual('1:aba|0:ba');
      expect(searchHighlightSegments('Alpha', 'x').length).assertEqual(0);
      expect(searchHighlightSegments('Alpha', '').length).assertEqual(0);
      expect(searchHighlightSegments('', 'alpha').length).assertEqual(0);
      expect(flagText(searchHighlightSegments('Alpha Song', 'asong'))).assertEqual('0:Alph|1:a|0: |1:Song');
    });

    it('highlights_pinyin_and_initials_matches', 0, () => {
      expect(flagText(searchHighlightSegments('W-B-X ~W-Boiled Extreme~', 'wbx')))
        .assertEqual('1:W|0:-|1:B|0:-|1:X|0: ~W-Boiled Extreme~');
      expect(flagText(searchHighlightSegments('W-B-X ~W-Boiled Extreme~', 'wbxw')))
        .assertEqual('1:W|0:-|1:B|0:-|1:X|0: ~|1:W|0:-Boiled Extreme~');
      expect(flagText(searchHighlightSegments('W-B-X ~W-Boiled Extreme~', 'wbe')))
        .assertEqual('0:W-B-X ~|1:W|0:-|1:B|0:oiled |1:E|0:xtreme~');
      expect(flagText(searchHighlightSegments('Night-Sea', 'nightsea'))).assertEqual('1:Night|0:-|1:Sea');
      expect(searchHighlightSegments('Alpha Song', 'zzz').length).assertEqual(0);
    });

    it('highlights_chinese_literal_matches', 0, () => {
      expect(flagText(searchHighlightSegments('晴天', '晴天'))).assertEqual('1:晴天');
      expect(flagText(searchHighlightSegments('我喜欢晴天', '晴天'))).assertEqual('0:我喜欢|1:晴天');
    });

    it('highlights_unordered_han_in_original_order', 0, () => {
      expect(flagText(searchHighlightSegments('银の龙の背に乗って', '银龙')))
        .assertEqual('1:银|0:の|1:龙|0:の背に乗って');
      expect(flagText(searchHighlightSegments('x银-龙y', '银龙'))).assertEqual('0:x|1:银|0:-|1:龙|0:y');
      expect(searchHighlightSegments('AxxBxxC', 'abc').length).assertEqual(0);
      expect(flagText(searchHighlightSegments('一二三', '三一'))).assertEqual('1:一|0:二|1:三');
      expect(flagText(searchHighlightSegments('一二三', '三二一'))).assertEqual('1:一二三');
      expect(flagText(searchHighlightSegments('一二三', '二三'))).assertEqual('0:一|1:二三');
      expect(searchHighlightSegments('一二三', '三三').length).assertEqual(0);
      expect(searchHighlightSegments('一二三', '四一').length).assertEqual(0);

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
        expect(flagText(searchHighlightSegments('銀の龍の背に乗って', '银龙')))
          .assertEqual('1:銀|0:の|1:龍|0:の背に乗って');
      } finally {
        PinyinHelper.setSimplifierForTest(undefined);
      }
    });

    it('highlights_traditional_text_for_simplified_query', 0, () => {
      const map: Map<string, string> = new Map<string, string>();
      map.set('愛', '爱');
      map.set('後', '后');
      map.set('來', '来');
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
        expect(flagText(searchHighlightSegments('我愛後來', '后来'))).assertEqual('0:我愛|1:後來');
        expect(searchHighlightSegments('我愛後來', '后来').length).assertEqual(2);
      } finally {
        PinyinHelper.setSimplifierForTest(undefined);
      }
    });
  });
}
