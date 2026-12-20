import { normalizeRemotePath, normalizeRemoteRootPath } from '../../common/RemotePath';
import { PROGRESS_RESTORE_GUARD_MS } from '../../common/PlaybackTiming';
import { remoteFileName, remoteParentPath } from '../../common/NasPath';
import { ContinuationSnapshot } from '../../model/ContinuationSnapshot';
import { Song } from '../../model/Song';
import {
  isSelfSignedTlsConnection,
  isValidNasConnection,
  PROTOCOL_DLNA,
  NasConnection
} from '../../model/NasConnection';
import { isDlnaConnection, parseDlnaConnectionConfig } from '../../service/dlna/DlnaConnectionRules';
import { dlnaDisplayFileName } from '../../service/dlna/DlnaPathRules';

function normalizedHost(host: string): string {
  return host.trim().toLowerCase();
}

function normalizedProtocol(protocol: string): string {
  return protocol.trim().toLowerCase();
}

function normalizedUsername(username: string): string {
  return username.trim();
}

function nasEndpointMatches(connection: NasConnection, snapshot: ContinuationSnapshot): boolean {
  const protocol: string = normalizedProtocol(snapshot.remoteProtocol);
  if (protocol.length === 0 || normalizedProtocol(connection.protocol) !== protocol) {
    return false;
  }
  if (protocol === PROTOCOL_DLNA) {
    const targetUdn: string = parseDlnaConnectionConfig(connection.protocolConfig).udn.trim();
    const snapshotUdn: string = snapshot.remoteUdn.trim();
    if (targetUdn.length > 0 && snapshotUdn.length > 0) {
      return targetUdn === snapshotUdn;
    }
    return normalizedHost(connection.host) === normalizedHost(snapshot.remoteHost) &&
      connection.port === snapshot.remotePort;
  }
  return normalizedHost(connection.host) === normalizedHost(snapshot.remoteHost) &&
    connection.port === snapshot.remotePort &&
    normalizeRemoteRootPath(connection.rootPath) === normalizeRemoteRootPath(snapshot.remoteRootPath) &&
    normalizedUsername(connection.username) === normalizedUsername(snapshot.remoteUsername) &&
    connection.useTls === snapshot.remoteUseTls;
}

/** 源端把 NAS 在线播放信息填入快照；远端路径为空、连接无效或自签名 HTTPS 时返回 false（拒绝接续）。 */
export function fillNasSnapshotFields(snapshot: ContinuationSnapshot, song: Song,
  connection: NasConnection): boolean {
  const remotePath: string = normalizeRemotePath(song.sourcePath);
  if (remotePath.length === 0 || remotePath === '/' || connection.deleted ||
    !isValidNasConnection(connection) || isSelfSignedTlsConnection(connection)) {
    return false;
  }
  snapshot.remoteOnly = true;
  // 版本兼容保留（后续删除）：双写旧字段 onlineOnly，兼容未升级目标端。
  snapshot.onlineOnly = true;
  snapshot.remoteConnectionId = connection.id;
  snapshot.remoteProtocol = connection.protocol;
  snapshot.remoteHost = connection.host;
  snapshot.remotePort = connection.port;
  snapshot.remoteRootPath = connection.rootPath;
  snapshot.remoteUsername = connection.username;
  snapshot.remoteUseTls = connection.useTls;
  snapshot.remoteUdn = isDlnaConnection(connection)
    ? parseDlnaConnectionConfig(connection.protocolConfig).udn : '';
  return true;
}

/** 目标端匹配本机 NAS 连接：优先源端连接 id，其次按端点（DLNA 优先 UDN）匹配。 */
export function findNasConnectionForContinuation(connections: NasConnection[],
  snapshot: ContinuationSnapshot): NasConnection | undefined {
  const candidates: NasConnection[] = [];
  for (let i = 0; i < connections.length; i++) {
    const connection: NasConnection = connections[i];
    if (connection.deleted || !isValidNasConnection(connection)) {
      continue;
    }
    candidates.push(connection);
  }
  const sourceId: string = snapshot.remoteConnectionId.trim();
  if (sourceId.length > 0) {
    for (let i = 0; i < candidates.length; i++) {
      if (candidates[i].id === sourceId) {
        return candidates[i];
      }
    }
  }
  for (let i = 0; i < candidates.length; i++) {
    if (nasEndpointMatches(candidates[i], snapshot)) {
      return candidates[i];
    }
  }
  return undefined;
}

function fallbackNasTitle(remotePath: string, connection: NasConnection): string {
  const name: string = isDlnaConnection(connection)
    ? dlnaDisplayFileName(remotePath) : remoteFileName(remotePath);
  return name.length > 0 ? name : remotePath;
}

/** 目标端按快照与本机连接构造仅内存在线歌曲（不写入本地曲库）。 */
export function buildNasContinuationSong(snapshot: ContinuationSnapshot,
  connection: NasConnection): Song {
  const remotePath: string = normalizeRemotePath(snapshot.sourcePath);
  const song: Song = new Song();
  song.id = `nas:${connection.id}:${remotePath}`;
  song.title = snapshot.title.length > 0 ? snapshot.title : fallbackNasTitle(remotePath, connection);
  song.artist = snapshot.artist.length > 0 ? snapshot.artist : connection.name;
  song.album = snapshot.album;
  song.durationMs = snapshot.durationMs;
  song.size = snapshot.size;
  song.sourcePath = remotePath;
  song.folder = remoteParentPath(remotePath);
  song.remoteOnly = true;
  song.remoteConnectionId = connection.id;
  return song;
}

/** 接续进度夹紧：未知时长保持原进度，接近结尾时归零避免目标端立即播完。 */
export function clampContinuationPosition(positionMs: number, durationMs: number): number {
  let position: number = Number.isFinite(positionMs) ? Math.max(0, positionMs) : 0;
  if (durationMs > 0) {
    position = Math.min(position, durationMs);
    if (position >= durationMs - PROGRESS_RESTORE_GUARD_MS) {
      position = 0;
    }
  }
  return position;
}
