import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import {
  buildWebDavBaseUrl,
  buildWebDavUrl,
  normalizeRemotePath
} from '../../common/WebDavPath';
import { WebDavConnection, WebDavEntry, WebDavError, WebDavErrorKind } from '../../model/WebDavConnection';
import { buildPropfindBody, parseWebDavMultiStatus } from './WebDavXml';
import { webDavErrorKindForCode, webDavErrorKindForHttpStatus } from './WebDavErrorMapping';
import { HttpDownloader } from './HttpDownloader';
import { WebDavStreamSource } from './WebDavStreamSource';
import { WebDavPutSocket } from './WebDavPutSocket';

const CONNECT_TIMEOUT_MS: number = 15000;
const READ_TIMEOUT_MS: number = 30000;
const UPLOAD_READ_TIMEOUT_MS: number = 120000;
const UPLOAD_SOCKET_CHUNK_BYTES: number = 64 * 1024;

/** 单连接 WebDAV 客户端；密码只在内存中使用，不写日志。 */
export class WebDavClient {
  private connection: WebDavConnection;
  private password: string;
  private baseAuth: string = '';
  /** 当前在途的 PROPFIND/MKCOL 请求；close() 时用于中止网络等待。 */
  private activeRequest: http.HttpRequest | undefined = undefined;
  /** 当前在途 PUT 套接字的取消回调：close() 时调用以真正断开连接。 */
  private activePutAbort: (() => void) | undefined = undefined;
  private closed: boolean = false;

  constructor(connection: WebDavConnection, password: string) {
    this.connection = connection;
    this.password = password;
    this.baseAuth = WebDavClient.buildBasicAuth(connection.username, password);
  }

  private static buildBasicAuth(username: string, password: string): string {
    if (username.length === 0) {
      return '';
    }
    try {
      const bytes: Uint8Array = new util.TextEncoder().encodeInto(`${username}:${password}`);
      const encoded: string = new util.Base64Helper().encodeToStringSync(bytes);
      return `Basic ${encoded}`;
    } catch (err) {
      Logger.warn('WebDav', 'build basic auth failed');
      return '';
    }
  }

  private headers(depth: number): Record<string, string> {
    const headers: Record<string, string> = {
      'Depth': `${depth}`,
      'Content-Type': 'application/xml; charset=utf-8'
    };
    if (this.baseAuth.length > 0) {
      headers['Authorization'] = this.baseAuth;
    }
    return headers;
  }

  private async propfind(path: string, depth: number): Promise<string> {
    if (this.closed) {
      throw new WebDavError(WebDavErrorKind.CANCELLED, 'client closed');
    }
    const request: http.HttpRequest = http.createHttp();
    this.activeRequest = request;
    try {
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.POST,
        customMethod: 'PROPFIND',
        header: this.headers(depth),
        extraData: buildPropfindBody(),
        connectTimeout: CONNECT_TIMEOUT_MS,
        readTimeout: READ_TIMEOUT_MS,
        expectDataType: http.HttpDataType.STRING
      };
      if (this.connection.allowSelfSigned) {
        options.remoteValidation = 'skip';
      }
      const response: http.HttpResponse =
        await request.request(buildWebDavUrl(this.connection, path, true), options);
      if (this.closed) {
        throw new WebDavError(WebDavErrorKind.CANCELLED, 'client closed');
      }
      const status: number = response.responseCode;
      if (status !== 207 && status !== 200) {
        throw new WebDavError(webDavErrorKindForHttpStatus(status), `http ${status}`);
      }
      if (typeof response.result !== 'string') {
        throw new WebDavError(WebDavErrorKind.PROTOCOL, 'non-text propfind response');
      }
      return response.result as string;
    } catch (err) {
      if (this.closed) {
        throw new WebDavError(WebDavErrorKind.CANCELLED, 'client closed');
      }
      if (err instanceof WebDavError) {
        throw err;
      }
      const error: BusinessError = err as BusinessError;
      Logger.warn('WebDav', `propfind failed: ${error.code} ${error.message}`);
      throw new WebDavError(webDavErrorKindForCode(error.code), error.message);
    } finally {
      if (this.activeRequest === request) {
        this.activeRequest = undefined;
        request.destroy();
      }
    }
  }

  /** 连接测试：rootPath 必须返回一个 Multi-Status 文档。 */
  async connect(): Promise<void> {
    const body: string = await this.propfind('/', 0);
    if (body.indexOf('multistatus') < 0) {
      throw new WebDavError(WebDavErrorKind.UNSUPPORTED, 'not a webdav multistatus');
    }
  }

  async list(path: string): Promise<WebDavEntry[]> {
    const normalized: string = normalizeRemotePath(path);
    const body: string = await this.propfind(normalized, 1);
    return parseWebDavMultiStatus(body, buildWebDavBaseUrl(this.connection), normalized);
  }

  async download(entry: WebDavEntry, destPath: string,
    onProgress: (received: number, total: number) => void,
    isCancelled: () => boolean): Promise<number> {
    const url: string = buildWebDavUrl(this.connection, entry.path, false);
    const headers: Record<string, string> = {};
    if (this.baseAuth.length > 0) {
      headers['Authorization'] = this.baseAuth;
    }
    return HttpDownloader.download(url, destPath, headers, this.connection.allowSelfSigned,
      onProgress, isCancelled);
  }

  /** 构造 PUT 请求头（目标路径已由 buildWebDavUrl 完成编码）。 */
  private buildPutHeader(remotePath: string, contentType: string, contentLength: number): string {
    const url: string = buildWebDavUrl(this.connection, remotePath, false);
    const schemeEnd: number = url.indexOf('://');
    const authorityStart: number = schemeEnd >= 0 ? schemeEnd + 3 : 0;
    const pathStart: number = url.indexOf('/', authorityStart);
    const authority: string = pathStart >= 0
      ? url.substring(authorityStart, pathStart)
      : url.substring(authorityStart);
    const target: string = pathStart >= 0 ? url.substring(pathStart) : '/';
    let header: string = `PUT ${target} HTTP/1.1\r\n`;
    header += `Host: ${authority}\r\n`;
    header += 'Connection: close\r\n';
    if (this.baseAuth.length > 0) {
      header += `Authorization: ${this.baseAuth}\r\n`;
    }
    header += `Content-Type: ${contentType}\r\n`;
    header += `Content-Length: ${contentLength}\r\n`;
    header += '\r\n';
    return header;
  }

  private static parseStatusCode(bytes: number[]): number {
    if (bytes.length < 12) {
      return -1;
    }
    const h: number = bytes[9] - 48;
    const t: number = bytes[10] - 48;
    const u: number = bytes[11] - 48;
    if (h < 0 || h > 9 || t < 0 || t > 9 || u < 0 || u > 9) {
      return -1;
    }
    const code: number = h * 100 + t * 10 + u;
    return code >= 100 && code <= 599 ? code : -1;
  }

  /**
   * 原始 PUT 上传一个文件；使用 TCP/TLS 套接字分块发送，取消时 close() 可真正断开连接。
   * 每次调用前由调用方读入完整二进制内容。
   */
  async put(remotePath: string, data: ArrayBuffer, contentType: string,
    onProgress: (sent: number, total: number) => void,
    isCancelled: () => boolean): Promise<void> {
    if (this.closed || isCancelled()) {
      throw new WebDavError(WebDavErrorKind.CANCELLED, 'put cancelled');
    }
    const socketPut: WebDavPutSocket = new WebDavPutSocket(
      this.connection.host, this.connection.port, this.connection.useTls, this.connection.allowSelfSigned);
    let aborted: boolean = false;
    let statusSettled: boolean = false;
    let statusResolve: (outcome: number | WebDavError) => void = (_outcome: number | WebDavError): void => {};
    const responsePromise: Promise<number | WebDavError> = new Promise<number | WebDavError>(
      (resolve: (value: number | WebDavError) => void): void => {
        statusResolve = resolve;
      });
    const settleStatus: (status: number) => void = (status: number): void => {
      if (statusSettled) {
        return;
      }
      statusSettled = true;
      statusResolve(status);
    };
    const failStatus: (error: WebDavError) => void = (error: WebDavError): void => {
      if (statusSettled) {
        return;
      }
      statusSettled = true;
      statusResolve(error);
    };
    const abort: () => void = (): void => {
      aborted = true;
      socketPut.close();
      failStatus(new WebDavError(WebDavErrorKind.CANCELLED, 'put cancelled'));
    };
    this.activePutAbort = abort;
    let timer: number = -1;
    try {
      await socketPut.connect();
      if (this.closed || isCancelled() || aborted) {
        throw new WebDavError(WebDavErrorKind.CANCELLED, 'put cancelled');
      }
      const statusLine: number[] = [];
      socketPut.onMessage((message: ArrayBuffer): void => {
        if (statusSettled) {
          return;
        }
        const bytes: Uint8Array = new Uint8Array(message);
        for (let i = 0; i < bytes.length; i++) {
          statusLine.push(bytes[i]);
          const length: number = statusLine.length;
          if (length >= 2 && statusLine[length - 2] === 13 && statusLine[length - 1] === 10) {
            const code: number = WebDavClient.parseStatusCode(statusLine);
            if (code > 0) {
              settleStatus(code);
            } else {
              failStatus(new WebDavError(WebDavErrorKind.PROTOCOL, 'invalid put status line'));
            }
            return;
          }
          if (length >= 4096) {
            failStatus(new WebDavError(WebDavErrorKind.PROTOCOL, 'put status line too long'));
            return;
          }
        }
      });
      socketPut.onError((error: BusinessError): void => {
        failStatus(new WebDavError(webDavErrorKindForCode(error.code), error.message));
      });
      socketPut.onClose((): void => {
        if (!statusSettled) {
          failStatus(new WebDavError(WebDavErrorKind.NETWORK, 'put connection closed'));
        }
      });
      await socketPut.sendText(this.buildPutHeader(remotePath, contentType, data.byteLength));
      const total: number = data.byteLength;
      let sent: number = 0;
      while (sent < total) {
        if (this.closed || isCancelled() || aborted) {
          throw new WebDavError(WebDavErrorKind.CANCELLED, 'put cancelled');
        }
        const end: number = Math.min(total, sent + UPLOAD_SOCKET_CHUNK_BYTES);
        const chunk: ArrayBuffer = data.slice(sent, end);
        await socketPut.sendBinary(chunk);
        if (this.closed || isCancelled() || aborted) {
          throw new WebDavError(WebDavErrorKind.CANCELLED, 'put cancelled');
        }
        sent = end;
        onProgress(sent, total);
      }
      if (timer < 0 && !statusSettled) {
        timer = setTimeout((): void => {
          timer = -1;
          failStatus(new WebDavError(WebDavErrorKind.TIMEOUT, 'put response timeout'));
          socketPut.close();
        }, UPLOAD_READ_TIMEOUT_MS);
      }
      const outcome: number | WebDavError = await responsePromise;
      if (this.closed || isCancelled() || aborted) {
        throw new WebDavError(WebDavErrorKind.CANCELLED, 'put cancelled');
      }
      if (outcome instanceof WebDavError) {
        throw outcome;
      }
      const status: number = outcome;
      if (status !== 200 && status !== 201 && status !== 204) {
        throw new WebDavError(webDavErrorKindForHttpStatus(status), `http ${status}`);
      }
      onProgress(total, total);
    } catch (err) {
      if (this.closed || isCancelled() || aborted) {
        throw new WebDavError(WebDavErrorKind.CANCELLED, 'put cancelled');
      }
      if (err instanceof WebDavError) {
        throw err;
      }
      const error: BusinessError = err as BusinessError;
      Logger.warn('WebDav', `put failed: ${error.code} ${error.message}`);
      throw new WebDavError(webDavErrorKindForCode(error.code), error.message);
    } finally {
      if (timer >= 0) {
        clearTimeout(timer);
        timer = -1;
      }
      if (this.activePutAbort === abort) {
        this.activePutAbort = undefined;
      }
      socketPut.close();
    }
  }

  /** MKCOL 新建远端目录；返回 false 表示目录已存在。 */
  async createDirectory(remotePath: string): Promise<boolean> {
    if (this.closed) {
      throw new WebDavError(WebDavErrorKind.CANCELLED, 'client closed');
    }
    const request: http.HttpRequest = http.createHttp();
    this.activeRequest = request;
    try {
      const headers: Record<string, string> = { 'Depth': '0' };
      if (this.baseAuth.length > 0) {
        headers['Authorization'] = this.baseAuth;
      }
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.POST,
        customMethod: 'MKCOL',
        header: headers,
        connectTimeout: CONNECT_TIMEOUT_MS,
        readTimeout: READ_TIMEOUT_MS,
        expectDataType: http.HttpDataType.STRING
      };
      if (this.connection.allowSelfSigned) {
        options.remoteValidation = 'skip';
      }
      const response: http.HttpResponse =
        await request.request(buildWebDavUrl(this.connection, remotePath, true), options);
      if (this.closed) {
        throw new WebDavError(WebDavErrorKind.CANCELLED, 'client closed');
      }
      const status: number = response.responseCode;
      if (status === 200 || status === 201) {
        return true;
      }
      if (status === 405) {
        return false;
      }
      throw new WebDavError(webDavErrorKindForHttpStatus(status), `http ${status}`);
    } catch (err) {
      if (this.closed) {
        throw new WebDavError(WebDavErrorKind.CANCELLED, 'client closed');
      }
      if (err instanceof WebDavError) {
        throw err;
      }
      const error: BusinessError = err as BusinessError;
      Logger.warn('WebDav', `mkcol failed: ${error.code} ${error.message}`);
      throw new WebDavError(webDavErrorKindForCode(error.code), error.message);
    } finally {
      if (this.activeRequest === request) {
        this.activeRequest = undefined;
        request.destroy();
      }
    }
  }

  /** 构造远端音频流地址与 Basic Auth 请求头；不发起网络请求。 */
  streamSource(remotePath: string): WebDavStreamSource {
    const source: WebDavStreamSource = new WebDavStreamSource();
    source.url = buildWebDavUrl(this.connection, remotePath, false);
    source.allowSelfSigned = this.connection.allowSelfSigned;
    if (this.baseAuth.length > 0) {
      source.headers['Authorization'] = this.baseAuth;
    }
    return source;
  }

  close(): void {
    this.closed = true;
    const request: http.HttpRequest | undefined = this.activeRequest;
    this.activeRequest = undefined;
    if (request !== undefined) {
      try {
        request.destroy();
      } catch (err) { // silent-ok: 请求可能已自行结束并销毁
      }
    }
    const abortPut: (() => void) | undefined = this.activePutAbort;
    this.activePutAbort = undefined;
    if (abortPut !== undefined) {
      abortPut();
    }
  }
}
