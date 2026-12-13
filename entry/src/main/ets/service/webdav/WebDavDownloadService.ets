import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { ensureDir } from '../../common/FileUtil';
import { guessAudioExtension } from '../../common/WebDavPath';
import { webDavStableFileKey } from '../../common/WebDavDedup';
import { ImportSource } from '../../model/ImportSource';
import {
  WebDavConnection,
  WebDavEntry,
  WebDavError,
  WebDavErrorKind
} from '../../model/WebDavConnection';
import { WebDavClient } from './WebDavClient';
import { buildWebDavImportSource } from './WebDavImportRules';

export class WebDavDownloadRequest {
  connection: WebDavConnection = new WebDavConnection();
  client: WebDavClient | undefined = undefined;
  entries: WebDavEntry[] = [];
  existingKeys: Set<string> = new Set<string>();
  tempDir: string = '';
  isCancelled: () => boolean = (): boolean => false;
  onEntryReset: () => void = (): void => {};
  onEntryStart: (entry: WebDavEntry) => void = (): void => {};
  onProgress: (entry: WebDavEntry, received: number, total: number) => void = (): void => {};
  onTempFile: (path: string) => void = (): void => {};
}

export class WebDavDownloadResult {
  sources: ImportSource[] = [];
  downloadedPaths: string[] = [];
  tempFiles: string[] = [];
  skipped: number = 0;
  failed: number = 0;
  cancelledAt: number = -1;
  lastError: Object | undefined = undefined;
}

/** 单次 WebDAV 批次下载；只做网络与临时文件，不触碰 UI 状态。 */
export class WebDavDownloadService {
  async download(request: WebDavDownloadRequest): Promise<WebDavDownloadResult> {
    const result: WebDavDownloadResult = new WebDavDownloadResult();
    const client: WebDavClient | undefined = request.client;
    if (client === undefined) {
      return result;
    }
    for (let i = 0; i < request.entries.length; i++) {
      if (request.isCancelled()) {
        result.cancelledAt = i;
        break;
      }
      const entry: WebDavEntry = request.entries[i];
      request.onEntryReset();
      const entryKey: string = webDavStableFileKey(request.connection, request.connection.basePath, entry.path);
      if (request.existingKeys.has(entryKey)) {
        result.skipped++;
        continue;
      }
      const extension: string = guessAudioExtension(entry.name, entry.mimeType);
      const tempPath: string = `${request.tempDir}/${util.generateRandomUUID()}.${extension}`;
      request.onEntryStart(entry);
      try {
        ensureDir(request.tempDir);
        await client.download(entry, tempPath,
          (received: number, total: number): void => {
            request.onProgress(entry, received, total);
          },
          (): boolean => request.isCancelled());
        result.sources.push(buildWebDavImportSource(request.connection, entry, tempPath));
        result.downloadedPaths.push(entry.path);
        result.tempFiles.push(tempPath);
        request.onTempFile(tempPath);
      } catch (err) {
        if (err instanceof WebDavError && err.kind === WebDavErrorKind.CANCELLED) {
          result.cancelledAt = i;
          break;
        }
        result.failed++;
        result.lastError = err;
        Logger.warn('WebDav', `download skipped: ${entry.path}`);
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
        try {
          fileIo.unlinkSync(`${tempDir}/${names[i]}`);
        } catch (err) { // silent-ok: 清理单个残留文件失败不影响启动
        }
      }
    } catch (err) {
      Logger.warn('WebDav', `cleanup temp failed: ${(err as BusinessError).message}`);
    }
  }

  deleteFiles(paths: string[]): void {
    for (let i = 0; i < paths.length; i++) {
      try {
        if (fileIo.accessSync(paths[i])) {
          fileIo.unlinkSync(paths[i]);
        }
      } catch (err) { // silent-ok: 清理下载临时文件失败不影响结果
      }
    }
  }
}
