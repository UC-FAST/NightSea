import { describe, expect, it } from '@ohos/hypium';
import { nasStableFileKey } from '../main/ets/common/NasDedup';
import { ImportSource } from '../main/ets/model/ImportSource';
import { Song } from '../main/ets/model/Song';
import {
  PROTOCOL_WEBDAV, NasConnection, NasEntry
} from '../main/ets/model/NasConnection';
import {
  buildExistingDownloadKeys,
  buildNasImportSource,
  cloneNasConnection,
  findNasConnection,
  sameNasEndpoint
} from '../main/ets/service/nas/NasImportRules';

function makeConnection(id: string, name: string, host: string, port: number, username: string,
  useTls: boolean, rootPath: string = '/'): NasConnection {
  const connection: NasConnection = new NasConnection();
  connection.id = id;
  connection.name = name;
  connection.host = host;
  connection.port = port;
  connection.username = username;
  connection.useTls = useTls;
  connection.rootPath = rootPath;
  return connection;
}

function makeSong(sourcePath: string, sourceFolder: string): Song {
  const song: Song = new Song();
  song.sourcePath = sourcePath;
  song.sourceFolder = sourceFolder;
  return song;
}

export default function nasImportRulesTest() {
  describe('nas_import_rules', () => {
    it('same_webdav_endpoint_ignores_identity', 0, () => {
      const left: NasConnection =
        makeConnection('connection-a', 'Music', 'nas.local', 8080, 'music', false, '/library');
      const right: NasConnection =
        makeConnection('connection-b', 'Renamed', 'nas.local', 8080, 'music', false, '/library');
      expect(sameNasEndpoint(left, right)).assertTrue();
      right.port = 443;
      expect(sameNasEndpoint(left, right)).assertFalse();
      right.port = 8080;
      right.protocol = 'smb';
      expect(sameNasEndpoint(left, right)).assertFalse();
      right.protocol = PROTOCOL_WEBDAV;
      right.rootPath = '/other';
      expect(sameNasEndpoint(left, right)).assertFalse();
      right.rootPath = '/library';
      expect(sameNasEndpoint(left, right)).assertTrue();
    });

    it('clone_webdav_connection_copies_all_fields', 0, () => {
      const original: NasConnection =
        makeConnection('connection-a', 'Music', 'nas.local', 8080, 'music', false, '/library');
      original.allowSelfSigned = true;
      original.hasPassword = true;
      original.protocolConfig = '{"v":1,"domain":"WORKGROUP"}';
      const copy: NasConnection = cloneNasConnection(original);
      expect(copy === original).assertFalse();
      expect(copy.id).assertEqual(original.id);
      expect(copy.name).assertEqual(original.name);
      expect(copy.protocol).assertEqual(original.protocol);
      expect(copy.host).assertEqual(original.host);
      expect(copy.port).assertEqual(original.port);
      expect(copy.rootPath).assertEqual(original.rootPath);
      expect(copy.username).assertEqual(original.username);
      expect(copy.useTls).assertEqual(original.useTls);
      expect(copy.allowSelfSigned).assertEqual(original.allowSelfSigned);
      expect(copy.hasPassword).assertEqual(original.hasPassword);
      expect(copy.protocolConfig).assertEqual(original.protocolConfig);
      copy.name = 'Changed';
      expect(original.name).assertEqual('Music');
    });

    it('finds_retired_connection_for_dedup', 0, () => {
      const retired: NasConnection =
        makeConnection('old-id', 'Old', 'nas.local', 8080, 'music', false, '/library');
      const current: NasConnection =
        makeConnection('old-id', 'Current', 'nas.local', 8080, 'music', false, '/library');
      const retiredConnections: Map<string, NasConnection> = new Map<string, NasConnection>();
      retiredConnections.set(retired.id, retired);
      expect(findNasConnection('old-id', [], retiredConnections) === retired).assertTrue();
      expect(findNasConnection('old-id', [current], retiredConnections) === current).assertTrue();
      expect(findNasConnection('missing', [current], retiredConnections) === undefined).assertTrue();
    });

    it('builds_existing_keys_from_current_and_retired_connections', 0, () => {
      const owner: NasConnection =
        makeConnection('old-id', 'Old', 'nas.local', 8080, 'music', false, '/library');
      const retiredConnections: Map<string, NasConnection> = new Map<string, NasConnection>();
      retiredConnections.set(owner.id, owner);
      const song: Song = makeSong('webdav://old-id/Music/album/song.flac', 'webdav://old-id/Music/');
      const keys: Set<string> =
        buildExistingDownloadKeys([song], [], retiredConnections);
      expect(keys.size).assertEqual(1);
      expect(keys.has(nasStableFileKey(owner, '/Music', '/Music/album/song.flac'))).assertTrue();

      const malformed: Song = makeSong('file:///local/song.flac', '');
      const onlyValid: Set<string> =
        buildExistingDownloadKeys([malformed], [], retiredConnections);
      expect(onlyValid.size).assertEqual(0);
    });

    it('builds_import_source_metadata', 0, () => {
      const connection: NasConnection =
        makeConnection('connection-1', 'Music', 'nas.local', 8080, 'music', false, '/library');
      const entry: NasEntry = new NasEntry();
      entry.name = 'Song.flac';
      entry.path = '/album/Song.flac';
      entry.size = 12345;
      entry.modifiedAt = 67890;
      entry.mimeType = 'audio/flac';
      const source: ImportSource = buildNasImportSource(connection, entry, '/tmp/song.flac');
      expect(source.uri).assertEqual('/tmp/song.flac');
      expect(source.identityKey.length > 0).assertTrue();
      expect(source.folderName).assertEqual('album');
      expect(source.sourceFolder).assertEqual('webdav://connection-1/library');
      expect(source.size).assertEqual(12345);
      expect(source.modifiedAt).assertEqual(67890);
      expect(source.logicalSourcePath).assertEqual('webdav://connection-1/album/Song.flac');
      expect(source.title).assertEqual('Song');
      expect(source.useFolderImport).assertTrue();
    });
  });
}
