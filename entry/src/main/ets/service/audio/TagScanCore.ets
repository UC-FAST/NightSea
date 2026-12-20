import { fileIo } from '@kit.CoreFileKit';
import { isHeaderOnlyLoudnessTagFormat } from '../../common/AudioFormats';
import {
  encodeLoudnessTagInfo, expandedHeadLength, HEAD_SCAN_BYTES, LoudnessTagInfo, scanLoudnessTagBytes,
  TAIL_SCAN_BYTES, TRACK_HEAD_SCAN_BYTES, TRACK_TAIL_SCAN_BYTES
} from '../../common/LoudnessTagScan';
import { parseTrackNumberFromBytes } from './TrackTagParsing';

/** 读取标签扫描区间的同步实现（供 TaskPool 工作线程使用）。 */
function readTagSliceSync(fd: number, offset: number, length: number): Uint8Array | undefined {
  if (length <= 0) {
    return undefined;
  }
  try {
    const buffer: ArrayBuffer = new ArrayBuffer(length);
    const read: number = fileIo.readSync(fd, buffer, { offset: offset, length: length });
    if (read <= 0) {
      return undefined;
    }
    return new Uint8Array(read === length ? buffer : buffer.slice(0, read));
  } catch (err) {
    return undefined;
  }
}

/** 在工作线程扫描 ReplayGain / R128 标签，返回 `source|gainDb|peak`；空串表示无标签或读取失败。 */
export function scanLoudnessFileSync(filePath: string): string {
  if (filePath.length === 0) {
    return '';
  }
  let file: fileIo.File | undefined = undefined;
  try {
    file = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY);
    const stat: fileIo.Stat = fileIo.statSync(file.fd);
    if (stat.size <= 0) {
      return '';
    }
    const headLength: number = Math.min(stat.size, HEAD_SCAN_BYTES);
    let head: Uint8Array | undefined = readTagSliceSync(file.fd, 0, headLength);
    if (head !== undefined) {
      const wanted: number = expandedHeadLength(head, stat.size);
      if (wanted > head.length) {
        head = readTagSliceSync(file.fd, 0, wanted);
      }
    }
    if (head !== undefined) {
      const info: LoudnessTagInfo | undefined = scanLoudnessTagBytes(head);
      if (info !== undefined) {
        return encodeLoudnessTagInfo(info);
      }
    }
    if (isHeaderOnlyLoudnessTagFormat(filePath)) {
      return '';
    }
    if (stat.size > headLength) {
      const tailLength: number = Math.min(stat.size, TAIL_SCAN_BYTES);
      const tail: Uint8Array | undefined = readTagSliceSync(file.fd, stat.size - tailLength, tailLength);
      if (tail !== undefined) {
        return encodeLoudnessTagInfo(scanLoudnessTagBytes(tail));
      }
    }
    return '';
  } catch (err) {
    return '';
  } finally {
    if (file !== undefined) {
      try {
        fileIo.closeSync(file);
      } catch (closeErr) { // silent-ok: 工作线程关闭响度标签文件句柄失败不影响结果
      }
    }
  }
}

/** 在工作线程扫描内嵌音轨号；找不到或读取失败返回 0。 */
export function scanTrackNumberFileSync(filePath: string): number {
  if (filePath.length === 0) {
    return 0;
  }
  let file: fileIo.File | undefined = undefined;
  try {
    file = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY);
    const stat: fileIo.Stat = fileIo.statSync(file.fd);
    if (stat.size <= 0) {
      return 0;
    }
    const headLength: number = Math.min(stat.size, TRACK_HEAD_SCAN_BYTES);
    const head: Uint8Array | undefined = readTagSliceSync(file.fd, 0, headLength);
    if (head !== undefined) {
      const value: number = parseTrackNumberFromBytes(head);
      if (value > 0) {
        return value;
      }
    }
    if (stat.size > headLength) {
      const tailLength: number = Math.min(stat.size, TRACK_TAIL_SCAN_BYTES);
      const tail: Uint8Array | undefined = readTagSliceSync(file.fd, stat.size - tailLength, tailLength);
      if (tail !== undefined) {
        return parseTrackNumberFromBytes(tail);
      }
    }
    return 0;
  } catch (err) {
    return 0;
  } finally {
    if (file !== undefined) {
      try {
        fileIo.closeSync(file);
      } catch (closeErr) { // silent-ok: 工作线程关闭音轨号文件句柄失败不影响结果
      }
    }
  }
}
