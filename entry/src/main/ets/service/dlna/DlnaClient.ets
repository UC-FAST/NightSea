import { http } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import {
  WebDavConnection,
  WebDavEntry,
  WebDavError,
  WebDavErrorKind
} from '../../model/WebDavConnection';
import { HttpDownloader } from '../webdav/HttpDownloader';
import { webDavErrorKindForCode, webDavErrorKindForHttpStatus } from '../webdav/WebDavErrorMapping';
import { WebDavStreamSource } from '../webdav/WebDavStreamSource';
import {
  cacheDlnaEntries,
  cacheDlnaEntry,
  lookupDlnaEntry
} from './DlnaCatalogCache';
import {
  DlnaConnectionConfig,
  parseDlnaConnectionConfig
} from './DlnaConnectionRules';
import {
  extractSoapErrorDetail,
  isPlayableDlnaResourceUrl,
  parseDidlXml,
  parseDlnaBrowseSoapResponse
} from './DlnaDidlRules';
import { objectIdForPath } from './DlnaPathRules';
import {
  buildDlnaBrowseEnvelope,
  dlnaSoapAction,
  DLNA_BROWSE_DIRECT_CHILDREN,
  DLNA_BROWSE_METADATA,
  DlnaBrowseResponse
} from './DlnaSoapRules';

const SOAP_CONNECT_TIMEOUT_MS: number = 10000;
const SOAP_READ_TIMEOUT_MS: number = 30000;
const BROWSE_PAGE_SIZE: number = 100;
const MAX_BROWSE_PAGES: number = 100;

/** DLNA/UPnP ContentDirectory 只读客户端：SOAP Browse 列目录、解析 DIDL-Lite、解析资源地址。 */
export class DlnaClient {
  private readonly connection: WebDavConnection;
  private readonly config: DlnaConnectionConfig;
  private activeRequest: http.HttpRequest | undefined = undefined;
  private closed: boolean = false;

  constructor(connection: WebDavConnection) {
    this.connection = connection;
    this.config = parseDlnaConnectionConfig(connection.protocolConfig);
  }

  private baseUrl(): string {
    return this.config.descriptionUrl.length > 0 ? this.config.descriptionUrl : this.config.controlUrl;
  }

  private requireControlUrl(): string {
    if (this.closed) {
      throw new WebDavError(WebDavErrorKind.CANCELLED, 'client closed');
    }
    if (this.config.controlUrl.length === 0 || this.config.serviceType.length === 0) {
      throw new WebDavError(WebDavErrorKind.PROTOCOL, 'invalid dlna config');
    }
    return this.config.controlUrl;
  }

  private async soapBrowse(objectId: string, browseFlag: string, startingIndex: number,
    requestedCount: number): Promise<DlnaBrowseResponse> {
    const controlUrl: string = this.requireControlUrl();
    const body: string = buildDlnaBrowseEnvelope(this.config.serviceType, objectId, browseFlag,
      startingIndex, requestedCount);
    const request: http.HttpRequest = http.createHttp();
    this.activeRequest = request;
    try {
      const headers: Record<string, string> = {
        'Content-Type': 'text/xml; charset="utf-8"',
        'SOAPACTION': dlnaSoapAction(this.config.serviceType, 'Browse')
      };
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.POST,
        header: headers,
        extraData: body,
        connectTimeout: SOAP_CONNECT_TIMEOUT_MS,
        readTimeout: SOAP_READ_TIMEOUT_MS,
        expectDataType: http.HttpDataType.STRING
      };
      if (this.connection.allowSelfSigned) {
        options.remoteValidation = 'skip';
      }
      const response: http.HttpResponse = await request.request(controlUrl, options);
      if (this.closed) {
        throw new WebDavError(WebDavErrorKind.CANCELLED, 'client closed');
      }
      const status: number = response.responseCode;
      const text: string = typeof response.result === 'string' ? response.result as string : '';
      if (status < 200 || status >= 300) {
        const fault: string = extractSoapErrorDetail(text);
        const detail: string = fault.length > 0 ? fault : `http ${status}`;
        throw new WebDavError(webDavErrorKindForHttpStatus(status), detail);
      }
      if (text.length === 0) {
        throw new WebDavError(WebDavErrorKind.PROTOCOL, 'empty soap response');
      }
      const parsed: DlnaBrowseResponse | undefined = parseDlnaBrowseSoapResponse(text);
      if (parsed === undefined) {
        const fault: string = extractSoapErrorDetail(text);
        throw new WebDavError(WebDavErrorKind.PROTOCOL,
          fault.length > 0 ? fault : 'invalid browse response');
      }
      return parsed;
    } catch (err) {
      if (this.closed) {
        throw new WebDavError(WebDavErrorKind.CANCELLED, 'client closed');
      }
      if (err instanceof WebDavError) {
        throw err;
      }
      const error: BusinessError = err as BusinessError;
      Logger.warn('Dlna', `browse failed: ${error.code} ${error.message}`);
      throw new WebDavError(webDavErrorKindForCode(error.code), error.message);
    } finally {
      if (this.activeRequest === request) {
        this.activeRequest = undefined;
        request.destroy();
      }
    }
  }

  /** 连接测试：向 ContentDirectory 请求根目录第一页，验证 SOAP 与 DIDL 响应可解析。 */
  async connect(): Promise<void> {
    this.requireControlUrl();
    if (this.config.udn.length === 0) {
      throw new WebDavError(WebDavErrorKind.PROTOCOL, 'missing udn');
    }
    await this.soapBrowse('0', DLNA_BROWSE_DIRECT_CHILDREN, 0, 1);
  }

  private async collectChildren(objectId: string): Promise<WebDavEntry[]> {
    if (this.closed) {
      throw new WebDavError(WebDavErrorKind.CANCELLED, 'client closed');
    }
    const collected: WebDavEntry[] = [];
    const seenPaths: Set<string> = new Set<string>();
    let startIndex: number = 0;
    for (let page = 0; page < MAX_BROWSE_PAGES; page++) {
      const response: DlnaBrowseResponse = await this.soapBrowse(objectId,
        DLNA_BROWSE_DIRECT_CHILDREN, startIndex, BROWSE_PAGE_SIZE);
      const pageEntries: WebDavEntry[] = parseDidlXml(response.resultXml, this.baseUrl(), objectId);
      for (let i = 0; i < pageEntries.length; i++) {
        const entry: WebDavEntry = pageEntries[i];
        if (entry.path.length === 0 || seenPaths.has(entry.path)) {
          continue;
        }
        seenPaths.add(entry.path);
        collected.push(entry);
      }
      const returned: number = response.numberReturned;
      const total: number = response.totalMatches;
      startIndex += returned;
      if (returned <= 0) {
        break;
      }
      if (total > 0 && collected.length >= total) {
        break;
      }
      if (returned < BROWSE_PAGE_SIZE) {
        break;
      }
      if (total <= 0 && returned < BROWSE_PAGE_SIZE) {
        break;
      }
    }
    return collected;
  }

  async list(path: string): Promise<WebDavEntry[]> {
    const objectId: string = objectIdForPath(path);
    if (objectId.length === 0) {
      throw new WebDavError(WebDavErrorKind.NOT_FOUND, 'invalid dlna path');
    }
    const entries: WebDavEntry[] = await this.collectChildren(objectId);
    cacheDlnaEntries(this.connection.id, entries);
    return entries;
  }

  private async browseMetadata(objectId: string): Promise<WebDavEntry | undefined> {
    const response: DlnaBrowseResponse = await this.soapBrowse(objectId, DLNA_BROWSE_METADATA, 0, 1);
    const entries: WebDavEntry[] = parseDidlXml(response.resultXml, this.baseUrl(), '');
    for (let i = 0; i < entries.length; i++) {
      if (entries[i].objectId === objectId && !entries[i].isDirectory) {
        return entries[i];
      }
    }
    for (let i = 0; i < entries.length; i++) {
      if (!entries[i].isDirectory) {
        return entries[i];
      }
    }
    return undefined;
  }

  private async resolvePlayableEntry(path: string, known: WebDavEntry | undefined): Promise<WebDavEntry> {
    if (known !== undefined && isPlayableDlnaResourceUrl(known.resourceUrl)) {
      return known;
    }
    const cached: WebDavEntry | undefined = lookupDlnaEntry(this.connection.id, path);
    if (cached !== undefined && isPlayableDlnaResourceUrl(cached.resourceUrl)) {
      return cached;
    }
    const objectId: string = objectIdForPath(path);
    if (objectId.length === 0 || objectId === '0') {
      throw new WebDavError(WebDavErrorKind.NOT_FOUND, 'invalid dlna resource path');
    }
    const metadata: WebDavEntry | undefined = await this.browseMetadata(objectId);
    if (metadata === undefined || !isPlayableDlnaResourceUrl(metadata.resourceUrl)) {
      throw new WebDavError(WebDavErrorKind.NOT_FOUND, 'dlna resource not found');
    }
    cacheDlnaEntry(this.connection.id, metadata);
    return metadata;
  }

  async download(entry: WebDavEntry, destPath: string,
    onProgress: (received: number, total: number) => void,
    isCancelled: () => boolean): Promise<number> {
    if (this.closed || isCancelled()) {
      throw new WebDavError(WebDavErrorKind.CANCELLED, 'dlna download cancelled');
    }
    const resolved: WebDavEntry = await this.resolvePlayableEntry(entry.path,
      entry.resourceUrl.length > 0 ? entry : undefined);
    const headers: Record<string, string> = {};
    return HttpDownloader.download(resolved.resourceUrl, destPath, headers,
      this.connection.allowSelfSigned,
      (received: number, total: number): void => {
        onProgress(received, total > 0 ? total : resolved.size);
      }, isCancelled);
  }

  /** 解析在线播放地址；浏览时已缓存的条目直接使用，缺失时 BrowseMetadata 查询。 */
  async streamSource(remotePath: string): Promise<WebDavStreamSource> {
    if (this.closed) {
      throw new WebDavError(WebDavErrorKind.CANCELLED, 'client closed');
    }
    const entry: WebDavEntry = await this.resolvePlayableEntry(remotePath, undefined);
    const source: WebDavStreamSource = new WebDavStreamSource();
    source.url = entry.resourceUrl;
    source.allowSelfSigned = this.connection.allowSelfSigned;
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
