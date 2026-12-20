/** 远端来源逻辑前缀：新数据写 remote://。 */
export const REMOTE_SOURCE_SCHEME: string = 'remote://';
/** 版本兼容保留（后续删除）：旧持久化前缀 webdav://，旧数据与旧快照仍可能携带。 */
export const LEGACY_REMOTE_SOURCE_SCHEME: string = 'webdav://';

/** 版本兼容保留（后续删除）：判断是否为待迁移/待兼容的旧 webdav:// 前缀。 */
export function hasLegacyRemoteSourceScheme(value: string): boolean {
  return value.startsWith(LEGACY_REMOTE_SOURCE_SCHEME);
}

/** 把旧 webdav:// 前缀规范化为 remote://，其余值原样返回；幂等（版本兼容保留，后续删除旧前缀分支）。 */
export function canonicalRemoteSourceValue(value: string): string {
  return hasLegacyRemoteSourceScheme(value)
    ? `${REMOTE_SOURCE_SCHEME}${value.substring(LEGACY_REMOTE_SOURCE_SCHEME.length)}`
    : value;
}
