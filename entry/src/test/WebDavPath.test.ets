import { describe, expect, it } from '@ohos/hypium';
import { ROOT_FOLDER_NAME } from '../main/ets/common/Constants';
import {
  buildWebDavBaseUrl,
  buildWebDavUrl,
  guessAudioExtension,
  hrefToRemotePath,
  normalizeRemotePath,
  remoteFileName,
  remoteFolderName,
  remoteKey,
  remoteParentPath,
  webDavConnectionSubtitle
} from '../main/ets/common/WebDavPath';
import {
  DEFAULT_WEBDAV_HTTP_PORT,
  DEFAULT_WEBDAV_HTTPS_PORT,
  isValidWebDavConnection,
  isValidWebDavPort,
  normalizeWebDavConnection,
  resolveWebDavPort,
  WebDavConnection
} from '../main/ets/model/WebDavConnection';

function makeConnection(useTls: boolean = false, port?: number): WebDavConnection {
  const connection: WebDavConnection = new WebDavConnection();
  connection.id = 'nas-1';
  connection.name = 'Home NAS';
  connection.host = '192.168.1.10';
  connection.port = port !== undefined
    ? port : (useTls ? DEFAULT_WEBDAV_HTTPS_PORT : DEFAULT_WEBDAV_HTTP_PORT);
  connection.rootPath = '/dav';
  connection.useTls = useTls;
  return connection;
}

export default function webDavPathTest() {
  describe('web_dav_path', () => {
    it('normalizes_remote_paths', 0, () => {
      expect(normalizeRemotePath('')).assertEqual('/');
      expect(normalizeRemotePath('Music//Album/')).assertEqual('/Music/Album');
      expect(normalizeRemotePath('/Music/../Album')).assertEqual('/Album');
      expect(normalizeRemotePath('\\Music\\Album')).assertEqual('/Music/Album');
      expect(normalizeRemotePath('/../../Music')).assertEqual('/Music');
      expect(remoteFileName('/Music/Album/song.mp3')).assertEqual('song.mp3');
      expect(remoteParentPath('/Music/Album/song.mp3')).assertEqual('/Music/Album');
      expect(remoteParentPath('/')).assertEqual('/');
    });

    it('builds_webdav_urls', 0, () => {
      const plain: WebDavConnection = makeConnection();
      expect(buildWebDavUrl(plain, '/', true)).assertEqual('http://192.168.1.10/dav/');
      expect(buildWebDavUrl(plain, '/Music/专辑 1/a.mp3', false))
        .assertEqual('http://192.168.1.10/dav/Music/%E4%B8%93%E8%BE%91%201/a.mp3');
      expect(buildWebDavUrl(plain, '/Music/Album', true))
        .assertEqual('http://192.168.1.10/dav/Music/Album/');
      expect(buildWebDavBaseUrl(plain)).assertEqual('http://192.168.1.10/dav/');

      const customPort: WebDavConnection = makeConnection(false, 5005);
      expect(buildWebDavUrl(customPort, '/Music/a.mp3', false))
        .assertEqual('http://192.168.1.10:5005/dav/Music/a.mp3');

      const secure: WebDavConnection = makeConnection(true);
      expect(buildWebDavUrl(secure, '/Music/a.mp3', false))
        .assertEqual('https://192.168.1.10/dav/Music/a.mp3');
    });

    it('maps_href_to_connection_relative_path', 0, () => {
      expect(hrefToRemotePath('/dav/Music/Album%201/', 'http://192.168.1.10/dav/'))
        .assertEqual('/Music/Album 1');
      expect(hrefToRemotePath('Music/Album%201/', 'http://192.168.1.10/dav/'))
        .assertEqual('/Music/Album 1');
      expect(hrefToRemotePath('/dav/Music/a.mp3', 'http://192.168.1.10/dav/'))
        .assertEqual('/Music/a.mp3');
      expect(hrefToRemotePath('', 'http://192.168.1.10/dav/')).assertEqual('');
    });

    it('derives_folder_name_and_remote_key', 0, () => {
      expect(remoteFolderName('/Music', '/Music/Album/song.mp3')).assertEqual('Album');
      expect(remoteFolderName('/Music', '/Music/song.mp3')).assertEqual(ROOT_FOLDER_NAME);
      expect(remoteFolderName('/', '/Music/Album/song.mp3')).assertEqual('Music');
      expect(remoteKey('nas-1', '/Music/Album/song.mp3'))
        .assertEqual('webdav://nas-1/Music/Album/song.mp3');
    });

    it('guesses_audio_extension_and_subtitle', 0, () => {
      expect(guessAudioExtension('song.FLAC', '')).assertEqual('flac');
      expect(guessAudioExtension('song', 'audio/flac')).assertEqual('flac');
      expect(guessAudioExtension('song', 'audio/x-wav')).assertEqual('wav');
      expect(guessAudioExtension('song', 'application/octet-stream')).assertEqual('mp3');
      expect(webDavConnectionSubtitle(makeConnection())).assertEqual('WebDAV · http://192.168.1.10/dav');
      expect(webDavConnectionSubtitle(makeConnection(false, 5005))).assertEqual('WebDAV · http://192.168.1.10:5005/dav');
      expect(webDavConnectionSubtitle(makeConnection(true))).assertEqual('WebDAV · https://192.168.1.10/dav');
      expect(webDavConnectionSubtitle(makeConnection(true, 8443))).assertEqual('WebDAV · https://192.168.1.10:8443/dav');
    });

    it('normalizes_connection_input', 0, () => {
      const raw: WebDavConnection = new WebDavConnection();
      raw.host = ' https://nas.local/dav/ ';
      raw.port = 70000;
      raw.protocol = ' WebDAV ';
      raw.rootPath = 'dav/Music/';
      raw.name = '  ';
      raw.useTls = false;
      raw.hasPassword = true;
      raw.protocolConfig = ' { "v": 1 } ';
      const normalized: WebDavConnection = normalizeWebDavConnection(raw);
      expect(normalized.host).assertEqual('nas.local');
      expect(normalized.useTls).assertTrue();
      expect(normalized.port).assertEqual(443);
      expect(normalized.protocol).assertEqual('webdav');
      expect(normalized.hasPassword).assertTrue();
      expect(normalized.protocolConfig).assertEqual('{ "v": 1 }');
      expect(normalized.rootPath).assertEqual('/dav/Music');
      expect(normalized.name).assertEqual('nas.local');
    });

    it('normalizes_missing_port_to_tls_default', 0, () => {
      const secure: WebDavConnection =
        JSON.parse('{"host":"nas.local","useTls":true}') as WebDavConnection;
      expect(normalizeWebDavConnection(secure).port).assertEqual(443);

      const plain: WebDavConnection = JSON.parse('{"host":"nas.local"}') as WebDavConnection;
      expect(normalizeWebDavConnection(plain).port).assertEqual(80);

      const legacy: WebDavConnection = new WebDavConnection();
      legacy.host = 'nas.local';
      legacy.port = 0;
      legacy.useTls = true;
      expect(normalizeWebDavConnection(legacy).port).assertEqual(443);
    });

    it('validates_explicit_port_range', 0, () => {
      const connection: WebDavConnection = makeConnection(false, 80);
      expect(isValidWebDavConnection(connection)).assertTrue();

      connection.port = 0;
      expect(isValidWebDavConnection(connection)).assertFalse();

      connection.port = 65535;
      expect(isValidWebDavConnection(connection)).assertTrue();

      connection.port = 65536;
      expect(isValidWebDavConnection(connection)).assertFalse();
    });

    it('resolves_valid_webdav_ports', 0, () => {
      expect(isValidWebDavPort(80)).assertTrue();
      expect(isValidWebDavPort(0)).assertFalse();
      expect(isValidWebDavPort(65536)).assertFalse();
      expect(isValidWebDavPort(Number.NaN)).assertFalse();
      expect(resolveWebDavPort(5005.9, false)).assertEqual(5005);
      expect(resolveWebDavPort(0, false)).assertEqual(DEFAULT_WEBDAV_HTTP_PORT);
      expect(resolveWebDavPort(70000, true)).assertEqual(DEFAULT_WEBDAV_HTTPS_PORT);
    });
  });
}
