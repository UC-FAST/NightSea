import { describe, expect, it } from '@ohos/hypium';
import {
  formatMusicWebAddress,
  HttpHeadParseResult,
  HttpHeadStatus,
  isIpv4Literal,
  isPrivateLanIpv4,
  isMusicWebIdle,
  MUSIC_WEB_IDLE_TIMEOUT_MS,
  MUSIC_WEB_MAX_HEAD_BYTES,
  parseHttpRequestHead,
  parseRangeHeader,
  RangeKind,
  RangeResolution,
  resolveStaticAsset,
  StaticAssetSpec,
  statusText,
  tryDecodeUriComponent,
  utf8Encode
} from '../main/ets/service/musicweb/MusicWebProtocol';

function asciiBytes(text: string): Uint8Array {
  const out: Uint8Array = new Uint8Array(text.length);
  for (let i = 0; i < text.length; i++) {
    out[i] = text.charCodeAt(i) & 0xff;
  }
  return out;
}

export default function musicWebProtocolTest() {
  describe('music_web_protocol', () => {
    it('parses_complete_request_head_query_and_headers', 0, () => {
      const raw: string = 'GET /api/library?rev=abc%201&x=1 HTTP/1.1\r\n' +
        'Host: 192.168.3.5:8380\r\nContent-Type: text/plain\r\nX-Empty:\r\n\r\n';
      const bytes: Uint8Array = asciiBytes(raw);
      const result: HttpHeadParseResult = parseHttpRequestHead(bytes);
      expect(result.status).assertEqual(HttpHeadStatus.COMPLETE);
      expect(result.headBytes).assertEqual(bytes.length);
      expect(result.request.method).assertEqual('GET');
      expect(result.request.path).assertEqual('/api/library');
      expect(result.request.version).assertEqual('HTTP/1.1');
      expect(result.request.query.get('rev')).assertEqual('abc 1');
      expect(result.request.query.get('x')).assertEqual('1');
      expect(result.request.headers.get('host')).assertEqual('192.168.3.5:8380');
      expect(result.request.headers.get('x-empty')).assertEqual('');
      expect(result.request.hasContentLength).assertFalse();
      expect(result.request.contentLength).assertEqual(0);
    });

    it('reports_incomplete_and_oversized_heads', 0, () => {
      const partial: HttpHeadParseResult = parseHttpRequestHead(asciiBytes('GET / HTTP/1.1\r\nHost: x\r\n'));
      expect(partial.status).assertEqual(HttpHeadStatus.INCOMPLETE);
      let big: string = 'GET / HTTP/1.1\r\n';
      for (let i = 0; i < MUSIC_WEB_MAX_HEAD_BYTES; i++) {
        big += 'a';
      }
      const oversized: HttpHeadParseResult = parseHttpRequestHead(asciiBytes(big));
      expect(oversized.status).assertEqual(HttpHeadStatus.INVALID);
      const bigWithEnd: string = big + '\r\n\r\n';
      expect(parseHttpRequestHead(asciiBytes(bigWithEnd)).status).assertEqual(HttpHeadStatus.INVALID);
    });

    it('rejects_invalid_request_heads_and_parses_post_body_length', 0, () => {
      expect(parseHttpRequestHead(asciiBytes('PUT / HTTP/1.1\r\n\r\n')).status).assertEqual(HttpHeadStatus.INVALID);
      expect(parseHttpRequestHead(asciiBytes('GET api HTTP/1.1\r\n\r\n')).status).assertEqual(HttpHeadStatus.INVALID);
      expect(parseHttpRequestHead(asciiBytes('GET / HTTP/2.0\r\n\r\n')).status).assertEqual(HttpHeadStatus.INVALID);
      expect(parseHttpRequestHead(asciiBytes('GET / HTTP/1.1 extra\r\n\r\n')).status).assertEqual(HttpHeadStatus.INVALID);
      expect(parseHttpRequestHead(asciiBytes('GET / HTTP/1.1\r\nBrokenHeader\r\n\r\n')).status)
        .assertEqual(HttpHeadStatus.INVALID);
      expect(parseHttpRequestHead(asciiBytes('POST /api/favorite/s1 HTTP/1.1\r\nContent-Length: abc\r\n\r\n')).status)
        .assertEqual(HttpHeadStatus.INVALID);
      const post: HttpHeadParseResult = parseHttpRequestHead(asciiBytes(
        'POST /api/favorite/s1 HTTP/1.1\r\ncontent-length: 17\r\nContent-Type: application/json\r\n\r\n'));
      expect(post.status).assertEqual(HttpHeadStatus.COMPLETE);
      expect(post.request.method).assertEqual('POST');
      expect(post.request.hasContentLength).assertTrue();
      expect(post.request.contentLength).assertEqual(17);
      expect(post.request.headers.get('content-type')).assertEqual('application/json');
    });

    it('parses_range_headers_and_reports_unsatisfiable', 0, () => {
      const explicit: RangeResolution = parseRangeHeader('bytes=0-499', 1000);
      expect(explicit.kind).assertEqual(RangeKind.PARTIAL);
      expect(explicit.start).assertEqual(0);
      expect(explicit.end).assertEqual(499);
      const open: RangeResolution = parseRangeHeader('bytes=500-', 1000);
      expect(open.kind).assertEqual(RangeKind.PARTIAL);
      expect(open.start).assertEqual(500);
      expect(open.end).assertEqual(999);
      const suffix: RangeResolution = parseRangeHeader('bytes=-100', 1000);
      expect(suffix.kind).assertEqual(RangeKind.PARTIAL);
      expect(suffix.start).assertEqual(900);
      expect(suffix.end).assertEqual(999);
      const single: RangeResolution = parseRangeHeader('bytes=0-0', 1000);
      expect(single.kind).assertEqual(RangeKind.PARTIAL);
      expect(single.end).assertEqual(0);
      const clamped: RangeResolution = parseRangeHeader('bytes=990-5000', 1000);
      expect(clamped.kind).assertEqual(RangeKind.PARTIAL);
      expect(clamped.start).assertEqual(990);
      expect(clamped.end).assertEqual(999);
      const overSuffix: RangeResolution = parseRangeHeader('bytes=-5000', 1000);
      expect(overSuffix.kind).assertEqual(RangeKind.PARTIAL);
      expect(overSuffix.start).assertEqual(0);
      expect(parseRangeHeader('bytes=1000-', 1000).kind).assertEqual(RangeKind.UNSATISFIABLE);
      expect(parseRangeHeader('bytes=2000-3000', 1000).kind).assertEqual(RangeKind.UNSATISFIABLE);
      expect(parseRangeHeader('bytes=-0', 1000).kind).assertEqual(RangeKind.UNSATISFIABLE);
      expect(parseRangeHeader('bytes=0-10', 0).kind).assertEqual(RangeKind.UNSATISFIABLE);
      expect(parseRangeHeader('bytes=0-1, 5-9', 1000).kind).assertEqual(RangeKind.NONE);
      expect(parseRangeHeader('bytes=9-2', 1000).kind).assertEqual(RangeKind.NONE);
      expect(parseRangeHeader('items=0-5', 1000).kind).assertEqual(RangeKind.NONE);
      expect(parseRangeHeader('', 1000).kind).assertEqual(RangeKind.NONE);
      expect(parseRangeHeader('bytes=abc-def', 1000).kind).assertEqual(RangeKind.NONE);
    });

    it('resolves_static_asset_whitelist_only', 0, () => {
      const index: StaticAssetSpec | undefined = resolveStaticAsset('/');
      expect(index !== undefined).assertTrue();
      expect(index?.rawPath).assertEqual('web/index.html');
      expect(index?.contentType).assertEqual('text/html; charset=utf-8');
      expect(resolveStaticAsset('/index.html')?.rawPath).assertEqual('web/index.html');
      expect(resolveStaticAsset('/assets/app.css')?.rawPath).assertEqual('web/app.css');
      expect(resolveStaticAsset('/assets/app.js')?.contentType).assertEqual('text/javascript; charset=utf-8');
      expect(resolveStaticAsset('/assets/favicon.svg')?.rawPath).assertEqual('web/favicon.svg');
      expect(resolveStaticAsset('/assets/../index.html') === undefined).assertTrue();
      expect(resolveStaticAsset('/assets/other.js') === undefined).assertTrue();
      expect(resolveStaticAsset('/api/library') === undefined).assertTrue();
      expect(resolveStaticAsset('') === undefined).assertTrue();
    });

    it('validates_and_formats_lan_addresses', 0, () => {
      expect(isIpv4Literal('192.168.3.101')).assertTrue();
      expect(isIpv4Literal('10.0.0.2')).assertTrue();
      expect(isIpv4Literal('256.1.1.1')).assertFalse();
      expect(isIpv4Literal('192.168.01.1')).assertFalse();
      expect(isIpv4Literal('192.168.1')).assertFalse();
      expect(isIpv4Literal('::1')).assertFalse();
      expect(isPrivateLanIpv4('192.168.3.101')).assertTrue();
      expect(isPrivateLanIpv4('192.168.0.1')).assertTrue();
      expect(isPrivateLanIpv4('10.0.0.1')).assertTrue();
      expect(isPrivateLanIpv4('10.255.255.254')).assertTrue();
      expect(isPrivateLanIpv4('172.16.0.1')).assertTrue();
      expect(isPrivateLanIpv4('172.20.10.2')).assertTrue();
      expect(isPrivateLanIpv4('172.31.255.254')).assertTrue();
      expect(isPrivateLanIpv4('172.15.255.255')).assertFalse();
      expect(isPrivateLanIpv4('172.32.0.1')).assertFalse();
      expect(isPrivateLanIpv4('192.169.1.1')).assertFalse();
      expect(isPrivateLanIpv4('11.0.0.1')).assertFalse();
      expect(isPrivateLanIpv4('100.64.0.1')).assertFalse();
      expect(isPrivateLanIpv4('169.254.1.1')).assertFalse();
      expect(isPrivateLanIpv4('8.8.8.8')).assertFalse();
      expect(isPrivateLanIpv4('192.168.')).assertFalse();
      expect(isPrivateLanIpv4('10.0.0.01')).assertFalse();
      expect(formatMusicWebAddress('192.168.3.101', 8380)).assertEqual('http://192.168.3.101:8380/');
      expect(formatMusicWebAddress('192.168.3.101', 0)).assertEqual('');
      expect(formatMusicWebAddress('192.168.3.101', 70000)).assertEqual('');
      expect(formatMusicWebAddress('192.168.3.999', 8380)).assertEqual('');
    });

    it('detects_idle_window_only_in_low_power', 0, () => {
      const t0: number = 1000000;
      expect(isMusicWebIdle(t0, t0 + MUSIC_WEB_IDLE_TIMEOUT_MS - 1, true)).assertFalse();
      expect(isMusicWebIdle(t0, t0 + MUSIC_WEB_IDLE_TIMEOUT_MS, true)).assertTrue();
      expect(isMusicWebIdle(t0, t0 + MUSIC_WEB_IDLE_TIMEOUT_MS * 5, false)).assertFalse();
      expect(isMusicWebIdle(0, t0 + MUSIC_WEB_IDLE_TIMEOUT_MS, true)).assertFalse();
      expect(statusText(206)).assertEqual('Partial Content');
      expect(statusText(416)).assertEqual('Range Not Satisfiable');
      expect(statusText(999)).assertEqual('OK');
      expect(tryDecodeUriComponent('a%20b')).assertEqual('a b');
      expect(tryDecodeUriComponent('%E0%A4%A') === undefined).assertTrue();
    });

    it('encodes_utf8_for_headers_and_json_body', 0, () => {
      const ascii: Uint8Array = utf8Encode('abc');
      expect(ascii.length).assertEqual(3);
      expect(ascii[0]).assertEqual(97);
      const chinese: Uint8Array = utf8Encode('歌');
      expect(chinese.length).assertEqual(3);
      expect(chinese[0]).assertEqual(0xe6);
      expect(chinese[1]).assertEqual(0xad);
      expect(chinese[2]).assertEqual(0x8c);
      const emoji: Uint8Array = utf8Encode('a\uD83C\uDFB5');
      expect(emoji.length).assertEqual(5);
      expect(emoji[1]).assertEqual(0xf0);
      expect(emoji[4]).assertEqual(0xb5);
    });
  });
}
