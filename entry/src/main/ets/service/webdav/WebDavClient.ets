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
import { webDavErrorKindForCode } from './WebDavErrorMapping';
import { HttpDownloader } from './HttpDownloader';
import { WebDavStreamSource } from './WebDavStreamSource';

const CONNECT_TIMEOUT_MS: number = 15000;
const READ_TIMEOUT_MS: number = 30000;
const UPLOAD_READ_TIMEOUT_MS: number = 120000;

function errorKindForStatus(status: number): WebDavErrorKind {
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

/** 单连接 WebDAV 客户端；密码只在内存中使用，不写日志。 */
export class WebDavClient {
  private connection: WebDavConnection;
  private password: string;
  private baseAuth: string = '';
  /** 当前在途的 PROPFIND 请求；close() 时用于中止网络等待。 */
  private activeRequest: http.HttpRequest | undefined = undefined;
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
      if (status === 401 || status === 403) {
        throw new WebDavError(WebDavErrorKind.AUTH, `http ${status}`);
      }
      if (status === 404) {
        throw new WebDavError(WebDavErrorKind.NOT_FOUND, `http ${status}`);
      }
      if (status === 405 || status === 501) {
        throw new WebDavError(WebDavErrorKind.UNSUPPORTED, `http ${status}`);
      }
      if (status !== 207 && status !== 200) {
        throw new WebDavError(errorKindForStatus(status), `http ${status}`);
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

  /** 原始 PUT 上传一个文件；每次调用前由调用方读入完整二进制内容。 */
  async put(remotePath: string, data: ArrayBuffer, contentType: string,
    onProgress: (sent: number, total: number) => void,
    isCancelled: () => boolean): Promise<void> {
    if (this.closed || isCancelled()) {
      throw new WebDavError(WebDavErrorKind.CANCELLED, 'put cancelled');
    }
    const request: http.HttpRequest = http.createHttp();
    this.activeRequest = request;
    try {
      request.on('dataSendProgress', (info: http.DataSendProgressInfo): void => {
        if (!this.closed && !isCancelled()) {
          onProgress(info.sendSize, info.totalSize > 0 ? info.totalSize : data.byteLength);
        }
      });
      const headers: Record<string, string> = { 'Content-Type': contentType };
      if (this.baseAuth.length > 0) {
        headers['Authorization'] = this.baseAuth;
      }
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.PUT,
        header: headers,
        extraData: data,
        connectTimeout: CONNECT_TIMEOUT_MS,
        readTimeout: UPLOAD_READ_TIMEOUT_MS,
        expectDataType: http.HttpDataType.STRING
      };
      if (this.connection.allowSelfSigned) {
        options.remoteValidation = 'skip';
      }
      const response: http.HttpResponse =
        await request.request(buildWebDavUrl(this.connection, remotePath, false), options);
      if (this.closed || isCancelled()) {
        throw new WebDavError(WebDavErrorKind.CANCELLED, 'put cancelled');
      }
      const status: number = response.responseCode;
      if (status !== 200 && status !== 201 && status !== 204) {
        throw new WebDavError(errorKindForStatus(status), `http ${status}`);
      }
      onProgress(data.byteLength, data.byteLength);
    } catch (err) {
      if (this.closed || isCancelled()) {
        throw new WebDavError(WebDavErrorKind.CANCELLED, 'put cancelled');
      }
      if (err instanceof WebDavError) {
        throw err;
      }
      const error: BusinessError = err as BusinessError;
      Logger.warn('WebDav', `put failed: ${error.code} ${error.message}`);
      throw new WebDavError(webDavErrorKindForCode(error.code), error.message);
    } finally {
      try {
        request.off('dataSendProgress');
      } catch (err) { // silent-ok: 解绑上传进度监听失败不影响结果
      }
      if (this.activeRequest === request) {
        this.activeRequest = undefined;
        request.destroy();
      }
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
      throw new WebDavError(errorKindForStatus(status), `http ${status}`);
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
  }
}
