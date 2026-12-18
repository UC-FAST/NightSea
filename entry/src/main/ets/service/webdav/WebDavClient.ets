import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { delay } from '../../common/Delay';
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
import { WebDavRcpPut } from './WebDavRcpPut';
import { scheduleWebDavDeleteUrl } from './WebDavRemoteCleanup';
import {
  isRetryableWebDavMoveStatus,
  MAX_WEBDAV_MOVE_RETRIES,
  webDavMoveRetryDelayMs
} from './WebDavRetryRules';
import { DlnaClient } from '../dlna/DlnaClient';
import { isDlnaConnection } from '../dlna/DlnaConnectionRules';
import { isPlayableDlnaResourceUrl } from '../dlna/DlnaDidlRules';
import { lookupDlnaEntry } from '../dlna/DlnaCatalogCache';

const CONNECT_TIMEOUT_MS: number = 15000;
const READ_TIMEOUT_MS: number = 30000;
const MOVE_TIMEOUT_MS: number = 60000;

/** 单连接 NAS 客户端（WebDAV/DLNA）；密码只在内存中使用，不写日志。 */
export class WebDavClient {
  private connection: WebDavConnection;
  private baseAuth: string = '';
  /** 当前在途的 PROPFIND/MKCOL 请求；close() 时用于中止网络等待。 */
  private activeRequest: http.HttpRequest | undefined = undefined;
  /** 当前在途 PUT；close() 时取消请求并关闭会话以停止底层传输。 */
  private activePut: WebDavRcpPut | undefined = undefined;
  private dlna: DlnaClient | undefined = undefined;
  private closed: boolean = false;

  constructor(connection: WebDavConnection, password: string) {
    this.connection = connection;
    this.baseAuth = WebDavClient.buildBasicAuth(connection.username, password);
    if (isDlnaConnection(connection)) {
      this.dlna = new DlnaClient(connection);
    }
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

  /** 连接测试：WebDAV 验证 rootPath Multi-Status；DLNA 验证 ContentDirectory Browse。 */
  async connect(): Promise<void> {
    if (this.dlna !== undefined) {
      await this.dlna.connect();
      return;
    }
    const body: string = await this.propfind('/', 0);
    if (body.indexOf('multistatus') < 0) {
      throw new WebDavError(WebDavErrorKind.UNSUPPORTED, 'not a webdav multistatus');
    }
  }

  async list(path: string): Promise<WebDavEntry[]> {
    if (this.dlna !== undefined) {
      return this.dlna.list(path);
    }
    const normalized: string = normalizeRemotePath(path);
    const body: string = await this.propfind(normalized, 1);
    return parseWebDavMultiStatus(body, buildWebDavBaseUrl(this.connection), normalized);
  }

  async download(entry: WebDavEntry, destPath: string,
    onProgress: (received: number, total: number) => void,
    isCancelled: () => boolean): Promise<number> {
    if (this.dlna !== undefined) {
      return this.dlna.download(entry, destPath, onProgress, isCancelled);
    }
    const url: string = buildWebDavUrl(this.connection, entry.path, false);
    const headers: Record<string, string> = {};
    if (this.baseAuth.length > 0) {
      headers['Authorization'] = this.baseAuth;
    }
    return HttpDownloader.download(url, destPath, headers, this.connection.allowSelfSigned,
      onProgress, isCancelled);
  }

  /**
   * 流式 PUT 上传一个本地文件；通过 RCP UploadFromFile 读取句柄，完整 URL 支持域名 SNI/证书校验，
   * 取消时中止请求与会话。文件句柄由调用方在 Promise settle 后关闭。
   */
  async putFile(remotePath: string, file: fileIo.File, contentLength: number, contentType: string,
    onProgress: (sent: number, total: number) => void,
    isCancelled: () => boolean): Promise<void> {
    if (this.dlna !== undefined) {
      throw new WebDavError(WebDavErrorKind.UNSUPPORTED, 'dlna does not support upload');
    }
    if (this.closed || isCancelled()) {
      throw new WebDavError(WebDavErrorKind.CANCELLED, 'put cancelled');
    }
    const putClient: WebDavRcpPut = new WebDavRcpPut(this.connection, this.baseAuth);
    this.activePut = putClient;
    try {
      await putClient.putFile(remotePath, file, contentLength, contentType, onProgress, isCancelled);
    } finally {
      if (this.activePut === putClient) {
        this.activePut = undefined;
      }
    }
  }

  /** WebDAV MOVE：把已完整上传的临时文件改名到最终路径（Overwrite: F，不覆盖已有文件）；占用类状态短重试。 */
  async moveFile(sourcePath: string, destPath: string): Promise<void> {
    if (this.dlna !== undefined) {
      throw new WebDavError(WebDavErrorKind.UNSUPPORTED, 'dlna does not support move');
    }
    const sourceUrl: string = buildWebDavUrl(this.connection, sourcePath, false);
    const headers: Record<string, string> = {
      'Destination': buildWebDavUrl(this.connection, destPath, false),
      'Overwrite': 'F'
    };
    if (this.baseAuth.length > 0) {
      headers['Authorization'] = this.baseAuth;
    }
    for (let attempt = 0; ; attempt++) {
      if (this.closed) {
        throw new WebDavError(WebDavErrorKind.CANCELLED, 'client closed');
      }
      const request: http.HttpRequest = http.createHttp();
      this.activeRequest = request;
      try {
        const options: http.HttpRequestOptions = {
          method: http.RequestMethod.POST,
          customMethod: 'MOVE',
          header: headers,
          connectTimeout: CONNECT_TIMEOUT_MS,
          readTimeout: MOVE_TIMEOUT_MS,
          expectDataType: http.HttpDataType.STRING
        };
        if (this.connection.allowSelfSigned) {
          options.remoteValidation = 'skip';
        }
        const response: http.HttpResponse = await request.request(sourceUrl, options);
        if (this.closed) {
          throw new WebDavError(WebDavErrorKind.CANCELLED, 'client closed');
        }
        const status: number = response.responseCode;
        if (status === 200 || status === 201 || status === 204) {
          return;
        }
        if (!isRetryableWebDavMoveStatus(status) || attempt >= MAX_WEBDAV_MOVE_RETRIES) {
          Logger.warn('WebDav', `move failed: http ${status}`);
          throw new WebDavError(webDavErrorKindForHttpStatus(status), `move http ${status}`);
        }
      } catch (err) {
        if (this.closed) {
          throw new WebDavError(WebDavErrorKind.CANCELLED, 'client closed');
        }
        if (err instanceof WebDavError) {
          throw err;
        }
        const error: BusinessError = err as BusinessError;
        Logger.warn('WebDav', `move failed: ${error.code} ${error.message}`);
        throw new WebDavError(webDavErrorKindForCode(error.code), error.message);
      } finally {
        if (this.activeRequest === request) {
          this.activeRequest = undefined;
          request.destroy();
        }
      }
      await delay(webDavMoveRetryDelayMs(attempt));
    }
  }

  /** 异步 best-effort 删除远端文件：上传服务在 MOVE 失败或取消后清理临时文件。 */
  scheduleDeleteRemoteFile(remotePath: string): void {
    scheduleWebDavDeleteUrl(this.connection, this.baseAuth,
      buildWebDavUrl(this.connection, remotePath, false), 'upload');
  }

  /** MKCOL 新建远端目录；返回 false 表示目录已存在。 */
  async createDirectory(remotePath: string): Promise<boolean> {
    if (this.dlna !== undefined) {
      throw new WebDavError(WebDavErrorKind.UNSUPPORTED, 'dlna does not support mkcol');
    }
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

  /** 构造远端音频流地址与 Basic Auth 请求头；DLNA 仅返回已缓存资源地址，否则需异步解析。 */
  streamSource(remotePath: string): WebDavStreamSource {
    if (isDlnaConnection(this.connection)) {
      const cached: WebDavEntry | undefined = lookupDlnaEntry(this.connection.id, remotePath);
      if (cached === undefined || !isPlayableDlnaResourceUrl(cached.resourceUrl)) {
        throw new WebDavError(WebDavErrorKind.PROTOCOL, 'dlna stream requires async resolution');
      }
      const dlnaSource: WebDavStreamSource = new WebDavStreamSource();
      dlnaSource.url = cached.resourceUrl;
      dlnaSource.allowSelfSigned = this.connection.allowSelfSigned;
      return dlnaSource;
    }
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
    if (this.dlna !== undefined) {
      this.dlna.close();
    }
    const request: http.HttpRequest | undefined = this.activeRequest;
    this.activeRequest = undefined;
    if (request !== undefined) {
      try {
        request.destroy();
      } catch (err) { // silent-ok: 请求可能已自行结束并销毁
      }
    }
    const activePut: WebDavRcpPut | undefined = this.activePut;
    this.activePut = undefined;
    if (activePut !== undefined) {
      activePut.cancel();
    }
  }
}
