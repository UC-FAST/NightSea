import { rcp } from '@kit.RemoteCommunicationKit';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { delay } from '../../common/Delay';
import { Logger } from '../../common/Logger';
import { buildWebDavUrl } from '../../common/WebDavPath';
import { WebDavConnection, WebDavError, WebDavErrorKind } from '../../model/WebDavConnection';
import { webDavErrorKindForCode, webDavErrorKindForHttpStatus } from './WebDavErrorMapping';
import {
  isFollowablePutRedirect,
  MAX_WEBDAV_PUT_REDIRECTS,
  resolveSameOriginRedirect
} from './WebDavRedirectRules';
import { shouldCleanupCancelledPut } from './WebDavUploadCleanupRules';

const CONNECT_TIMEOUT_MS: number = 15000;
const UPLOAD_TRANSFER_TIMEOUT_MS: number = 24 * 60 * 60 * 1000;
const UPLOAD_INACTIVITY_TIMEOUT_MS: number = 120000;
const CLEANUP_CONNECT_TIMEOUT_MS: number = 5000;
const CLEANUP_TRANSFER_TIMEOUT_MS: number = 10000;
const CLEANUP_INACTIVITY_TIMEOUT_MS: number = 10000;

/** RCP PUT 上传封装：完整 URL 保留域名用于 SNI/Host/证书校验，取消时关闭请求与会话。 */
export class WebDavRcpPut {
  private connection: WebDavConnection;
  private baseAuth: string;
  private closed: boolean = false;
  private session: rcp.Session | undefined = undefined;
  private request: rcp.Request | undefined = undefined;
  private uploadStarted: boolean = false;
  private uploadCompleted: boolean = false;
  private cleanupScheduled: boolean = false;
  private currentUrl: string = '';

  constructor(connection: WebDavConnection, baseAuth: string) {
    this.connection = connection;
    this.baseAuth = baseAuth;
  }

  async putFile(remotePath: string, file: fileIo.File, contentLength: number, contentType: string,
    onProgress: (sent: number, total: number) => void,
    isCancelled: () => boolean): Promise<void> {
    if (this.closed || isCancelled()) {
      throw new WebDavError(WebDavErrorKind.CANCELLED, 'put cancelled');
    }
    let url: string = buildWebDavUrl(this.connection, remotePath, false);
    const visited: Set<string> = new Set<string>();
    visited.add(url);
    let redirectCount: number = 0;
    try {
      while (true) {
        if (this.closed || isCancelled()) {
          throw new WebDavError(WebDavErrorKind.CANCELLED, 'put cancelled');
        }
        const response: rcp.Response = await this.fetchPut(
          url, file, contentLength, contentType, onProgress, isCancelled);
        const status: number = response.statusCode;
        if (status === 200 || status === 201 || status === 204) {
          this.uploadCompleted = true;
          if (this.closed || isCancelled()) {
            throw new WebDavError(WebDavErrorKind.CANCELLED, 'put cancelled');
          }
          onProgress(contentLength, contentLength);
          return;
        }
        if (this.closed || isCancelled()) {
          throw new WebDavError(WebDavErrorKind.CANCELLED, 'put cancelled');
        }
        if (isFollowablePutRedirect(status) && redirectCount < MAX_WEBDAV_PUT_REDIRECTS) {
          const location: string = WebDavRcpPut.responseLocation(response.headers);
          const nextUrl: string = resolveSameOriginRedirect(url, location);
          if (nextUrl.length > 0 && !visited.has(nextUrl)) {
            if (!this.resetFileToStart(file)) {
              throw new WebDavError(WebDavErrorKind.IO, 'rewind upload file failed');
            }
            redirectCount++;
            visited.add(nextUrl);
            url = nextUrl;
            continue;
          }
          throw new WebDavError(WebDavErrorKind.PROTOCOL, 'invalid put redirect');
        }
        throw new WebDavError(webDavErrorKindForHttpStatus(status), `http ${status}`);
      }
    } catch (err) {
      if (this.closed || isCancelled()) {
        this.scheduleCleanupIfNeeded();
        throw new WebDavError(WebDavErrorKind.CANCELLED, 'put cancelled');
      }
      if (err instanceof WebDavError) {
        throw err;
      }
      const error: BusinessError = err as BusinessError;
      Logger.warn('WebDav', `rcp put failed: ${error.code} ${error.message}`);
      throw new WebDavError(webDavErrorKindForCode(error.code), error.message);
    } finally {
      this.request = undefined;
      this.closeSession();
    }
  }

  private async fetchPut(url: string, file: fileIo.File, contentLength: number, contentType: string,
    onProgress: (sent: number, total: number) => void,
    isCancelled: () => boolean): Promise<rcp.Response> {
    const session: rcp.Session = rcp.createSession();
    this.session = session;
    try {
      if (this.closed || isCancelled()) {
        throw new WebDavError(WebDavErrorKind.CANCELLED, 'put cancelled');
      }
      const headers: rcp.RequestHeaders = this.baseAuth.length > 0
        ? {
          'authorization': this.baseAuth,
          'content-type': contentType,
          'content-length': `${contentLength}`
        }
        : {
          'content-type': contentType,
          'content-length': `${contentLength}`
        };
      const request: rcp.Request = new rcp.Request(
        url, 'PUT', headers, new rcp.UploadFromFile(file));
      const handler: rcp.HttpEventsHandler = {
        onUploadProgress: (totalSize: number, transferredSize: number): void => {
          if (!this.closed && !isCancelled()) {
            const total: number = totalSize > 0 ? totalSize : contentLength;
            onProgress(transferredSize, total);
          }
        }
      };
      const transfer: rcp.TransferConfiguration = {
        autoRedirect: false,
        timeout: {
          connectMs: CONNECT_TIMEOUT_MS,
          transferMs: UPLOAD_TRANSFER_TIMEOUT_MS,
          inactivityMs: UPLOAD_INACTIVITY_TIMEOUT_MS
        }
      };
      const security: rcp.SecurityConfiguration = {
        remoteValidation: this.connection.allowSelfSigned ? 'skip' : 'system'
      };
      const tracing: rcp.TracingConfiguration = { httpEventsHandler: handler };
      const configuration: rcp.Configuration = {
        transfer,
        security,
        tracing
      };
      request.configuration = configuration;
      this.request = request;
      this.currentUrl = url;
      this.uploadStarted = true;
      if (this.closed || isCancelled()) {
        throw new WebDavError(WebDavErrorKind.CANCELLED, 'put cancelled');
      }
      return await session.fetch(request);
    } finally {
      this.request = undefined;
      this.closeSession();
    }
  }

  private resetFileToStart(file: fileIo.File): boolean {
    try {
      fileIo.lseek(file.fd, 0);
      return true;
    } catch (err) {
      return false;
    }
  }

  private static responseLocation(headers: rcp.ResponseHeaders): string {
    const lower: string | string[] | undefined = headers['location'];
    if (typeof lower === 'string' && lower.length > 0) {
      return lower;
    }
    const upper: string | string[] | undefined = headers['Location'];
    if (typeof upper === 'string' && upper.length > 0) {
      return upper;
    }
    return '';
  }

  cancel(): void {
    this.closed = true;
    const session: rcp.Session | undefined = this.session;
    const request: rcp.Request | undefined = this.request;
    if (session !== undefined && request !== undefined) {
      try {
        session.cancel(request);
      } catch (err) {
        Logger.warn('WebDav', `rcp cancel failed: ${(err as BusinessError).message}`);
      }
    }
    this.closeSession();
  }

  private closeSession(): void {
    const session: rcp.Session | undefined = this.session;
    this.session = undefined;
    if (session === undefined) {
      return;
    }
    try {
      session.close();
    } catch (err) {
      Logger.warn('WebDav', `rcp close failed: ${(err as BusinessError).message}`);
    }
  }

  private scheduleCleanupIfNeeded(): void {
    if (!shouldCleanupCancelledPut(this.uploadStarted, this.uploadCompleted, this.cleanupScheduled)) {
      return;
    }
    this.cleanupScheduled = true;
    const targetUrl: string = this.currentUrl;
    if (targetUrl.length === 0) {
      return;
    }
    this.cleanupRemote(targetUrl).catch((err: BusinessError): void => {
      Logger.warn('WebDav', `rcp cleanup failed: ${err.message}`);
    });
  }

  private async cleanupRemote(url: string): Promise<void> {
    for (let attempt = 0; attempt < 3; attempt++) {
      await delay(attempt === 0 ? 300 : (attempt === 1 ? 1000 : 2500));
      if (await this.cleanupAttempt(url)) {
        return;
      }
    }
    Logger.warn('WebDav', 'rcp cleanup exhausted');
  }

  /** 返回 true 表示清理已结束（成功或无需重试），false 表示服务端仍占用/暂态失败可重试。 */
  private async cleanupAttempt(url: string): Promise<boolean> {
    let session: rcp.Session | undefined = undefined;
    try {
      session = rcp.createSession();
      const headers: rcp.RequestHeaders = this.baseAuth.length > 0
        ? { 'authorization': this.baseAuth }
        : {};
      const request: rcp.Request = new rcp.Request(url, 'DELETE', headers);
      const transfer: rcp.TransferConfiguration = {
        autoRedirect: false,
        timeout: {
          connectMs: CLEANUP_CONNECT_TIMEOUT_MS,
          transferMs: CLEANUP_TRANSFER_TIMEOUT_MS,
          inactivityMs: CLEANUP_INACTIVITY_TIMEOUT_MS
        }
      };
      const security: rcp.SecurityConfiguration = {
        remoteValidation: this.connection.allowSelfSigned ? 'skip' : 'system'
      };
      const configuration: rcp.Configuration = {
        transfer,
        security
      };
      request.configuration = configuration;
      const response: rcp.Response = await session.fetch(request);
      const status: number = response.statusCode;
      const retryable: boolean = status === 409 || status === 423 || status === 429 || status >= 500;
      return !retryable;
    } catch (err) {
      return false;
    } finally {
      if (session !== undefined) {
        try {
          session.close();
        } catch (err) {
          Logger.warn('WebDav', `rcp cleanup close failed: ${(err as BusinessError).message}`);
        }
      }
    }
  }
}
