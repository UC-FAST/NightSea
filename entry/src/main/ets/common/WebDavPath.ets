import { ROOT_FOLDER_NAME } from './Constants';
import { fileExtension } from './FolderPath';
import { WebDavConnection } from '../model/WebDavConnection';

/** 折叠重复斜杠、解析 . / ..，并补前导 /；根目录保持 /。 */
export function normalizeRemotePath(path: string): string {
  const raw: string = typeof path === 'string' ? path.trim().split('\\').join('/') : '';
  const parts: string[] = raw.split('/');
  const stack: string[] = [];
  for (let i = 0; i < parts.length; i++) {
    const part: string = parts[i];
    if (part.length === 0 || part === '.') {
      continue;
    }
    if (part === '..') {
      if (stack.length > 0) {
        stack.pop();
      }
      continue;
    }
    stack.push(part);
  }
  return stack.length === 0 ? '/' : `/${stack.join('/')}`;
}

export function ensureRemoteTrailingSlash(path: string): string {
  const normalized: string = normalizeRemotePath(path);
  return normalized === '/' || normalized.endsWith('/') ? normalized : `${normalized}/`;
}

/** 拼接两个远端路径，结果始终是相对连接根的绝对远端路径。 */
export function joinRemotePath(base: string, relative: string): string {
  const normalizedBase: string = normalizeRemotePath(base);
  const normalizedRelative: string = normalizeRemotePath(relative);
  if (normalizedRelative === '/') {
    return normalizedBase;
  }
  if (normalizedBase === '/') {
    return normalizedRelative;
  }
  return normalizeRemotePath(`${normalizedBase}/${normalizedRelative.substring(1)}`);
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

/** 曲库文件夹分类：相对 basePath 的第一段目录；文件直接在根下时返回「音乐」。 */
export function remoteFolderName(basePath: string, remotePath: string): string {
  const base: string = normalizeRemotePath(basePath);
  const remote: string = normalizeRemotePath(remotePath);
  if (base !== '/' && remote === base) {
    return ROOT_FOLDER_NAME;
  }
  let relative: string = remote;
  if (base !== '/' && remote.startsWith(`${base}/`)) {
    relative = remote.substring(base.length + 1);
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
  return useTls ? 443 : 80;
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
  const resolvedPort: number =
    connection.port > 0 ? connection.port : defaultWebDavPort(connection.useTls);
  const portPart: string = resolvedPort === defaultWebDavPort(connection.useTls) ? '' : `:${resolvedPort}`;
  const base: string = normalizeRemotePath(connection.basePath);
  const remote: string = normalizeRemotePath(remotePath);
  let fullPath: string = base === '/'
    ? remote
    : (remote === '/' ? base : normalizeRemotePath(`${base}/${remote.substring(1)}`));
  if (isDirectory) {
    fullPath = ensureRemoteTrailingSlash(fullPath);
  }
  return `${scheme}://${hostWithBrackets(connection.host)}${portPart}${encodeRemotePath(fullPath)}`;
}

/** 连接根 URL（含 basePath，末尾带 /），用于解析 PROPFIND 返回的相对 href。 */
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
    const basePath: string = decodeHref(pathPartOf(baseUrl));
    let targetPath: string = pathPartOf(trimmed);
    if (targetPath.length === 0) {
      targetPath = trimmed;
    }
    if (!targetPath.startsWith('/')) {
      const baseDir: string = basePath.endsWith('/') ? basePath : `${basePath}/`;
      targetPath = `${baseDir}${targetPath}`;
    }
    const decodedTarget: string = decodeHref(targetPath);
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

function decodeHref(value: string): string {
  try {
    return decodeURIComponent(value);
  } catch (err) { // silent-ok: 非法编码时保持原值
    return value;
  }
}

/** 从文件名/MIME 推断音频扩展名，未知时回退 mp3。 */
export function guessAudioExtension(name: string, mimeType: string): string {
  const fromName: string = fileExtension(name);
  if (fromName.length > 0) {
    return fromName;
  }
  const mime: string = mimeType.toLowerCase();
  if (mime.indexOf('flac') >= 0) {
    return 'flac';
  }
  if (mime.indexOf('wav') >= 0) {
    return 'wav';
  }
  if (mime.indexOf('m4a') >= 0 || mime.indexOf('mp4') >= 0) {
    return 'm4a';
  }
  if (mime.indexOf('aac') >= 0) {
    return 'aac';
  }
  if (mime.indexOf('opus') >= 0) {
    return 'opus';
  }
  if (mime.indexOf('ogg') >= 0) {
    return 'ogg';
  }
  return 'mp3';
}

/** 连接列表副标题：host[:port]/basePath（默认端口省略）。 */
export function webDavConnectionSubtitle(connection: WebDavConnection): string {
  const resolvedPort: number =
    connection.port > 0 ? connection.port : defaultWebDavPort(connection.useTls);
  const portPart: string = resolvedPort === defaultWebDavPort(connection.useTls) ? '' : `:${resolvedPort}`;
  return `${connection.host}${portPart}${normalizeRemotePath(connection.basePath)}`;
}
