import { fileIo } from '@kit.CoreFileKit';
import { taskpool } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { isTagWritableAudioFile } from '../common/AudioFormats';
import {
  decodeLoudnessTagInfo, expandedHeadLength, HEAD_SCAN_BYTES, LoudnessTagInfo, readCustomLoudnessTag,
  scanLoudnessTagBytes, TAIL_SCAN_BYTES, TRACK_HEAD_SCAN_BYTES, TRACK_TAIL_SCAN_BYTES
} from '../common/LoudnessTagScan';
import { scanLoudnessTask, scanTrackNumberTask } from './audio/LoudnessScanTask';
import { parseTrackNumberFromBytes, parseTrackNumberFromCustomInfo } from './audio/TrackTagParsing';

export { LoudnessTagInfo };

/**
 * 读取音频文件中的 ReplayGain / R128 响度标签与内嵌音轨号。
 *
 * 优先使用 AVMetadataExtractor 的 customInfo（MP4/M4A）；
 * 其余格式在 TaskPool 中扫描文件头/尾的标签区域，避免阻塞 UI 线程；
 * 任务执行失败时回退主线程异步读取。解析失败返回 undefined/0，不影响导入。
 */
export class LoudnessTagService {
  static async readTrackGain(filePath: string, customInfo: Record<string, string> | undefined):
    Promise<LoudnessTagInfo | undefined> {
    if (filePath.length === 0) {
      return undefined;
    }
    const fromCustom: LoudnessTagInfo | undefined = readCustomLoudnessTag(customInfo);
    if (fromCustom !== undefined) {
      return fromCustom;
    }
    try {
      const output: Object = await taskpool.execute(scanLoudnessTask, filePath);
      if (typeof output !== 'string') {
        return undefined;
      }
      return decodeLoudnessTagInfo(output as string);
    } catch (err) {
      Logger.warn('Loudness', `taskpool tag scan failed: ${(err as BusinessError).message}`);
      return LoudnessTagService.readTrackGainLocal(filePath);
    }
  }

  /**
   * 读取内嵌标签中的音轨号；找不到或解析失败返回 0，不抛异常。
   */
  static async readTrackNumber(filePath: string, customInfo?: Record<string, string>):
    Promise<number> {
    if (filePath.length === 0 || filePath.startsWith('cloud://')) {
      return 0;
    }
    const fromCustom: number = parseTrackNumberFromCustomInfo(customInfo);
    if (fromCustom > 0) {
      return fromCustom;
    }
    try {
      const output: Object = await taskpool.execute(scanTrackNumberTask, filePath);
      if (typeof output !== 'number') {
        return 0;
      }
      const value: number = output as number;
      return Number.isFinite(value) ? Math.max(0, Math.floor(value)) : 0;
    } catch (err) {
      Logger.warn('TrackNo', `taskpool tag scan failed: ${(err as BusinessError).message}`);
      return LoudnessTagService.readTrackNumberLocal(filePath);
    }
  }

  /** 主线程异步回退：与工作线程任务保持相同读取范围与解析逻辑。 */
  private static async readTrackGainLocal(filePath: string): Promise<LoudnessTagInfo | undefined> {
    let file: fileIo.File | undefined = undefined;
    try {
      file = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY);
      const stat: fileIo.Stat = fileIo.statSync(file.fd);
      if (stat.size <= 0) {
        return undefined;
      }
      const headLength: number = Math.min(stat.size, HEAD_SCAN_BYTES);
      let head: Uint8Array | undefined = await LoudnessTagService.readAt(file.fd, 0, headLength);
      if (head !== undefined) {
        const wanted: number = expandedHeadLength(head, stat.size);
        if (wanted > head.length) {
          head = await LoudnessTagService.readAt(file.fd, 0, wanted);
        }
      }
      if (head !== undefined) {
        const info: LoudnessTagInfo | undefined = scanLoudnessTagBytes(head);
        if (info !== undefined) {
          return info;
        }
      }
      if (isTagWritableAudioFile(filePath)) {
        return undefined;
      }
      if (stat.size > headLength) {
        const tailLength: number = Math.min(stat.size, TAIL_SCAN_BYTES);
        const tail: Uint8Array | undefined =
          await LoudnessTagService.readAt(file.fd, stat.size - tailLength, tailLength);
        if (tail !== undefined) {
          return scanLoudnessTagBytes(tail);
        }
      }
      return undefined;
    } catch (err) {
      Logger.warn('Loudness', `tag read failed: ${(err as BusinessError).message}`);
      return undefined;
    } finally {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (closeErr) { // silent-ok: 关闭只读文件句柄失败不影响标签解析
        }
      }
    }
  }

  private static async readTrackNumberLocal(filePath: string): Promise<number> {
    let file: fileIo.File | undefined = undefined;
    try {
      file = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY);
      const stat: fileIo.Stat = fileIo.statSync(file.fd);
      if (stat.size <= 0) {
        return 0;
      }
      const headLength: number = Math.min(stat.size, TRACK_HEAD_SCAN_BYTES);
      const head: Uint8Array | undefined = await LoudnessTagService.readAt(file.fd, 0, headLength);
      if (head !== undefined) {
        const value: number = parseTrackNumberFromBytes(head);
        if (value > 0) {
          return value;
        }
      }
      if (stat.size > headLength) {
        const tailLength: number = Math.min(stat.size, TRACK_TAIL_SCAN_BYTES);
        const tail: Uint8Array | undefined =
          await LoudnessTagService.readAt(file.fd, stat.size - tailLength, tailLength);
        if (tail !== undefined) {
          return parseTrackNumberFromBytes(tail);
        }
      }
      return 0;
    } catch (err) {
      Logger.warn('TrackNo', `tag read failed: ${(err as BusinessError).message}`);
      return 0;
    } finally {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (closeErr) { // silent-ok: 关闭只读音轨号文件句柄失败不影响结果
        }
      }
    }
  }

  private static async readAt(fd: number, offset: number, length: number): Promise<Uint8Array | undefined> {
    if (length <= 0) {
      return undefined;
    }
    try {
      const buffer: ArrayBuffer = new ArrayBuffer(length);
      const read: number = await fileIo.read(fd, buffer, { offset: offset, length: length });
      if (read <= 0) {
        return undefined;
      }
      return new Uint8Array(read === length ? buffer : buffer.slice(0, read));
    } catch (err) {
      Logger.warn('Loudness', `read failed: ${(err as BusinessError).message}`);
      return undefined;
    }
  }
}
