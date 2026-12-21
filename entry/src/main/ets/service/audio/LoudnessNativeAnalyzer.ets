import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { fileExtension } from '../../common/FolderPath';
import { canonicalGainFromLufs } from './AudioLoudnessMath';
import type { LoudnessNativeResult } from 'libnightsea_loudness.so';

const LOUDNESS_NATIVE_MODULE_NAME: string = 'libnightsea_loudness.so';
export const LOUDNESS_NATIVE_SOURCE: string = 'measured-v3';
export const LOUDNESS_NATIVE_SCAN_TIMEOUT_MS: number = 30000;
const LOUDNESS_NATIVE_MAX_PEAK: number = 8;

interface LoudnessNativeModule {
  analyzeFile(path: string, timeoutMs: number): Promise<LoudnessNativeResult>;
}

/** Native 全曲响度扫描结果（增益已换算为相对 -14 LUFS 规范目标的值）。 */
export class LoudnessScanOutcome {
  gainDb: number = 0;
  peak: number = 0;
  source: string = LOUDNESS_NATIVE_SOURCE;
  lufs: number = 0;
  scanMs: number = 0;
  durationMs: number = 0;
}

let cachedNative: LoudnessNativeModule | undefined = undefined;
let nativeLoadFailed: boolean = false;

function loadLoudnessNative(): LoudnessNativeModule | undefined {
  if (cachedNative !== undefined) {
    return cachedNative;
  }
  if (nativeLoadFailed) {
    return undefined;
  }
  try {
    const native: LoudnessNativeModule =
      loadNativeModule(LOUDNESS_NATIVE_MODULE_NAME) as LoudnessNativeModule;
    cachedNative = native;
    return native;
  } catch (error) {
    nativeLoadFailed = true;
    const err = error as BusinessError;
    Logger.warn('LoudnessNative', `load native module failed: ${err.code} ${err.message}`);
    return undefined;
  }
}

/** 解码本地音频全曲并测量响度；任何失败返回 undefined，绝不向外抛异常。 */
export async function analyzeLocalLoudness(path: string): Promise<LoudnessScanOutcome | undefined> {
  if (path.length === 0) {
    return undefined;
  }
  const native: LoudnessNativeModule | undefined = loadLoudnessNative();
  if (native === undefined) {
    return undefined;
  }
  try {
    const result: LoudnessNativeResult = await native.analyzeFile(path, LOUDNESS_NATIVE_SCAN_TIMEOUT_MS);
    const ext: string = fileExtension(path);
    if (!result.ok) {
      Logger.warn('LoudnessNative',
        `scan failed code=${result.errorCode} scanMs=${result.scanMs} ext=${ext}`);
      return undefined;
    }
    const gainDb: number | undefined = canonicalGainFromLufs(result.lufs);
    if (gainDb === undefined || !Number.isFinite(result.peak) || result.peak < 0 ||
      result.peak > LOUDNESS_NATIVE_MAX_PEAK) {
      Logger.warn('LoudnessNative',
        `invalid scan result lufs=${result.lufs} peak=${result.peak} ext=${ext}`);
      return undefined;
    }
    const outcome: LoudnessScanOutcome = new LoudnessScanOutcome();
    outcome.gainDb = gainDb;
    outcome.peak = result.peak;
    outcome.source = LOUDNESS_NATIVE_SOURCE;
    outcome.lufs = result.lufs;
    outcome.scanMs = Number.isFinite(result.scanMs) && result.scanMs > 0 ? result.scanMs : 0;
    outcome.durationMs = Number.isFinite(result.durationMs) && result.durationMs > 0 ? result.durationMs : 0;
    const speed: string = outcome.scanMs > 0 && outcome.durationMs > 0
      ? (outcome.durationMs / outcome.scanMs).toFixed(1) : '0';
    Logger.info('LoudnessNative',
      `scan ok ext=${ext} lufs=${outcome.lufs.toFixed(2)} gain=${outcome.gainDb}dB ` +
        `peak=${outcome.peak.toFixed(3)} sr=${result.sampleRate} ch=${result.channels} ` +
        `scanMs=${outcome.scanMs} durationMs=${outcome.durationMs} speed=${speed}x`);
    return outcome;
  } catch (error) {
    const err = error as BusinessError;
    Logger.warn('LoudnessNative', `scan error: ${err.code} ${err.message}`);
    return undefined;
  }
}
