/** WebDAV 连接（不含密码，密码由 WebDavSecretStore 单独保存）。 */
export class WebDavConnection {
  id: string = '';
  name: string = '';
  host: string = '';
  /** 0 表示按 HTTPS 开关使用默认端口 80/443。 */
  port: number = 0;
  basePath: string = '/';
  username: string = '';
  useTls: boolean = false;
  /** 允许自签名证书：仅在用户显式开启时跳过服务端证书校验。 */
  allowSelfSigned: boolean = false;
}

/** 自签名 HTTPS：媒体框架无法跳过证书校验，在线播放不可用。 */
export function isSelfSignedTlsConnection(connection: WebDavConnection): boolean {
  return connection.useTls && connection.allowSelfSigned;
}

/** 远端目录项；path 始终相对连接根路径，以 / 开头。 */
export class WebDavEntry {
  name: string = '';
  path: string = '';
  isDirectory: boolean = false;
  size: number = 0;
  modifiedAt: number = 0;
  mimeType: string = '';
}

export enum WebDavErrorKind {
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
  CLEARTEXT = 11
}

/** 统一协议错误：保留可映射到用户文案的类别，避免 UI 解析原始错误字符串。 */
export class WebDavError extends Error {
  kind: WebDavErrorKind = WebDavErrorKind.UNKNOWN;
  detail: string = '';

  constructor(kind: WebDavErrorKind, detail: string) {
    super(detail);
    this.name = 'WebDavError';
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

function normalizedBasePath(raw: string): string {
  let path: string = raw.trim();
  if (path.length === 0) {
    return '/';
  }
  if (!path.startsWith('/')) {
    path = `/${path}`;
  }
  while (path.indexOf('//') >= 0) {
    path = path.split('//').join('/');
  }
  if (path.length > 1 && path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  return path;
}

/** 把持久化/表单数据归一化；用于 JSON 解析后与保存前。 */
export function normalizeWebDavConnection(input: WebDavConnection): WebDavConnection {
  const result: WebDavConnection = new WebDavConnection();
  result.id = typeof input.id === 'string' ? input.id.trim() : '';
  const originalHost: string = typeof input.host === 'string' ? input.host : '';
  result.host = normalizedHost(originalHost);
  result.useTls = input.useTls === true || originalHost.trim().toLowerCase().startsWith('https://');
  const rawPort: number = typeof input.port === 'number' ? input.port : 0;
  if (Number.isFinite(rawPort) && rawPort > 0 && rawPort <= 65535) {
    result.port = Math.floor(rawPort);
  } else {
    result.port = 0;
  }
  result.basePath = normalizedBasePath(typeof input.basePath === 'string' ? input.basePath : '/');
  result.username = typeof input.username === 'string' ? input.username.trim() : '';
  result.allowSelfSigned = input.allowSelfSigned === true;
  const rawName: string = typeof input.name === 'string' ? input.name.trim() : '';
  result.name = rawName.length > 0 ? rawName : result.host;
  return result;
}

export function isValidWebDavConnection(connection: WebDavConnection): boolean {
  const host: string = connection.host.trim();
  if (host.length === 0 || host.indexOf(' ') >= 0) {
    return false;
  }
  if (connection.port < 0 || connection.port > 65535) {
    return false;
  }
  return connection.basePath.startsWith('/');
}
