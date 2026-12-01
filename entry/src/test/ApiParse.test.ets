import { describe, expect, it } from '@ohos/hypium';
import {
  isApiRejected, parseAlbumSongId, parseLyricText, parseSongCoverUrl, parseSongId
} from '../main/ets/common/LyricsApi';
import { parseQqAlbumMid, parseQqLyricText, parseQqSongMid } from '../main/ets/common/QqLyricsApi';
import { parseLrclibLyrics } from '../main/ets/common/LrclibApi';
import { parseItunesCoverUrl } from '../main/ets/common/ItunesApi';

export default function apiParseTest() {
  describe('api_parse', () => {
    it('malformed_json_returns_empty_and_reports_error', 0, () => {
      let errors: number = 0;
      const onError: (detail: string) => void = (detail: string): void => {
        errors++;
      };
      expect(parseSongId('not json', 'Night Song', 'Night Artist', 200, onError)).assertEqual('');
      expect(parseAlbumSongId('not json', 'Great Album', 'Night Artist', onError)).assertEqual('');
      expect(parseLyricText('not json', onError)).assertEqual('');
      expect(parseSongCoverUrl('not json', onError)).assertEqual('');
      expect(parseQqSongMid('not json', 'Night Song', 'Night Artist', 200, onError)).assertEqual('');
      expect(parseQqAlbumMid('not json', 'Night Song', 'Night Artist', 200, onError)).assertEqual('');
      expect(parseQqLyricText('not json', onError)).assertEqual('');
      expect(parseLrclibLyrics('not json', 'Night Song', 'Night Artist', 200, onError)).assertEqual('');
      expect(parseItunesCoverUrl('not json', 'Night Song', 'Night Artist', 200, onError)).assertEqual('');
      expect(errors).assertEqual(9);
    });

    it('netease_search_picks_best_match', 0, () => {
      const json: string = '{"result":{"songs":[{"id":123,"name":"Night Song","duration":200000,' +
        '"artists":[{"name":"Night Artist"}]}]}}';
      expect(parseSongId(json, 'Night Song', 'Night Artist', 200)).assertEqual('123');
    });

    it('netease_album_fallback_matches_album_name', 0, () => {
      const json: string = '{"data":[{"id":9,"album":{"name":"Great Album"},' +
        '"artists":[{"name":"Night Artist"}]}]}';
      expect(parseAlbumSongId(json, 'Great Album', 'Night Artist')).assertEqual('9');
    });

    it('netease_lyric_and_cover_parse', 0, () => {
      expect(parseLyricText('{"lrc":{"lyric":"[00:01.00]hi"}}')).assertEqual('[00:01.00]hi');
      expect(parseSongCoverUrl('{"songs":[{"album":{"picUrl":" https://cover/x.jpg "}}]}'))
        .assertEqual('https://cover/x.jpg');
      expect(parseLyricText('{"nolyric":true}')).assertEqual('');
      expect(parseSongCoverUrl('{"songs":[]}')).assertEqual('');
    });

    it('qq_jsonp_and_html_entities_parse', 0, () => {
      const search: string = 'callback({"data":{"song":{"list":[{"songmid":"abc","albummid":"album-mid",' +
        '"songname":"Night Song","interval":200,"singer":[{"name":"Night Artist"}]}]}}})';
      expect(parseQqSongMid(search, 'Night Song', 'Night Artist', 200)).assertEqual('abc');
      expect(parseQqAlbumMid(search, 'Night Song', 'Night Artist', 200)).assertEqual('album-mid');
      expect(parseQqLyricText('callback({"lyric":"[00:01.00]&#58; hi"})')).assertEqual('[00:01.00]: hi');
    });

    it('lrclib_prefers_synced_lyrics', 0, () => {
      const json: string = '[{"trackName":"Night Song","artistName":"Night Artist","duration":200,' +
        '"syncedLyrics":"[00:01.00]hi","plainLyrics":"hi"}]';
      expect(parseLrclibLyrics(json, 'Night Song', 'Night Artist', 200)).assertEqual('[00:01.00]hi');
      expect(parseLrclibLyrics('[]', 'Night Song', 'Night Artist', 200)).assertEqual('');
    });

    it('itunes_upgrades_artwork_size', 0, () => {
      const json: string = '{"results":[{"trackName":"Night Song","artistName":"Night Artist",' +
        '"artworkUrl100":"https://x/100x100bb.jpg","trackTimeMillis":200000}]}';
      expect(parseItunesCoverUrl(json, 'Night Song', 'Night Artist', 200))
        .assertEqual('https://x/600x600bb.jpg');
      expect(parseItunesCoverUrl('{"results":[]}', 'Night Song', 'Night Artist', 200)).assertEqual('');
    });

    it('detects_rate_limit_response', 0, () => {
      expect(isApiRejected('{"code":405,"msg":"操作频繁"}')).assertTrue();
      expect(isApiRejected('{"msg":"操作频繁"}')).assertTrue();
      expect(isApiRejected('{"code":200}')).assertFalse();
    });
  });
}
