/**
 * 音频标签字节工具（纯函数）。
 *
 * 统一 ID3 头/大小、大小写不敏感键匹配、UTF-16 数值扫描与 CustomInfo 遍历，
 * 供音轨号解析、ReplayGain 解析与歌曲技术信息读取共用。
 */

const DEFAULT_VALUE_WINDOW: number = 64;

export function isAsciiDigit(value: number): boolean {
  return value >= 0x30 && value <= 0x39;
}

export function isAsciiLetter(value: number): boolean {
  return (value >= 0x41 && value <= 0x5A) || (value >= 0x61 && value <= 0x7A);
}

export function isKeyChar(value: number): boolean {
  return isAsciiLetter(value) || isAsciiDigit(value) || value === 0x5F;
}

export function lowerAscii(value: number): number {
  return value >= 0x41 && value <= 0x5A ? value + 0x20 : value;
}

export function matchesAsciiKey(bytes: Uint8Array, index: number, key: string): boolean {
  if (index < 0 || index + key.length > bytes.length) {
    return false;
  }
  for (let i = 0; i < key.length; i++) {
    if (lowerAscii(bytes[index + i]) !== lowerAscii(key.charCodeAt(i))) {
      return false;
    }
  }
  return true;
}

export function matchesAsciiText(bytes: Uint8Array, index: number, text: string): boolean {
  if (index < 0 || index + text.length > bytes.length) {
    return false;
  }
  for (let i = 0; i < text.length; i++) {
    if (bytes[index + i] !== text.charCodeAt(i)) {
      return false;
    }
  }
  return true;
}

export function isId3Tag(bytes: Uint8Array): boolean {
  return bytes.length >= 10 && bytes[0] === 0x49 && bytes[1] === 0x44 && bytes[2] === 0x33;
}

export function syncSafe(bytes: Uint8Array, start: number): number {
  if (start < 0 || start + 3 >= bytes.length) {
    return 0;
  }
  return ((bytes[start] & 0x7F) << 21) |
    ((bytes[start + 1] & 0x7F) << 14) |
    ((bytes[start + 2] & 0x7F) << 7) |
    (bytes[start + 3] & 0x7F);
}

export function id3TagSize(bytes: Uint8Array): number {
  return isId3Tag(bytes) ? syncSafe(bytes, 6) : 0;
}

export function readUint16Be(bytes: Uint8Array, index: number): number {
  if (index < 0 || index + 1 >= bytes.length) {
    return 0;
  }
  return (bytes[index] << 8) | bytes[index + 1];
}

export function readUint32Le(bytes: Uint8Array, index: number): number {
  if (index < 0 || index + 3 >= bytes.length) {
    return 0;
  }
  return (bytes[index] | (bytes[index + 1] << 8) | (bytes[index + 2] << 16) |
    (bytes[index + 3] << 24)) >>> 0;
}

/** 从键值后面取第一个正整数；允许 UTF-16 的零字节分隔，连续两个零终止。 */
export function parsePositiveIntInWindow(bytes: Uint8Array, start: number,
  window: number = DEFAULT_VALUE_WINDOW): number {
  if (start < 0 || start >= bytes.length) {
    return 0;
  }
  const limit: number = Math.min(bytes.length, start + window);
  let index: number = start;
  while (index < limit && !isAsciiDigit(bytes[index])) {
    index++;
  }
  if (index >= limit) {
    return 0;
  }
  let value: number = 0;
  let digits: number = 0;
  let zeroRun: number = 0;
  while (index < limit && digits < 4) {
    const byte: number = bytes[index];
    if (isAsciiDigit(byte)) {
      value = value * 10 + (byte - 0x30);
      digits++;
      zeroRun = 0;
      index++;
      continue;
    }
    if (byte === 0) {
      zeroRun++;
      if (zeroRun >= 2) {
        break;
      }
      index++;
      continue;
    }
    break;
  }
  return digits > 0 ? value : 0;
}

/** 从键名后解析数值；跳过分隔符与 UTF-16 中间的空字节。 */
export function parseDecimalValue(bytes: Uint8Array, start: number,
  window: number = DEFAULT_VALUE_WINDOW): number | undefined {
  const limit: number = Math.min(bytes.length, start + window);
  let i: number = start;
  while (i < limit) {
    const b: number = bytes[i];
    if (b === 0x2D || b === 0x2B || isAsciiDigit(b)) {
      break;
    }
    i++;
  }
  if (i >= limit) {
    return undefined;
  }
  let negative: boolean = false;
  if (bytes[i] === 0x2D) {
    negative = true;
    i++;
  } else if (bytes[i] === 0x2B) {
    i++;
  }
  let intPart: number = 0;
  let fracPart: number = 0;
  let fracDiv: number = 1;
  let seen: boolean = false;
  let inFrac: boolean = false;
  let nullRun: number = 0;
  while (i < limit) {
    const b: number = bytes[i];
    if (b === 0) {
      nullRun++;
      if (nullRun >= 2) {
        break;
      }
      i++;
      continue;
    }
    nullRun = 0;
    if (isAsciiDigit(b)) {
      const digit: number = b - 0x30;
      if (inFrac) {
        fracPart = fracPart * 10 + digit;
        fracDiv *= 10;
      } else {
        intPart = intPart * 10 + digit;
      }
      seen = true;
      i++;
      continue;
    }
    if (b === 0x2E && !inFrac) {
      inFrac = true;
      i++;
      continue;
    }
    break;
  }
  if (!seen) {
    return undefined;
  }
  const value: number = intPart + fracPart / fracDiv;
  return negative ? -value : value;
}

/** 遍历 CustomInfo；visit 返回 true 时提前停止。 */
export function forEachCustomInfo(info: Record<string, string> | undefined,
  visit: (key: string, value: string) => boolean): void {
  if (info === undefined) {
    return;
  }
  const keys: string[] = Object.keys(info);
  for (let i = 0; i < keys.length; i++) {
    const key: string = keys[i];
    if (visit(key, info[key])) {
      return;
    }
  }
}
