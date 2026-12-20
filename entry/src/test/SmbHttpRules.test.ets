import { describe, expect, it } from '@ohos/hypium';
import {
  buildSmbBridgeUrl,
  extractSmbBridgeTokenFromUrl,
  parseSmbBridgeRoute,
  smbHttpContentType,
  SmbBridgeRoute
} from '../main/ets/service/smb/SmbHttpRules';

export default function smbHttpRulesTest() {
  describe('SmbHttpRules', () => {
    it('parses_bridge_route_and_builds_url', 0, () => {
      const route: SmbBridgeRoute | undefined = parseSmbBridgeRoute('/smb/abc-123/song%20a.mp3?x=1');
      expect(route !== undefined).assertTrue();
      if (route !== undefined) {
        expect(route.token).assertEqual('abc-123');
      }
      const bare: SmbBridgeRoute | undefined = parseSmbBridgeRoute('/smb/token-only');
      expect(bare !== undefined).assertTrue();
      if (bare !== undefined) {
        expect(bare.token).assertEqual('token-only');
      }
      expect(parseSmbBridgeRoute('/webdav/token') === undefined).assertTrue();
      expect(parseSmbBridgeRoute('/smb/') === undefined).assertTrue();
      expect(parseSmbBridgeRoute('/smb/bad_token/x') === undefined).assertTrue();
      expect(parseSmbBridgeRoute('/smb/../secret') === undefined).assertTrue();
      expect(parseSmbBridgeRoute('/smb/' + 'a'.repeat(65)) === undefined).assertTrue();

      expect(buildSmbBridgeUrl('http://localhost/', 'tok-1', '/music/a b.mp3'))
        .assertEqual('http://localhost/smb/tok-1/a%20b.mp3');
      expect(buildSmbBridgeUrl('http://localhost', 'tok-2', '/')).assertEqual(
        'http://localhost/smb/tok-2/stream');
      const built: string = buildSmbBridgeUrl('http://localhost', 'tok-3', '/dir/song.flac?x=1');
      expect(built.indexOf('password') < 0).assertTrue();
      expect(built.endsWith('/smb/tok-3/song.flac')).assertTrue();
      expect(extractSmbBridgeTokenFromUrl(built)).assertEqual('tok-3');
      expect(extractSmbBridgeTokenFromUrl('http://localhost/no-token')).assertEqual('');
    });

    it('maps_smb_content_types', 0, () => {
      expect(smbHttpContentType('/music/a.mp3')).assertEqual('audio/mpeg');
      expect(smbHttpContentType('/music/a.FLAC')).assertEqual('audio/flac');
      expect(smbHttpContentType('/music/readme.txt')).assertEqual('application/octet-stream');
    });
  });
}
