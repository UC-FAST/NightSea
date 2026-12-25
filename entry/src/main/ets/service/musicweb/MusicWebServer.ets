import { socket } from '@kit.NetworkKit';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import {
  buildErrorJson, buildFavoriteJson, buildWebLibraryJson, buildWebLibraryUnchangedJson
} from './MusicWebPayloads';
import {
  findHttpHeaderEnd, HttpHeadParseResult, HttpHeadStatus, HttpRequestHead, MUSIC_WEB_CHUNK_BYTES,
  MUSIC_WEB_HEAD_TIMEOUT_MS, MUSIC_WEB_MAX_BODY_BYTES, MUSIC_WEB_MAX_CONNECTIONS, MUSIC_WEB_MAX_HEAD_BYTES,
  MUSIC_WEB_MAX_STREAMS, parseHttpRequestHead, parseRangeHeader, RangeKind, RangeResolution, statusText,
  utf8Encode
} from './MusicWebProtocol';
import { resolveWebRoute, WebRoute, WebRouteKind } from './MusicWebRoutes';
import { MusicWebAudioFile, MusicWebHost } from './MusicWebHost';

const MUSIC_WEB_COVER_READ_LIMIT_BYTES: number = 32 * 1024 * 1024;
const MUSIC_WEB_LOG_SCOPE: string = 'MusicWeb';

interface MusicWebFavoriteRequest {
  favorite?: boolean;
}

class MusicWebConnectionState {
  id: number;
  conn: socket.TCPSocketConnection;
  buffer: Uint8Array = new Uint8Array(0);
  headTimer: number = -1;
  handling: boolean = false;
  closed: boolean = false;
  finished: boolean = false;

  constructor(id: number, conn: socket.TCPSocketConnection) {
    this.id = id;
    this.conn = conn;
  }
}

function toArrayBuffer(data: Uint8Array): ArrayBuffer {
  if (data.byteOffset === 0 && data.byteLength === data.buffer.byteLength) {
    return data.buffer as ArrayBuffer;
  }
  return data.buffer.slice(data.byteOffset, data.byteOffset + data.byteLength) as ArrayBuffer;
}

function concatBytes(first: Uint8Array, second: Uint8Array): Uint8Array {
  const merged: Uint8Array = new Uint8Array(first.length + second.length);
  merged.set(first, 0);
  merged.set(second, first.length);
  return merged;
}

function asciiDecodeBytes(bytes: Uint8Array, start: number, end: number): string {
  let out: string = '';
  const limit: number = Math.min(end, bytes.length);
  for (let i = start; i < limit; i++) {
    out += String.fromCharCode(bytes[i]);
  }
  return out;
}

/**
 * 本地音乐 Web 服务器：基于 TCPSocketServer 的最小 HTTP/1.1（GET/HEAD/POST）。
 * 每个响应带 Connection: close 并在发送完成后关闭连接；音频流支持单段 Range。
 * 数据与文件均经 MusicWebHost 读取，服务器本身不依赖 PlayerViewModel。
 */
export class MusicWebServer {
  private server: socket.TCPSocketServer | undefined = undefined;
  private host: MusicWebHost | undefined = undefined;
  private connections: Map<number, MusicWebConnectionState> = new Map<number, MusicWebConnectionState>();
  private nextConnectionId: number = 1;
  private activeStreamCount: number = 0;
  private running: boolean = false;
  private lastActivityMs: number = 0;
  private libraryCacheKey: string = '';
  private libraryCacheJson: string = '';

  setHost(host: MusicWebHost): void {
    this.host = host;
  }

  isRunning(): boolean {
    return this.running;
  }

  lastActivityAt(): number {
    return this.lastActivityMs;
  }

  activeConnections(): number {
    return this.connections.size;
  }

  activeStreams(): number {
    return this.activeStreamCount;
  }

  /** 绑定到指定本机 IPv4 并开始监听；返回实际端口（bind 冲突时系统可能改分配随机端口）。 */
  async start(address: string, port: number): Promise<number> {
    await this.stop();
    const server: socket.TCPSocketServer = socket.constructTCPSocketServerInstance();
    this.server = server;
    this.running = true;
    this.lastActivityMs = Date.now();
    server.on('connect', (conn: socket.TCPSocketConnection): void => {
      this.onConnect(conn);
    });
    server.on('error', (err: BusinessError): void => {
      Logger.warn(MUSIC_WEB_LOG_SCOPE, `server error: ${err.code} ${err.message}`);
    });
    try {
      await server.listen({ address: address, port: port, family: 1 });
      const local: socket.NetAddress = await server.getLocalAddress();
      const localPort: number = local.port !== undefined ? local.port : 0;
      return localPort > 0 ? localPort : port;
    } catch (error) {
      const err: BusinessError = error as BusinessError;
      Logger.warn(MUSIC_WEB_LOG_SCOPE, `listen failed: ${err.code} ${err.message}`);
      this.running = false;
      this.server = undefined;
      this.detachServer(server);
      throw new Error(`listen failed: ${err.code}`);
    }
  }

  /** 停止监听并关闭所有活动连接。 */
  async stop(): Promise<void> {
    this.running = false;
    const server: socket.TCPSocketServer | undefined = this.server;
    this.server = undefined;
    if (server !== undefined) {
      this.detachServer(server);
      await this.closeServerQuietly(server);
    }
    const ids: number[] = [];
    this.connections.forEach((_state: MusicWebConnectionState, id: number): void => {
      ids.push(id);
    });
    for (let i = 0; i < ids.length; i++) {
      const state: MusicWebConnectionState | undefined = this.connections.get(ids[i]);
      if (state !== undefined) {
        await this.finishConnection(state);
      }
    }
    this.connections.clear();
    this.libraryCacheKey = '';
    this.libraryCacheJson = '';
    this.lastActivityMs = Date.now();
  }

  private detachServer(server: socket.TCPSocketServer): void {
    try {
      server.off('connect');
    } catch (err) { // silent-ok: 未监听时 off 失败可忽略
    }
    try {
      server.off('error');
    } catch (err) { // silent-ok: 未监听时 off 失败可忽略
    }
  }

  private async closeServerQuietly(server: socket.TCPSocketServer): Promise<void> {
    try {
      await server.close();
    } catch (err) { // silent-ok: 服务器已停止/未监听时 close 报错可忽略
    }
  }

  private touch(): void {
    this.lastActivityMs = Date.now();
  }

  private onConnect(conn: socket.TCPSocketConnection): void {
    if (!this.running) {
      void this.rejectAndRelease(conn, 503, 'unavailable');
      return;
    }
    if (this.connections.size >= MUSIC_WEB_MAX_CONNECTIONS) {
      void this.rejectAndRelease(conn, 503, 'busy');
      return;
    }
    const state: MusicWebConnectionState = new MusicWebConnectionState(this.nextConnectionId++, conn);
    this.connections.set(state.id, state);
    this.touch();
    conn.on('message', (info: socket.SocketMessageInfo): void => {
      this.onMessage(state, info);
    });
    conn.on('close', (): void => {
      state.closed = true;
      this.cleanupConnection(state);
    });
    conn.on('error', (err: BusinessError): void => {
      state.closed = true;
      Logger.warn(MUSIC_WEB_LOG_SCOPE, `connection error: ${err.code}`);
      this.cleanupConnection(state);
    });
    state.headTimer = setTimeout((): void => {
      state.headTimer = -1;
      if (!state.handling && !state.closed) {
        state.closed = true;
        this.cleanupConnection(state);
        void this.closeConnectionQuietly(conn);
      }
    }, MUSIC_WEB_HEAD_TIMEOUT_MS);
  }

  private cleanupConnection(state: MusicWebConnectionState): void {
    if (state.headTimer >= 0) {
      clearTimeout(state.headTimer);
      state.headTimer = -1;
    }
    this.connections.delete(state.id);
  }

  private async closeConnectionQuietly(conn: socket.TCPSocketConnection): Promise<void> {
    try {
      await conn.close();
    } catch (err) { // silent-ok: 对端已断开时 close 抛错可忽略
    }
  }

  private async finishConnection(state: MusicWebConnectionState): Promise<void> {
    if (state.headTimer >= 0) {
      clearTimeout(state.headTimer);
      state.headTimer = -1;
    }
    this.connections.delete(state.id);
    if (state.finished) {
      return;
    }
    state.finished = true;
    state.closed = true;
    await this.closeConnectionQuietly(state.conn);
    this.touch();
  }

  private onMessage(state: MusicWebConnectionState, info: socket.SocketMessageInfo): void {
    if (state.closed || state.handling) {
      return;
    }
    const chunk: Uint8Array = new Uint8Array(info.message);
    if (chunk.length === 0) {
      return;
    }
    if (state.buffer.length + chunk.length > MUSIC_WEB_MAX_HEAD_BYTES + MUSIC_WEB_MAX_BODY_BYTES + 64) {
      state.handling = true;
      void this.respondErrorAndFinish(state, 431, 'request_too_large');
      return;
    }
    state.buffer = concatBytes(state.buffer, chunk);
    const parsed: HttpHeadParseResult = parseHttpRequestHead(state.buffer);
    if (parsed.status === HttpHeadStatus.INCOMPLETE) {
      return;
    }
    if (parsed.status === HttpHeadStatus.INVALID) {
      state.handling = true;
      const status: number = findHttpHeaderEnd(state.buffer) < 0 ? 431 : 400;
      void this.respondErrorAndFinish(state, status, 'bad_request');
      return;
    }
    const request: HttpRequestHead = parsed.request;
    let body: Uint8Array = new Uint8Array(0);
    if (request.method === 'POST') {
      if (request.hasContentLength && request.contentLength > MUSIC_WEB_MAX_BODY_BYTES) {
        state.handling = true;
        void this.respondErrorAndFinish(state, 413, 'payload_too_large');
        return;
      }
      const expectedBody: number = request.hasContentLength ? request.contentLength : 0;
      if (state.buffer.length < parsed.headBytes + expectedBody) {
        return;
      }
      body = state.buffer.slice(parsed.headBytes, parsed.headBytes + expectedBody);
    }
    state.handling = true;
    state.buffer = new Uint8Array(0);
    void this.handleRequest(state, request, body);
  }

  private async rejectAndRelease(conn: socket.TCPSocketConnection, status: number, error: string): Promise<void> {
    try {
      const body: Uint8Array = utf8Encode(buildErrorJson(error));
      const head: Uint8Array = this.buildHeadBytes(status, 'application/json; charset=utf-8', body.length,
        'no-store', []);
      await conn.send({ data: toArrayBuffer(concatBytes(head, body)) });
    } catch (err) {
      Logger.warn(MUSIC_WEB_LOG_SCOPE, 'reject send failed');
    }
    await this.closeConnectionQuietly(conn);
  }

  private buildHeadBytes(status: number, contentType: string, contentLength: number, cacheControl: string,
    extraHeaders: string[]): Uint8Array {
    let text: string = `HTTP/1.1 ${status} ${statusText(status)}\r\n`;
    if (contentType.length > 0) {
      text += `Content-Type: ${contentType}\r\n`;
    }
    text += `Content-Length: ${contentLength}\r\n`;
    if (cacheControl.length > 0) {
      text += `Cache-Control: ${cacheControl}\r\n`;
    }
    for (let i = 0; i < extraHeaders.length; i++) {
      text += `${extraHeaders[i]}\r\n`;
    }
    text += 'Connection: close\r\nX-Content-Type-Options: nosniff\r\n\r\n';
    return utf8Encode(text);
  }

  private async sendAll(state: MusicWebConnectionState, data: Uint8Array): Promise<boolean> {
    if (state.closed || state.finished) {
      return false;
    }
    let offset: number = 0;
    try {
      while (offset < data.length) {
        if (state.closed) {
          return false;
        }
        const end: number = Math.min(offset + MUSIC_WEB_CHUNK_BYTES, data.length);
        const slice: Uint8Array = data.subarray(offset, end);
        await state.conn.send({ data: toArrayBuffer(slice) });
        this.touch();
        offset = end;
      }
      return !state.closed;
    } catch (error) {
      const err: BusinessError = error as BusinessError;
      Logger.warn(MUSIC_WEB_LOG_SCOPE, `send failed: ${err.code}`);
      state.closed = true;
      return false;
    }
  }

  private async respondBytes(state: MusicWebConnectionState, status: number, contentType: string,
    body: Uint8Array, cacheControl: string, headOnly: boolean, extraHeaders: string[] = []): Promise<void> {
    const head: Uint8Array = this.buildHeadBytes(status, contentType, body.length, cacheControl, extraHeaders);
    const ok: boolean = await this.sendAll(state, head);
    if (ok && !headOnly && body.length > 0) {
      await this.sendAll(state, body);
    }
    await this.finishConnection(state);
  }

  private async respondJson(state: MusicWebConnectionState, status: number, json: string, cacheControl: string,
    headOnly: boolean, extraHeaders: string[] = []): Promise<void> {
    await this.respondBytes(state, status, 'application/json; charset=utf-8', utf8Encode(json), cacheControl,
      headOnly, extraHeaders);
  }

  private async respondErrorAndFinish(state: MusicWebConnectionState, status: number, error: string,
    extraHeaders: string[] = []): Promise<void> {
    await this.respondJson(state, status, buildErrorJson(error), 'no-store', false, extraHeaders);
  }

  private async handleRequest(state: MusicWebConnectionState, head: HttpRequestHead, body: Uint8Array): Promise<void> {
    const host: MusicWebHost | undefined = this.host;
    try {
      if (host === undefined) {
        await this.respondErrorAndFinish(state, 503, 'unavailable');
        return;
      }
      const route: WebRoute = resolveWebRoute(head.method, head.path, head.query);
      switch (route.kind) {
        case WebRouteKind.BAD_REQUEST:
          await this.respondErrorAndFinish(state, 400, 'bad_request');
          return;
        case WebRouteKind.NOT_FOUND:
          await this.respondErrorAndFinish(state, 404, 'not_found');
          return;
        case WebRouteKind.METHOD_NOT_ALLOWED:
          await this.respondErrorAndFinish(state, 405, 'method_not_allowed', [`Allow: ${route.allowedMethods}`]);
          return;
        case WebRouteKind.STATIC:
          await this.handleStatic(state, head, route, host);
          return;
        case WebRouteKind.LIBRARY:
          await this.handleLibrary(state, head, route, host);
          return;
        case WebRouteKind.LYRICS:
          await this.handleLyrics(state, route, host);
          return;
        case WebRouteKind.COVER:
          await this.handleCover(state, route, host);
          return;
        case WebRouteKind.STREAM:
          await this.handleStream(state, head, route, host);
          return;
        case WebRouteKind.FAVORITE:
          await this.handleFavorite(state, head, route, body, host);
          return;
        default:
          await this.respondErrorAndFinish(state, 404, 'not_found');
          return;
      }
    } catch (error) {
      const err: BusinessError = error as BusinessError;
      Logger.warn(MUSIC_WEB_LOG_SCOPE, `request failed ${head.method} ${head.path}: ${err.message}`);
      await this.respondErrorAndFinish(state, 500, 'internal_error');
    }
  }

  private async handleStatic(state: MusicWebConnectionState, head: HttpRequestHead, route: WebRoute,
    host: MusicWebHost): Promise<void> {
    const asset = route.asset;
    if (asset === undefined) {
      await this.respondErrorAndFinish(state, 404, 'not_found');
      return;
    }
    const bytes: Uint8Array | undefined = host.staticAsset(asset.rawPath);
    if (bytes === undefined || bytes.length === 0) {
      await this.respondErrorAndFinish(state, 404, 'not_found');
      return;
    }
    const cacheControl: string = asset.rawPath === 'web/index.html' ? 'no-cache' : 'public, max-age=3600';
    await this.respondBytes(state, 200, asset.contentType, bytes, cacheControl, head.method === 'HEAD');
  }

  private async handleLibrary(state: MusicWebConnectionState, head: HttpRequestHead, route: WebRoute,
    host: MusicWebHost): Promise<void> {
    const snapshot = host.librarySnapshot();
    const lowPowerTag: string = snapshot.lowPower ? '1' : '0';
    const key: string = `${snapshot.rev}|${lowPowerTag}`;
    let json: string = '';
    if (route.rev.length > 0 && route.rev === snapshot.rev) {
      json = buildWebLibraryUnchangedJson(snapshot.rev, snapshot.lowPower);
    } else if (this.libraryCacheKey === key && this.libraryCacheJson.length > 0) {
      json = this.libraryCacheJson;
    } else {
      json = buildWebLibraryJson(snapshot.rev, snapshot.lowPower, snapshot.songs);
      this.libraryCacheKey = key;
      this.libraryCacheJson = json;
    }
    await this.respondJson(state, 200, json, 'no-store', head.method === 'HEAD');
  }

  private async handleLyrics(state: MusicWebConnectionState, route: WebRoute, host: MusicWebHost): Promise<void> {
    const json: string | undefined = host.lyricsJson(route.id);
    if (json === undefined) {
      await this.respondErrorAndFinish(state, 404, 'not_found');
      return;
    }
    await this.respondJson(state, 200, json, 'no-store', false);
  }

  private async handleCover(state: MusicWebConnectionState, route: WebRoute, host: MusicWebHost): Promise<void> {
    if (!host.songExists(route.id)) {
      await this.respondErrorAndFinish(state, 404, 'not_found');
      return;
    }
    let path: string = host.coverPathFor(route.id);
    let isDefault: boolean = false;
    try {
      if (path.length === 0) {
        path = await host.defaultCoverPath();
        isDefault = true;
      }
    } catch (error) {
      const err: BusinessError = error as BusinessError;
      Logger.warn(MUSIC_WEB_LOG_SCOPE, `default cover failed: ${err.message}`);
      path = '';
    }
    const bytes: Uint8Array | undefined = path.length > 0 ? this.readWholeFile(path) : undefined;
    if (bytes === undefined) {
      await this.respondErrorAndFinish(state, 404, 'not_found');
      return;
    }
    await this.respondBytes(state, 200, 'image/png', bytes, isDefault ? 'public, max-age=600' : 'public, max-age=86400',
      false);
  }

  private readWholeFile(path: string): Uint8Array | undefined {
    let file: fileIo.File | undefined = undefined;
    try {
      file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
      const stat: fileIo.Stat = fileIo.statSync(file.fd);
      const size: number = stat.size;
      if (size <= 0 || size > MUSIC_WEB_COVER_READ_LIMIT_BYTES) {
        return undefined;
      }
      const buffer: ArrayBuffer = new ArrayBuffer(size);
      let total: number = 0;
      while (total < size) {
        const want: number = size - total;
        const read: number = fileIo.readSync(file.fd, buffer, { offset: total, length: want });
        if (read <= 0) {
          break;
        }
        total += read;
      }
      if (total <= 0) {
        return undefined;
      }
      return total === size ? new Uint8Array(buffer) : new Uint8Array(buffer, 0, total);
    } catch (error) {
      const err: BusinessError = error as BusinessError;
      Logger.warn(MUSIC_WEB_LOG_SCOPE, `cover read failed: ${err.code}`);
      return undefined;
    } finally {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (err) { // silent-ok: 关闭只读封面文件失败不影响响应
        }
      }
    }
  }

  private async handleFavorite(state: MusicWebConnectionState, head: HttpRequestHead, route: WebRoute,
    body: Uint8Array, host: MusicWebHost): Promise<void> {
    const contentType: string = head.headers.get('content-type') ?? '';
    if (contentType.toLowerCase().indexOf('application/json') < 0) {
      await this.respondErrorAndFinish(state, 415, 'unsupported_media_type');
      return;
    }
    const bodyText: string = asciiDecodeBytes(body, 0, body.length);
    let parsed: MusicWebFavoriteRequest | undefined = undefined;
    try {
      parsed = JSON.parse(bodyText) as MusicWebFavoriteRequest;
    } catch (err) {
      parsed = undefined;
    }
    if (parsed === undefined || typeof parsed.favorite !== 'boolean') {
      await this.respondErrorAndFinish(state, 400, 'bad_request');
      return;
    }
    const requested: boolean = parsed.favorite === true;
    const result: boolean | undefined = host.setFavorite(route.id, requested);
    if (result === undefined) {
      await this.respondErrorAndFinish(state, 404, 'not_found');
      return;
    }
    const rev: string = host.librarySnapshot().rev;
    await this.respondJson(state, 200, buildFavoriteJson(true, result, rev, ''), 'no-store', false);
  }

  private async handleStream(state: MusicWebConnectionState, head: HttpRequestHead, route: WebRoute,
    host: MusicWebHost): Promise<void> {
    let audio: MusicWebAudioFile | undefined = undefined;
    let slotHeld: boolean = false;
    try {
      if (this.activeStreamCount >= MUSIC_WEB_MAX_STREAMS) {
        await this.respondErrorAndFinish(state, 503, 'busy');
        return;
      }
      audio = await host.openAudio(route.id);
      if (audio === undefined) {
        await this.respondErrorAndFinish(state, 404, 'not_found');
        return;
      }
      if (audio.size <= 0) {
        await this.respondErrorAndFinish(state, 404, 'empty_file');
        return;
      }
      let start: number = 0;
      let end: number = audio.size - 1;
      let status: number = 200;
      const rangeHeader: string | undefined = head.headers.get('range');
      if (rangeHeader !== undefined) {
        const range: RangeResolution = parseRangeHeader(rangeHeader, audio.size);
        if (range.kind === RangeKind.UNSATISFIABLE) {
          await this.respondErrorAndFinish(state, 416, 'range_not_satisfiable',
            [`Content-Range: bytes */${audio.size}`]);
          return;
        }
        if (range.kind === RangeKind.PARTIAL) {
          status = 206;
          start = range.start;
          end = range.end;
        }
      }
      const length: number = end - start + 1;
      const extraHeaders: string[] = ['Accept-Ranges: bytes'];
      if (status === 206) {
        extraHeaders.push(`Content-Range: bytes ${start}-${end}/${audio.size}`);
      }
      this.activeStreamCount++;
      slotHeld = true;
      const responseHead: Uint8Array = this.buildHeadBytes(status, audio.contentType, length, 'no-store',
        extraHeaders);
      let offset: number = start;
      let remaining: number = length;
      if (await this.sendAll(state, responseHead) && head.method !== 'HEAD') {
        while (remaining > 0 && !state.closed) {
          const want: number = Math.min(MUSIC_WEB_CHUNK_BYTES, remaining);
          const buffer: ArrayBuffer = new ArrayBuffer(want);
          const read: number = fileIo.readSync(audio.fd, buffer, { offset: offset, length: want });
          if (read <= 0) {
            break;
          }
          const chunk: Uint8Array = read === want ? new Uint8Array(buffer) : new Uint8Array(buffer, 0, read);
          if (!(await this.sendAll(state, chunk))) {
            break;
          }
          offset += read;
          remaining -= read;
        }
      }
    } catch (error) {
      const err: BusinessError = error as BusinessError;
      Logger.warn(MUSIC_WEB_LOG_SCOPE, `stream failed ${route.id}: ${err.code} ${err.message}`);
    } finally {
      if (audio !== undefined) {
        try {
          audio.close();
        } catch (err) { // silent-ok: 音频文件句柄已被释放时 close 报错可忽略
        }
      }
      if (slotHeld) {
        this.activeStreamCount = Math.max(0, this.activeStreamCount - 1);
      }
      await this.finishConnection(state);
    }
  }
}
