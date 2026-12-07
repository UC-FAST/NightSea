import { ROOT_FOLDER_NAME } from './Constants';

/** 用户目录前缀（小写用于匹配）：展示为 ~/ 相对路径。 */
const USER_STORAGE_FILE_PREFIX: string = 'file://docs/storage/users/currentuser';
const USER_STORAGE_PATH_PREFIX: string = '/storage/users/currentuser';
const AUDIO_SUFFIX: string[] = ['.mp3', '.flac', '.wav', '.m4a', '.aac', '.ogg', '.opus'];

/** 将用户目录文件 URI/路径转为 ~/ 相对路径；非用户路径原样返回。 */
export function displayUserPath(path: string): string {
  if (path.length === 0) {
    return path;
  }
  const lower: string = path.toLowerCase();
  let prefixLength: number = -1;
  if (lower === USER_STORAGE_FILE_PREFIX || lower.startsWith(`${USER_STORAGE_FILE_PREFIX}/`)) {
    prefixLength = USER_STORAGE_FILE_PREFIX.length;
  } else if (lower === USER_STORAGE_PATH_PREFIX || lower.startsWith(`${USER_STORAGE_PATH_PREFIX}/`)) {
    prefixLength = USER_STORAGE_PATH_PREFIX.length;
  }
  if (prefixLength < 0) {
    return path;
  }
  let relative: string = path.substring(prefixLength);
  while (relative.startsWith('/')) {
    relative = relative.substring(1);
  }
  return relative.length > 0 ? `~/${relative}` : '~/';
}

/** 目录展示路径补结尾 /；空路径和已有结尾斜杠保持不变。 */
export function ensureTrailingSlash(path: string): string {
  return path.length === 0 || path.endsWith('/') ? path : `${path}/`;
}

/** 取 URI 最后一段作为文件夹显示名。 */
export function folderName(uri: string): string {
  let clean: string = uri;
  const query: number = clean.indexOf('?');
  if (query >= 0) {
    clean = clean.substring(0, query);
  }
  if (clean.endsWith('/')) {
    clean = clean.substring(0, clean.length - 1);
  }
  const slash: number = clean.lastIndexOf('/');
  let name: string = slash >= 0 ? clean.substring(slash + 1) : clean;
  try {
    name = decodeURIComponent(name);
  } catch (err) { // silent-ok: URI 编码异常时保留原值
  }
  return name.length > 0 ? name : ROOT_FOLDER_NAME;
}

export function isAudioPath(lowerPath: string): boolean {
  for (let i = 0; i < AUDIO_SUFFIX.length; i++) {
    if (lowerPath.endsWith(AUDIO_SUFFIX[i])) {
      return true;
    }
  }
  return false;
}

export function normalizeRelative(path: string): string {
  let result: string = path;
  while (result.startsWith('/')) {
    result = result.substring(1);
  }
  return result;
}

export function joinUri(base: string, relative: string): string {
  const rel: string = normalizeRelative(relative);
  if (base.endsWith('/')) {
    return `${base}${rel}`;
  }
  return `${base}/${rel}`;
}

export function stripExtension(path: string): string {
  const dot: number = path.lastIndexOf('.');
  if (dot <= 0) {
    return path;
  }
  return path.substring(0, dot);
}

/** 取 URI/路径最后一段文件名；去掉 query/fragment 并解码。 */
export function fileNameOf(path: string): string {
  if (path.length === 0) {
    return '';
  }
  let clean: string = path;
  const query: number = clean.indexOf('?');
  if (query >= 0) {
    clean = clean.substring(0, query);
  }
  const fragment: number = clean.indexOf('#');
  if (fragment >= 0) {
    clean = clean.substring(0, fragment);
  }
  const slash: number = clean.lastIndexOf('/');
  let name: string = slash >= 0 ? clean.substring(slash + 1) : clean;
  try {
    name = decodeURIComponent(name);
  } catch (err) { // silent-ok: 解码失败时保留原文件名
  }
  return name;
}

/** 取文件扩展名原文（保留大小写）；无扩展名或隐藏文件返回空串。 */
export function fileExtensionRaw(path: string): string {
  const name: string = fileNameOf(path);
  const dot: number = name.lastIndexOf('.');
  if (dot <= 0 || dot === name.length - 1) {
    return '';
  }
  return name.substring(dot + 1);
}

/** 规范化扩展名：小写、仅字母数字、长度 1..5；否则返回空串。 */
export function fileExtension(path: string): string {
  const ext: string = fileExtensionRaw(path).toLowerCase();
  if (ext.length === 0 || ext.length > 5) {
    return '';
  }
  for (let i = 0; i < ext.length; i++) {
    const code: number = ext.charCodeAt(i);
    const isDigit: boolean = code >= 48 && code <= 57;
    const isLower: boolean = code >= 97 && code <= 122;
    if (!isDigit && !isLower) {
      return '';
    }
  }
  return ext;
}

/** 规范化扩展名；没有有效扩展名时返回 fallback。 */
export function fileExtensionOr(path: string, fallback: string): string {
  const ext: string = fileExtension(path);
  return ext.length > 0 ? ext : fallback;
}

/** 原始大小写扩展名带点；无扩展名返回空串。 */
export function extensionWithDot(path: string): string {
  const ext: string = fileExtensionRaw(path);
  return ext.length > 0 ? `.${ext}` : '';
}

/** 文件名去扩展名，用于无内嵌标题时的歌曲标题。 */
export function fileStem(path: string): string {
  return stripExtension(fileNameOf(path));
}
