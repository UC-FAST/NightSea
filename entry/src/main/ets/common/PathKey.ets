import { fileUri } from '@kit.CoreFileKit';

/**
 * 文件身份键工具。
 *
 * 抽成独立模块的原因：导入去重、文件夹同步、歌词来源比较都依赖「同一文件的不同写法要得到同一个键」，
 * 这属于纯字符串规则，放在 MusicFolderService 里既不好复用，也无法在单测里直接验证。
 */

/** file:// URI 转本地路径；非 URI 或解析失败时返回空串。 */
export function localPathOrEmpty(uri: string): string {
  if (!uri.startsWith('file://')) {
    return '';
  }
  try {
    const parsed: fileUri.FileUri = new fileUri.FileUri(uri);
    return parsed.path.length > 0 ? parsed.path : '';
  } catch (err) {
    return '';
  }
}

/** file:// URI 转本地路径；非 URI 或解析失败时返回原串。 */
export function localPathOf(uri: string): string {
  const path: string = localPathOrEmpty(uri);
  return path.length > 0 ? path : uri;
}

/** 去掉 query/fragment、折叠重复斜杠、去掉末尾斜杠；纯字符串处理，可直接单测。 */
export function normalizePathKey(path: string): string {
  let key: string = path;
  const query: number = key.indexOf('?');
  if (query >= 0) {
    key = key.substring(0, query);
  }
  const fragment: number = key.indexOf('#');
  if (fragment >= 0) {
    key = key.substring(0, fragment);
  }
  while (key.indexOf('//') >= 0) {
    key = key.split('//').join('/');
  }
  if (key.length > 1 && key.endsWith('/')) {
    key = key.substring(0, key.length - 1);
  }
  return key;
}

/** 生成跨 Picker 会话稳定的文件身份键，用于导入去重与同步匹配。 */
export function pathKeyOf(uri: string): string {
  if (uri.length === 0) {
    return '';
  }
  const path: string = localPathOf(uri);
  if (path.startsWith('file://')) {
    return path;
  }
  return normalizePathKey(path);
}
