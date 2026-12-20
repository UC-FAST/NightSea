import { decodeUriComponentSafe } from '../../common/FolderPath';
import { ensureRemoteTrailingSlash } from '../../common/NasPath';
import { normalizeRemotePath } from '../../common/RemotePath';
import {
  defaultWebDavPort,
  NasConnection,
  NasError,
  NasErrorKind,
  PROTOCOL_SMB
} from '../../model/NasConnection';

function hostWithBrackets(host: string): string {
  const trimmed: string = host.trim();
  if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
    return trimmed;
  }
  if (trimmed.indexOf(':') >= 0) {
    return `[${trimmed}]`;
  }
  return trimmed;
}

function encodeRemotePath(path: string): string {
  const normalized: string = normalizeRemotePath(path);
  if (normalized === '/') {
    return '/';
  }
  const trailing: boolean = path.length > 1 && path.endsWith('/');
  const segments: string[] = normalized.substring(1).split('/');
  const encoded: string[] = [];
  for (let i = 0; i < segments.length; i++) {
    if (segments[i].length > 0) {
      encoded.push(encodeURIComponent(segments[i]));
    }
  }
  const result: string = `/${encoded.join('/')}`;
  return trailing ? `${result}/` : result;
}

/** 拼出可直接请求的 WebDAV URL；目录会自动补末尾 /。 */
export function buildWebDavUrl(connection: NasConnection, remotePath: string, isDirectory: boolean): string {
  if (connection.protocol === PROTOCOL_SMB) {
    throw new NasError(NasErrorKind.SMB_UNSUPPORTED, 'smb does not use webdav urls');
  }
  const scheme: string = connection.useTls ? 'https' : 'http';
  const portPart: string =
    connection.port === defaultWebDavPort(connection.useTls) ? '' : `:${connection.port}`;
  const root: string = normalizeRemotePath(connection.rootPath);
  const remote: string = normalizeRemotePath(remotePath);
  let fullPath: string = root === '/'
    ? remote
    : (remote === '/' ? root : normalizeRemotePath(`${root}/${remote.substring(1)}`));
  if (isDirectory) {
    fullPath = ensureRemoteTrailingSlash(fullPath);
  }
  return `${scheme}://${hostWithBrackets(connection.host)}${portPart}${encodeRemotePath(fullPath)}`;
}

/** 连接根 URL（含 rootPath，末尾带 /），用于解析 PROPFIND 返回的相对 href。 */
export function buildWebDavBaseUrl(connection: NasConnection): string {
  return buildWebDavUrl(connection, '/', true);
}

/** 从绝对 URL/路径中取 path 部分；相对路径返回空串。 */
function pathPartOf(value: string): string {
  let text: string = value;
  const scheme: number = text.indexOf('://');
  if (scheme >= 0) {
    const afterAuthority: number = text.indexOf('/', scheme + 3);
    text = afterAuthority >= 0 ? text.substring(afterAuthority) : '/';
  } else if (text.startsWith('//')) {
    const afterAuthority: number = text.indexOf('/', 2);
    text = afterAuthority >= 0 ? text.substring(afterAuthority) : '/';
  }
  const query: number = text.indexOf('?');
  if (query >= 0) {
    text = text.substring(0, query);
  }
  const fragment: number = text.indexOf('#');
  if (fragment >= 0) {
    text = text.substring(0, fragment);
  }
  return text;
}

/**
 * 把 PROPFIND 的 href 转为相对连接根的远端路径。
 * 服务器常返回包含 basePath 的绝对 href；这里统一剥掉 basePath。
 */
export function hrefToRemotePath(href: string, baseUrl: string): string {
  const trimmed: string = href.trim();
  if (trimmed.length === 0) {
    return '';
  }
  try {
    const basePath: string = decodeUriComponentSafe(pathPartOf(baseUrl));
    let targetPath: string = pathPartOf(trimmed);
    if (targetPath.length === 0) {
      targetPath = trimmed;
    }
    if (!targetPath.startsWith('/')) {
      const baseDir: string = basePath.endsWith('/') ? basePath : `${basePath}/`;
      targetPath = `${baseDir}${targetPath}`;
    }
    const decodedTarget: string = decodeUriComponentSafe(targetPath);
    const normalizedBase: string = normalizeRemotePath(basePath);
    const normalizedTarget: string = normalizeRemotePath(decodedTarget);
    if (normalizedBase !== '/' &&
      (normalizedTarget === normalizedBase || normalizedTarget.startsWith(`${normalizedBase}/`))) {
      return normalizeRemotePath(normalizedTarget.substring(normalizedBase.length));
    }
    return normalizedTarget;
  } catch (err) {
    return '';
  }
}
