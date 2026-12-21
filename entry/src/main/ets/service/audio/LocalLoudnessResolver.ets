import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { localPathOrEmpty } from '../../common/PathKey';
import { AudioTagService, LoudnessTagInfo } from '../AudioTagService';
import { analyzeLocalLoudness, LoudnessScanOutcome } from './LoudnessNativeAnalyzer';

/** 本地文件解析得到的响度结果：内嵌标签优先，无标签才用 Native 全曲测量。 */
export class LocalLoudnessResult {
  gainDb: number = 0;
  peak: number = 0;
  source: string = '';
}

/** 解析本地音频响度；任何失败返回 undefined，不抛出。 */
export async function resolveLocalLoudness(filePath: string,
  tagCustomInfo?: Record<string, string>): Promise<LocalLoudnessResult | undefined> {
  const parsedPath: string = localPathOrEmpty(filePath);
  const path: string = parsedPath.length > 0 ? parsedPath : filePath;
  if (path.length === 0) {
    return undefined;
  }
  try {
    const tag: LoudnessTagInfo | undefined = await AudioTagService.readTrackGain(path, tagCustomInfo);
    if (tag !== undefined) {
      const result: LocalLoudnessResult = new LocalLoudnessResult();
      result.gainDb = tag.gainDb;
      result.peak = tag.peak;
      result.source = tag.source;
      Logger.info('Loudness',
        `local tag gain ${tag.gainDb}dB peak=${tag.peak} (${tag.source})`);
      return result;
    }
  } catch (error) {
    const err = error as BusinessError;
    Logger.warn('Loudness', `local tag read failed: ${err.code} ${err.message}`);
  }
  try {
    const scan: LoudnessScanOutcome | undefined = await analyzeLocalLoudness(path);
    if (scan !== undefined) {
      const result: LocalLoudnessResult = new LocalLoudnessResult();
      result.gainDb = scan.gainDb;
      result.peak = scan.peak;
      result.source = scan.source;
      Logger.info('Loudness',
        `local native gain ${scan.gainDb}dB lufs=${scan.lufs.toFixed(2)} peak=${scan.peak.toFixed(3)} ` +
          `scanMs=${scan.scanMs} durationMs=${scan.durationMs}`);
      return result;
    }
  } catch (error) {
    const err = error as BusinessError;
    Logger.warn('Loudness', `local native scan failed: ${err.code} ${err.message}`);
  }
  return undefined;
}
