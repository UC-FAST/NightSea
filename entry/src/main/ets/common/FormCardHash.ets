const FORM_CARD_HASH_MULTIPLIER: number = 31;
const FORM_CARD_HASH_MODULUS: number = 1000000007;

/** 桌面卡片封面/背景 key 的简单字符串散列（保持既有 31/1000000007 输出）。 */
export function formCardHash(seed: string): number {
  let value: number = 0;
  for (let i = 0; i < seed.length; i++) {
    value = (value * FORM_CARD_HASH_MULTIPLIER + seed.charCodeAt(i)) % FORM_CARD_HASH_MODULUS;
  }
  return value;
}
