import { describe, expect, it } from '@ohos/hypium';
import {
  isApiRejected, parseAlbumSongId, parseLyricRomaji, parseLyricText, parseLyricTranslation, parseSongCoverUrl,
  parseSongId
} from '../main/ets/common/LyricsApi';
import {
  buildQqMusicuBody, decodeQqLyricField, decodeQqRomaField, parseQqAlbumMid, parseQqLyricBundle,
  parseQqLyricRomaji, parseQqLyricText, parseQqLyricTranslation, parseQqMusicuLyrics, parseQqSongMid,
  QqLyricBundle
} from '../main/ets/common/QqLyricsApi';
import {
  hexToBytes, isQqQrcHex, parseQqQrcRomaXml, qrcTripleDesDecryptBytes
} from '../main/ets/common/QqQrcCodec';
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

    it('netease_lyric_translation_parse', 0, () => {
      expect(parseLyricTranslation('{"lrc":{"lyric":"[00:01.00]hi"},' +
        '"tlyric":{"lyric":"[00:01.00]你好"}}')).assertEqual('[00:01.00]你好');
      expect(parseLyricTranslation('{"lrc":{"lyric":"[00:01.00]hi"}}')).assertEqual('');
      expect(parseLyricTranslation('{"nolyric":true,"tlyric":{"lyric":"[00:01.00]你好"}}')).assertEqual('');
      expect(parseLyricTranslation('not json')).assertEqual('');
    });

    it('qq_lyric_translation_parse', 0, () => {
      expect(parseQqLyricTranslation('callback({"lyric":"[00:01.00]hi",' +
        '"trans":"[00:01.00]&#58; &#10;你好"})')).assertEqual('[00:01.00]: \n你好');
      expect(parseQqLyricTranslation('{"lyric":"[00:01.00]hi"}')).assertEqual('');
      expect(parseQqLyricTranslation('{"lyric":"[00:01.00]hi","trans":"   "}')).assertEqual('');
      expect(parseQqLyricTranslation('not json')).assertEqual('');
    });

    it('netease_lyric_romaji_parse', 0, () => {
      expect(parseLyricRomaji('{"lrc":{"lyric":"[00:01.00]こんにちは"},' +
        '"romalrc":{"lyric":"[00:01.00]konnichiwa"}}')).assertEqual('[00:01.00]konnichiwa');
      expect(parseLyricRomaji('{"lrc":{"lyric":"[00:01.00]こんにちは"}}')).assertEqual('');
      expect(parseLyricRomaji('{"nolyric":true,"romalrc":{"lyric":"[00:01.00]konnichiwa"}}')).assertEqual('');
      expect(parseLyricRomaji('not json')).assertEqual('');
    });

    it('qq_lyric_romaji_parse', 0, () => {
      expect(parseQqLyricRomaji('callback({"lyric":"[00:01.00]hi",' +
        '"roma":"[00:01.00]&#58; konnichiwa"})')).assertEqual('[00:01.00]: konnichiwa');
      expect(parseQqLyricRomaji('{"lyric":"[00:01.00]hi"}')).assertEqual('');
      expect(parseQqLyricRomaji('{"lyric":"[00:01.00]hi","roma":"   "}')).assertEqual('');
      expect(parseQqLyricRomaji('not json')).assertEqual('');
    });

    it('qq_field_decode_handles_entities_and_base64', 0, () => {
      expect(decodeQqLyricField('')).assertEqual('');
      expect(decodeQqLyricField('   ')).assertEqual('');
      expect(decodeQqLyricField('[00:01.00]&#58; hi&#10;line2')).assertEqual('[00:01.00]: hi\nline2');
      expect(decodeQqLyricField('&#x5B;00:01.00&#x5D; hi')).assertEqual('[00:01.00] hi');
      expect(decodeQqLyricField('WzAwOjAxLjAwXWhp')).assertEqual('[00:01.00]hi');
      expect(decodeQqLyricField('abcdefgh')).assertEqual('');
    });

    it('qq_musicu_bundle_parse_and_base64', 0, () => {
      const plain: QqLyricBundle = parseQqMusicuLyrics(
        '{"code":0,"req_0":{"code":0,"data":{"lyric":"[00:01.00]こんにちは",' +
        '"trans":"[00:01.00]你好","roma":"[00:01.00]konnichiwa"}}}');
      expect(plain.lyric).assertEqual('[00:01.00]こんにちは');
      expect(plain.trans).assertEqual('[00:01.00]你好');
      expect(plain.roma).assertEqual('[00:01.00]konnichiwa');

      const encoded: QqLyricBundle = parseQqMusicuLyrics(
        '{"code":0,"req":{"code":0,"data":{"lyric":"WzAwOjAxLjAwXWhp",' +
        '"trans":"WzAwOjAxLjAwXWhp","roma":"WzAwOjAxLjAwXWhp"}}}');
      expect(encoded.lyric).assertEqual('[00:01.00]hi');
      expect(encoded.trans).assertEqual('[00:01.00]hi');
      expect(encoded.roma).assertEqual('[00:01.00]hi');

      const topData: QqLyricBundle = parseQqMusicuLyrics(
        '{"data":{"lyric":"[00:01.00]hi","tlyric":"[00:01.00]你好","romalrc":"[00:01.00]kon"}}');
      expect(topData.lyric).assertEqual('[00:01.00]hi');
      expect(topData.trans).assertEqual('[00:01.00]你好');
      expect(topData.roma).assertEqual('[00:01.00]kon');

      let errors: number = 0;
      const onError: (detail: string) => void = (detail: string): void => {
        errors++;
      };
      const missing: QqLyricBundle = parseQqMusicuLyrics('{"code":0,"req_0":{"code":-1}}', onError);
      expect(missing.lyric).assertEqual('');
      expect(missing.trans).assertEqual('');
      expect(missing.roma).assertEqual('');
      const malformed: QqLyricBundle = parseQqMusicuLyrics('not json', onError);
      expect(malformed.lyric).assertEqual('');
      expect(errors).assertEqual(1);
    });

    it('qq_fcg_bundle_parse_supports_base64_fields', 0, () => {
      const bundle: QqLyricBundle = parseQqLyricBundle(
        'callback({"lyric":"[00:01.00]hi","trans":"WzAwOjAxLjAwXWhp",' +
        '"roma":"[00:01.00]&#58; kon"})');
      expect(bundle.lyric).assertEqual('[00:01.00]hi');
      expect(bundle.trans).assertEqual('[00:01.00]hi');
      expect(bundle.roma).assertEqual('[00:01.00]: kon');
    });

    it('qq_musicu_request_body_contains_lyric_info', 0, () => {
      const body: string = buildQqMusicuBody('0025NhlN2yWrP4');
      expect(body.indexOf('music.musichallSong.PlayLyricInfo') > 0).assertTrue();
      expect(body.indexOf('GetPlayLyricInfo') > 0).assertTrue();
      expect(body.indexOf('"songMID":"0025NhlN2yWrP4"') > 0).assertTrue();
      expect(body.indexOf('"format":"json"') > 0).assertTrue();
      expect(body.indexOf('"trans":1') > 0).assertTrue();
      expect(body.indexOf('"roma":1') > 0).assertTrue();
      expect(buildQqMusicuBody('ab-cd/ef').indexOf('"songMID":"abcdef"') > 0).assertTrue();
    });

    it('qq_musicu_bundle_keeps_encrypted_roma_hex', 0, () => {
      const bundle: QqLyricBundle = parseQqMusicuLyrics(
        '{"req_0":{"code":0,"data":{"lyric":"WzAwOjAxLjAwXWhp",' +
        '"trans":"WzAwOjAxLjAwXWhp","roma":"BBC6D780E79BA477"}}}');
      expect(bundle.lyric).assertEqual('[00:01.00]hi');
      expect(bundle.trans).assertEqual('[00:01.00]hi');
      expect(bundle.roma).assertEqual('BBC6D780E79BA477');
      expect(decodeQqRomaField('WzAwOjAxLjAwXWhp')).assertEqual('[00:01.00]hi');
      expect(decodeQqRomaField('')).assertEqual('');
    });

    it('qq_qrc_roma_codec_decrypts_and_converts_xml', 0, () => {
      const encrypted: Uint8Array | undefined = hexToBytes(
        'BBC6D780E79BA477B2BFC76D8D857145B0E4E3C8EA8F0D1F3FCB3999748034AF');
      expect(encrypted !== undefined).assertTrue();
      let input: Uint8Array = new Uint8Array(0);
      if (encrypted !== undefined) {
        input = encrypted;
      }
      expect(isQqQrcHex('BBC6D780E79BA477')).assertTrue();
      expect(isQqQrcHex('[00:01.00]hi')).assertFalse();
      const decrypted: Uint8Array = qrcTripleDesDecryptBytes(input);
      let head: string = '';
      for (let i = 0; i < 16 && i < decrypted.length; i++) {
        const hex: string = decrypted[i].toString(16);
        head += hex.length === 1 ? `0${hex}` : hex;
      }
      expect(head).assertEqual('789c4d59cb8e5c57159d47ca3f947a42');
      const xml: string = '<?xml version="1.0" encoding="utf-8"?><QrcInfos><LyricInfo>' +
        '<Lyric_1 LyricType="1" LyricContent="[ti:Test]&#10;[1250,100]u (1250,50)ru (2250,50)' +
        '&#10;[2000,100]Don&apos;t  (2000,100)give  (2100,100)up (2200,50)' +
        '&#10;[3500,50]a (b) (3500,50)"/>' +
        '</LyricInfo></QrcInfos>';
      expect(parseQqQrcRomaXml(xml)).assertEqual(
        '[00:01.25]u ru\n[00:02.00]Don\'t  give  up\n[00:03.50]a (b)');
    });
  });
}
