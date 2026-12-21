import { isAudioPath } from './FolderPath';
import { mimeFromAudioExtension } from './AudioFormats';
import { normalizeRemotePath } from './RemotePath';
import {
  PROTOCOL_SMB,
  NasConnection,
  NasEntry,
  NasError,
  NasErrorKind
} from '../model/NasConnection';

export const SMB_SUPPORTED_ABIS: string[] = ['arm64-v8a', 'x86_64'];

/** ABI 列表包含 arm64-v8a 或 x86_64 时才允许加载 libnightsea_smb.so（arm64 真机与 x86_64 模拟器）。 */
export function isSmbAbiSupported(abiList: string): boolean {
  const normalized: string = abiList.trim().toLowerCase();
  if (normalized.length === 0) {
    return false;
  }
  const parts: string[] = normalized.replace(/,/g, ' ').split(' ');
  for (let i = 0; i < parts.length; i++) {
    const part: string = parts[i].trim();
    for (let j = 0; j < SMB_SUPPORTED_ABIS.length; j++) {
      if (part === SMB_SUPPORTED_ABIS[j]) {
        return true;
      }
    }
  }
  return false;
}

/** SMB 连接根：共享名与共享内基准目录（basePath 无前导斜杠，根为 ''）。 */
export class SmbRootTarget {
  share: string = '';
  basePath: string = '';
}

/** 原生层目录项输入（与 libnightsea_smb.so 的 SmbNativeEntry 字段一致，避免单测加载原生库）。 */
export class SmbRawEntry {
  name: string = '';
  isDirectory: boolean = false;
  size: number = 0;
  modifiedAtSec: number = 0;
}

export function isSmbConnection(connection: NasConnection): boolean {
  return connection.protocol === PROTOCOL_SMB;
}

/** 把连接 rootPath（如 /music/sub）拆为共享名 music 与共享内目录 sub。 */
export function smbRootTarget(rootPath: string): SmbRootTarget | undefined {
  const normalized: string = normalizeRemotePath(rootPath);
  if (normalized === '/') {
    return undefined;
  }
  const segments: string[] = normalized.substring(1).split('/');
  const nonEmpty: string[] = [];
  for (let i = 0; i < segments.length; i++) {
    if (segments[i].length > 0) {
      nonEmpty.push(segments[i]);
    }
  }
  if (nonEmpty.length === 0) {
    return undefined;
  }
  const target: SmbRootTarget = new SmbRootTarget();
  target.share = nonEmpty[0];
  const baseSegments: string[] = [];
  for (let i = 1; i < nonEmpty.length; i++) {
    baseSegments.push(nonEmpty[i]);
  }
  target.basePath = baseSegments.join('/');
  return target;
}

export function isValidSmbRootPath(rootPath: string): boolean {
  return smbRootTarget(rootPath) !== undefined;
}

/** 把连接内逻辑路径（/dir/file）映射为共享内绝对 SMB 路径（/base/dir/file 或 /）。 */
export function smbRemotePath(basePath: string, logicalPath: string): string {
  const logical: string = normalizeRemotePath(logicalPath);
  let base: string = basePath.trim();
  while (base.startsWith('/')) {
    base = base.substring(1);
  }
  while (base.endsWith('/')) {
    base = base.substring(0, base.length - 1);
  }
  if (base.length === 0) {
    return logical;
  }
  if (logical === '/') {
    return `/${base}`;
  }
  return normalizeRemotePath(`/${base}/${logical.substring(1)}`);
}

export function smbJoinLogicalPath(dirPath: string, name: string): string {
  const dir: string = normalizeRemotePath(dirPath);
  const trimmed: string = name.trim();
  if (trimmed.length === 0) {
    return dir;
  }
  if (dir === '/') {
    return normalizeRemotePath(`/${trimmed}`);
  }
  return normalizeRemotePath(`${dir}/${trimmed}`);
}

/**
 * 原生目录项映射为 NasEntry：只保留目录与音频文件，目录优先后按名称排序，
 * 与 WebDAV 的 parseWebDavMultiStatus 行为一致。
 */
export function smbEntriesFromNative(entries: SmbRawEntry[], dirPath: string): NasEntry[] {
  const result: NasEntry[] = [];
  const normalizedDir: string = normalizeRemotePath(dirPath);
  for (let i = 0; i < entries.length; i++) {
    const raw: SmbRawEntry = entries[i];
    const name: string = raw.name.trim();
    if (name.length === 0 || name === '.' || name === '..') {
      continue;
    }
    if (!raw.isDirectory && !isAudioPath(name.toLowerCase())) {
      continue;
    }
    const entry: NasEntry = new NasEntry();
    entry.name = name;
    entry.path = smbJoinLogicalPath(normalizedDir, name);
    entry.isDirectory = raw.isDirectory;
    const rawSize: number = Number(raw.size);
    entry.size = Number.isFinite(rawSize) && rawSize > 0 ? Math.floor(rawSize) : 0;
    const rawModified: number = Number(raw.modifiedAtSec);
    entry.modifiedAt = Number.isFinite(rawModified) && rawModified > 0 ? Math.floor(rawModified) * 1000 : 0;
    entry.mimeType = raw.isDirectory ? '' : mimeFromAudioExtension(name);
    result.push(entry);
  }
  result.sort((left: NasEntry, right: NasEntry): number => {
    if (left.isDirectory !== right.isDirectory) {
      return left.isDirectory ? -1 : 1;
    }
    return left.name.localeCompare(right.name);
  });
  return result;
}

/** 已建立会话的 SMB 操作遇到这些错误时，视为旧会话可能已因网络切换/失效：可重建会话并重试一次（仅用于幂等的读操作）。 */
export function isSmbSessionRetryableError(err: Object): boolean {
  return err instanceof NasError &&
    (err.kind === NasErrorKind.NETWORK || err.kind === NasErrorKind.TIMEOUT ||
      err.kind === NasErrorKind.PROTOCOL);
}

/** 原生 SmbErrorCode（1..10）映射为统一错误类别。 */
export function smbErrorKindForNativeCode(code: number): NasErrorKind {
  if (!Number.isFinite(code)) {
    return NasErrorKind.UNKNOWN;
  }
  switch (Math.floor(code)) {
    case 1:
      return NasErrorKind.NETWORK;
    case 2:
      return NasErrorKind.AUTH;
    case 3:
      return NasErrorKind.NOT_FOUND;
    case 4:
      return NasErrorKind.SMB_UNSUPPORTED;
    case 5:
      return NasErrorKind.TIMEOUT;
    case 6:
      return NasErrorKind.IO;
    case 7:
      return NasErrorKind.PROTOCOL;
    case 8:
      return NasErrorKind.DNS;
    case 9:
      return NasErrorKind.PROTOCOL;
    case 10:
      return NasErrorKind.CANCELLED;
    default:
      return NasErrorKind.UNKNOWN;
  }
}
