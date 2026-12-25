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
  });
}
