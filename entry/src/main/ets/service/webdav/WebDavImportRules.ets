import { fileStem } from '../../common/FolderPath';
import { normalizeRemotePath, remoteFolderName, remoteKey } from '../../common/WebDavPath';
import { parseWebDavSourceValue, WebDavSourceRef, webDavStableFileKey } from '../../common/WebDavDedup';
import { ImportSource } from '../../model/ImportSource';
import { Song } from '../../model/Song';
import { WebDavConnection, WebDavEntry } from '../../model/WebDavConnection';
import { MusicFolderService } from '../MusicFolderService';

export function sameWebDavEndpoint(left: WebDavConnection, right: WebDavConnection): boolean {
  if (left.protocol === 'dlna' || right.protocol === 'dlna') {
    return left.protocol === right.protocol && left.protocolConfig === right.protocolConfig &&
      left.name === right.name;
  }
  return left.protocol === right.protocol && left.host === right.host && left.port === right.port &&
    left.rootPath === right.rootPath && left.username === right.username &&
    left.useTls === right.useTls && left.allowSelfSigned === right.allowSelfSigned;
}

export function cloneWebDavConnection(connection: WebDavConnection): WebDavConnection {
  const copy: WebDavConnection = new WebDavConnection();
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

export function findWebDavConnection(connectionId: string, connections: WebDavConnection[],
  retiredConnections: Map<string, WebDavConnection>): WebDavConnection | undefined {
  for (let i = 0; i < connections.length; i++) {
    if (connections[i].id === connectionId) {
      return connections[i];
    }
  }
  return retiredConnections.get(connectionId);
}

/** 用已导入歌曲的远端来源构建稳定键；不依赖 connectionId 相同。 */
export function buildExistingDownloadKeys(songs: Song[], connections: WebDavConnection[],
  retiredConnections: Map<string, WebDavConnection>): Set<string> {
  const keys: Set<string> = new Set<string>();
  for (let i = 0; i < songs.length; i++) {
    const source: WebDavSourceRef | undefined = parseWebDavSourceValue(songs[i].sourcePath);
    if (source === undefined) {
      continue;
    }
    const owner: WebDavConnection | undefined =
      findWebDavConnection(source.connectionId, connections, retiredConnections);
    if (owner === undefined) {
      continue;
    }
    const folder: WebDavSourceRef | undefined = parseWebDavSourceValue(songs[i].sourceFolder);
    const rootPath: string = folder !== undefined ? folder.path : owner.rootPath;
    keys.add(webDavStableFileKey(owner, rootPath, source.path));
  }
  return keys;
}

export function buildWebDavImportSource(connection: WebDavConnection, entry: WebDavEntry,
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
  source.copyToSandbox = true;
  return source;
}
