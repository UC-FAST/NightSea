import { describe, expect, it } from '@ohos/hypium';
import {
  buildErrorJson,
  buildFavoriteJson,
  buildWebLibraryJson,
  buildWebLibraryUnchangedJson,
  buildWebLyricsJson,
  computeLibraryRev,
  WebFavoritePayload,
  WebLibraryFullPayload,
  WebLibrarySong,
  WebLibraryUnchangedPayload,
  WebLyricsPayload
} from '../main/ets/service/musicweb/MusicWebPayloads';

function makeSong(id: string, title: string, artist: string, fav: boolean, cover: string): WebLibrarySong {
  const song: WebLibrarySong = {
    id: id,
    title: title,
    artist: artist,
    album: '专辑',
    durationMs: 185000,
    cover: cover,
    fav: fav
  };
  return song;
}

export default function musicWebPayloadsTest() {
  describe('music_web_payloads', () => {
    it('builds_library_full_and_unchanged_payloads', 0, () => {
      const songs: WebLibrarySong[] = [
        makeSong('s1', '第一首', '歌手甲', true, 'cv_1.png'),
        makeSong('s2', 'Quote "and" \\ slash', '歌手乙', false, '')
      ];
      const fullText: string = buildWebLibraryJson('rev1', false, songs);
      const full: WebLibraryFullPayload = JSON.parse(fullText) as WebLibraryFullPayload;
      expect(full.rev).assertEqual('rev1');
      expect(full.lowPower).assertFalse();
      expect(full.songs.length).assertEqual(2);
      expect(full.songs[0].id).assertEqual('s1');
      expect(full.songs[0].title).assertEqual('第一首');
      expect(full.songs[0].fav).assertTrue();
      expect(full.songs[0].cover).assertEqual('cv_1.png');
      expect(full.songs[1].title).assertEqual('Quote "and" \\ slash');
      expect(full.songs[1].fav).assertFalse();
      const unchangedText: string = buildWebLibraryUnchangedJson('rev1', true);
      const unchanged: WebLibraryUnchangedPayload = JSON.parse(unchangedText) as WebLibraryUnchangedPayload;
      expect(unchanged.rev).assertEqual('rev1');
      expect(unchanged.lowPower).assertTrue();
      expect(unchanged.unchanged).assertTrue();
      expect(unchangedText.indexOf('songs')).assertEqual(-1);
    });

    it('changes_rev_when_any_library_dimension_changes', 0, () => {
      const base: string = computeLibraryRev(1, 2, 0, 10);
      expect(base.length > 0).assertTrue();
      expect(computeLibraryRev(1, 2, 0, 10)).assertEqual(base);
      expect(computeLibraryRev(2, 2, 0, 10) === base).assertFalse();
      expect(computeLibraryRev(1, 3, 0, 10) === base).assertFalse();
      expect(computeLibraryRev(1, 2, 1, 10) === base).assertFalse();
      expect(computeLibraryRev(1, 2, 0, 11) === base).assertFalse();
    });

    it('builds_timed_lyrics_with_translation_and_romaji', 0, () => {
      const lrc: string = '[00:01.00]hello\n[00:02.50]bye\n[translation]\n[00:01.00]你好\n[00:02.50]再见\n' +
        '[romaji]\n[00:01.00]konnichiwa\n';
      const lrcText: string = buildWebLyricsJson('s1', lrc, 60000, '版权说明\n翻译版权说明');
      const payload: WebLyricsPayload = JSON.parse(lrcText) as WebLyricsPayload;
      expect(payload.songId).assertEqual('s1');
      expect(payload.hasLyrics).assertTrue();
      expect(payload.hasTimeline).assertTrue();
      expect(payload.hasTranslation).assertTrue();
      expect(payload.hasRomaji).assertTrue();
      expect(payload.copyright).assertEqual('版权说明\n翻译版权说明');
      expect(payload.lines.length).assertEqual(2);
      expect(payload.lines[0].t).assertEqual(1000);
      expect(payload.lines[0].text).assertEqual('hello');
      expect(payload.lines[0].tr).assertEqual('你好');
      expect(payload.lines[0].ro).assertEqual('konnichiwa');
      expect(payload.lines[1].t).assertEqual(2500);
      expect(payload.lines[1].tr).assertEqual('再见');
      expect(payload.lines[1].ro).assertEqual('');
    });

    it('estimates_timeline_for_untimed_lyrics_and_handles_empty', 0, () => {
      const plain: string = '第一行\n第二行\n第三行\n';
      const estimated: WebLyricsPayload = JSON.parse(buildWebLyricsJson('s2', plain, 12000, '版权')) as WebLyricsPayload;
      expect(estimated.hasLyrics).assertTrue();
      expect(estimated.hasTimeline).assertFalse();
      expect(estimated.copyright).assertEqual('版权');
      expect(estimated.lines.length).assertEqual(3);
      expect(estimated.lines[0].t).assertEqual(3000);
      expect(estimated.lines[1].t).assertEqual(6000);
      expect(estimated.lines[2].t).assertEqual(9000);
      const zeroDuration: WebLyricsPayload = JSON.parse(buildWebLyricsJson('s2', plain, 0)) as WebLyricsPayload;
      expect(zeroDuration.lines[0].t).assertEqual(0);
      expect(zeroDuration.copyright).assertEqual('');
      const empty: WebLyricsPayload =
        JSON.parse(buildWebLyricsJson('s3', '   \n ', 1000, '不应出现')) as WebLyricsPayload;
      expect(empty.hasLyrics).assertFalse();
      expect(empty.copyright).assertEqual('');
      expect(empty.lines.length).assertEqual(0);
      const blankLrc: WebLyricsPayload =
        JSON.parse(buildWebLyricsJson('s4', '[ar:artist]\n', 1000, '不应出现')) as WebLyricsPayload;
      expect(blankLrc.hasLyrics).assertFalse();
      expect(blankLrc.copyright).assertEqual('');
    });

    it('builds_favorite_and_error_payloads', 0, () => {
      const ok: WebFavoritePayload = JSON.parse(buildFavoriteJson(true, true, 'rev9', '')) as WebFavoritePayload;
      expect(ok.ok).assertTrue();
      expect(ok.favorite).assertTrue();
      expect(ok.rev).assertEqual('rev9');
      expect(ok.error).assertEqual('');
      const failText: string = buildFavoriteJson(false, false, 'rev9', 'unknown_song');
      const fail: WebFavoritePayload = JSON.parse(failText) as WebFavoritePayload;
      expect(fail.ok).assertFalse();
      expect(fail.rev).assertEqual('');
      expect(fail.error).assertEqual('unknown_song');
      const errorText: string = buildErrorJson('not_found');
      expect(errorText.indexOf('"ok":false') >= 0).assertTrue();
      expect(errorText.indexOf('not_found') >= 0).assertTrue();
    });
  });
}
