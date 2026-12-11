import { http } from '@kit.NetworkKit';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { WebDavError, WebDavErrorKind } from '../../model/WebDavConnection';

const CONNECT_TIMEOUT_MS: number = 20000;
const READ_TIMEOUT_MS: number = 120000;

function deleteQuietly(path: string): void {
  try {
    if (fileIo.accessSync(path)) {
      fileIo.unlinkSync(path);
    }
  } catch (err) { // silent-ok: 删除半文件失败不覆盖原始错误
  }
}

function mapHttpStatus(status: number): WebDavErrorKind {
  if (status === 401 || status === 403) {
    return WebDavErrorKind.AUTH;
  }
  if (status === 404) {
    return WebDavErrorKind.NOT_FOUND;
  }
  if (status === 405 || status === 501) {
    return WebDavErrorKind.UNSUPPORTED;
  }
  return WebDavErrorKind.PROTOCOL;
}

/** 流式 HTTP 下载；WebDAV 与后续协议共用，调用方负责提供临时文件路径。 */
export class HttpDownloader {
  static async download(url: string, destPath: string, headers: Record<string, string>,
    allowSelfSigned: boolean, onProgress: (received: number, total: number) => void,
    isCancelled: () => boolean): Promise<number> {
    const request: http.HttpRequest = http.createHttp();
    let file: fileIo.File | undefined = undefined;
    let received: number = 0;
    let writeErrorMessage: string = '';
    let cancelled: boolean = false;
    let lastProgressAt: number = 0;

    try {
      const target: fileIo.File = fileIo.openSync(destPath,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      file = target;
      request.on('dataReceive', (data: ArrayBuffer) => {
        if (cancelled || writeErrorMessage.length > 0) {
          return;
        }
        if (isCancelled()) {
          cancelled = true;
          request.destroy();
          return;
        }
        try {
          const bytes: Uint8Array = new Uint8Array(data);
          let offset: number = 0;
          while (offset < bytes.length) {
            const written: number = fileIo.writeSync(target.fd, data.slice(offset));
            if (written <= 0) {
              throw new Error('write returned 0');
            }
            offset += written;
          }
          received += bytes.length;
        } catch (err) {
          writeErrorMessage = (err as BusinessError).message;
          request.destroy();
        }
      });
      request.on('dataReceiveProgress', (info: http.DataReceiveProgressInfo) => {
        const now: number = Date.now();
        if (now - lastProgressAt < 100) {
          return;
        }
        lastProgressAt = now;
        onProgress(info.receiveSize, info.totalSize);
      });

      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        header: headers,
        connectTimeout: CONNECT_TIMEOUT_MS,
        readTimeout: READ_TIMEOUT_MS,
        usingCache: false
      };
      if (allowSelfSigned) {
        options.remoteValidation = 'skip';
      }
      const status: number = await request.requestInStream(url, options);
      if (cancelled || isCancelled()) {
        throw new WebDavError(WebDavErrorKind.CANCELLED, 'download cancelled');
      }
      if (writeErrorMessage.length > 0) {
        throw new WebDavError(WebDavErrorKind.IO, writeErrorMessage);
      }
      if (status !== 200) {
        throw new WebDavError(mapHttpStatus(status), `http ${status}`);
      }
      if (received <= 0) {
        throw new WebDavError(WebDavErrorKind.PROTOCOL, 'empty response');
      }
      onProgress(received, received);
      return received;
    } catch (err) {
      deleteQuietly(destPath);
      if (err instanceof WebDavError) {
        throw err;
      }
      if (cancelled || isCancelled()) {
        throw new WebDavError(WebDavErrorKind.CANCELLED, 'download cancelled');
      }
      const error: BusinessError = err as BusinessError;
      Logger.warn('WebDav', `download failed: ${error.code} ${error.message}`);
      if (error.code === 2300060) {
        throw new WebDavError(WebDavErrorKind.AUTH, error.message);
      }
      throw new WebDavError(WebDavErrorKind.NETWORK, error.message);
    } finally {
      try {
        request.off('dataReceive');
        request.off('dataReceiveProgress');
      } catch (err) { // silent-ok: 解绑监听失败不影响结果
      }
      request.destroy();
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (err) { // silent-ok: 关闭下载文件失败不影响结果
        }
      }
    }
  }
}
