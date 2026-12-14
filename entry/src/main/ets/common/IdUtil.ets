import { util } from '@kit.ArkTS';

/** 生成新的 UUID 主键（歌曲、歌单、设备标识等）。 */
export function generateUuid(): string {
  return util.generateRandomUUID();
}

/** 判断 ID 是否为 UUID 格式；旧版歌曲 ID 为路径哈希，不含连字符。 */
export function isUuidFormat(id: string): boolean {
  return id.length === 36 && id.charAt(8) === '-' && id.charAt(13) === '-' &&
    id.charAt(18) === '-' && id.charAt(23) === '-';
}

/** 生成新的歌曲主键：仅本机使用；跨设备匹配请使用 contentHash。 */
export function generateSongId(): string {
  return generateUuid();
}
