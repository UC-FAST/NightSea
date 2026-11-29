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
