import { media } from '@kit.MediaKit';
import { Logger } from '../../common/Logger';
import { generateUuid } from '../../common/IdUtil';
import { NasConnection, NasError, NasErrorKind } from '../../model/NasConnection';
import { cloneNasConnection } from '../nas/NasImportRules';
import { NasStreamSource } from '../nas/NasStreamSource';
import { SmbClient } from './SmbClient';
import { SmbClientPool, SmbPooledClient } from './SmbClientPool';
import { isSmbRuntimeSupported } from './SmbNativeLoader';
import {
  buildSmbBridgeUrl,
  extractSmbBridgeTokenFromUrl,
  SMB_BRIDGE_MAX_TOKENS,
  SMB_BRIDGE_TOKEN_TTL_MS,
  smbHttpContentType
} from './SmbHttpRules';
import type { SmbOpenFileResult } from 'libnightsea_smb.so';

const SMB_LOADER_URL_BASE: string = 'http://localhost';
const SMB_LOADER_CHUNK_BYTES: number = 64 * 1024;
const SMB_RANGE_CHUNK_BYTES: number = 256 * 1024;

function concatRangeBuffers(chunks: ArrayBuffer[], total: number): ArrayBuffer {
  const output: Uint8Array = new Uint8Array(total);
  let offset: number = 0;
  for (let i = 0; i < chunks.length; i++) {
    const part: ArrayBuffer = chunks[i];
    output.set(new Uint8Array(part), offset);
    offset += part.byteLength;
  }
  return output.buffer;
}

class SmbBridgeStream {
  token: string = '';
  connection: NasConnection;
  remotePath: string = '';
  lastAccessMs: number = 0;
  activeRequests: number = 0;
  released: boolean = false;
  private pool: SmbClientPool;
  private password: string = '';
  private clientEntry: SmbPooledClient | undefined = undefined;
  private connectTask: Promise<SmbPooledClient> | undefined = undefined;
  private rangeHandle: number = -1;
  private rangeSize: number = 0;
  private resourcesClosed: boolean = false;

  constructor(pool: SmbClientPool, token: string, connection: NasConnection, password: string,
    remotePath: string) {
    this.pool = pool;
    this.token = token;
    this.connection = connection;
    this.password = password;
    this.remotePath = remotePath;
  }

  async clientForRequest(): Promise<SmbClient> {
    const entry: SmbPooledClient = await this.acquireEntry();
    return entry.client;
  }

  private acquireEntry(): Promise<SmbPooledClient> {
    if (this.released) {
      return Promise.reject(new NasError(NasErrorKind.CANCELLED, 'smb stream released'));
    }
    const ready: SmbPooledClient | undefined = this.clientEntry;
    if (ready !== undefined) {
      if (!ready.client.isClosed()) {
        return Promise.resolve(ready);
      }
      this.clientEntry = undefined;
      this.connectTask = undefined;
      this.pool.discard(ready);
    }
    let task: Promise<SmbPooledClient> | undefined = this.connectTask;
    if (task === undefined) {
      const created: Promise<SmbPooledClient> =
        this.pool.acquire(this.connection, this.password).then(
          (entry: SmbPooledClient): SmbPooledClient => {
            if (this.released) {
              this.pool.release(entry);
              throw new NasError(NasErrorKind.CANCELLED, 'smb stream released');
            }
            this.clientEntry = entry;
            return entry;
          });
      this.connectTask = created;
      created.catch((_err: Object): void => {
        if (this.connectTask === created) {
          this.connectTask = undefined;
        }
      });
      task = created;
    }
    return task;
  }

  markRequestStart(now: number): void {
    this.activeRequests++;
    this.lastAccessMs = now;
  }

  markRequestEnd(): void {
    if (this.activeRequests > 0) {
      this.activeRequests--;
    }
    this.lastAccessMs = Date.now();
    if (this.released && this.activeRequests === 0) {
      this.closeResources();
    }
  }

  release(): void {
    this.released = true;
    if (this.activeRequests === 0) {
      this.closeResources();
    }
  }

  discardClient(client: SmbClient): void {
    const entry: SmbPooledClient | undefined = this.clientEntry;
    if (entry !== undefined && entry.client === client) {
      this.clientEntry = undefined;
      this.connectTask = undefined;
      this.pool.discard(entry);
    }
  }

  async readRange(start: number, end: number): Promise<ArrayBuffer | undefined> {
    if (this.released || !Number.isFinite(start) || !Number.isFinite(end)) {
      return undefined;
    }
    const begin: number = Math.floor(start);
    let finish: number = Math.floor(end);
    if (begin < 0 || finish < begin) {
      return undefined;
    }
    this.markRequestStart(Date.now());
    let entry: SmbPooledClient | undefined = undefined;
    try {
      entry = await this.acquireEntry();
      if (this.rangeHandle < 0) {
        const opened: SmbOpenFileResult = await entry.client.openStream(this.remotePath);
        this.rangeHandle = opened.fileHandle;
        this.rangeSize = Number.isFinite(opened.size) ? Math.max(0, Math.floor(opened.size)) : 0;
      }
      if (this.released) {
        return undefined;
      }
      const size: number = this.rangeSize;
      if (size <= 0 || begin >= size) {
        return undefined;
      }
      if (finish >= size) {
        finish = size - 1;
      }
      const chunks: ArrayBuffer[] = [];
      let total: number = 0;
      let offset: number = begin;
      while (offset <= finish) {
        const want: number = Math.min(SMB_RANGE_CHUNK_BYTES, finish - offset + 1);
        const chunk: ArrayBuffer = await entry.client.readStream(this.rangeHandle, offset, want);
        if (chunk.byteLength <= 0) {
          this.discardRangeState(entry);
          return undefined;
        }
        const data: ArrayBuffer = chunk.byteLength > want ? chunk.slice(0, want) : chunk;
        chunks.push(data);
        total += data.byteLength;
        offset += data.byteLength;
      }
      if (total <= 0) {
        return undefined;
      }
      return concatRangeBuffers(chunks, total);
    } catch (err) {
      Logger.warn('SmbHttp', 'range read failed');
      if (entry !== undefined) {
        this.discardRangeState(entry);
      }
      return undefined;
    } finally {
      this.markRequestEnd();
    }
  }

  private discardRangeState(entry: SmbPooledClient): void {
    const handle: number = this.rangeHandle;
    this.rangeHandle = -1;
    this.rangeSize = 0;
    const current: SmbPooledClient | undefined = this.clientEntry;
    if (current !== undefined && current === entry) {
      this.clientEntry = undefined;
      this.connectTask = undefined;
    }
    if (handle >= 0 && !entry.client.isClosed()) {
      entry.client.closeStream(handle).then((): void => {
        this.pool.discard(entry);
      }, (_err: Object): void => {
        this.pool.discard(entry);
      });
      return;
    }
    this.pool.discard(entry);
  }

  private closeResources(): void {
    if (this.resourcesClosed) {
      return;
    }
    this.resourcesClosed = true;
    this.password = '';
    const entry: SmbPooledClient | undefined = this.clientEntry;
    this.clientEntry = undefined;
    this.connectTask = undefined;
    const handle: number = this.rangeHandle;
    this.rangeHandle = -1;
    this.rangeSize = 0;
    if (entry === undefined || entry.client.isClosed()) {
      return;
    }
    if (handle >= 0) {
      entry.client.closeStream(handle).then((): void => {
        this.pool.release(entry);
      }, (_err: Object): void => {
        this.pool.discard(entry);
      });
      return;
    }
    this.pool.release(entry);
  }
}

class SmbLoaderReadRequest {
  offset: number = 0;
  length: number = 0;
}

class SmbLoaderSession {
  uuid: number = 0;
  request: media.MediaSourceLoadingRequest;
  stream: SmbBridgeStream;
  token: string = '';
  client: SmbClient | undefined = undefined;
  fileHandle: number = -1;
  size: number = 0;
  initDone: boolean = false;
  closed: boolean = false;
  activeMarked: boolean = true;
  reading: boolean = false;
  pendingReads: SmbLoaderReadRequest[] = [];

  constructor(uuid: number, request: media.MediaSourceLoadingRequest, stream: SmbBridgeStream,
    token: string) {
    this.uuid = uuid;
    this.request = request;
    this.stream = stream;
    this.token = token;
  }
}

/**
 * SMB 流桥接：按随机 token 登记远端文件，播放经 MediaSourceLoader 直接取数据，
 * 元数据经 NasStreamSource.readRange 直接读取片段；已认证连接由 SmbClientPool 复用。
 */
export class SmbHttpBridge {
  private pool: SmbClientPool = new SmbClientPool();
  private tokens: Map<string, SmbBridgeStream> = new Map<string, SmbBridgeStream>();
  private loaderSessions: Map<number, SmbLoaderSession> = new Map<number, SmbLoaderSession>();
  private nextLoaderUuid: number = 1;

  async registerStream(connection: NasConnection, password: string,
    remotePath: string): Promise<NasStreamSource> {
    if (!isSmbRuntimeSupported()) {
      throw new NasError(NasErrorKind.SMB_RUNTIME_UNSUPPORTED,
        'smb stream unavailable in this environment');
    }
    this.pool.pruneIdle(Date.now());
    this.pruneIdleTokens(Date.now());
    const token: string = generateUuid();
    const stream: SmbBridgeStream = new SmbBridgeStream(this.pool, token,
      cloneNasConnection(connection), password, remotePath);
    stream.lastAccessMs = Date.now();
    this.tokens.set(token, stream);
    const source: NasStreamSource = new NasStreamSource();
    source.url = buildSmbBridgeUrl(SMB_LOADER_URL_BASE, token, remotePath);
    source.allowSelfSigned = false;
    source.readRange = (start: number, end: number): Promise<ArrayBuffer | undefined> =>
      stream.readRange(start, end);
    source.releaseStream = (): void => {
      this.unregister(token);
    };
    return source;
  }

  /** 为 SMB 流源创建 MediaSourceLoader：AVPlayer 经回调直接取数据，不经过系统 HTTP 代理。 */
  createMediaSourceLoader(url: string): media.MediaSourceLoader | undefined {
    const token: string = extractSmbBridgeTokenFromUrl(url);
    if (token.length === 0) {
      return undefined;
    }
    const stream: SmbBridgeStream | undefined = this.tokens.get(token);
    if (stream === undefined) {
      return undefined;
    }
    const loader: media.MediaSourceLoader = {
      open: (request: media.MediaSourceLoadingRequest): number => this.loaderOpen(request),
      read: (uuid: number, requestedOffset: number, requestedLength: number): void => {
        this.loaderRead(uuid, requestedOffset, requestedLength);
      },
      close: (uuid: number): void => {
        this.loaderClose(uuid);
      }
    };
    return loader;
  }

  private loaderOpen(request: media.MediaSourceLoadingRequest): number {
    const token: string = extractSmbBridgeTokenFromUrl(request.url);
    if (token.length === 0) {
      Logger.warn('SmbHttp', 'loader open missing token');
      return 0;
    }
    const stream: SmbBridgeStream | undefined = this.tokens.get(token);
    if (stream === undefined || stream.released) {
      Logger.warn('SmbHttp', 'loader open stream unavailable');
      return 0;
    }
    const uuid: number = this.nextLoaderUuid++;
    const session: SmbLoaderSession = new SmbLoaderSession(uuid, request, stream, token);
    stream.markRequestStart(Date.now());
    this.loaderSessions.set(uuid, session);
    this.initLoaderSession(session).catch((_err: Object): void => {
      Logger.warn('SmbHttp', `loader init rejected uuid=${uuid}`);
      this.finishLoaderActivity(session);
      this.failLoaderSession(session, media.LoadingRequestError.LOADING_ERROR_NO_RESOURCE);
    });
    return uuid;
  }

  private async initLoaderSession(session: SmbLoaderSession): Promise<void> {
    try {
      const client: SmbClient = await session.stream.clientForRequest();
      if (session.closed) {
        this.finishLoaderActivity(session);
        return;
      }
      const opened: SmbOpenFileResult = await client.openStream(session.stream.remotePath);
      if (session.closed) {
        try {
          await client.closeStream(opened.fileHandle);
        } catch (err) { // silent-ok: 播放器关闭后迟到的句柄释放失败可忽略
        }
        this.finishLoaderActivity(session);
        return;
      }
      session.client = client;
      session.fileHandle = opened.fileHandle;
      session.size = Number.isFinite(opened.size) ? Math.max(0, Math.floor(opened.size)) : 0;
      session.initDone = true;
      const headers: Record<string, string> = {
        'Content-Type': smbHttpContentType(session.stream.remotePath),
        'content-length': `${session.size}`,
        'Accept-Ranges': 'bytes'
      };
      try {
        session.request.respondHeader(session.uuid, headers);
      } catch (err) { // silent-ok: 响应头发送失败由后续读取失败收敛
        Logger.warn('SmbHttp', `loader header failed uuid=${session.uuid}`);
      }
      this.pumpLoaderReads(session);
    } catch (err) {
      Logger.warn('SmbHttp', `loader init failed uuid=${session.uuid}`);
      this.finishLoaderActivity(session);
      this.failLoaderSession(session, media.LoadingRequestError.LOADING_ERROR_NO_RESOURCE);
    }
  }

  private loaderRead(uuid: number, requestedOffset: number, requestedLength: number): void {
    const session: SmbLoaderSession | undefined = this.loaderSessions.get(uuid);
    if (session === undefined || session.closed) {
      return;
    }
    const readRequest: SmbLoaderReadRequest = new SmbLoaderReadRequest();
    readRequest.offset = requestedOffset;
    readRequest.length = requestedLength;
    session.pendingReads.push(readRequest);
    this.pumpLoaderReads(session);
  }

  private pumpLoaderReads(session: SmbLoaderSession): void {
    if (session.reading || session.closed || !session.initDone) {
      return;
    }
    const next: SmbLoaderReadRequest | undefined = session.pendingReads.shift();
    if (next === undefined) {
      return;
    }
    session.reading = true;
    this.processLoaderRead(session, next).catch((_err: Object): void => {
      Logger.warn('SmbHttp', `loader read rejected uuid=${session.uuid}`);
      this.failLoaderSession(session, media.LoadingRequestError.LOADING_ERROR_NOT_READY);
    }).finally((): void => {
      session.reading = false;
      if (!session.closed) {
        this.pumpLoaderReads(session);
      }
    });
  }

  private async processLoaderRead(session: SmbLoaderSession, readRequest: SmbLoaderReadRequest):
    Promise<void> {
    const client: SmbClient | undefined = session.client;
    if (client === undefined || session.closed) {
      return;
    }
    const size: number = session.size;
    let offset: number = Number.isFinite(readRequest.offset) ? Math.floor(readRequest.offset) : 0;
    if (offset < 0) {
      offset = 0;
    }
    if (offset >= size) {
      this.notifyLoaderFinish(session, media.LoadingRequestError.LOADING_ERROR_SUCCESS);
      return;
    }
    let limit: number = size;
    if (readRequest.length >= 0) {
      const requestedEnd: number = offset + Math.floor(readRequest.length);
      if (requestedEnd < limit) {
        limit = requestedEnd;
      }
    }
    let remaining: number = limit - offset;
    let stopped: boolean = false;
    while (remaining > 0 && !session.closed && !stopped) {
      const want: number = Math.min(SMB_LOADER_CHUNK_BYTES, remaining);
      const chunk: ArrayBuffer = await client.readStream(session.fileHandle, offset, want);
      if (chunk.byteLength === 0) {
        break;
      }
      const data: ArrayBuffer = chunk.byteLength > remaining ? chunk.slice(0, remaining) : chunk;
      let accepted: number = 0;
      try {
        accepted = session.request.respondData(session.uuid, offset, data);
      } catch (err) {
        Logger.warn('SmbHttp', `loader respondData threw uuid=${session.uuid}`);
        stopped = true;
        break;
      }
      if (accepted === -3 || accepted === -2) {
        stopped = true;
        break;
      }
      if (accepted <= 0) {
        Logger.warn('SmbHttp', `loader respondData ret=${accepted} uuid=${session.uuid}`);
        stopped = true;
        break;
      }
      const advanced: number = Math.min(accepted, data.byteLength);
      offset += advanced;
      remaining -= advanced;
    }
    if (!stopped && !session.closed && remaining <= 0 && offset >= size) {
      this.notifyLoaderFinish(session, media.LoadingRequestError.LOADING_ERROR_SUCCESS);
    }
  }

  private notifyLoaderFinish(session: SmbLoaderSession, state: media.LoadingRequestError): void {
    try {
      session.request.finishLoading(session.uuid, state);
    } catch (err) { // silent-ok: finishLoading 失败时由播放器错误回调收敛
      Logger.warn('SmbHttp', `loader finish threw uuid=${session.uuid}`);
    }
  }

  private failLoaderSession(session: SmbLoaderSession, state: media.LoadingRequestError): void {
    if (session.closed) {
      return;
    }
    this.notifyLoaderFinish(session, state);
    this.releaseLoaderSession(session);
  }

  private loaderClose(uuid: number): void {
    const session: SmbLoaderSession | undefined = this.loaderSessions.get(uuid);
    if (session === undefined) {
      return;
    }
    this.releaseLoaderSession(session);
  }

  private finishLoaderActivity(session: SmbLoaderSession): void {
    if (!session.activeMarked) {
      return;
    }
    session.activeMarked = false;
    session.stream.markRequestEnd();
  }

  private releaseLoaderSession(session: SmbLoaderSession): void {
    if (session.closed) {
      return;
    }
    session.closed = true;
    session.pendingReads = [];
    this.loaderSessions.delete(session.uuid);
    const client: SmbClient | undefined = session.client;
    const handle: number = session.fileHandle;
    session.client = undefined;
    session.fileHandle = -1;
    if (client !== undefined && handle >= 0) {
      client.closeStream(handle).then((): void => {
        this.finishLoaderActivity(session);
      }, (_err: Object): void => {
        session.stream.discardClient(client);
        this.finishLoaderActivity(session);
      });
      return;
    }
    this.finishLoaderActivity(session);
  }

  unregister(token: string): void {
    const stream: SmbBridgeStream | undefined = this.tokens.get(token);
    if (stream === undefined) {
      return;
    }
    this.tokens.delete(token);
    const sessionIds: number[] = [];
    this.loaderSessions.forEach((session: SmbLoaderSession, uuid: number): void => {
      if (session.token === token) {
        sessionIds.push(uuid);
      }
    });
    for (let i = 0; i < sessionIds.length; i++) {
      const session: SmbLoaderSession | undefined = this.loaderSessions.get(sessionIds[i]);
      if (session !== undefined) {
        this.releaseLoaderSession(session);
      }
    }
    stream.release();
  }

  releaseConnection(connectionId: string): void {
    const matched: string[] = [];
    this.tokens.forEach((stream: SmbBridgeStream, token: string): void => {
      if (stream.connection.id === connectionId) {
        matched.push(token);
      }
    });
    for (let i = 0; i < matched.length; i++) {
      this.unregister(matched[i]);
    }
    this.pool.clearConnection(connectionId);
  }

  private pruneIdleTokens(now: number): void {
    const expired: string[] = [];
    this.tokens.forEach((stream: SmbBridgeStream, token: string): void => {
      if (!stream.released && stream.activeRequests === 0 &&
        now - stream.lastAccessMs > SMB_BRIDGE_TOKEN_TTL_MS) {
        expired.push(token);
      }
    });
    for (let i = 0; i < expired.length; i++) {
      this.unregister(expired[i]);
    }
    while (this.tokens.size > SMB_BRIDGE_MAX_TOKENS) {
      let oldestToken: string = '';
      let oldestTime: number = Number.MAX_SAFE_INTEGER;
      this.tokens.forEach((stream: SmbBridgeStream, token: string): void => {
        if (!stream.released && stream.activeRequests === 0 && stream.lastAccessMs < oldestTime) {
          oldestTime = stream.lastAccessMs;
          oldestToken = token;
        }
      });
      if (oldestToken.length === 0) {
        break;
      }
      this.unregister(oldestToken);
    }
  }
}

export const smbHttpBridge: SmbHttpBridge = new SmbHttpBridge();
