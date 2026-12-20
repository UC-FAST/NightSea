import { PROTOCOL_DLNA, PROTOCOL_SMB, NasConnection } from '../model/NasConnection';
import { parseDlnaConnectionConfig } from '../service/dlna/DlnaConnectionRules';
import { normalizeRemotePath } from './RemotePath';
import { LEGACY_REMOTE_SOURCE_SCHEME, REMOTE_SOURCE_SCHEME } from './RemoteSourcePrefix';

const KEY_SEPARATOR: string = '\u0000';

/** 从 `remote://<connectionId>/<path>`（或旧 `webdav://`）解析出的来源引用。 */
export class NasSourceRef {
  connectionId: string = '';
  path: string = '/';
}

/** 解析 NAS 逻辑来源；兼容 new remote:// 与旧 webdav:// 前缀，格式不符时返回 undefined。 */
export function parseNasSourceValue(value: string): NasSourceRef | undefined {
  let rest: string = '';
  if (value.startsWith(REMOTE_SOURCE_SCHEME)) {
    rest = value.substring(REMOTE_SOURCE_SCHEME.length);
  } else if (value.startsWith(LEGACY_REMOTE_SOURCE_SCHEME)) {
    // 版本兼容保留（后续删除）：兼容旧持久化前缀 webdav://。
    rest = value.substring(LEGACY_REMOTE_SOURCE_SCHEME.length);
  } else {
    return undefined;
  }
  const slash: number = rest.indexOf('/');
  if (slash <= 0) {
    return undefined;
  }
  const connectionId: string = rest.substring(0, slash);
  if (connectionId.length === 0) {
    return undefined;
  }
  const ref: NasSourceRef = new NasSourceRef();
  ref.connectionId = connectionId;
  ref.path = normalizeRemotePath(rest.substring(slash));
  return ref;
}

function endpointKey(connection: NasConnection): string {
  if (connection.protocol === PROTOCOL_DLNA) {
    const config = parseDlnaConnectionConfig(connection.protocolConfig);
    return `dlna://${config.udn.trim().toLowerCase()}`;
  }
  const host: string = connection.host.trim().toLowerCase();
  const username: string = connection.username.trim();
  if (connection.protocol === PROTOCOL_SMB) {
    const protocol: string = PROTOCOL_SMB;
    return `${protocol}${KEY_SEPARATOR}${host}${KEY_SEPARATOR}${connection.port}${KEY_SEPARATOR}${username}`;
  }
  const scheme: string = connection.useTls ? 'https' : 'http';
  return `${scheme}${KEY_SEPARATOR}${host}${KEY_SEPARATOR}${connection.port}${KEY_SEPARATOR}${username}`;
}

/**
 * 稳定远端文件键：同一端点、同一账号、同一 rootPath 与路径得到相同结果。
 * 不包含 connectionId、密码、连接名称与 allowSelfSigned。
 */
export function nasStableFileKey(connection: NasConnection, rootPath: string,
  remotePath: string): string {
  return endpointKey(connection) + KEY_SEPARATOR + normalizeRemotePath(rootPath) +
    KEY_SEPARATOR + normalizeRemotePath(remotePath);
}
