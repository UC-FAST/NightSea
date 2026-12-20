import { fileStem } from '../../common/FolderPath';
import { remoteFolderName, remoteKey } from '../../common/NasPath';
import { normalizeRemotePath } from '../../common/RemotePath';
import { parseNasSourceValue, NasSourceRef, nasStableFileKey } from '../../common/NasDedup';
import { ImportSource } from '../../model/ImportSource';
import { Song } from '../../model/Song';
import { NasConnection, NasEntry } from '../../model/NasConnection';
import { MusicFolderService } from '../MusicFolderService';

export function sameNasEndpoint(left: NasConnection, right: NasConnection): boolean {
  if (left.protocol === 'dlna' || right.protocol === 'dlna') {
    return left.protocol === right.protocol && left.protocolConfig === right.protocolConfig &&
      left.name === right.name;
  }
  return left.protocol === right.protocol && left.host === right.host && left.port === right.port &&
    left.rootPath === right.rootPath && left.username === right.username &&
    left.useTls === right.useTls && left.allowSelfSigned === right.allowSelfSigned;
}

export function cloneNasConnection(connection: NasConnection): NasConnection {
  const copy: NasConnection = new NasConnection();
  copy.id = connection.id;
  copy.name = connection.name;
  copy.protocol = connection.protocol;
  copy.host = connection.host;
  copy.port = connection.port;
  copy.rootPath = connection.rootPath;
  copy.username = connection.username;
  copy.useTls = connection.useTls;
  copy.allowSelfSigned = connection.allowSelfSigned;
  copy.hasPassword = connection.hasPassword;
  copy.protocolConfig = connection.protocolConfig;
  return copy;
}

export function findNasConnection(connectionId: string, connections: NasConnection[],
  retiredConnections: Map<string, NasConnection>): NasConnection | undefined {
  for (let i = 0; i < connections.length; i++) {
    if (connections[i].id === connectionId) {
      return connections[i];
    }
  }
  return retiredConnections.get(connectionId);
}

/** 用已导入歌曲的远端来源构建稳定键；不依赖 connectionId 相同。 */
export function buildExistingDownloadKeys(songs: Song[], connections: NasConnection[],
  retiredConnections: Map<string, NasConnection>): Set<string> {
  const keys: Set<string> = new Set<string>();
  for (let i = 0; i < songs.length; i++) {
    const source: NasSourceRef | undefined = parseNasSourceValue(songs[i].sourcePath);
    if (source === undefined) {
      continue;
    }
    const owner: NasConnection | undefined =
      findNasConnection(source.connectionId, connections, retiredConnections);
    if (owner === undefined) {
      continue;
    }
    const folder: NasSourceRef | undefined = parseNasSourceValue(songs[i].sourceFolder);
    const rootPath: string = folder !== undefined ? folder.path : owner.rootPath;
    keys.add(nasStableFileKey(owner, rootPath, source.path));
  }
  return keys;
}

export function buildNasImportSource(connection: NasConnection, entry: NasEntry,
  tempPath: string): ImportSource {
  const logicalSource: string = remoteKey(connection.id, entry.path);
  const source: ImportSource = new ImportSource();
  source.uri = tempPath;
  source.identityKey = MusicFolderService.dedupKey(logicalSource);
  source.folderName = remoteFolderName(connection.rootPath, entry.path);
  source.sourceFolder = `webdav://${connection.id}${normalizeRemotePath(connection.rootPath)}`;
  source.size = entry.size;
  source.modifiedAt = entry.modifiedAt;
  source.logicalSourcePath = logicalSource;
  const title: string = fileStem(entry.name);
  source.title = title.length > 0 ? title : entry.name;
  source.useFolderImport = true;
  return source;
}
