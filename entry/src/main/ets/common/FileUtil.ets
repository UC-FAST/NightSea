import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from './Logger';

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
      Logger.warn('Cache', `remove file failed: ${(err as BusinessError).message}`);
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
    Logger.error('Cache', `mkdir failed: ${(err as BusinessError).message}`);
  }
}
