import { hash } from '@kit.CoreFileKit';
import { FINGERPRINT_VERSION } from './ContentFingerprint';

/** 采样指纹的单块读取大小（字节）：5 个采样点合计最多 320KB。 */
export const FINGERPRINT_BLOCK: number = 64 * 1024;

/** 采样点：头、1/4、1/2、3/4、尾；小文件自动去重为少量偏移。 */
export function sampleOffsets(size: number, blockSize: number): number[] {
  const candidates: number[] = [
    0,
    Math.floor(size / 4),
    Math.floor(size / 2),
    Math.floor(size * 3 / 4),
    Math.max(0, size - blockSize)
  ];
  const offsets: number[] = [];
  for (let i = 0; i < candidates.length; i++) {
    const offset: number = Math.min(Math.max(0, candidates[i]), size - 1);
    if (offsets.indexOf(offset) < 0) {
      offsets.push(offset);
    }
  }
  offsets.sort((a: number, b: number) => a - b);
  return offsets;
}

export function fingerprintKey(size: number, digest: string): string {
  return `${FINGERPRINT_VERSION}:${size}:${digest}`;
}

export function encodeFingerprintResult(size: number, key: string): string {
  return `${size}|${key}`;
}

/** 将按顺序读取的采样块做 SHA-256，返回 `v1:<size>:<digest>`；无有效块返回空串。 */
export function fingerprintFromBlocks(size: number, blocks: ArrayBuffer[]): string {
  if (size <= 0 || blocks.length === 0) {
    return '';
  }
  try {
    const hasher: hash.HashStream = hash.createHash('sha256');
    for (let i = 0; i < blocks.length; i++) {
      hasher.update(blocks[i]);
    }
    return fingerprintKey(size, hasher.digest());
  } catch (err) {
    // 哈希计算失败按无指纹处理，调用方回退为空 key
    return '';
  }
}
