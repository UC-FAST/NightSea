import { describe, expect, it } from '@ohos/hypium';
import { WebDavConnection } from '../main/ets/model/WebDavConnection';
import {
  parseWebDavSourceValue,
  WebDavSourceRef,
  webDavStableFileKey
} from '../main/ets/common/WebDavDedup';

function makeConnection(id: string, host: string, port: number, username: string,
  useTls: boolean, rootPath: string = '/'): WebDavConnection {
  const connection: WebDavConnection = new WebDavConnection();
  connection.id = id;
  connection.host = host;
  connection.port = port;
  connection.username = username;
  connection.useTls = useTls;
  connection.rootPath = rootPath;
  return connection;
}

export default function webDavDedupTest() {
  describe('webdav_dedup', () => {
    it('same_endpoint_ignores_connection_id_and_host_case', 0, () => {
      const left: WebDavConnection = makeConnection('connection-a', 'nas.local', 8080, 'music', false, '/library');
      const right: WebDavConnection = makeConnection('connection-b', 'nas.local', 8080, 'music', false, '/library');
      expect(webDavStableFileKey(left, '/library', '/album/song.flac'))
        .assertEqual(webDavStableFileKey(right, '/library', '/album/song.flac'));

      const upper: WebDavConnection = makeConnection('one', 'NAS.LOCAL', 8080, 'music', false);
      const lower: WebDavConnection = makeConnection('two', 'nas.local', 8080, 'music', false);
      expect(webDavStableFileKey(upper, '/', '/song.flac'))
        .assertEqual(webDavStableFileKey(lower, '/', '/song.flac'));
    });

    it('port_base_path_username_and_remote_path_participate_in_key', 0, () => {
      const secureDefault: WebDavConnection = makeConnection('one', 'nas.local', 443, 'music', true, '/');
      const secureCustom: WebDavConnection = makeConnection('two', 'nas.local', 8443, 'music', true, '/');
      expect(webDavStableFileKey(secureDefault, '/', '/song.flac') ===
        webDavStableFileKey(secureCustom, '/', '/song.flac')).assertFalse();

      const httpDefault: WebDavConnection = makeConnection('three', 'nas.local', 80, 'music', false, '/');
      const httpCustom: WebDavConnection = makeConnection('four', 'nas.local', 8080, 'music', false, '/');
      expect(webDavStableFileKey(httpDefault, '/', '/song.flac') ===
        webDavStableFileKey(httpCustom, '/', '/song.flac')).assertFalse();

      const connection: WebDavConnection = makeConnection('one', 'nas.local', 8080, 'music', false, '/library');
      expect(webDavStableFileKey(connection, '/library', '/song.flac') ===
        webDavStableFileKey(connection, '/other', '/song.flac')).assertFalse();

      const alice: WebDavConnection = makeConnection('one', 'nas.local', 8080, 'alice', false);
      const bob: WebDavConnection = makeConnection('two', 'nas.local', 8080, 'bob', false);
      expect(webDavStableFileKey(alice, '/', '/song.flac') ===
        webDavStableFileKey(bob, '/', '/song.flac')).assertFalse();
      expect(webDavStableFileKey(connection, '/', '/a.flac') ===
        webDavStableFileKey(connection, '/', '/b.flac')).assertFalse();
    });

    it('parses_webdav_source_and_folder_root', 0, () => {
      const ref: WebDavSourceRef | undefined =
        parseWebDavSourceValue('webdav://connection-1/Music//album/song.flac');
      expect(ref !== undefined).assertTrue();
      if (ref !== undefined) {
        expect(ref.connectionId).assertEqual('connection-1');
        expect(ref.path).assertEqual('/Music/album/song.flac');
      }
      const root: WebDavSourceRef | undefined = parseWebDavSourceValue('webdav://connection-1/');
      expect(root !== undefined).assertTrue();
      if (root !== undefined) {
        expect(root.path).assertEqual('/');
      }
    });

    it('rejects_malformed_source', 0, () => {
      expect(parseWebDavSourceValue('') === undefined).assertTrue();
      expect(parseWebDavSourceValue('file:///tmp/song.flac') === undefined).assertTrue();
      expect(parseWebDavSourceValue('webdav://connection-1') === undefined).assertTrue();
    });
  });
}
