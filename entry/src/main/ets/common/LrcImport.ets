/** 应用自定义的 LRC 统一数据类型；与 module.json5 / utd.json5 保持一致。 */
export const LRC_UTD_TYPE: string = 'com.mkdir800.nightsea.lrc';
export const LRC_MIME_TYPE: string = 'application/lrc';
export const LRC_FILE_SUFFIX: string = '.lrc';

/** 取 URI 最后一段的文件名；去掉 query/fragment 并解码百分号转义。 */
export function lrcFileName(uri: string): string {
  const clean: string = uri.split('?')[0].split('#')[0];
  const name: string = clean.substring(clean.lastIndexOf('/') + 1);
  try {
    return decodeURIComponent(name);
  } catch (err) {
    return name;
  }
}

/** 判断外部 Want 的 URI 是否应进入歌词应用流程。 */
export function isLrcOpenUri(uri: string, wantType: string): boolean {
  const type: string = wantType.trim().toLowerCase();
  if (type === LRC_UTD_TYPE || type === LRC_MIME_TYPE) {
    return true;
  }
  return lrcFileName(uri).toLowerCase().endsWith(LRC_FILE_SUFFIX);
}
