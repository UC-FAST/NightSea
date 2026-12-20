import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from './Logger';
import { localPathOrEmpty } from './PathKey';

export function fileExists(path: string): boolean {
  if (path.length === 0) {
    return false;
  }
  try {
    return fileIo.accessSync(path);
  } catch (err) {
    return false;
  }
}

export function removeFile(path: string, logFailure: boolean = true): void {
  if (path.length === 0) {
    return;
  }
  try {
    if (fileIo.accessSync(path)) {
      fileIo.unlinkSync(path);
    }
  } catch (err) {
    if (logFailure) {
      Logger.warn('Storage', `remove file failed: ${(err as BusinessError).message}`);
    }
  }
}

export function removeFileQuiet(path: string): void {
  removeFile(path, false);
}

export function ensureDir(path: string): void {
  try {
    if (!fileIo.accessSync(path)) {
      fileIo.mkdirSync(path, true);
    }
  } catch (err) {
    Logger.error('Storage', `mkdir failed: ${(err as BusinessError).message}`);
  }
}

/** 只读打开文件：URI 直接打开失败时退回解析出的本地路径。 */
export function openReadOnly(path: string): fileIo.File {
  let lastError: Error = new Error('open read only failed');
  try {
    return fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
  } catch (err) {
    lastError = new Error((err as BusinessError).message);
  }
  const localPath: string = localPathOrEmpty(path);
  if (localPath.length > 0 && localPath !== path) {
    try {
      return fileIo.openSync(localPath, fileIo.OpenMode.READ_ONLY);
    } catch (err) {
      lastError = new Error((err as BusinessError).message);
    }
  }
  throw lastError;
}

/** 依次尝试候选路径的只读打开；全部失败时抛出最后一个错误。 */
export function openReadOnlyCandidates(candidates: string[]): fileIo.File {
  let lastError: Error = new Error('open read only failed');
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < candidates.length; i++) {
    const candidate: string = candidates[i];
    if (candidate.length === 0 || seen.has(candidate)) {
      continue;
    }
    seen.add(candidate);
    try {
      return openReadOnly(candidate);
    } catch (err) {
      lastError = new Error((err as BusinessError).message);
    }
  }
  throw lastError;
}
