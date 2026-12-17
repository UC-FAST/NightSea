import { ROOT_FOLDER_NAME } from './Constants';
import { decodeUriComponentSafe } from './FolderPath';
import { normalizeRemotePath as normalizeRemotePathCore } from './RemotePath';
import { guessAudioExtension as inferAudioExtension } from './AudioFormats';
import {
  defaultWebDavPort as defaultPortForConnection,
  PROTOCOL_DLNA,
  WebDavConnection
} from '../model/WebDavConnection';
import { dlnaConnectionSubtitle } from '../service/dlna/DlnaConnectionRules';

/** 折叠重复斜杠、解析 . / ..，并补前导 /；根目录保持 /。 */
export function normalizeRemotePath(path: string): string {
  return normalizeRemotePathCore(path);
}

export function ensureRemoteTrailingSlash(path: string): string {
  const normalized: string = normalizeRemotePath(path);
  return normalized === '/' || normalized.endsWith('/') ? normalized : `${normalized}/`;
}

export function remoteFileName(path: string): string {
  const normalized: string = normalizeRemotePath(path);
  if (normalized === '/') {
    return '';
  }
  const slash: number = normalized.lastIndexOf('/');
  return normalized.substring(slash + 1);
}

export function remoteParentPath(path: string): string {
  const normalized: string = normalizeRemotePath(path);
  if (normalized === '/') {
    return '/';
  }
  const slash: number = normalized.lastIndexOf('/');
  return slash <= 0 ? '/' : normalized.substring(0, slash);
}

/** 曲库文件夹分类：相对 rootPath 的第一段目录；文件直接在根下时返回「音乐」。 */
export function remoteFolderName(rootPath: string, remotePath: string): string {
  const root: string = normalizeRemotePath(rootPath);
  const remote: string = normalizeRemotePath(remotePath);
  if (root !== '/' && remote === root) {
    return ROOT_FOLDER_NAME;
  }
  let relative: string = remote;
  if (root !== '/' && remote.startsWith(`${root}/`)) {
    relative = remote.substring(root.length + 1);
  }
  if (relative.startsWith('/')) {
    relative = relative.substring(1);
  }
  const slash: number = relative.indexOf('/');
  if (slash < 0) {
    return ROOT_FOLDER_NAME;
  }
  const first: string = relative.substring(0, slash);
  return first.length > 0 ? first : ROOT_FOLDER_NAME;
}

/** 远端逻辑来源键：只用于去重与展示，不是可访问 URL。 */
export function remoteKey(connectionId: string, remotePath: string): string {
  return `webdav://${connectionId}${normalizeRemotePath(remotePath)}`;
}

export function defaultWebDavPort(useTls: boolean): number {
  return defaultPortForConnection(useTls);
}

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
export function buildWebDavUrl(connection: WebDavConnection, remotePath: string, isDirectory: boolean): string {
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
export function buildWebDavBaseUrl(connection: WebDavConnection): string {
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

/** 从文件名/MIME 推断音频扩展名，未知时回退 mp3。 */
export function guessAudioExtension(name: string, mimeType: string): string {
  return inferAudioExtension(name, mimeType);
}

/** 连接列表与 NAS 根连接卡片副标题：WebDAV / DLNA 均以协议名开头。 */
export function webDavConnectionSubtitle(connection: WebDavConnection): string {
  if (connection.protocol === PROTOCOL_DLNA) {
    return dlnaConnectionSubtitle(connection);
  }
  const scheme: string = connection.useTls ? 'https' : 'http';
  const portPart: string =
    connection.port === defaultWebDavPort(connection.useTls) ? '' : `:${connection.port}`;
  return `WebDAV · ${scheme}://${connection.host}${portPart}${normalizeRemotePath(connection.rootPath)}`;
}
