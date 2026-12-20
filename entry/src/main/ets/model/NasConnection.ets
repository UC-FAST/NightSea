import { normalizeRemoteRootPath } from '../common/RemotePath';

/** 复用 HTTP/HTTPS 默认端口（供 WebDAV 与 DLNA 等非 SMB 协议共用）。 */
export const DEFAULT_REMOTE_HTTP_PORT: number = 80;
export const DEFAULT_REMOTE_HTTPS_PORT: number = 443;
/** WebDAV 显式默认端口：HTTP 80，HTTPS 443；SMB 默认端口 445。 */
export const DEFAULT_WEBDAV_HTTP_PORT: number = DEFAULT_REMOTE_HTTP_PORT;
export const DEFAULT_WEBDAV_HTTPS_PORT: number = DEFAULT_REMOTE_HTTPS_PORT;
export const DEFAULT_SMB_PORT: number = 445;

export function defaultRemotePort(useTls: boolean): number {
  return useTls ? DEFAULT_REMOTE_HTTPS_PORT : DEFAULT_REMOTE_HTTP_PORT;
}

export function defaultWebDavPort(useTls: boolean): number {
  return useTls ? DEFAULT_WEBDAV_HTTPS_PORT : DEFAULT_WEBDAV_HTTP_PORT;
}

export function isValidNasPort(port: number): boolean {
  return Number.isFinite(port) && port > 0 && port <= 65535;
}

/** 按协议取默认端口：SMB 固定 445，其余协议按 TLS 取 80/443。 */
export function defaultConnectionPort(protocol: string, useTls: boolean): number {
  return protocol === PROTOCOL_SMB ? DEFAULT_SMB_PORT : defaultRemotePort(useTls);
}

export function resolveConnectionPort(port: number, protocol: string, useTls: boolean): number {
  return isValidNasPort(port) ? Math.floor(port) : defaultConnectionPort(protocol, useTls);
}
/** 已实现的连接协议：WebDAV、DLNA/UPnP MediaServer（只读）与 SMB2/3（浏览/下载/上传）。 */
export const PROTOCOL_WEBDAV: string = 'webdav';
export const PROTOCOL_SMB: string = 'smb';
export const PROTOCOL_DLNA: string = 'dlna';
export const PROTOCOL_DELETED: string = 'deleted';

/** NAS 连接（不含密码，密码由 NasSecretStore 单独保存）。 */
export class NasConnection {
  id: string = '';
  name: string = '';
  /** 连接协议：webdav、smb 或 dlna。 */
  protocol: string = PROTOCOL_WEBDAV;
  host: string = '';
  /** 显式端口；HTTP 默认 80，HTTPS 默认 443，SMB 默认 445。 */
  port: number = DEFAULT_WEBDAV_HTTP_PORT;
  /** 连接根路径。 */
  rootPath: string = '/';
  username: string = '';
  useTls: boolean = false;
  /** 允许自签名证书：仅在用户显式开启时跳过服务端证书校验。 */
  allowSelfSigned: boolean = false;
  /** 云端/其他设备是否报告该连接有密码；不含密码内容。 */
  hasPassword: boolean = false;
  /** 协议扩展字段的原始 JSON（当前各协议均为 "{}"），不得包含密码/私钥。 */
  protocolConfig: string = '{}';
  /** 软删除墓碑标记：true 表示该行已删除，读取时过滤。 */
  deleted: boolean = false;
}

/** 自签名 HTTPS：媒体框架无法跳过证书校验，在线播放不可用。 */
export function isSelfSignedTlsConnection(connection: NasConnection): boolean {
  return connection.useTls && connection.allowSelfSigned;
}

/** 远端目录项；path 始终相对连接根路径，以 / 开头。 */
export class NasEntry {
  name: string = '';
  path: string = '';
  isDirectory: boolean = false;
  size: number = 0;
  modifiedAt: number = 0;
  mimeType: string = '';
  /** DLNA 元数据（WebDAV 保持为空）；resourceUrl/coverUrl 仅在内存中使用。 */
  title: string = '';
  artist: string = '';
  album: string = '';
  durationMs: number = 0;
  coverUrl: string = '';
  resourceUrl: string = '';
  /** DLNA ContentDirectory ObjectID；WebDAV 为空。 */
  objectId: string = '';
}

export enum NasErrorKind {
  NETWORK = 0,
  AUTH = 1,
  NOT_FOUND = 2,
  UNSUPPORTED = 3,
  TIMEOUT = 4,
  CANCELLED = 5,
  IO = 6,
  PROTOCOL = 7,
  UNKNOWN = 8,
  DNS = 9,
  TLS = 10,
  CLEARTEXT = 11,
  SMB_UNSUPPORTED = 12,
  SMB_RUNTIME_UNSUPPORTED = 13
}

/** 统一协议错误：保留可映射到用户文案的类别，避免 UI 解析原始错误字符串。 */
export class NasError extends Error {
  kind: NasErrorKind = NasErrorKind.UNKNOWN;
  detail: string = '';

  constructor(kind: NasErrorKind, detail: string) {
    super(detail);
    this.name = 'NasError';
    this.kind = kind;
    this.detail = detail;
  }
}

function normalizedHost(raw: string): string {
  let host: string = raw.trim();
  const lower: string = host.toLowerCase();
  if (lower.startsWith('http://')) {
    host = host.substring(7);
  } else if (lower.startsWith('https://')) {
    host = host.substring(8);
  }
  const slash: number = host.indexOf('/');
  if (slash >= 0) {
    host = host.substring(0, slash);
  }
  while (host.endsWith('/')) {
    host = host.substring(0, host.length - 1);
  }
  return host;
}

/** 把持久化/表单数据归一化；用于 JSON 解析后与保存前。 */
export function normalizeNasConnection(input: NasConnection): NasConnection {
  const result: NasConnection = new NasConnection();
  result.id = typeof input.id === 'string' ? input.id.trim() : '';
  const rawProtocol: string = typeof input.protocol === 'string' ? input.protocol.trim().toLowerCase() : '';
  result.protocol = rawProtocol.length > 0 ? rawProtocol : PROTOCOL_WEBDAV;
  const originalHost: string = typeof input.host === 'string' ? input.host : '';
  result.host = normalizedHost(originalHost);
  const isSmb: boolean = result.protocol === PROTOCOL_SMB;
  result.useTls = !isSmb &&
    (input.useTls === true || originalHost.trim().toLowerCase().startsWith('https://'));
  const rawPort: number = typeof input.port === 'number' ? input.port : 0;
  // 旧数据/缺失端口按当前协议落到显式默认端口，不再保留 0 哨兵。
  result.port = resolveConnectionPort(rawPort, result.protocol, result.useTls);
  result.rootPath = normalizeRemoteRootPath(typeof input.rootPath === 'string' ? input.rootPath : '/');
  result.username = typeof input.username === 'string' ? input.username.trim() : '';
  result.allowSelfSigned = !isSmb && input.allowSelfSigned === true;
  result.hasPassword = input.hasPassword === true;
  result.deleted = input.deleted === true;
  const rawConfig: string = typeof input.protocolConfig === 'string' ? input.protocolConfig.trim() : '';
  result.protocolConfig = rawConfig.length > 0 ? rawConfig : '{}';
  const rawName: string = typeof input.name === 'string' ? input.name.trim() : '';
  result.name = rawName.length > 0 ? rawName : result.host;
  return result;
}

export function isValidNasConnection(connection: NasConnection): boolean {
  if (typeof connection.protocol !== 'string' || connection.protocol.trim().length === 0) {
    return false;
  }
  const host: string = connection.host.trim();
  if (host.length === 0 || host.indexOf(' ') >= 0) {
    return false;
  }
  if (!isValidNasPort(connection.port)) {
    return false;
  }
  if (!connection.rootPath.startsWith('/')) {
    return false;
  }
  if (connection.protocol === PROTOCOL_SMB) {
    const normalizedRoot: string = normalizeRemoteRootPath(connection.rootPath);
    return normalizedRoot.length > 1;
  }
  return true;
}
