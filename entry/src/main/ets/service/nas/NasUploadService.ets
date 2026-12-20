import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { delay } from '../../common/Delay';
import { Logger } from '../../common/Logger';
import { Song } from '../../model/Song';
import { NasError, NasErrorKind } from '../../model/NasConnection';
import { SongSourceService } from '../SongSourceService';
import { NasClient } from './NasClient';
import { nasErrorKindForCode } from './NasErrorMapping';
import {
  joinNasRemotePath,
  uniqueNasUploadName,
  nasUploadContentType,
  nasUploadSourceName,
  nasUploadTempName
} from './NasUploadRules';
import {
  MAX_NAS_UPLOAD_RETRIES,
  shouldRetryNasUpload,
  nasUploadRetryDelayMs
} from './NasUploadRetryRules';

export class NasUploadRequest {
  client: NasClient | undefined = undefined;
  songs: Song[] = [];
  destinationPath: string = '/';
  existingNames: Set<string> = new Set<string>();
  isCancelled: () => boolean = (): boolean => false;
  onEntryStart: (song: Song, index: number, total: number) => void = (): void => {};
  onProgress: (sent: number, total: number) => void = (): void => {};
  onEntryDone: (song: Song, succeeded: boolean) => void = (): void => {};
}

export class NasUploadResult {
  succeeded: number = 0;
  failed: number = 0;
  uploadedPaths: string[] = [];
  cancelledAt: number = -1;
  lastError: Object | undefined = undefined;
  /** 遇到认证错误时中止批次的歌曲索引；-1 表示未发生认证中止。 */
  authFailedIndex: number = -1;
}

/** 单次 NAS（WebDAV/SMB/DLNA 支持协议）批次上传：读取本地音频并逐个写入；不触碰 UI 状态。 */
export class NasUploadService {
  private tempSequence: number = 0;

  /** 每次尝试使用独立临时路径：取消失败清理不会误删重试中的文件。 */
  private nextTempPath(destinationPath: string, attempt: number): string {
    this.tempSequence++;
    const randomPart: number = Math.floor(Math.random() * 46656);
    const seed: string = `${Date.now().toString(36)}-${attempt}-${this.tempSequence.toString(36)}-${randomPart.toString(36)}`;
    return joinNasRemotePath(destinationPath, nasUploadTempName(seed));
  }

  async upload(request: NasUploadRequest): Promise<NasUploadResult> {
    const result: NasUploadResult = new NasUploadResult();
    const client: NasClient | undefined = request.client;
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
      const safeName: string = nasUploadSourceName(song);
      const remoteName: string = uniqueNasUploadName(safeName, request.existingNames);
      request.existingNames.add(remoteName.toLowerCase());
      const remotePath: string = joinNasRemotePath(request.destinationPath, remoteName);
      const contentType: string = nasUploadContentType(remoteName);
      let succeeded: boolean = false;
      let cancelledSong: boolean = false;
      let authFailedSong: boolean = false;
      let lastError: Object | undefined = undefined;
      for (let attempt = 0; ; attempt++) {
        if (request.isCancelled()) {
          cancelledSong = true;
          break;
        }
        let file: fileIo.File | undefined = undefined;
        let retry: boolean = false;
        try {
          await SongSourceService.ensureAccess(song);
          file = SongSourceService.openReadOnly(song);
          const stat: fileIo.Stat = fileIo.statSync(file.fd);
          if (stat.size <= 0) {
            lastError = new Error('read local audio failed');
            break;
          }
          if (attempt > 0) {
            request.onProgress(0, stat.size);
          }
          const tempPath: string = this.nextTempPath(request.destinationPath, attempt);
          await client.putFile(tempPath, file, stat.size, contentType,
            (sent: number, totalBytes: number): void => {
              request.onProgress(sent, totalBytes);
            },
            request.isCancelled);
          if (request.isCancelled()) {
            client.scheduleDeleteRemoteFile(tempPath);
            cancelledSong = true;
          } else {
            try {
              await client.moveFile(tempPath, remotePath);
              succeeded = true;
            } catch (moveErr) {
              client.scheduleDeleteRemoteFile(tempPath);
              if (moveErr instanceof NasError) {
                throw moveErr;
              }
              const error: BusinessError = moveErr as BusinessError;
              throw new NasError(nasErrorKindForCode(error.code), error.message);
            }
          }
        } catch (err) {
          if (err instanceof NasError && err.kind === NasErrorKind.CANCELLED) {
            cancelledSong = true;
          } else if (err instanceof NasError && err.kind === NasErrorKind.AUTH) {
            lastError = err;
            authFailedSong = true;
          } else {
            lastError = err;
            if (err instanceof NasError &&
              shouldRetryNasUpload(err.kind, attempt, MAX_NAS_UPLOAD_RETRIES) &&
              !request.isCancelled()) {
              retry = true;
            }
          }
        } finally {
          if (file !== undefined) {
            try {
              fileIo.closeSync(file);
            } catch (err) { // silent-ok: 关闭上传文件句柄失败不影响上传结果
            }
          }
        }
        if (succeeded || cancelledSong || authFailedSong || !retry) {
          break;
        }
        const stillActive: boolean = await this.waitForRetry(
          nasUploadRetryDelayMs(attempt), request.isCancelled);
        if (!stillActive) {
          cancelledSong = true;
          break;
        }
      }
      if (authFailedSong) {
        request.onEntryDone(song, false);
        result.lastError = lastError !== undefined ? lastError : new NasError(NasErrorKind.AUTH, 'auth failed');
        result.authFailedIndex = i;
        break;
      }
      if (cancelledSong) {
        result.cancelledAt = i;
        break;
      }
      if (succeeded) {
        result.succeeded++;
        result.uploadedPaths.push(remotePath);
        request.onEntryDone(song, true);
      } else {
        result.failed++;
        result.lastError = lastError !== undefined ? lastError : new Error('upload failed');
        request.onEntryDone(song, false);
        Logger.warn('Nas', `upload failed at index ${i}`);
      }
    }
    return result;
  }

  /** 重试退避等待，期间按短间隔检查取消，避免取消后仍等待完整退避时间。 */
  private async waitForRetry(ms: number, isCancelled: () => boolean): Promise<boolean> {
    const deadline: number = Date.now() + ms;
    while (Date.now() < deadline) {
      if (isCancelled()) {
        return false;
      }
      const remaining: number = deadline - Date.now();
      await delay(Math.min(100, remaining));
    }
    return !isCancelled();
  }
}
