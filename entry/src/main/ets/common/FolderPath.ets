import { ROOT_FOLDER_NAME } from './Constants';

/** 用户目录前缀（小写用于匹配）：展示为 ~/ 相对路径。 */
const USER_STORAGE_FILE_PREFIX: string = 'file://docs/storage/users/currentuser';
const USER_STORAGE_PATH_PREFIX: string = '/storage/users/currentuser';
const AUDIO_SUFFIX: string[] = ['.mp3', '.flac', '.wav', '.m4a', '.aac', '.ogg', '.opus'];
const INVALID_NAME_CHARS: string = '\\/:*?"<>|';

/** 百分号解码；非法编码时保留原值。 */
export function decodeUriComponentSafe(value: string): string {
  try {
    return decodeURIComponent(value);
  } catch (err) { // silent-ok: URI 编码异常时保留原值
    return value;
  }
}

/** 将文件名非法字符/控制字符替换为 _；不改变长度。 */
export function replaceInvalidFileNameChars(raw: string): string {
  let result: string = '';
  for (let i = 0; i < raw.length; i++) {
    const ch: string = raw.charAt(i);
    const code: number = ch.charCodeAt(0);
    const invalid: boolean = INVALID_NAME_CHARS.indexOf(ch) >= 0 || code < 32 || code === 127;
    result += invalid ? '_' : ch;
  }
  return result;
}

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
  const name: string = decodeUriComponentSafe(slash >= 0 ? clean.substring(slash + 1) : clean);
  return name.length > 0 ? name : ROOT_FOLDER_NAME;
}

/** 存储根路径段（小写）：落在这些段上说明没有真实目录名。 */
const NON_FOLDER_PARENT_SEGMENTS: string[] = ['currentuser', 'users', 'user', 'storage', 'docs'];

function isNumericSegment(value: string): boolean {
  if (value.length === 0) {
    return false;
  }
  for (let i = 0; i < value.length; i++) {
    const code: number = value.charCodeAt(i);
    if (code < 48 || code > 57) {
      return false;
    }
  }
  return true;
}

/** 取文件 URI/路径直接父目录的显示名；无法判定或落在系统路径段时返回 ROOT_FOLDER_NAME。 */
export function parentFolderName(uri: string): string {
  if (uri.length === 0) {
    return ROOT_FOLDER_NAME;
  }
  let clean: string = uri;
  const query: number = clean.indexOf('?');
  if (query >= 0) {
    clean = clean.substring(0, query);
  }
  const fragment: number = clean.indexOf('#');
  if (fragment >= 0) {
    clean = clean.substring(0, fragment);
  }
  while (clean.endsWith('/')) {
    clean = clean.substring(0, clean.length - 1);
  }
  const slash: number = clean.lastIndexOf('/');
  if (slash <= 0) {
    return ROOT_FOLDER_NAME;
  }
  const parent: string = clean.substring(0, slash);
  const parentSlash: number = parent.lastIndexOf('/');
  const name: string = decodeUriComponentSafe(parentSlash >= 0 ? parent.substring(parentSlash + 1) : parent);
  if (name.length === 0 || NON_FOLDER_PARENT_SEGMENTS.indexOf(name.toLowerCase()) >= 0 ||
    isNumericSegment(name)) {
    return ROOT_FOLDER_NAME;
  }
  return name;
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
  return decodeUriComponentSafe(slash >= 0 ? clean.substring(slash + 1) : clean);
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
