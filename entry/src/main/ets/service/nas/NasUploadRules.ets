import { decodeUriComponentSafe, replaceInvalidFileNameChars } from '../../common/FolderPath';
import { mimeFromAudioExtension } from '../../common/AudioFormats';
import { normalizeRemotePath } from '../../common/RemotePath';
import { PROTOCOL_SMB, PROTOCOL_WEBDAV, NasConnection } from '../../model/NasConnection';
import { Song } from '../../model/Song';

const INVALID_NAME_CHARS: string = '\\/:*?"<>|';
const MAX_UPLOAD_NAME_LENGTH: number = 120;
const MAX_FOLDER_NAME_LENGTH: number = 100;
const MAX_NAME_SUFFIX: number = 10000;
const TEMP_UPLOAD_NAME_PREFIX: string = '.nightsea-upload-';
const TEMP_UPLOAD_NAME_SUFFIX: string = '.part';
const MAX_TEMP_SEED_LENGTH: number = 40;

/** 本地可上传歌曲：排除 NAS 在线条目、仅云端歌曲与无本地文件路径的条目。 */
export function isNasUploadableSong(song: Song): boolean {
  return !song.remoteOnly && !song.cloudOnly && song.filePath.length > 0;
}

/** DLNA 媒体服务器只读，不可作为上传目标；WebDAV 与 SMB 可上传。 */
export function isNasUploadConnection(connection: NasConnection): boolean {
  return connection.protocol === PROTOCOL_WEBDAV || connection.protocol === PROTOCOL_SMB;
}

export function filterNasUploadConnections(connections: NasConnection[]): NasConnection[] {
  const result: NasConnection[] = [];
  for (let i = 0; i < connections.length; i++) {
    if (isNasUploadConnection(connections[i])) {
      result.push(connections[i]);
    }
  }
  return result;
}

/** 解析上传面板默认连接：显式指定优先；未指定且恰好一个连接时自动选中；否则保持空。 */
export function resolveNasUploadConnectionId(requestedConnectionId: string,
  connectionIds: string[]): string {
  if (requestedConnectionId.length > 0) {
    return requestedConnectionId;
  }
  if (connectionIds.length === 1) {
    return connectionIds[0];
  }
  return '';
}

/** 上传到 NAS 根目录返回：仅当从上传目标页进入、未上传且处于根目录浏览态时回“上传”目标页。 */
export function canNasUploadBackToTargets(returnToTargets: boolean, uploading: boolean,
  browsing: boolean, currentPath: string): boolean {
  return returnToTargets && !uploading && browsing && currentPath === '/';
}

/** 按传入 id 顺序去重过滤 NAS 可上传本地歌曲（保持调用方顺序）。 */
export function filterNasUploadableIdsByLookup(ids: string[],
  songById: (id: string) => Song | undefined): string[] {
  const result: string[] = [];
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < ids.length; i++) {
    const id: string = ids[i];
    if (seen.has(id)) {
      continue;
    }
    const song: Song | undefined = songById(id);
    if (song !== undefined && isNasUploadableSong(song)) {
      seen.add(id);
      result.push(id);
    }
  }
  return result;
}

function sanitizeNamePart(raw: string): string {
  return replaceInvalidFileNameChars(raw).trim();
}

function trimUploadNameToLength(name: string, maxLength: number): string {
  if (name.length <= maxLength) {
    return name;
  }
  const dot: number = name.lastIndexOf('.');
  const hasExtension: boolean = dot > 0 && dot < name.length - 1 && name.length - dot <= 12;
  const extension: string = hasExtension ? name.substring(dot) : '';
  const stemLimit: number = Math.max(1, maxLength - extension.length);
  const stem: string = name.substring(0, hasExtension ? dot : name.length).substring(0, stemLimit).trim();
  const fallbackStem: string = stem.length > 0 ? stem : 'nightsea_upload';
  return `${fallbackStem}${extension}`;
}

function uploadBaseName(path: string): string {
  const normalized: string = path.split('\\').join('/');
  const slash: number = normalized.lastIndexOf('/');
  const name: string = slash >= 0 ? normalized.substring(slash + 1) : normalized;
  return decodeUriComponentSafe(name);
}

/** 远端上传文件名清洗：取最后一段文件名，替换非法字符，保留扩展名，空值回退。 */
export function nasUploadSafeName(fileName: string, fallbackBase: string): string {
  const raw: string = uploadBaseName(fileName);
  const fallback: string = trimUploadNameToLength(
    sanitizeNamePart(fallbackBase.length > 0 ? fallbackBase : 'nightsea_upload'),
    MAX_UPLOAD_NAME_LENGTH);
  let candidate: string = trimUploadNameToLength(sanitizeNamePart(raw), MAX_UPLOAD_NAME_LENGTH);
  if (candidate.length === 0 || candidate === '.' || candidate === '..' || candidate.startsWith('.')) {
    candidate = fallback.length > 0 ? fallback : 'nightsea_upload';
  }
  return candidate;
}

/**
 * 由歌曲来源文件名生成远端文件名：
 * 沙箱副本名为 `<songId>.<ext>` 时优先用原始 sourcePath 的文件名，否则用 filePath；
 * 无有效来源名时回退为 nightsea_<songId>。
 */
export function nasUploadSourceName(song: Song): string {
  const normalizedPath: string = song.filePath.split('\\').join('/');
  const idMarker: string = `/${song.id}.`;
  const looksGenerated: boolean = song.id.length > 0 &&
    (normalizedPath.endsWith(`/${song.id}`) || normalizedPath.indexOf(idMarker) >= 0);
  let source: string = song.filePath;
  if (looksGenerated && song.sourcePath.length > 0) {
    source = song.sourcePath;
  } else if (source.length === 0) {
    source = song.sourcePath;
  }
  return nasUploadSafeName(source, `nightsea_${song.id}`);
}

/** 重名自动重命名：在扩展名前追加 (1)、(2)…；比较交给调用方的小写集合。 */
export function uniqueNasUploadName(fileName: string, takenLowerNames: Set<string>): string {
  if (!takenLowerNames.has(fileName.toLowerCase())) {
    return fileName;
  }
  const dot: number = fileName.lastIndexOf('.');
  const hasExtension: boolean = dot > 0 && dot < fileName.length - 1;
  const stem: string = hasExtension ? fileName.substring(0, dot) : fileName;
  const extension: string = hasExtension ? fileName.substring(dot) : '';
  for (let i = 1; i < MAX_NAME_SUFFIX; i++) {
    const candidate: string = `${stem} (${i})${extension}`;
    if (!takenLowerNames.has(candidate.toLowerCase())) {
      return candidate;
    }
  }
  return `${stem} (${takenLowerNames.size + 1})${extension}`;
}

function sanitizeTempSeed(seed: string): string {
  const lower: string = seed.toLowerCase();
  let clean: string = '';
  for (let i = 0; i < lower.length && clean.length < MAX_TEMP_SEED_LENGTH; i++) {
    const ch: string = lower.charAt(i);
    const code: number = ch.charCodeAt(0);
    const isDigit: boolean = code >= 48 && code <= 57;
    const isLetter: boolean = code >= 97 && code <= 122;
    if (isDigit || isLetter || ch === '-') {
      clean += ch;
    }
  }
  return clean.length > 0 ? clean : 'x';
}

/** 上传中临时文件名：同目录隐藏 .part 文件；PUT 完整成功后再 MOVE 到最终文件名。 */
export function nasUploadTempName(seed: string): string {
  return `${TEMP_UPLOAD_NAME_PREFIX}${sanitizeTempSeed(seed)}${TEMP_UPLOAD_NAME_SUFFIX}`;
}

/** 按扩展名给出上传 Content-Type；未知类型回退二进制流。 */
export function nasUploadContentType(fileName: string): string {
  return mimeFromAudioExtension(fileName);
}

/** 认证中止后剩余待上传歌曲：从失败歌曲开始；索引非法返回空。 */
export function remainingUploadSongs(songs: Song[], authFailedIndex: number): Song[] {
  if (authFailedIndex < 0 || authFailedIndex >= songs.length) {
    return [];
  }
  return songs.slice(authFailedIndex);
}

/** 恢复上传时的已占用文件名集合：原目录条目 + 已成功上传的远端文件名（统一小写）。 */
export function uploadExistingNames(entryNames: string[], uploadedPaths: string[]): Set<string> {
  const taken: Set<string> = new Set<string>();
  for (let i = 0; i < entryNames.length; i++) {
    const name: string = entryNames[i].trim().toLowerCase();
    if (name.length > 0) {
      taken.add(name);
    }
  }
  for (let i = 0; i < uploadedPaths.length; i++) {
    const path: string = uploadedPaths[i];
    const slash: number = path.lastIndexOf('/');
    const name: string = (slash >= 0 ? path.substring(slash + 1) : path).trim().toLowerCase();
    if (name.length > 0) {
      taken.add(name);
    }
  }
  return taken;
}

/** 拼接远端目录与文件名；目录返回规范化的绝对远端路径。 */
export function joinNasRemotePath(dirPath: string, fileName: string): string {
  const dir: string = normalizeRemotePath(dirPath);
  const name: string = fileName.trim();
  return dir === '/' ? normalizeRemotePath(`/${name}`) : normalizeRemotePath(`${dir}/${name}`);
}

/** 新建远端文件夹名称校验：非空、非 . / ..、不含路径分隔符/非法字符/控制字符。 */
export function isValidNasFolderName(name: string): boolean {
  const trimmed: string = name.trim();
  if (trimmed.length === 0 || trimmed.length > MAX_FOLDER_NAME_LENGTH) {
    return false;
  }
  if (trimmed === '.' || trimmed === '..') {
    return false;
  }
  for (let i = 0; i < trimmed.length; i++) {
    const ch: string = trimmed.charAt(i);
    const code: number = ch.charCodeAt(0);
    if (INVALID_NAME_CHARS.indexOf(ch) >= 0 || code < 32 || code === 127) {
      return false;
    }
  }
  return true;
}
