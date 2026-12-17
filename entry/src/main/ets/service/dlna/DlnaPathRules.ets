import { decodeUriComponentSafe } from '../../common/FolderPath';
import { normalizeRemotePath } from '../../common/WebDavPath';

export const DLNA_ROOT_OBJECT_ID: string = '0';
const OID_SEGMENT: string = 'oid';

/** DLNA ObjectID → 应用内虚拟远端路径（根对象 0 映射为 /）。 */
export function pathForObjectId(objectId: string): string {
  const trimmed: string = objectId.trim();
  if (trimmed.length === 0 || trimmed === DLNA_ROOT_OBJECT_ID) {
    return '/';
  }
  return `/${OID_SEGMENT}/${encodeURIComponent(trimmed)}`;
}

/** 虚拟远端路径 → DLNA ObjectID；非 DLNA 路径返回空串。 */
export function objectIdForPath(path: string): string {
  const normalized: string = normalizeRemotePath(path);
  if (normalized === '/') {
    return DLNA_ROOT_OBJECT_ID;
  }
  const prefix: string = `/${OID_SEGMENT}/`;
  if (!normalized.startsWith(prefix)) {
    return '';
  }
  const encoded: string = normalized.substring(prefix.length);
  if (encoded.length === 0 || encoded.indexOf('/') >= 0) {
    return '';
  }
  return decodeUriComponentSafe(encoded).trim();
}

export function isDlnaVirtualPath(path: string): boolean {
  return normalizeRemotePath(path).startsWith(`/${OID_SEGMENT}/`);
}

const DLNA_DECODE_PASSES: number = 5;

/** 虚拟路径中的 objectId 完全解码为可读文本（处理多层 URL 编码，最多 5 轮）。 */
export function dlnaDecodedObjectPath(path: string): string {
  const normalized: string = normalizeRemotePath(path);
  const prefix: string = `/${OID_SEGMENT}/`;
  if (!normalized.startsWith(prefix)) {
    return '';
  }
  const encoded: string = normalized.substring(prefix.length);
  if (encoded.length === 0 || encoded.indexOf('/') >= 0) {
    return '';
  }
  // 1) 撤销虚拟路径的 encodeURIComponent，恢复 DLNA 服务器原始 objectId。
  let decoded: string = decodeUriComponentSafe(encoded);
  // 2) objectId 本身是 URL/query 编码时，首次按 query 规则把 + 视为空格。
  if (decoded.indexOf('%') >= 0) {
    const prepared: string = decoded.split('+').join('%20');
    const queryDecoded: string = decodeUriComponentSafe(prepared);
    if (queryDecoded !== decoded) {
      decoded = queryDecoded;
      // 3) 兼容多层编码：仅普通解码，避免误伤 %2B 解出的字面 +。
      for (let i = 1; i < DLNA_DECODE_PASSES; i++) {
        const next: string = decodeUriComponentSafe(decoded);
        if (next === decoded) {
          break;
        }
        decoded = next;
      }
    }
  }
  return decoded.trim();
}

/** DLNA 歌曲信息文件名：完全解码后的最后一段（去尾部斜杠）；无法解析返回空串。 */
export function dlnaDisplayFileName(path: string): string {
  const decoded: string = dlnaDecodedObjectPath(path);
  if (decoded.length === 0) {
    return '';
  }
  let trimmed: string = decoded;
  while (trimmed.length > 0 && trimmed.endsWith('/')) {
    trimmed = trimmed.substring(0, trimmed.length - 1);
  }
  const slash: number = Math.max(trimmed.lastIndexOf('/'), trimmed.lastIndexOf('\\'));
  return slash >= 0 ? trimmed.substring(slash + 1) : trimmed;
}

/** DLNA 歌曲信息远端路径：完全解码去前导斜杠后放在 /oid/ 之后；无法解析回退规范化原路径。 */
export function dlnaDisplayRemotePath(path: string): string {
  let decoded: string = dlnaDecodedObjectPath(path);
  if (decoded.length === 0) {
    return normalizeRemotePath(path);
  }
  while (decoded.startsWith('/') || decoded.startsWith('\\')) {
    decoded = decoded.substring(1);
  }
  return decoded.length > 0 ? `/${OID_SEGMENT}/${decoded}` : normalizeRemotePath(path);
}

/** 解析 UPnP res@duration（H:MM:SS[.mmm] 或纯秒）为毫秒；非法返回 0。 */
export function parseDlnaDurationMs(raw: string): number {
  const text: string = raw.trim();
  if (text.length === 0) {
    return 0;
  }
  const parts: string[] = text.split(':');
  if (parts.length > 3) {
    return 0;
  }
  let seconds: number = 0;
  for (let i = 0; i < parts.length; i++) {
    const value: number = Number(parts[i]);
    if (!Number.isFinite(value) || value < 0) {
      return 0;
    }
    seconds = seconds * 60 + value;
  }
  return Math.round(seconds * 1000);
}

export function parseDlnaPositiveInt(raw: string): number {
  const value: number = Number(raw.trim());
  if (!Number.isFinite(value) || value <= 0) {
    return 0;
  }
  return Math.floor(value);
}

/** 从 URL 末尾取显示用文件名（URL 解码）；失败返回空串。 */
export function dlnaFileNameFromUrl(url: string): string {
  let text: string = url.trim();
  const query: number = text.indexOf('?');
  if (query >= 0) {
    text = text.substring(0, query);
  }
  const hash: number = text.indexOf('#');
  if (hash >= 0) {
    text = text.substring(0, hash);
  }
  const slash: number = text.lastIndexOf('/');
  const name: string = slash >= 0 ? text.substring(slash + 1) : text;
  return decodeUriComponentSafe(name).trim();
}
