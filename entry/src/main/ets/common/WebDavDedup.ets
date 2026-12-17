import { PROTOCOL_DLNA, WebDavConnection } from '../model/WebDavConnection';
import { parseDlnaConnectionConfig } from '../service/dlna/DlnaConnectionRules';
import { normalizeRemotePath } from './WebDavPath';

const WEBDAV_SOURCE_PREFIX: string = 'webdav://';
const KEY_SEPARATOR: string = '\u0000';

/** 从 `webdav://<connectionId>/<path>` 解析出的来源引用。 */
export class WebDavSourceRef {
  connectionId: string = '';
  path: string = '/';
}

/** 解析 NAS 逻辑来源；格式不符时返回 undefined。 */
export function parseWebDavSourceValue(value: string): WebDavSourceRef | undefined {
  if (!value.startsWith(WEBDAV_SOURCE_PREFIX)) {
    return undefined;
  }
  const rest: string = value.substring(WEBDAV_SOURCE_PREFIX.length);
  const slash: number = rest.indexOf('/');
  if (slash <= 0) {
    return undefined;
  }
  const connectionId: string = rest.substring(0, slash);
  if (connectionId.length === 0) {
    return undefined;
  }
  const ref: WebDavSourceRef = new WebDavSourceRef();
  ref.connectionId = connectionId;
  ref.path = normalizeRemotePath(rest.substring(slash));
  return ref;
}

function endpointKey(connection: WebDavConnection): string {
  if (connection.protocol === PROTOCOL_DLNA) {
    const config = parseDlnaConnectionConfig(connection.protocolConfig);
    return `dlna://${config.udn.trim().toLowerCase()}`;
  }
  const scheme: string = connection.useTls ? 'https' : 'http';
  const host: string = connection.host.trim().toLowerCase();
  const username: string = connection.username.trim();
  return `${scheme}${KEY_SEPARATOR}${host}${KEY_SEPARATOR}${connection.port}${KEY_SEPARATOR}${username}`;
}

/**
 * 稳定远端文件键：同一端点、同一账号、同一 rootPath 与路径得到相同结果。
 * 不包含 connectionId、密码、连接名称与 allowSelfSigned。
 */
export function webDavStableFileKey(connection: WebDavConnection, rootPath: string,
  remotePath: string): string {
  return endpointKey(connection) + KEY_SEPARATOR + normalizeRemotePath(rootPath) +
    KEY_SEPARATOR + normalizeRemotePath(remotePath);
}
