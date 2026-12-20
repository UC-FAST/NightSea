const FNV_OFFSET_BASIS: number = 0x811c9dc5;
const FNV_PRIME: number = 0x01000193;

/** FNV-1a 32 位字符串哈希；输出 `<hex>_<lengthHex>`，用于封面/云音频缓存文件名。 */
export function fnv1aString(text: string): string {
  let value: number = FNV_OFFSET_BASIS;
  for (let i = 0; i < text.length; i++) {
    value = value ^ text.charCodeAt(i);
    value = Math.imul(value, FNV_PRIME) >>> 0;
  }
  return `${value.toString(16)}_${text.length.toString(16)}`;
}

/** FNV-1a 32 位字节哈希；输出格式与 fnv1aString 一致。 */
export function fnv1aBytes(bytes: Uint8Array): string {
  let value: number = FNV_OFFSET_BASIS;
  for (let i = 0; i < bytes.length; i++) {
    value = value ^ bytes[i];
    value = Math.imul(value, FNV_PRIME) >>> 0;
  }
  return `${value.toString(16)}_${bytes.length.toString(16)}`;
}
