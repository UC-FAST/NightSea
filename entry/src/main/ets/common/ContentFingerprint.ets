/** 内容采样指纹的版本号；算法或采样点调整时升级，避免与旧值混用。 */
export const FINGERPRINT_VERSION: string = 'v1';
/** 内容指纹键前缀，例如 `v1:`；云端 songKey 与本地 contentHash 共用。 */
export const CONTENT_HASH_PREFIX: string = `${FINGERPRINT_VERSION}:`;
