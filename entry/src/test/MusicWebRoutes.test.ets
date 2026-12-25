import { describe, expect, it } from '@ohos/hypium';
import {
  resolveWebRoute,
  WebRoute,
  WebRouteKind
} from '../main/ets/service/musicweb/MusicWebRoutes';
import { parseQueryString } from '../main/ets/service/musicweb/MusicWebProtocol';

function emptyQuery(): Map<string, string> {
  return new Map<string, string>();
}

export default function musicWebRoutesTest() {
  describe('music_web_routes', () => {
    it('matches_static_and_library_routes', 0, () => {
      const index: WebRoute = resolveWebRoute('GET', '/', emptyQuery());
      expect(index.kind).assertEqual(WebRouteKind.STATIC);
      expect(index.asset?.rawPath).assertEqual('web/index.html');
      const headJs: WebRoute = resolveWebRoute('HEAD', '/assets/app.js', emptyQuery());
      expect(headJs.kind).assertEqual(WebRouteKind.STATIC);
      const library: WebRoute = resolveWebRoute('GET', '/api/library',
        parseQueryString('rev=9f3a_4'));
      expect(library.kind).assertEqual(WebRouteKind.LIBRARY);
      expect(library.rev).assertEqual('9f3a_4');
      const noRev: WebRoute = resolveWebRoute('GET', '/api/library', emptyQuery());
      expect(noRev.kind).assertEqual(WebRouteKind.LIBRARY);
      expect(noRev.rev).assertEqual('');
      const postLibrary: WebRoute = resolveWebRoute('POST', '/api/library', emptyQuery());
      expect(postLibrary.kind).assertEqual(WebRouteKind.METHOD_NOT_ALLOWED);
      expect(postLibrary.allowedMethods).assertEqual('GET');
      const postStatic: WebRoute = resolveWebRoute('POST', '/assets/app.css', emptyQuery());
      expect(postStatic.kind).assertEqual(WebRouteKind.METHOD_NOT_ALLOWED);
      expect(postStatic.allowedMethods).assertEqual('GET, HEAD');
    });

    it('matches_song_id_routes_and_decodes_ids', 0, () => {
      const lyrics: WebRoute = resolveWebRoute('GET', '/api/lyrics/song-1', emptyQuery());
      expect(lyrics.kind).assertEqual(WebRouteKind.LYRICS);
      expect(lyrics.id).assertEqual('song-1');
      const decoded: WebRoute = resolveWebRoute('GET', '/api/lyrics/a%20b', emptyQuery());
      expect(decoded.kind).assertEqual(WebRouteKind.LYRICS);
      expect(decoded.id).assertEqual('a b');
      const cover: WebRoute = resolveWebRoute('GET', '/api/cover/song-1', emptyQuery());
      expect(cover.kind).assertEqual(WebRouteKind.COVER);
      const stream: WebRoute = resolveWebRoute('GET', '/api/stream/song-1', emptyQuery());
      expect(stream.kind).assertEqual(WebRouteKind.STREAM);
      expect(stream.id).assertEqual('song-1');
      const streamHead: WebRoute = resolveWebRoute('HEAD', '/api/stream/song-1', emptyQuery());
      expect(streamHead.kind).assertEqual(WebRouteKind.STREAM);
      const favorite: WebRoute = resolveWebRoute('POST', '/api/favorite/song-1', emptyQuery());
      expect(favorite.kind).assertEqual(WebRouteKind.FAVORITE);
      expect(favorite.id).assertEqual('song-1');
    });

    it('matches_lyrics_source_query_and_rejects_unknown_source', 0, () => {
      const netease: WebRoute = resolveWebRoute('GET', '/api/lyrics/song-1',
        parseQueryString('source=netease'));
      expect(netease.kind).assertEqual(WebRouteKind.LYRICS);
      expect(netease.id).assertEqual('song-1');
      expect(netease.source).assertEqual('netease');
      const qq: WebRoute = resolveWebRoute('GET', '/api/lyrics/song-1',
        parseQueryString('source=qq'));
      expect(qq.kind).assertEqual(WebRouteKind.LYRICS);
      expect(qq.source).assertEqual('qq');
      const noSource: WebRoute = resolveWebRoute('GET', '/api/lyrics/song-1', emptyQuery());
      expect(noSource.kind).assertEqual(WebRouteKind.LYRICS);
      expect(noSource.source).assertEqual('');
      const emptySource: WebRoute = resolveWebRoute('GET', '/api/lyrics/song-1',
        parseQueryString('source='));
      expect(emptySource.kind).assertEqual(WebRouteKind.LYRICS);
      expect(emptySource.source).assertEqual('');
      expect(resolveWebRoute('GET', '/api/lyrics/song-1', parseQueryString('source=lrclib')).kind)
        .assertEqual(WebRouteKind.BAD_REQUEST);
      expect(resolveWebRoute('GET', '/api/lyrics/song-1', parseQueryString('source=NetEase')).kind)
        .assertEqual(WebRouteKind.BAD_REQUEST);
      const postBadSource: WebRoute = resolveWebRoute('POST', '/api/lyrics/song-1',
        parseQueryString('source=foo'));
      expect(postBadSource.kind).assertEqual(WebRouteKind.METHOD_NOT_ALLOWED);
      expect(postBadSource.allowedMethods).assertEqual('GET');
    });

    it('rejects_wrong_methods_bad_ids_and_unknown_paths', 0, () => {
      const postLyrics: WebRoute = resolveWebRoute('POST', '/api/lyrics/song-1', emptyQuery());
      expect(postLyrics.kind).assertEqual(WebRouteKind.METHOD_NOT_ALLOWED);
      expect(postLyrics.allowedMethods).assertEqual('GET');
      const getFavorite: WebRoute = resolveWebRoute('GET', '/api/favorite/song-1', emptyQuery());
      expect(getFavorite.kind).assertEqual(WebRouteKind.METHOD_NOT_ALLOWED);
      expect(getFavorite.allowedMethods).assertEqual('POST');
      const postStream: WebRoute = resolveWebRoute('POST', '/api/stream/song-1', emptyQuery());
      expect(postStream.kind).assertEqual(WebRouteKind.METHOD_NOT_ALLOWED);
      expect(postStream.allowedMethods).assertEqual('GET, HEAD');
      expect(resolveWebRoute('GET', '/api/lyrics/', emptyQuery()).kind).assertEqual(WebRouteKind.NOT_FOUND);
      expect(resolveWebRoute('GET', '/api/lyrics/a/b', emptyQuery()).kind).assertEqual(WebRouteKind.NOT_FOUND);
      expect(resolveWebRoute('GET', '/api/lyrics/%2e%2e', emptyQuery()).kind).assertEqual(WebRouteKind.NOT_FOUND);
      expect(resolveWebRoute('GET', '/api/cover/%E0%A4%A', emptyQuery()).kind).assertEqual(WebRouteKind.BAD_REQUEST);
      expect(resolveWebRoute('GET', '/assets/secret.js', emptyQuery()).kind).assertEqual(WebRouteKind.NOT_FOUND);
      expect(resolveWebRoute('GET', '/api/unknown', emptyQuery()).kind).assertEqual(WebRouteKind.NOT_FOUND);
      expect(resolveWebRoute('GET', 'api/library', emptyQuery()).kind).assertEqual(WebRouteKind.BAD_REQUEST);
      let longId: string = '';
      for (let i = 0; i < 200; i++) {
        longId += 'x';
      }
      expect(resolveWebRoute('GET', '/api/stream/' + longId, emptyQuery()).kind).assertEqual(WebRouteKind.NOT_FOUND);
    });

    it('matches_auth_routes_and_rejects_wrong_methods', 0, () => {
      expect(resolveWebRoute('GET', '/api/auth/status', emptyQuery()).kind).assertEqual(WebRouteKind.AUTH_STATUS);
      const postStatus: WebRoute = resolveWebRoute('POST', '/api/auth/status', emptyQuery());
      expect(postStatus.kind).assertEqual(WebRouteKind.METHOD_NOT_ALLOWED);
      expect(postStatus.allowedMethods).assertEqual('GET');
      expect(resolveWebRoute('POST', '/api/auth/quiz', emptyQuery()).kind).assertEqual(WebRouteKind.AUTH_QUIZ);
      expect(resolveWebRoute('POST', '/api/auth/answer', emptyQuery()).kind).assertEqual(WebRouteKind.AUTH_ANSWER);
      expect(resolveWebRoute('POST', '/api/auth/guest', emptyQuery()).kind).assertEqual(WebRouteKind.AUTH_GUEST);
      const getQuiz: WebRoute = resolveWebRoute('GET', '/api/auth/quiz', emptyQuery());
      expect(getQuiz.kind).assertEqual(WebRouteKind.METHOD_NOT_ALLOWED);
      expect(getQuiz.allowedMethods).assertEqual('POST');
      const getAnswer: WebRoute = resolveWebRoute('GET', '/api/auth/answer', emptyQuery());
      expect(getAnswer.kind).assertEqual(WebRouteKind.METHOD_NOT_ALLOWED);
      expect(getAnswer.allowedMethods).assertEqual('POST');
      const getGuest: WebRoute = resolveWebRoute('GET', '/api/auth/guest', emptyQuery());
      expect(getGuest.kind).assertEqual(WebRouteKind.METHOD_NOT_ALLOWED);
      expect(getGuest.allowedMethods).assertEqual('POST');
      expect(resolveWebRoute('GET', '/api/auth/unknown', emptyQuery()).kind).assertEqual(WebRouteKind.NOT_FOUND);
      expect(resolveWebRoute('GET', '/api/auth/status/x', emptyQuery()).kind).assertEqual(WebRouteKind.NOT_FOUND);
    });

    it('matches_system_auth_routes_and_validates_request_id', 0, () => {
      expect(resolveWebRoute('POST', '/api/auth/system/start', emptyQuery()).kind)
        .assertEqual(WebRouteKind.AUTH_SYSTEM_START);
      const getStart: WebRoute = resolveWebRoute('GET', '/api/auth/system/start', emptyQuery());
      expect(getStart.kind).assertEqual(WebRouteKind.METHOD_NOT_ALLOWED);
      expect(getStart.allowedMethods).assertEqual('POST');
      const status: WebRoute = resolveWebRoute('GET', '/api/auth/system/status',
        parseQueryString('id=abc123'));
      expect(status.kind).assertEqual(WebRouteKind.AUTH_SYSTEM_STATUS);
      expect(status.id).assertEqual('abc123');
      expect(resolveWebRoute('GET', '/api/auth/system/status', emptyQuery()).kind)
        .assertEqual(WebRouteKind.BAD_REQUEST);
      expect(resolveWebRoute('GET', '/api/auth/system/status', parseQueryString('id=')).kind)
        .assertEqual(WebRouteKind.BAD_REQUEST);
      let longId: string = '';
      for (let i = 0; i < 65; i++) {
        longId += 'x';
      }
      expect(resolveWebRoute('GET', '/api/auth/system/status', parseQueryString('id=' + longId)).kind)
        .assertEqual(WebRouteKind.BAD_REQUEST);
      const postStatus: WebRoute = resolveWebRoute('POST', '/api/auth/system/status',
        parseQueryString('id=abc'));
      expect(postStatus.kind).assertEqual(WebRouteKind.METHOD_NOT_ALLOWED);
      expect(postStatus.allowedMethods).assertEqual('GET');
      expect(resolveWebRoute('POST', '/api/auth/system/cancel', emptyQuery()).kind)
        .assertEqual(WebRouteKind.AUTH_SYSTEM_CANCEL);
      const getCancel: WebRoute = resolveWebRoute('GET', '/api/auth/system/cancel', emptyQuery());
      expect(getCancel.kind).assertEqual(WebRouteKind.METHOD_NOT_ALLOWED);
      expect(getCancel.allowedMethods).assertEqual('POST');
    });

    it('matches_pin_auth_route_and_rejects_wrong_methods', 0, () => {
      expect(resolveWebRoute('POST', '/api/auth/pin', emptyQuery()).kind)
        .assertEqual(WebRouteKind.AUTH_PIN);
      const getPin: WebRoute = resolveWebRoute('GET', '/api/auth/pin', emptyQuery());
      expect(getPin.kind).assertEqual(WebRouteKind.METHOD_NOT_ALLOWED);
      expect(getPin.allowedMethods).assertEqual('POST');
      expect(resolveWebRoute('GET', '/api/auth/pin/x', emptyQuery()).kind).assertEqual(WebRouteKind.NOT_FOUND);
    });
  });
}
