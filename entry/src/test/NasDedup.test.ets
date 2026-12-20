import { describe, expect, it } from '@ohos/hypium';
import { NasConnection } from '../main/ets/model/NasConnection';
import {
  parseNasSourceValue,
  NasSourceRef,
  nasStableFileKey
} from '../main/ets/common/NasDedup';
import { canonicalRemoteSourceValue } from '../main/ets/common/RemoteSourcePrefix';

function makeConnection(id: string, host: string, port: number, username: string,
  useTls: boolean, rootPath: string = '/'): NasConnection {
  const connection: NasConnection = new NasConnection();
  connection.id = id;
  connection.host = host;
  connection.port = port;
  connection.username = username;
  connection.useTls = useTls;
  connection.rootPath = rootPath;
  return connection;
}

export default function nasDedupTest() {
  describe('nas_dedup', () => {
    it('same_endpoint_ignores_connection_id_and_host_case', 0, () => {
      const left: NasConnection = makeConnection('connection-a', 'nas.local', 8080, 'music', false, '/library');
      const right: NasConnection = makeConnection('connection-b', 'nas.local', 8080, 'music', false, '/library');
      expect(nasStableFileKey(left, '/library', '/album/song.flac'))
        .assertEqual(nasStableFileKey(right, '/library', '/album/song.flac'));

      const upper: NasConnection = makeConnection('one', 'NAS.LOCAL', 8080, 'music', false);
      const lower: NasConnection = makeConnection('two', 'nas.local', 8080, 'music', false);
      expect(nasStableFileKey(upper, '/', '/song.flac'))
        .assertEqual(nasStableFileKey(lower, '/', '/song.flac'));
    });

    it('port_base_path_username_and_remote_path_participate_in_key', 0, () => {
      const secureDefault: NasConnection = makeConnection('one', 'nas.local', 443, 'music', true, '/');
      const secureCustom: NasConnection = makeConnection('two', 'nas.local', 8443, 'music', true, '/');
      expect(nasStableFileKey(secureDefault, '/', '/song.flac') ===
        nasStableFileKey(secureCustom, '/', '/song.flac')).assertFalse();

      const httpDefault: NasConnection = makeConnection('three', 'nas.local', 80, 'music', false, '/');
      const httpCustom: NasConnection = makeConnection('four', 'nas.local', 8080, 'music', false, '/');
      expect(nasStableFileKey(httpDefault, '/', '/song.flac') ===
        nasStableFileKey(httpCustom, '/', '/song.flac')).assertFalse();

      const connection: NasConnection = makeConnection('one', 'nas.local', 8080, 'music', false, '/library');
      expect(nasStableFileKey(connection, '/library', '/song.flac') ===
        nasStableFileKey(connection, '/other', '/song.flac')).assertFalse();

      const alice: NasConnection = makeConnection('one', 'nas.local', 8080, 'alice', false);
      const bob: NasConnection = makeConnection('two', 'nas.local', 8080, 'bob', false);
      expect(nasStableFileKey(alice, '/', '/song.flac') ===
        nasStableFileKey(bob, '/', '/song.flac')).assertFalse();
      expect(nasStableFileKey(connection, '/', '/a.flac') ===
        nasStableFileKey(connection, '/', '/b.flac')).assertFalse();
    });

    it('parses_nas_source_with_legacy_webdav_prefix', 0, () => {
      const ref: NasSourceRef | undefined =
        parseNasSourceValue('webdav://connection-1/Music//album/song.flac');
      expect(ref !== undefined).assertTrue();
      if (ref !== undefined) {
        expect(ref.connectionId).assertEqual('connection-1');
        expect(ref.path).assertEqual('/Music/album/song.flac');
      }
      const root: NasSourceRef | undefined = parseNasSourceValue('webdav://connection-1/');
      expect(root !== undefined).assertTrue();
      if (root !== undefined) {
        expect(root.path).assertEqual('/');
      }
    });

    it('rejects_malformed_source', 0, () => {
      expect(parseNasSourceValue('') === undefined).assertTrue();
      expect(parseNasSourceValue('file:///tmp/song.flac') === undefined).assertTrue();
      expect(parseNasSourceValue('webdav://connection-1') === undefined).assertTrue();
      expect(parseNasSourceValue('remote://connection-1') === undefined).assertTrue();
    });

    it('parses_remote_prefix_and_canonicalizes_legacy_prefix', 0, () => {
      const ref: NasSourceRef | undefined =
        parseNasSourceValue('remote://connection-1/Music//album/song.flac');
      expect(ref !== undefined).assertTrue();
      if (ref !== undefined) {
        expect(ref.connectionId).assertEqual('connection-1');
        expect(ref.path).assertEqual('/Music/album/song.flac');
      }
      const root: NasSourceRef | undefined = parseNasSourceValue('remote://connection-1/');
      expect(root !== undefined).assertTrue();
      if (root !== undefined) {
        expect(root.path).assertEqual('/');
      }
      expect(canonicalRemoteSourceValue('webdav://connection-1/Music/a.flac'))
        .assertEqual('remote://connection-1/Music/a.flac');
      expect(canonicalRemoteSourceValue('remote://connection-1/Music/a.flac'))
        .assertEqual('remote://connection-1/Music/a.flac');
      expect(canonicalRemoteSourceValue('file:///tmp/a.flac')).assertEqual('file:///tmp/a.flac');
      expect(canonicalRemoteSourceValue('')).assertEqual('');
      expect(canonicalRemoteSourceValue(canonicalRemoteSourceValue('webdav://c/a')))
        .assertEqual('remote://c/a');
    });
  });
}
