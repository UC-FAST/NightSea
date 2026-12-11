import { normalizeRemotePath, remoteFileName, remoteKey } from '../common/WebDavPath';

/** NAS 上被镜像同步的一个远端文件夹。 */
export class WebDavSyncFolder {
  connectionId: string = '';
  /** 相对连接根路径的远端目录。 */
  remotePath: string = '/';
  /** 列表展示名；为空时由远端路径推导。 */
  displayName: string = '';
  autoSync: boolean = true;
  lastSyncAt: number = 0;
}

function rawString(value: string | undefined): string {
  return typeof value === 'string' ? value : '';
}

export function normalizeWebDavSyncFolder(input: WebDavSyncFolder): WebDavSyncFolder {
  const result: WebDavSyncFolder = new WebDavSyncFolder();
  result.connectionId = rawString(input.connectionId).trim();
  result.remotePath = normalizeRemotePath(rawString(input.remotePath));
  const rawName: string = rawString(input.displayName).trim();
  result.displayName = rawName.length > 0 ? rawName
    : (result.remotePath === '/' ? '/' : remoteFileName(result.remotePath));
  result.autoSync = input.autoSync !== false;
  result.lastSyncAt = typeof input.lastSyncAt === 'number' && Number.isFinite(input.lastSyncAt)
    ? Math.max(0, Math.floor(input.lastSyncAt)) : 0;
  return result;
}

export function syncFolderKey(connectionId: string, remotePath: string): string {
  return `${connectionId}|${normalizeRemotePath(remotePath)}`;
}

export function syncFolderRootKey(connectionId: string, remotePath: string): string {
  return remoteKey(connectionId, remotePath);
}

/** sourcePath 是否位于该同步根下。 */
export function isSourceUnderSyncRoot(sourcePath: string, rootKey: string): boolean {
  if (rootKey.length === 0 || sourcePath.length === 0) {
    return false;
  }
  if (rootKey.endsWith('/')) {
    return sourcePath.startsWith(rootKey);
  }
  return sourcePath === rootKey || sourcePath.startsWith(`${rootKey}/`);
}

/** 同一连接下相同或父子目录不允许同时作为同步源。 */
export function isSyncFolderOverlap(a: WebDavSyncFolder, b: WebDavSyncFolder): boolean {
  if (a.connectionId !== b.connectionId) {
    return false;
  }
  const left: string = normalizeRemotePath(a.remotePath);
  const right: string = normalizeRemotePath(b.remotePath);
  if (left === right) {
    return true;
  }
  if (left === '/') {
    return true;
  }
  if (right === '/') {
    return true;
  }
  return left.startsWith(`${right}/`) || right.startsWith(`${left}/`);
}
