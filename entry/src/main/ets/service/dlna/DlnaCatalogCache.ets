import { normalizeRemotePath } from '../../common/RemotePath';
import { NasEntry } from '../../model/NasConnection';

const MAX_CACHED_ENTRIES: number = 2000;
const KEY_SEPARATOR: string = '\u0000';

const entryCache: Map<string, NasEntry> = new Map<string, NasEntry>();

function cacheKey(connectionId: string, path: string): string {
  return `${connectionId}${KEY_SEPARATOR}${normalizeRemotePath(path)}`;
}

function trimCache(): void {
  while (entryCache.size > MAX_CACHED_ENTRIES) {
    const first: IteratorResult<string> = entryCache.keys().next();
    if (first.done === true) {
      break;
    }
    entryCache.delete(first.value);
  }
}

/** 列目录后缓存条目，供在线播放解析资源地址与目录标题回显。 */
export function cacheDlnaEntries(connectionId: string, entries: NasEntry[]): void {
  if (connectionId.length === 0) {
    return;
  }
  for (let i = 0; i < entries.length; i++) {
    const entry: NasEntry = entries[i];
    entryCache.delete(cacheKey(connectionId, entry.path));
    entryCache.set(cacheKey(connectionId, entry.path), entry);
  }
  trimCache();
}

export function cacheDlnaEntry(connectionId: string, entry: NasEntry): void {
  if (connectionId.length === 0) {
    return;
  }
  entryCache.delete(cacheKey(connectionId, entry.path));
  entryCache.set(cacheKey(connectionId, entry.path), entry);
  trimCache();
}

export function lookupDlnaEntry(connectionId: string, path: string): NasEntry | undefined {
  return entryCache.get(cacheKey(connectionId, path));
}

/** DLNA 虚拟路径对应的目录显示名；未知（如重启后直接刷新）返回空串由调用方回退。 */
export function dlnaFolderDisplayName(connectionId: string, path: string): string {
  const normalized: string = normalizeRemotePath(path);
  if (normalized === '/') {
    return '';
  }
  const entry: NasEntry | undefined = entryCache.get(cacheKey(connectionId, normalized));
  if (entry === undefined || !entry.isDirectory) {
    return '';
  }
  return entry.name;
}

export function clearDlnaCacheForConnection(connectionId: string): void {
  const prefix: string = `${connectionId}${KEY_SEPARATOR}`;
  const keys: string[] = [];
  entryCache.forEach((_value: NasEntry, key: string): void => {
    if (key.startsWith(prefix)) {
      keys.push(key);
    }
  });
  for (let i = 0; i < keys.length; i++) {
    entryCache.delete(keys[i]);
  }
}
