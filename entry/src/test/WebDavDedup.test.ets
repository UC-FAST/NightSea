import { describe, expect, it } from '@ohos/hypium';
import { WebDavConnection } from '../main/ets/model/WebDavConnection';
import {
  parseWebDavSourceValue,
  WebDavSourceRef,
  webDavStableFileKey
} from '../main/ets/common/WebDavDedup';

function makeConnection(id: string, host: string, port: number, username: string,
  useTls: boolean, basePath: string = '/'): WebDavConnection {
  const connection: WebDavConnection = new WebDavConnection();
  connection.id = id;
  connection.host = host;
  connection.port = port;
  connection.username = username;
  connection.useTls = useTls;
  connection.basePath = basePath;
  return connection;
}

export default function webDavDedupTest() {
  describe('webdav_dedup', () => {
    it('same_endpoint_ignores_connection_id', 0, () => {
      const left: WebDavConnection = makeConnection('connection-a', 'nas.local', 8080, 'music', false, '/library');
      const right: WebDavConnection = makeConnection('connection-b', 'nas.local', 8080, 'music', false, '/library');
      expect(webDavStableFileKey(left, '/library', '/album/song.flac'))
        .assertEqual(webDavStableFileKey(right, '/library', '/album/song.flac'));
    });

    it('default_port_matches_explicit_port', 0, () => {
      const implicit: WebDavConnection = makeConnection('one', 'nas.local', 0, 'music', true, '/');
      const explicit: WebDavConnection = makeConnection('two', 'nas.local', 443, 'music', true, '/');
      expect(webDavStableFileKey(implicit, '/', '/song.flac'))
        .assertEqual(webDavStableFileKey(explicit, '/', '/song.flac'));
    });

    it('host_is_case_insensitive', 0, () => {
      const upper: WebDavConnection = makeConnection('one', 'NAS.LOCAL', 8080, 'music', false);
      const lower: WebDavConnection = makeConnection('two', 'nas.local', 8080, 'music', false);
      expect(webDavStableFileKey(upper, '/', '/song.flac'))
        .assertEqual(webDavStableFileKey(lower, '/', '/song.flac'));
    });

    it('base_path_participates_in_key', 0, () => {
      const connection: WebDavConnection =
        makeConnection('one', 'nas.local', 8080, 'music', false, '/library');
      const first: string = webDavStableFileKey(connection, '/library', '/song.flac');
      const second: string = webDavStableFileKey(connection, '/other', '/song.flac');
      expect(first === second).assertFalse();
    });

    it('username_participates_in_key', 0, () => {
      const alice: WebDavConnection = makeConnection('one', 'nas.local', 8080, 'alice', false);
      const bob: WebDavConnection = makeConnection('two', 'nas.local', 8080, 'bob', false);
      expect(webDavStableFileKey(alice, '/', '/song.flac') ===
        webDavStableFileKey(bob, '/', '/song.flac')).assertFalse();
    });

    it('remote_path_participates_in_key', 0, () => {
      const connection: WebDavConnection = makeConnection('one', 'nas.local', 8080, 'music', false);
      expect(webDavStableFileKey(connection, '/', '/a.flac') ===
        webDavStableFileKey(connection, '/', '/b.flac')).assertFalse();
    });

    it('parses_webdav_source', 0, () => {
      const ref: WebDavSourceRef | undefined =
        parseWebDavSourceValue('webdav://connection-1/Music//album/song.flac');
      expect(ref !== undefined).assertTrue();
      if (ref !== undefined) {
        expect(ref.connectionId).assertEqual('connection-1');
        expect(ref.path).assertEqual('/Music/album/song.flac');
      }
    });

    it('parses_source_folder_root', 0, () => {
      const ref: WebDavSourceRef | undefined = parseWebDavSourceValue('webdav://connection-1/');
      expect(ref !== undefined).assertTrue();
      if (ref !== undefined) {
        expect(ref.path).assertEqual('/');
      }
    });

    it('rejects_malformed_source', 0, () => {
      expect(parseWebDavSourceValue('') === undefined).assertTrue();
      expect(parseWebDavSourceValue('file:///tmp/song.flac') === undefined).assertTrue();
      expect(parseWebDavSourceValue('webdav://connection-1') === undefined).assertTrue();
    });
  });
}
