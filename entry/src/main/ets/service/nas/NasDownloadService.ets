import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { generateUuid } from '../../common/IdUtil';
import { ensureDir, removeFileQuiet } from '../../common/FileUtil';
import { guessAudioExtension } from '../../common/AudioFormats';
import { nasStableFileKey } from '../../common/NasDedup';
import { ImportSource } from '../../model/ImportSource';
import {
  NasConnection,
  NasEntry,
  NasError,
  NasErrorKind
} from '../../model/NasConnection';
import { NasClient } from './NasClient';
import { buildNasImportSource } from './NasImportRules';

export class NasDownloadRequest {
  connection: NasConnection = new NasConnection();
  client: NasClient | undefined = undefined;
  entries: NasEntry[] = [];
  existingKeys: Set<string> = new Set<string>();
  tempDir: string = '';
  isCancelled: () => boolean = (): boolean => false;
  onEntryReset: () => void = (): void => {};
  onEntryStart: (entry: NasEntry) => void = (): void => {};
  onProgress: (entry: NasEntry, received: number, total: number) => void = (): void => {};
  onEntryDone: (entry: NasEntry, succeeded: boolean) => void = (): void => {};
  onTempFile: (path: string) => void = (): void => {};
}

export class NasDownloadResult {
  sources: ImportSource[] = [];
  downloadedPaths: string[] = [];
  tempFiles: string[] = [];
  skipped: number = 0;
  failed: number = 0;
  cancelledAt: number = -1;
  lastError: Object | undefined = undefined;
}

/** 单次 NAS（WebDAV/SMB/DLNA）批次下载；只做网络与临时文件，不触碰 UI 状态。 */
export class NasDownloadService {
  async download(request: NasDownloadRequest): Promise<NasDownloadResult> {
    const result: NasDownloadResult = new NasDownloadResult();
    const client: NasClient | undefined = request.client;
    if (client === undefined) {
      return result;
    }
    for (let i = 0; i < request.entries.length; i++) {
      if (request.isCancelled()) {
        result.cancelledAt = i;
        break;
      }
      const entry: NasEntry = request.entries[i];
      request.onEntryReset();
      const entryKey: string = nasStableFileKey(request.connection, request.connection.rootPath, entry.path);
      if (request.existingKeys.has(entryKey)) {
        result.skipped++;
        request.onEntryDone(entry, true);
        continue;
      }
      const extension: string = guessAudioExtension(entry.name, entry.mimeType);
      const tempPath: string = `${request.tempDir}/${generateUuid()}.${extension}`;
      request.onEntryStart(entry);
      try {
        ensureDir(request.tempDir);
        await client.download(entry, tempPath,
          (received: number, total: number): void => {
            request.onProgress(entry, received, total);
          },
          (): boolean => request.isCancelled());
        result.sources.push(buildNasImportSource(request.connection, entry, tempPath));
        result.downloadedPaths.push(entry.path);
        result.tempFiles.push(tempPath);
        request.onTempFile(tempPath);
        request.onEntryDone(entry, true);
      } catch (err) {
        if (err instanceof NasError && err.kind === NasErrorKind.CANCELLED) {
          result.cancelledAt = i;
          break;
        }
        result.failed++;
        result.lastError = err;
        request.onEntryDone(entry, false);
        Logger.warn('Nas', `download skipped: ${entry.path}`);
      }
    }
    return result;
  }

  cleanupStale(tempDir: string): void {
    try {
      if (!fileIo.accessSync(tempDir)) {
        return;
      }
      const names: string[] = fileIo.listFileSync(tempDir);
      for (let i = 0; i < names.length; i++) {
        removeFileQuiet(`${tempDir}/${names[i]}`);
      }
    } catch (err) {
      Logger.warn('Nas', `cleanup temp failed: ${(err as BusinessError).message}`);
    }
  }

  deleteFiles(paths: string[]): void {
    for (let i = 0; i < paths.length; i++) {
      removeFileQuiet(paths[i]);
    }
  }
}
