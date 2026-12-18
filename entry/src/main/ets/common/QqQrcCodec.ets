/**
 * QQ 音乐 QRC/罗马音加密数据（十六进制）的纯算法编解码：
 * 定制 Triple-DES（两处 S-box 与标准 DES 不同）解密，以及 QRC XML 罗马音转标准 LRC。
 * 不依赖系统能力，可在本地单测中直接验证。
 */

const QRC_HEX_PATTERN: RegExp = /^[0-9a-fA-F]+$/;
const QRC_3DES_KEY_TEXT: string = '!@#)(*$%123ZXC!@!@#)(NHL';
const DES_ENCRYPT: number = 1;
const DES_DECRYPT: number = 0;

const DES_SBOX: number[][] = [
  [14, 4, 13, 1, 2, 15, 11, 8, 3, 10, 6, 12, 5, 9, 0, 7, 0, 15, 7, 4, 14, 2, 13, 1, 10, 6, 12, 11, 9, 5, 3, 8, 4, 1, 14, 8, 13, 6, 2, 11, 15, 12, 9, 7, 3, 10, 5, 0, 15, 12, 8, 2, 4, 9, 1, 7, 5, 11, 3, 14, 10, 0, 6, 13],
  [15, 1, 8, 14, 6, 11, 3, 4, 9, 7, 2, 13, 12, 0, 5, 10, 3, 13, 4, 7, 15, 2, 8, 15, 12, 0, 1, 10, 6, 9, 11, 5, 0, 14, 7, 11, 10, 4, 13, 1, 5, 8, 12, 6, 9, 3, 2, 15, 13, 8, 10, 1, 3, 15, 4, 2, 11, 6, 7, 12, 0, 5, 14, 9],
  [10, 0, 9, 14, 6, 3, 15, 5, 1, 13, 12, 7, 11, 4, 2, 8, 13, 7, 0, 9, 3, 4, 6, 10, 2, 8, 5, 14, 12, 11, 15, 1, 13, 6, 4, 9, 8, 15, 3, 0, 11, 1, 2, 12, 5, 10, 14, 7, 1, 10, 13, 0, 6, 9, 8, 7, 4, 15, 14, 3, 11, 5, 2, 12],
  [7, 13, 14, 3, 0, 6, 9, 10, 1, 2, 8, 5, 11, 12, 4, 15, 13, 8, 11, 5, 6, 15, 0, 3, 4, 7, 2, 12, 1, 10, 14, 9, 10, 6, 9, 0, 12, 11, 7, 13, 15, 1, 3, 14, 5, 2, 8, 4, 3, 15, 0, 6, 10, 10, 13, 8, 9, 4, 5, 11, 12, 7, 2, 14],
  [2, 12, 4, 1, 7, 10, 11, 6, 8, 5, 3, 15, 13, 0, 14, 9, 14, 11, 2, 12, 4, 7, 13, 1, 5, 0, 15, 10, 3, 9, 8, 6, 4, 2, 1, 11, 10, 13, 7, 8, 15, 9, 12, 5, 6, 3, 0, 14, 11, 8, 12, 7, 1, 14, 2, 13, 6, 15, 0, 9, 10, 4, 5, 3],
  [12, 1, 10, 15, 9, 2, 6, 8, 0, 13, 3, 4, 14, 7, 5, 11, 10, 15, 4, 2, 7, 12, 9, 5, 6, 1, 13, 14, 0, 11, 3, 8, 9, 14, 15, 5, 2, 8, 12, 3, 7, 0, 4, 10, 1, 13, 11, 6, 4, 3, 2, 12, 9, 5, 15, 10, 11, 14, 1, 7, 6, 0, 8, 13],
  [4, 11, 2, 14, 15, 0, 8, 13, 3, 12, 9, 7, 5, 10, 6, 1, 13, 0, 11, 7, 4, 9, 1, 10, 14, 3, 5, 12, 2, 15, 8, 6, 1, 4, 11, 13, 12, 3, 7, 14, 10, 15, 6, 8, 0, 5, 9, 2, 6, 11, 13, 8, 1, 4, 10, 7, 9, 5, 0, 15, 14, 2, 3, 12],
  [13, 2, 8, 4, 6, 15, 11, 1, 10, 9, 3, 14, 5, 0, 12, 7, 1, 15, 13, 8, 10, 3, 7, 4, 12, 5, 6, 11, 0, 14, 9, 2, 7, 11, 4, 1, 9, 12, 14, 2, 0, 6, 10, 13, 15, 3, 5, 8, 2, 1, 14, 7, 4, 10, 8, 13, 15, 12, 9, 0, 3, 5, 6, 11]
];

const KEY_RND_SHIFT: number[] = [1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1];
const KEY_PERM_C: number[] = [
  56, 48, 40, 32, 24, 16, 8, 0, 57, 49, 41, 33, 25, 17, 9, 1, 58, 50, 42, 34, 26, 18, 10, 2, 59,
  51, 43, 35
];
const KEY_PERM_D: number[] = [
  62, 54, 46, 38, 30, 22, 14, 6, 61, 53, 45, 37, 29, 21, 13, 5, 60, 52, 44, 36, 28, 20, 12, 4,
  27, 19, 11, 3
];
const KEY_COMPRESSION: number[] = [
  13, 16, 10, 23, 0, 4, 2, 27, 14, 5, 20, 9, 22, 18, 11, 3, 25, 7, 15, 6, 26, 19, 12, 1, 40, 51,
  30, 36, 46, 54, 29, 39, 50, 44, 32, 47, 43, 48, 38, 55, 33, 52, 45, 41, 49, 35, 28, 31
];

class DesHalfState {
  s0: number;
  s1: number;

  constructor(s0: number, s1: number) {
    this.s0 = s0;
    this.s1 = s1;
  }
}

function numAt(arr: number[], index: number): number {
  const value: number | undefined = arr[index];
  return value === undefined ? 0 : value;
}

function byteAt(arr: Uint8Array, index: number): number {
  const value: number | undefined = arr[index];
  return value === undefined ? 0 : value;
}

function scheduleAt(list: Uint8Array[], index: number): Uint8Array {
  const value: Uint8Array | undefined = list[index];
  return value === undefined ? new Uint8Array(6) : value;
}

function sboxRow(index: number): number[] {
  const row: number[] | undefined = DES_SBOX[index];
  return row === undefined ? [] : row;
}

function bitnum(data: Uint8Array, bitIndex: number, shift: number): number {
  const byteIndex: number = ((bitIndex / 32) | 0) * 4 + 3 - (((bitIndex % 32) / 8) | 0);
  return ((((byteAt(data, byteIndex) >>> (7 - (bitIndex % 8))) & 1) << shift) >>> 0);
}

function bitnumIntr(a: number, b: number, c: number): number {
  return ((((a >>> (31 - b)) & 1) << c) >>> 0);
}

function bitnumIntl(a: number, b: number, c: number): number {
  return (((((a << b) >>> 0) & 0x80000000) >>> 0) >>> c);
}

function sboxBit(a: number): number {
  return (a & 32) | ((a & 31) >>> 1) | ((a & 1) << 4);
}

function sboxLookup(rowIndex: number, input: number): number {
  return numAt(sboxRow(rowIndex), sboxBit(input));
}

function initialPermutation(input: Uint8Array): DesHalfState {
  const s0: number = (
    bitnum(input, 57, 31) | bitnum(input, 49, 30) | bitnum(input, 41, 29) | bitnum(input, 33, 28) |
    bitnum(input, 25, 27) | bitnum(input, 17, 26) | bitnum(input, 9, 25) | bitnum(input, 1, 24) |
    bitnum(input, 59, 23) | bitnum(input, 51, 22) | bitnum(input, 43, 21) | bitnum(input, 35, 20) |
    bitnum(input, 27, 19) | bitnum(input, 19, 18) | bitnum(input, 11, 17) | bitnum(input, 3, 16) |
    bitnum(input, 61, 15) | bitnum(input, 53, 14) | bitnum(input, 45, 13) | bitnum(input, 37, 12) |
    bitnum(input, 29, 11) | bitnum(input, 21, 10) | bitnum(input, 13, 9) | bitnum(input, 5, 8) |
    bitnum(input, 63, 7) | bitnum(input, 55, 6) | bitnum(input, 47, 5) | bitnum(input, 39, 4) |
    bitnum(input, 31, 3) | bitnum(input, 23, 2) | bitnum(input, 15, 1) | bitnum(input, 7, 0)
  ) >>> 0;
  const s1: number = (
    bitnum(input, 56, 31) | bitnum(input, 48, 30) | bitnum(input, 40, 29) | bitnum(input, 32, 28) |
    bitnum(input, 24, 27) | bitnum(input, 16, 26) | bitnum(input, 8, 25) | bitnum(input, 0, 24) |
    bitnum(input, 58, 23) | bitnum(input, 50, 22) | bitnum(input, 42, 21) | bitnum(input, 34, 20) |
    bitnum(input, 26, 19) | bitnum(input, 18, 18) | bitnum(input, 10, 17) | bitnum(input, 2, 16) |
    bitnum(input, 60, 15) | bitnum(input, 52, 14) | bitnum(input, 44, 13) | bitnum(input, 36, 12) |
    bitnum(input, 28, 11) | bitnum(input, 20, 10) | bitnum(input, 12, 9) | bitnum(input, 4, 8) |
    bitnum(input, 62, 7) | bitnum(input, 54, 6) | bitnum(input, 46, 5) | bitnum(input, 38, 4) |
    bitnum(input, 30, 3) | bitnum(input, 22, 2) | bitnum(input, 14, 1) | bitnum(input, 6, 0)
  ) >>> 0;
  return new DesHalfState(s0, s1);
}

function inversePermutation(s0: number, s1: number): Uint8Array {
  const out: Uint8Array = new Uint8Array(8);
  out[3] = (
    bitnumIntr(s1, 7, 7) | bitnumIntr(s0, 7, 6) | bitnumIntr(s1, 15, 5) | bitnumIntr(s0, 15, 4) |
    bitnumIntr(s1, 23, 3) | bitnumIntr(s0, 23, 2) | bitnumIntr(s1, 31, 1) | bitnumIntr(s0, 31, 0)
  ) & 0xff;
  out[2] = (
    bitnumIntr(s1, 6, 7) | bitnumIntr(s0, 6, 6) | bitnumIntr(s1, 14, 5) | bitnumIntr(s0, 14, 4) |
    bitnumIntr(s1, 22, 3) | bitnumIntr(s0, 22, 2) | bitnumIntr(s1, 30, 1) | bitnumIntr(s0, 30, 0)
  ) & 0xff;
  out[1] = (
    bitnumIntr(s1, 5, 7) | bitnumIntr(s0, 5, 6) | bitnumIntr(s1, 13, 5) | bitnumIntr(s0, 13, 4) |
    bitnumIntr(s1, 21, 3) | bitnumIntr(s0, 21, 2) | bitnumIntr(s1, 29, 1) | bitnumIntr(s0, 29, 0)
  ) & 0xff;
  out[0] = (
    bitnumIntr(s1, 4, 7) | bitnumIntr(s0, 4, 6) | bitnumIntr(s1, 12, 5) | bitnumIntr(s0, 12, 4) |
    bitnumIntr(s1, 20, 3) | bitnumIntr(s0, 20, 2) | bitnumIntr(s1, 28, 1) | bitnumIntr(s0, 28, 0)
  ) & 0xff;
  out[7] = (
    bitnumIntr(s1, 3, 7) | bitnumIntr(s0, 3, 6) | bitnumIntr(s1, 11, 5) | bitnumIntr(s0, 11, 4) |
    bitnumIntr(s1, 19, 3) | bitnumIntr(s0, 19, 2) | bitnumIntr(s1, 27, 1) | bitnumIntr(s0, 27, 0)
  ) & 0xff;
  out[6] = (
    bitnumIntr(s1, 2, 7) | bitnumIntr(s0, 2, 6) | bitnumIntr(s1, 10, 5) | bitnumIntr(s0, 10, 4) |
    bitnumIntr(s1, 18, 3) | bitnumIntr(s0, 18, 2) | bitnumIntr(s1, 26, 1) | bitnumIntr(s0, 26, 0)
  ) & 0xff;
  out[5] = (
    bitnumIntr(s1, 1, 7) | bitnumIntr(s0, 1, 6) | bitnumIntr(s1, 9, 5) | bitnumIntr(s0, 9, 4) |
    bitnumIntr(s1, 17, 3) | bitnumIntr(s0, 17, 2) | bitnumIntr(s1, 25, 1) | bitnumIntr(s0, 25, 0)
  ) & 0xff;
  out[4] = (
    bitnumIntr(s1, 0, 7) | bitnumIntr(s0, 0, 6) | bitnumIntr(s1, 8, 5) | bitnumIntr(s0, 8, 4) |
    bitnumIntr(s1, 16, 3) | bitnumIntr(s0, 16, 2) | bitnumIntr(s1, 24, 1) | bitnumIntr(s0, 24, 0)
  ) & 0xff;
  return out;
}

function desF(state: number, key: Uint8Array): number {
  const t1: number = (
    bitnumIntl(state, 31, 0) | (((state & 0xf0000000) >>> 0) >>> 1) | bitnumIntl(state, 4, 5) |
    bitnumIntl(state, 3, 6) | (((state & 0x0f000000) >>> 0) >>> 3) | bitnumIntl(state, 8, 11) |
    bitnumIntl(state, 7, 12) | (((state & 0x00f00000) >>> 0) >>> 5) | bitnumIntl(state, 12, 17) |
    bitnumIntl(state, 11, 18) | (((state & 0x000f0000) >>> 0) >>> 7) | bitnumIntl(state, 16, 23)
  ) >>> 0;
  const t2: number = (
    bitnumIntl(state, 15, 0) | (((state & 0x0000f000) << 15) >>> 0) | bitnumIntl(state, 20, 5) |
    bitnumIntl(state, 19, 6) | (((state & 0x00000f00) << 13) >>> 0) | bitnumIntl(state, 24, 11) |
    bitnumIntl(state, 23, 12) | (((state & 0x000000f0) << 11) >>> 0) | bitnumIntl(state, 28, 17) |
    bitnumIntl(state, 27, 18) | (((state & 0x0000000f) << 9) >>> 0) | bitnumIntl(state, 0, 23)
  ) >>> 0;

  const lrgstate: number[] = [
    (t1 >>> 24) & 0xff,
    (t1 >>> 16) & 0xff,
    (t1 >>> 8) & 0xff,
    (t2 >>> 24) & 0xff,
    (t2 >>> 16) & 0xff,
    (t2 >>> 8) & 0xff
  ];
  for (let i = 0; i < 6; i++) {
    lrgstate[i] = numAt(lrgstate, i) ^ byteAt(key, i);
  }

  const g0: number = numAt(lrgstate, 0);
  const g1: number = numAt(lrgstate, 1);
  const g2: number = numAt(lrgstate, 2);
  const g3: number = numAt(lrgstate, 3);
  const g4: number = numAt(lrgstate, 4);
  const g5: number = numAt(lrgstate, 5);
  const s: number = (
    (sboxLookup(0, g0 >>> 2) << 28) |
    (sboxLookup(1, ((g0 & 0x03) << 4) | (g1 >>> 4)) << 24) |
    (sboxLookup(2, ((g1 & 0x0f) << 2) | (g2 >>> 6)) << 20) |
    (sboxLookup(3, g2 & 0x3f) << 16) |
    (sboxLookup(4, g3 >>> 2) << 12) |
    (sboxLookup(5, ((g3 & 0x03) << 4) | (g4 >>> 4)) << 8) |
    (sboxLookup(6, ((g4 & 0x0f) << 2) | (g5 >>> 6)) << 4) |
    sboxLookup(7, g5 & 0x3f)
  ) >>> 0;

  return (
    bitnumIntl(s, 15, 0) | bitnumIntl(s, 6, 1) | bitnumIntl(s, 19, 2) | bitnumIntl(s, 20, 3) |
    bitnumIntl(s, 28, 4) | bitnumIntl(s, 11, 5) | bitnumIntl(s, 27, 6) | bitnumIntl(s, 16, 7) |
    bitnumIntl(s, 0, 8) | bitnumIntl(s, 14, 9) | bitnumIntl(s, 22, 10) | bitnumIntl(s, 25, 11) |
    bitnumIntl(s, 4, 12) | bitnumIntl(s, 17, 13) | bitnumIntl(s, 30, 14) | bitnumIntl(s, 9, 15) |
    bitnumIntl(s, 1, 16) | bitnumIntl(s, 7, 17) | bitnumIntl(s, 23, 18) | bitnumIntl(s, 13, 19) |
    bitnumIntl(s, 31, 20) | bitnumIntl(s, 26, 21) | bitnumIntl(s, 2, 22) | bitnumIntl(s, 8, 23) |
    bitnumIntl(s, 18, 24) | bitnumIntl(s, 12, 25) | bitnumIntl(s, 29, 26) | bitnumIntl(s, 5, 27) |
    bitnumIntl(s, 21, 28) | bitnumIntl(s, 10, 29) | bitnumIntl(s, 3, 30) | bitnumIntl(s, 24, 31)
  ) >>> 0;
}

function desCrypt(input: Uint8Array, schedule: Uint8Array[]): Uint8Array {
  const state: DesHalfState = initialPermutation(input);
  let s0: number = state.s0;
  let s1: number = state.s1;
  for (let i = 0; i < 15; i++) {
    const prev: number = s1;
    s1 = (desF(s1, scheduleAt(schedule, i)) ^ s0) >>> 0;
    s0 = prev;
  }
  s0 = (desF(s1, scheduleAt(schedule, 15)) ^ s0) >>> 0;
  return inversePermutation(s0, s1);
}

function keySchedule(key: Uint8Array, mode: number): Uint8Array[] {
  const schedule: Uint8Array[] = [];
  for (let i = 0; i < 16; i++) {
    schedule.push(new Uint8Array(6));
  }
  let c: number = 0;
  let d: number = 0;
  for (let i = 0; i < 28; i++) {
    c = (c | bitnum(key, numAt(KEY_PERM_C, i), 31 - i)) >>> 0;
    d = (d | bitnum(key, numAt(KEY_PERM_D, i), 31 - i)) >>> 0;
  }
  for (let i = 0; i < 16; i++) {
    const shift: number = numAt(KEY_RND_SHIFT, i);
    c = ((((c << shift) >>> 0) | (c >>> (28 - shift))) & 0xfffffff0) >>> 0;
    d = ((((d << shift) >>> 0) | (d >>> (28 - shift))) & 0xfffffff0) >>> 0;
    const togen: number = mode === DES_DECRYPT ? 15 - i : i;
    const row: Uint8Array = scheduleAt(schedule, togen);
    for (let j = 0; j < 24; j++) {
      const idx: number = (j / 8) | 0;
      row[idx] = (byteAt(row, idx) | bitnumIntr(c, numAt(KEY_COMPRESSION, j), 7 - (j % 8))) >>> 0;
    }
    for (let j = 24; j < 48; j++) {
      const idx: number = (j / 8) | 0;
      row[idx] = (byteAt(row, idx) |
        bitnumIntr(d, numAt(KEY_COMPRESSION, j) - 27, 7 - (j % 8))) >>> 0;
    }
  }
  return schedule;
}

function tripleDesKeySetup(key: Uint8Array, mode: number): Uint8Array[][] {
  if (mode === DES_ENCRYPT) {
    return [
      keySchedule(key.subarray(0, 8), DES_ENCRYPT),
      keySchedule(key.subarray(8, 16), DES_DECRYPT),
      keySchedule(key.subarray(16, 24), DES_ENCRYPT)
    ];
  }
  return [
    keySchedule(key.subarray(16, 24), DES_DECRYPT),
    keySchedule(key.subarray(8, 16), DES_ENCRYPT),
    keySchedule(key.subarray(0, 8), DES_DECRYPT)
  ];
}

function asciiToBytes(text: string): Uint8Array {
  const out: Uint8Array = new Uint8Array(text.length);
  for (let i = 0; i < text.length; i++) {
    out[i] = text.charCodeAt(i) & 0xff;
  }
  return out;
}

/** 是否为 QQ 加密 QRC 十六进制串（偶数长度、仅 0-9a-fA-F）。 */
export function isQqQrcHex(raw: string): boolean {
  const trimmed: string = raw.trim();
  return trimmed.length >= 16 && trimmed.length % 2 === 0 && QRC_HEX_PATTERN.test(trimmed);
}

/** 十六进制转字节；非法输入返回 undefined。 */
export function hexToBytes(hex: string): Uint8Array | undefined {
  const trimmed: string = hex.trim();
  if (trimmed.length === 0 || trimmed.length % 2 !== 0 || !QRC_HEX_PATTERN.test(trimmed)) {
    return undefined;
  }
  const out: Uint8Array = new Uint8Array(trimmed.length / 2);
  for (let i = 0; i < out.length; i++) {
    const value: number = parseInt(trimmed.substring(i * 2, i * 2 + 2), 16);
    if (!Number.isFinite(value)) {
      return undefined;
    }
    out[i] = value;
  }
  return out;
}

/** UTF-8 字节转字符串（非法字节以 U+FFFD 替换）。 */
export function decodeUtf8Bytes(bytes: Uint8Array): string {
  let out: string = '';
  let i: number = 0;
  while (i < bytes.length) {
    const first: number = byteAt(bytes, i);
    if (first < 0x80) {
      out += String.fromCharCode(first);
      i++;
    } else if (first >= 0xC0 && first < 0xE0 && i + 1 < bytes.length) {
      const cp: number = ((first & 0x1F) << 6) | (byteAt(bytes, i + 1) & 0x3F);
      out += String.fromCharCode(cp);
      i += 2;
    } else if (first >= 0xE0 && first < 0xF0 && i + 2 < bytes.length) {
      const cp: number = ((first & 0x0F) << 12) | ((byteAt(bytes, i + 1) & 0x3F) << 6) |
        (byteAt(bytes, i + 2) & 0x3F);
      out += String.fromCharCode(cp);
      i += 3;
    } else if (first >= 0xF0 && first < 0xF8 && i + 3 < bytes.length) {
      const cp: number = ((first & 0x07) << 18) | ((byteAt(bytes, i + 1) & 0x3F) << 12) |
        ((byteAt(bytes, i + 2) & 0x3F) << 6) | (byteAt(bytes, i + 3) & 0x3F);
      out += String.fromCodePoint(cp);
      i += 4;
    } else {
      out += '\uFFFD';
      i++;
    }
  }
  return out;
}

/** 用 QQ 定制 3DES 分块（每块 8 字节）解密 QRC/roma 二进制。 */
export function qrcTripleDesDecryptBytes(input: Uint8Array): Uint8Array {
  if (input.length === 0) {
    return new Uint8Array(0);
  }
  const key: Uint8Array = asciiToBytes(QRC_3DES_KEY_TEXT);
  const schedules: Uint8Array[][] = tripleDesKeySetup(key, DES_DECRYPT);
  const blockCount: number = Math.ceil(input.length / 8);
  const output: Uint8Array = new Uint8Array(blockCount * 8);
  for (let blockIndex = 0; blockIndex < blockCount; blockIndex++) {
    const block: Uint8Array = new Uint8Array(8);
    for (let j = 0; j < 8; j++) {
      const pos: number = blockIndex * 8 + j;
      if (pos < input.length) {
        block[j] = byteAt(input, pos);
      }
    }
    let transformed: Uint8Array = block;
    for (const schedule of schedules) {
      transformed = desCrypt(transformed, schedule);
    }
    output.set(transformed, blockIndex * 8);
  }
  return output;
}

function decodeXmlEntities(text: string): string {
  let out: string = text;
  out = out.replace(/&#(\d+);/g, (match: string, digits: string): string => {
    const code: number = Number(digits);
    if (!Number.isFinite(code) || code < 0 || code > 0x10FFFF) {
      return match;
    }
    return String.fromCodePoint(code);
  });
  out = out.replace(/&#x([0-9a-fA-F]+);/g, (match: string, hex: string): string => {
    const code: number = parseInt(hex, 16);
    if (!Number.isFinite(code) || code < 0 || code > 0x10FFFF) {
      return match;
    }
    return String.fromCodePoint(code);
  });
  out = out.split('&amp;').join('&');
  out = out.split('&lt;').join('<');
  out = out.split('&gt;').join('>');
  out = out.split('&quot;').join('"');
  out = out.split('&apos;').join('\'');
  out = out.split('&nbsp;').join(' ');
  return out;
}

function extractQrcLyricContent(xml: string): string {
  const marker: string = 'LyricContent="';
  const start: number = xml.indexOf(marker);
  if (start < 0) {
    return '';
  }
  const contentStart: number = start + marker.length;
  const end: number = xml.indexOf('"', contentStart);
  if (end < 0) {
    return '';
  }
  return decodeXmlEntities(xml.substring(contentStart, end));
}

function isAllDigits(text: string): boolean {
  if (text.length === 0) {
    return false;
  }
  for (let i = 0; i < text.length; i++) {
    const code: number = text.charCodeAt(i);
    if (code < 48 || code > 57) {
      return false;
    }
  }
  return true;
}

function extractQrcLineText(body: string): string {
  let out: string = '';
  let prevEnd: number = 0;
  let i: number = 0;
  while (i < body.length) {
    if (body.charCodeAt(i) === 40) {
      const close: number = body.indexOf(')', i);
      if (close > i) {
        const inner: string = body.substring(i + 1, close);
        const comma: number = inner.indexOf(',');
        if (comma > 0 && isAllDigits(inner.substring(0, comma)) &&
          isAllDigits(inner.substring(comma + 1))) {
          out += body.substring(prevEnd, i);
          prevEnd = close + 1;
          i = close + 1;
          continue;
        }
      }
    }
    i++;
  }
  return out;
}

function pad2(value: number): string {
  return value < 10 ? `0${value}` : `${value}`;
}

function formatLrcTimestamp(ms: number): string {
  const cs: number = Math.floor(ms / 10);
  const minutes: number = Math.floor(cs / 6000);
  const seconds: number = Math.floor((cs % 6000) / 100);
  const hundredths: number = cs % 100;
  return `${pad2(minutes)}:${pad2(seconds)}.${pad2(hundredths)}`;
}

/** 将 QRC XML（roma 解密结果）转为标准 LRC 文本，行时间与原文歌词时间戳对齐。 */
export function parseQqQrcRomaXml(xml: string): string {
  const content: string = extractQrcLyricContent(xml);
  if (content.length === 0) {
    return '';
  }
  const lines: string[] = content.split('\n');
  const out: string[] = [];
  for (const rawLine of lines) {
    const line: string = rawLine.replace('\r', '').trim();
    if (line.length < 4 || line.charCodeAt(0) !== 91) {
      continue;
    }
    const close: number = line.indexOf(']');
    if (close < 0) {
      continue;
    }
    const head: string = line.substring(1, close);
    const comma: number = head.indexOf(',');
    if (comma <= 0) {
      continue;
    }
    const startText: string = head.substring(0, comma);
    const durText: string = head.substring(comma + 1);
    if (!isAllDigits(startText) || !isAllDigits(durText)) {
      continue;
    }
    const startMs: number = Number(startText);
    if (!Number.isFinite(startMs)) {
      continue;
    }
    const body: string = line.substring(close + 1);
    const text: string = extractQrcLineText(body).trim();
    if (text.length === 0) {
      continue;
    }
    out.push(`[${formatLrcTimestamp(startMs)}]${text}`);
  }
  return out.join('\n');
}
