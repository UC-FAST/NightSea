import { describe, expect, it } from '@ohos/hypium';
import { webDavStableFileKey } from '../main/ets/common/WebDavDedup';
import { ImportSource } from '../main/ets/model/ImportSource';
import { Song } from '../main/ets/model/Song';
import {
  PROTOCOL_WEBDAV, WebDavConnection, WebDavEntry
} from '../main/ets/model/WebDavConnection';
import {
  buildExistingDownloadKeys,
  buildWebDavImportSource,
  cloneWebDavConnection,
  findWebDavConnection,
  sameWebDavEndpoint
} from '../main/ets/service/webdav/WebDavImportRules';

function makeConnection(id: string, name: string, host: string, port: number, username: string,
  useTls: boolean, rootPath: string = '/'): WebDavConnection {
  const connection: WebDavConnection = new WebDavConnection();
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

export default function webDavImportRulesTest() {
  describe('webdav_import_rules', () => {
    it('same_webdav_endpoint_ignores_identity', 0, () => {
      const left: WebDavConnection =
        makeConnection('connection-a', 'Music', 'nas.local', 8080, 'music', false, '/library');
      const right: WebDavConnection =
        makeConnection('connection-b', 'Renamed', 'nas.local', 8080, 'music', false, '/library');
      expect(sameWebDavEndpoint(left, right)).assertTrue();
      right.port = 443;
      expect(sameWebDavEndpoint(left, right)).assertFalse();
      right.port = 8080;
      right.protocol = 'smb';
      expect(sameWebDavEndpoint(left, right)).assertFalse();
      right.protocol = PROTOCOL_WEBDAV;
      right.rootPath = '/other';
      expect(sameWebDavEndpoint(left, right)).assertFalse();
      right.rootPath = '/library';
      expect(sameWebDavEndpoint(left, right)).assertTrue();
    });

    it('clone_webdav_connection_copies_all_fields', 0, () => {
      const original: WebDavConnection =
        makeConnection('connection-a', 'Music', 'nas.local', 8080, 'music', false, '/library');
      original.allowSelfSigned = true;
      original.hasPassword = true;
      original.protocolConfig = '{"v":1,"domain":"WORKGROUP"}';
      const copy: WebDavConnection = cloneWebDavConnection(original);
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
      const retired: WebDavConnection =
        makeConnection('old-id', 'Old', 'nas.local', 8080, 'music', false, '/library');
      const current: WebDavConnection =
        makeConnection('old-id', 'Current', 'nas.local', 8080, 'music', false, '/library');
      const retiredConnections: Map<string, WebDavConnection> = new Map<string, WebDavConnection>();
      retiredConnections.set(retired.id, retired);
      expect(findWebDavConnection('old-id', [], retiredConnections) === retired).assertTrue();
      expect(findWebDavConnection('old-id', [current], retiredConnections) === current).assertTrue();
      expect(findWebDavConnection('missing', [current], retiredConnections) === undefined).assertTrue();
    });

    it('builds_existing_keys_from_current_and_retired_connections', 0, () => {
      const owner: WebDavConnection =
        makeConnection('old-id', 'Old', 'nas.local', 8080, 'music', false, '/library');
      const retiredConnections: Map<string, WebDavConnection> = new Map<string, WebDavConnection>();
      retiredConnections.set(owner.id, owner);
      const song: Song = makeSong('webdav://old-id/Music/album/song.flac', 'webdav://old-id/Music/');
      const keys: Set<string> =
        buildExistingDownloadKeys([song], [], retiredConnections);
      expect(keys.size).assertEqual(1);
      expect(keys.has(webDavStableFileKey(owner, '/Music', '/Music/album/song.flac'))).assertTrue();

      const malformed: Song = makeSong('file:///local/song.flac', '');
      const onlyValid: Set<string> =
        buildExistingDownloadKeys([malformed], [], retiredConnections);
      expect(onlyValid.size).assertEqual(0);
    });

    it('builds_import_source_metadata', 0, () => {
      const connection: WebDavConnection =
        makeConnection('connection-1', 'Music', 'nas.local', 8080, 'music', false, '/library');
      const entry: WebDavEntry = new WebDavEntry();
      entry.name = 'Song.flac';
      entry.path = '/album/Song.flac';
      entry.size = 12345;
      entry.modifiedAt = 67890;
      entry.mimeType = 'audio/flac';
      const source: ImportSource = buildWebDavImportSource(connection, entry, '/tmp/song.flac');
      expect(source.uri).assertEqual('/tmp/song.flac');
      expect(source.identityKey.length > 0).assertTrue();
      expect(source.folderName).assertEqual('album');
      expect(source.sourceFolder).assertEqual('webdav://connection-1/library');
      expect(source.size).assertEqual(12345);
      expect(source.modifiedAt).assertEqual(67890);
      expect(source.logicalSourcePath).assertEqual('webdav://connection-1/album/Song.flac');
      expect(source.title).assertEqual('Song');
      expect(source.useFolderImport).assertTrue();
      expect(source.copyToSandbox).assertTrue();
    });
  });
}
