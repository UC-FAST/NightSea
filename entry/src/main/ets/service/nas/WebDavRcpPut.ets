import { rcp } from '@kit.RemoteCommunicationKit';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { buildWebDavUrl } from './WebDavUrl';
import { NasConnection, NasError, NasErrorKind } from '../../model/NasConnection';
import { nasErrorKindForCode, nasErrorKindForHttpStatus } from './NasErrorMapping';
import {
  isFollowablePutRedirect,
  MAX_WEBDAV_PUT_REDIRECTS,
  resolveSameOriginRedirect
} from './WebDavRedirectRules';
import { shouldCleanupPut } from './WebDavUploadCleanupRules';
import { scheduleWebDavDeleteUrl } from './WebDavRemoteCleanup';

const CONNECT_TIMEOUT_MS: number = 15000;
const UPLOAD_TRANSFER_TIMEOUT_MS: number = 24 * 60 * 60 * 1000;
const UPLOAD_INACTIVITY_TIMEOUT_MS: number = 120000;

/** RCP PUT 上传封装：完整 URL 保留域名用于 SNI/Host/证书校验，取消时关闭请求与会话。 */
export class WebDavRcpPut {
  private connection: NasConnection;
  private baseAuth: string;
  private closed: boolean = false;
  private session: rcp.Session | undefined = undefined;
  private request: rcp.Request | undefined = undefined;
  private uploadStarted: boolean = false;
  private uploadCompleted: boolean = false;
  private cleanupScheduled: boolean = false;
  private currentUrl: string = '';

  constructor(connection: NasConnection, baseAuth: string) {
    this.connection = connection;
    this.baseAuth = baseAuth;
  }

  async putFile(remotePath: string, file: fileIo.File, contentLength: number, contentType: string,
    onProgress: (sent: number, total: number) => void,
    isCancelled: () => boolean): Promise<void> {
    if (this.closed || isCancelled()) {
      throw new NasError(NasErrorKind.CANCELLED, 'put cancelled');
    }
    let url: string = buildWebDavUrl(this.connection, remotePath, false);
    const visited: Set<string> = new Set<string>();
    visited.add(url);
    let redirectCount: number = 0;
    try {
      while (true) {
        if (this.closed || isCancelled()) {
          throw new NasError(NasErrorKind.CANCELLED, 'put cancelled');
        }
        const response: rcp.Response = await this.fetchPut(
          url, file, contentLength, contentType, onProgress, isCancelled);
        const status: number = response.statusCode;
        if (status === 200 || status === 201 || status === 204) {
          this.uploadCompleted = true;
          if (this.closed || isCancelled()) {
            throw new NasError(NasErrorKind.CANCELLED, 'put cancelled');
          }
          onProgress(contentLength, contentLength);
          return;
        }
        if (this.closed || isCancelled()) {
          throw new NasError(NasErrorKind.CANCELLED, 'put cancelled');
        }
        if (isFollowablePutRedirect(status) && redirectCount < MAX_WEBDAV_PUT_REDIRECTS) {
          const location: string = WebDavRcpPut.responseLocation(response.headers);
          const nextUrl: string = resolveSameOriginRedirect(url, location);
          if (nextUrl.length > 0 && !visited.has(nextUrl)) {
            if (!this.resetFileToStart(file)) {
              throw new NasError(NasErrorKind.IO, 'rewind upload file failed');
            }
            redirectCount++;
            visited.add(nextUrl);
            url = nextUrl;
            continue;
          }
          throw new NasError(NasErrorKind.PROTOCOL, 'invalid put redirect');
        }
        throw new NasError(nasErrorKindForHttpStatus(status), `http ${status}`);
      }
    } catch (err) {
      const cancelled: boolean = this.closed || isCancelled();
      this.scheduleCleanupIfNeeded(cancelled);
      if (cancelled) {
        throw new NasError(NasErrorKind.CANCELLED, 'put cancelled');
      }
      if (err instanceof NasError) {
        throw err;
      }
      const error: BusinessError = err as BusinessError;
      Logger.warn('Nas', `rcp put failed: ${error.code} ${error.message}`);
      throw new NasError(nasErrorKindForCode(error.code), error.message);
    } finally {
      this.request = undefined;
      this.closeSession();
    }
  }

  private async fetchPut(url: string, file: fileIo.File, contentLength: number, contentType: string,
    onProgress: (sent: number, total: number) => void,
    isCancelled: () => boolean): Promise<rcp.Response> {
    try {
      const session: rcp.Session = rcp.createSession();
      this.session = session;
      if (this.closed || isCancelled()) {
        throw new NasError(NasErrorKind.CANCELLED, 'put cancelled');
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
        throw new NasError(NasErrorKind.CANCELLED, 'put cancelled');
      }
      return await session.fetch(request);
    } catch (err) {
      if (err instanceof NasError) {
        throw err;
      }
      const error: BusinessError = err as BusinessError;
      Logger.warn('Nas', `rcp fetch put failed: ${error.code} ${error.message}`);
      throw new NasError(nasErrorKindForCode(error.code), error.message);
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
        Logger.warn('Nas', `rcp cancel failed: ${(err as BusinessError).message}`);
      }
    }
    this.scheduleCleanupIfNeeded(true);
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
      Logger.warn('Nas', `rcp close failed: ${(err as BusinessError).message}`);
    }
  }

  private scheduleCleanupIfNeeded(cancelled: boolean): void {
    if (!shouldCleanupPut(this.uploadStarted, this.uploadCompleted, cancelled, this.cleanupScheduled)) {
      return;
    }
    this.cleanupScheduled = true;
    if (this.currentUrl.length === 0) {
      return;
    }
    scheduleWebDavDeleteUrl(this.connection, this.baseAuth, this.currentUrl, 'put');
  }
}
