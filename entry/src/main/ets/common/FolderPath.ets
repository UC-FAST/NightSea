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
