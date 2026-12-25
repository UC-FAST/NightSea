import { describe, expect, it } from '@ohos/hypium';
import {
  buildErrorJson,
  buildFavoriteJson,
  buildWebAuthResultJson,
  buildWebDownloadName,
  buildWebLibraryJson,
  buildWebLibraryUnchangedJson,
  buildWebLyricsJson,
  buildWebQuizResponseJson,
  buildWebSystemAuthStartJson,
  buildWebSystemAuthStatusJson,
  computeLibraryRev,
  WebAuthResultPayload,
  WebFavoritePayload,
  WebLibraryFullPayload,
  WebLibrarySong,
  WebLibraryUnchangedPayload,
  WebLyricsPayload,
  WebQuizResponsePayload,
  WebSystemAuthStartPayload,
  WebSystemAuthStatusPayload
} from '../main/ets/service/musicweb/MusicWebPayloads';
import { WebQuizDraft, WebQuizKind } from '../main/ets/service/musicweb/MusicWebQuiz';

function makeSong(id: string, title: string, artist: string, fav: boolean, cover: string): WebLibrarySong {
  const song: WebLibrarySong = {
    id: id,
    title: title,
    artist: artist,
    album: '专辑',
    durationMs: 185000,
    cover: cover,
    downloadName: id + '.mp3',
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
      expect(full.songs[0].downloadName).assertEqual('s1.mp3');
      expect(full.songs[1].title).assertEqual('Quote "and" \\ slash');
      expect(full.songs[1].fav).assertFalse();
      const unchangedText: string = buildWebLibraryUnchangedJson('rev1', true);
      const unchanged: WebLibraryUnchangedPayload = JSON.parse(unchangedText) as WebLibraryUnchangedPayload;
      expect(unchanged.rev).assertEqual('rev1');
      expect(unchanged.lowPower).assertTrue();
      expect(unchanged.unchanged).assertTrue();
      expect(unchangedText.indexOf('songs')).assertEqual(-1);
    });

    it('builds_web_download_names', 0, () => {
      expect(buildWebDownloadName('s1', '/storage/music/歌曲 - 歌手.flac', ''))
        .assertEqual('歌曲 - 歌手.flac');
      expect(buildWebDownloadName('s2', '/storage/music/a.mp3', 'file://docs/storage/Users/currentUser/Music/orig.MP3'))
        .assertEqual('a.mp3');
      expect(buildWebDownloadName('abc',
        '/data/sandbox/abc.mp3', 'file://docs/storage/Users/currentUser/Music/My%20Song.m4a?x=1'))
        .assertEqual('My Song.m4a');
      expect(buildWebDownloadName('abc', '', 'C:\\Music\\bad:name*.ogg')).assertEqual('bad_name_.ogg');
      expect(buildWebDownloadName('abc', '/x/bad\u0001name.mp3', '')).assertEqual('bad_name.mp3');
      expect(buildWebDownloadName('a/b', '', '')).assertEqual('nightsea_a_b');
      expect(buildWebDownloadName('abc', '/x/..', '')).assertEqual('nightsea_abc');
      expect(buildWebDownloadName('abc', '/x/.', '')).assertEqual('nightsea_abc');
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

    it('builds_source_lyrics_fields_and_network_failure_state', 0, () => {
      const lrc: string = '[00:01.00]hello\n[00:02.50]bye\n';
      const netease: WebLyricsPayload =
        JSON.parse(buildWebLyricsJson('s5', lrc, 60000, '版权', 'netease')) as WebLyricsPayload;
      expect(netease.hasLyrics).assertTrue();
      expect(netease.source).assertEqual('netease');
      expect(netease.networkFailed).assertFalse();
      expect(netease.copyright).assertEqual('版权');
      const defaultPayload: WebLyricsPayload =
        JSON.parse(buildWebLyricsJson('s5', lrc, 60000, '版权')) as WebLyricsPayload;
      expect(defaultPayload.source).assertEqual('');
      expect(defaultPayload.networkFailed).assertFalse();
      const failed: WebLyricsPayload =
        JSON.parse(buildWebLyricsJson('s6', '', 0, '', 'qq', true)) as WebLyricsPayload;
      expect(failed.hasLyrics).assertFalse();
      expect(failed.source).assertEqual('qq');
      expect(failed.networkFailed).assertTrue();
      expect(failed.copyright).assertEqual('');
      expect(failed.lines.length).assertEqual(0);
      const miss: WebLyricsPayload =
        JSON.parse(buildWebLyricsJson('s7', '', 0, '', 'netease', false)) as WebLyricsPayload;
      expect(miss.hasLyrics).assertFalse();
      expect(miss.source).assertEqual('netease');
      expect(miss.networkFailed).assertFalse();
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

    it('builds_auth_and_quiz_payloads_without_leaking_correct_flags', 0, () => {
      const authText: string = buildWebAuthResultJson(true, true, 'member', '', 0);
      const auth: WebAuthResultPayload = JSON.parse(authText) as WebAuthResultPayload;
      expect(auth.ok).assertTrue();
      expect(auth.authed).assertTrue();
      expect(auth.role).assertEqual('member');
      expect(auth.error).assertEqual('');
      expect(auth.retryAfterSec).assertEqual(0);
      const failed: WebAuthResultPayload =
        JSON.parse(buildWebAuthResultJson(false, false, '', 'wrong_answer', 0)) as WebAuthResultPayload;
      expect(failed.ok).assertFalse();
      expect(failed.authed).assertFalse();
      expect(failed.error).assertEqual('wrong_answer');
      const limited: WebAuthResultPayload =
        JSON.parse(buildWebAuthResultJson(false, false, '', 'rate_limited', 42)) as WebAuthResultPayload;
      expect(limited.retryAfterSec).assertEqual(42);

      const draft: WebQuizDraft = {
        kind: WebQuizKind.RECENT_PLAYED,
        multi: true,
        options: [
          { id: 'a', label: '歌名', sub: '歌手', correct: true },
          { id: 'b', label: '另一首', sub: '', correct: false }
        ]
      };
      const quizText: string = buildWebQuizResponseJson('qid1', draft);
      const response: WebQuizResponsePayload = JSON.parse(quizText) as WebQuizResponsePayload;
      expect(response.ok).assertTrue();
      expect(response.authed).assertFalse();
      expect(response.role).assertEqual('');
      expect(response.quiz.quizId).assertEqual('qid1');
      expect(response.quiz.kind).assertEqual('recent_played');
      expect(response.quiz.multi).assertTrue();
      expect(response.quiz.options.length).assertEqual(2);
      expect(response.quiz.options[0].id).assertEqual('a');
      expect(response.quiz.options[0].label).assertEqual('歌名');
      expect(response.quiz.options[0].sub).assertEqual('歌手');
      expect(response.quiz.options[1].sub).assertEqual('');
      expect(quizText.indexOf('correct') < 0).assertTrue();
    });

    it('builds_system_auth_start_and_status_payloads', 0, () => {
      const startText: string = buildWebSystemAuthStartJson(true, 'req1', '123456', 120, 1500, 'ignored', 9);
      const start: WebSystemAuthStartPayload = JSON.parse(startText) as WebSystemAuthStartPayload;
      expect(start.ok).assertTrue();
      expect(start.requestId).assertEqual('req1');
      expect(start.code).assertEqual('123456');
      expect(start.expiresInSec).assertEqual(120);
      expect(start.pollIntervalMs).assertEqual(1500);
      expect(start.error).assertEqual('');
      expect(start.retryAfterSec).assertEqual(0);

      const limitedText: string =
        buildWebSystemAuthStartJson(false, 'req1', '123456', 120, 1500, 'rate_limited', 12);
      const limited: WebSystemAuthStartPayload = JSON.parse(limitedText) as WebSystemAuthStartPayload;
      expect(limited.ok).assertFalse();
      expect(limited.requestId).assertEqual('');
      expect(limited.code).assertEqual('');
      expect(limited.expiresInSec).assertEqual(0);
      expect(limited.pollIntervalMs).assertEqual(1500);
      expect(limited.error).assertEqual('rate_limited');
      expect(limited.retryAfterSec).assertEqual(12);

      const approvedText: string = buildWebSystemAuthStatusJson(true, 'approved', true, 'member', '', 0);
      const approved: WebSystemAuthStatusPayload = JSON.parse(approvedText) as WebSystemAuthStatusPayload;
      expect(approved.ok).assertTrue();
      expect(approved.status).assertEqual('approved');
      expect(approved.authed).assertTrue();
      expect(approved.role).assertEqual('member');
      expect(approved.error).assertEqual('');
      expect(approved.retryAfterSec).assertEqual(0);

      const pendingText: string = buildWebSystemAuthStatusJson(true, 'pending', false, '', '', 0);
      const pending: WebSystemAuthStatusPayload = JSON.parse(pendingText) as WebSystemAuthStatusPayload;
      expect(pending.ok).assertTrue();
      expect(pending.status).assertEqual('pending');
      expect(pending.authed).assertFalse();
      expect(pending.role).assertEqual('');
    });
  });
}
