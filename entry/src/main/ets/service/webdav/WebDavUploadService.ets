import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { Song } from '../../model/Song';
import { WebDavError, WebDavErrorKind } from '../../model/WebDavConnection';
import { SongSourceService } from '../SongSourceService';
import { WebDavClient } from './WebDavClient';
import {
  joinWebDavRemotePath,
  uniqueWebDavUploadName,
  webDavUploadContentType,
  webDavUploadSourceName
} from './WebDavUploadRules';

export class WebDavUploadRequest {
  client: WebDavClient | undefined = undefined;
  songs: Song[] = [];
  destinationPath: string = '/';
  existingNames: Set<string> = new Set<string>();
  isCancelled: () => boolean = (): boolean => false;
  onEntryStart: (song: Song, index: number, total: number) => void = (): void => {};
  onProgress: (sent: number, total: number) => void = (): void => {};
  onEntryDone: (song: Song, succeeded: boolean) => void = (): void => {};
}

export class WebDavUploadResult {
  succeeded: number = 0;
  failed: number = 0;
  uploadedPaths: string[] = [];
  cancelledAt: number = -1;
  lastError: Object | undefined = undefined;
}

/** 单次 WebDAV 批次上传：读取本地音频并逐个 PUT；不触碰 UI 状态。 */
export class WebDavUploadService {
  async upload(request: WebDavUploadRequest): Promise<WebDavUploadResult> {
    const result: WebDavUploadResult = new WebDavUploadResult();
    const client: WebDavClient | undefined = request.client;
    if (client === undefined) {
      return result;
    }
    const total: number = request.songs.length;
    for (let i = 0; i < total; i++) {
      if (request.isCancelled()) {
        result.cancelledAt = i;
        break;
      }
      const song: Song = request.songs[i];
      request.onEntryStart(song, i, total);
      try {
        const buffer: ArrayBuffer | undefined = await this.readSongBytes(song);
        if (buffer === undefined) {
          result.failed++;
          result.lastError = new Error('read local audio failed');
          request.onEntryDone(song, false);
          continue;
        }
        const safeName: string = webDavUploadSourceName(song);
        const remoteName: string = uniqueWebDavUploadName(safeName, request.existingNames);
        request.existingNames.add(remoteName.toLowerCase());
        const remotePath: string = joinWebDavRemotePath(request.destinationPath, remoteName);
        await client.put(remotePath, buffer, webDavUploadContentType(remoteName),
          (sent: number, totalBytes: number): void => {
            request.onProgress(sent, totalBytes);
          },
          request.isCancelled);
        result.succeeded++;
        result.uploadedPaths.push(remotePath);
        request.onEntryDone(song, true);
      } catch (err) {
        if (err instanceof WebDavError && err.kind === WebDavErrorKind.CANCELLED) {
          result.cancelledAt = i;
          break;
        }
        result.failed++;
        result.lastError = err;
        request.onEntryDone(song, false);
        Logger.warn('WebDav', `upload failed at index ${i}`);
      }
    }
    return result;
  }

  /** 读取整首音频为 ArrayBuffer；关闭文件句柄，读取失败返回 undefined。 */
  private async readSongBytes(song: Song): Promise<ArrayBuffer | undefined> {
    let file: fileIo.File | undefined = undefined;
    try {
      await SongSourceService.ensureAccess(song);
      file = SongSourceService.openReadOnly(song);
      const stat: fileIo.Stat = fileIo.statSync(file.fd);
      if (stat.size <= 0) {
        return undefined;
      }
      const buffer: ArrayBuffer = new ArrayBuffer(stat.size);
      const readLen: number = fileIo.readSync(file.fd, buffer);
      if (readLen !== stat.size) {
        return undefined;
      }
      return buffer;
    } catch (err) {
      Logger.warn('WebDav', `read upload file failed: ${(err as BusinessError).message}`);
      return undefined;
    } finally {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (err) { // silent-ok: 关闭上传文件句柄失败不影响已读取结果
        }
      }
    }
  }
}
