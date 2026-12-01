import { fileIo, hash } from '@kit.CoreFileKit';
import {
  encodeFingerprintResult,
  fingerprintKey,
  FINGERPRINT_BLOCK,
  sampleOffsets
} from '../../common/FingerprintSampling';

/** TaskPool 中计算文件采样指纹；返回 `size|v1:size:hash`，失败返回 `0|`。 */
@Concurrent
export function computeFingerprintTask(candidates: string[]): string {
  let fd: number = -1;
  let size: number = 0;
  try {
    for (let i = 0; i < candidates.length; i++) {
      try {
        const file: fileIo.File = fileIo.openSync(candidates[i], fileIo.OpenMode.READ_ONLY);
        fd = file.fd;
        break;
      } catch (err) { // silent-ok: 候选路径打不开时继续尝试下一个
      }
    }
    if (fd < 0) {
      return encodeFingerprintResult(0, '');
    }
    const stat: fileIo.Stat = fileIo.statSync(fd);
    size = stat.size;
    if (size <= 0) {
      return encodeFingerprintResult(size, '');
    }
    const hasher: hash.HashStream = hash.createHash('sha256');
    const offsets: number[] = sampleOffsets(size, FINGERPRINT_BLOCK);
    let sampled: boolean = false;
    for (let i = 0; i < offsets.length; i++) {
      const offset: number = offsets[i];
      const length: number = Math.min(FINGERPRINT_BLOCK, size - offset);
      if (length <= 0) {
        continue;
      }
      const buffer: ArrayBuffer = new ArrayBuffer(length);
      const read: number = fileIo.readSync(fd, buffer, { offset: offset, length: length });
      if (read <= 0) {
        continue;
      }
      hasher.update(read === length ? buffer : buffer.slice(0, read));
      sampled = true;
    }
    if (!sampled) {
      return encodeFingerprintResult(size, '');
    }
    return encodeFingerprintResult(size, fingerprintKey(size, hasher.digest()));
  } catch (err) {
    return encodeFingerprintResult(size, '');
  } finally {
    if (fd >= 0) {
      try {
        fileIo.closeSync(fd);
      } catch (err) { // silent-ok: 工作线程关闭文件句柄失败不影响返回结果
      }
    }
  }
}
