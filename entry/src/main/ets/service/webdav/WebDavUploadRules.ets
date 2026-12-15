import { fileExtension } from '../../common/FolderPath';
import { normalizeRemotePath } from '../../common/WebDavPath';
import { Song } from '../../model/Song';

const INVALID_NAME_CHARS: string = '\\/:*?"<>|';
const MAX_UPLOAD_NAME_LENGTH: number = 120;
const MAX_FOLDER_NAME_LENGTH: number = 100;
const MAX_NAME_SUFFIX: number = 10000;

/** 本地可上传歌曲：排除 NAS 在线条目、仅云端歌曲与无本地文件路径的条目。 */
export function isNasUploadableSong(song: Song): boolean {
  return !song.onlineOnly && !song.cloudOnly && song.filePath.length > 0;
}

export function filterNasUploadableSongs(songs: Song[]): Song[] {
  const result: Song[] = [];
  for (let i = 0; i < songs.length; i++) {
    if (isNasUploadableSong(songs[i])) {
      result.push(songs[i]);
    }
  }
  return result;
}

export function filterNasUploadableIds(songs: Song[], ids: string[]): string[] {
  const selected: Set<string> = new Set<string>();
  for (let i = 0; i < ids.length; i++) {
    selected.add(ids[i]);
  }
  const result: string[] = [];
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < songs.length; i++) {
    const song: Song = songs[i];
    if (!selected.has(song.id) || seen.has(song.id) || !isNasUploadableSong(song)) {
      continue;
    }
    seen.add(song.id);
    result.push(song.id);
  }
  return result;
}

function sanitizeNamePart(raw: string): string {
  let result: string = '';
  for (let i = 0; i < raw.length; i++) {
    const ch: string = raw.charAt(i);
    const code: number = ch.charCodeAt(0);
    const invalid: boolean = INVALID_NAME_CHARS.indexOf(ch) >= 0 || code < 32 || code === 127;
    result += invalid ? '_' : ch;
  }
  return result.trim();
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
  let name: string = slash >= 0 ? normalized.substring(slash + 1) : normalized;
  try {
    name = decodeURIComponent(name);
  } catch (err) { // silent-ok: 文件名编码异常时保留原值
  }
  return name;
}

/** 远端上传文件名清洗：取最后一段文件名，替换非法字符，保留扩展名，空值回退。 */
export function webDavSafeUploadName(fileName: string, fallbackBase: string): string {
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
export function webDavUploadSourceName(song: Song): string {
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
  return webDavSafeUploadName(source, `nightsea_${song.id}`);
}

/** 重名自动重命名：在扩展名前追加 (1)、(2)…；比较交给调用方的小写集合。 */
export function uniqueWebDavUploadName(fileName: string, takenLowerNames: Set<string>): string {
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

/** 按扩展名给出上传 Content-Type；未知类型回退二进制流。 */
export function webDavUploadContentType(fileName: string): string {
  switch (fileExtension(fileName)) {
    case 'mp3':
      return 'audio/mpeg';
    case 'flac':
      return 'audio/flac';
    case 'wav':
      return 'audio/wav';
    case 'm4a':
    case 'mp4':
      return 'audio/mp4';
    case 'aac':
      return 'audio/aac';
    case 'ogg':
    case 'oga':
      return 'audio/ogg';
    case 'opus':
      return 'audio/opus';
    default:
      return 'application/octet-stream';
  }
}

/** 拼接远端目录与文件名；目录返回规范化的绝对远端路径。 */
export function joinWebDavRemotePath(dirPath: string, fileName: string): string {
  const dir: string = normalizeRemotePath(dirPath);
  const name: string = fileName.trim();
  return dir === '/' ? normalizeRemotePath(`/${name}`) : normalizeRemotePath(`${dir}/${name}`);
}

/** 新建远端文件夹名称校验：非空、非 . / ..、不含路径分隔符/非法字符/控制字符。 */
export function isValidWebDavFolderName(name: string): boolean {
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
