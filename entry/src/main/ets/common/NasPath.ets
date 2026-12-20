import { ROOT_FOLDER_NAME } from './Constants';
import { normalizeRemotePath as normalizeRemotePathCore } from './RemotePath';
import { guessAudioExtension as inferAudioExtension } from './AudioFormats';
import {
  DEFAULT_SMB_PORT,
  defaultRemotePort,
  PROTOCOL_DLNA,
  PROTOCOL_SMB,
  NasConnection
} from '../model/NasConnection';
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

/** 远端逻辑来源键：只用于去重与展示，不是可访问 URL（兼容持久化前缀 webdav://）。 */
export function remoteKey(connectionId: string, remotePath: string): string {
  return `webdav://${connectionId}${normalizeRemotePath(remotePath)}`;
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

/** 从文件名/MIME 推断音频扩展名，未知时回退 mp3。 */
export function guessAudioExtension(name: string, mimeType: string): string {
  return inferAudioExtension(name, mimeType);
}

/** 连接列表与 NAS 根连接卡片副标题：WebDAV / SMB / DLNA 均以协议名开头。 */
export function nasConnectionSubtitle(connection: NasConnection): string {
  if (connection.protocol === PROTOCOL_DLNA) {
    return dlnaConnectionSubtitle(connection);
  }
  if (connection.protocol === PROTOCOL_SMB) {
    const portPart: string =
      connection.port === DEFAULT_SMB_PORT ? '' : `:${connection.port}`;
    return `SMB · smb://${hostWithBrackets(connection.host)}${portPart}` +
      `${normalizeRemotePath(connection.rootPath)}`;
  }
  const scheme: string = connection.useTls ? 'https' : 'http';
  const portPart: string =
    connection.port === defaultRemotePort(connection.useTls) ? '' : `:${connection.port}`;
  return `WebDAV · ${scheme}://${connection.host}${portPart}${normalizeRemotePath(connection.rootPath)}`;
}
