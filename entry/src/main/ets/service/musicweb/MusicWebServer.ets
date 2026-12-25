import { socket } from '@kit.NetworkKit';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { Logger } from '../../common/Logger';
import {
  buildErrorJson, buildFavoriteJson, buildWebAuthResultJson, buildWebLibraryJson, buildWebLibraryUnchangedJson,
  buildWebQuizResponseJson, buildWebSystemAuthStartJson, buildWebSystemAuthStatusJson
} from './MusicWebPayloads';
import {
  findHttpHeaderEnd, HttpHeadParseResult, HttpHeadStatus, HttpRequestHead, MUSIC_WEB_ASSET_VERSION,
  MUSIC_WEB_CHUNK_BYTES, MUSIC_WEB_HEAD_TIMEOUT_MS, MUSIC_WEB_MAX_BODY_BYTES, MUSIC_WEB_MAX_CONNECTIONS,
  MUSIC_WEB_MAX_HEAD_BYTES, MUSIC_WEB_MAX_STREAMS, parseHttpRequestHead, parseRangeHeader, RangeKind,
  RangeResolution, statusText, utf8Encode
} from './MusicWebProtocol';
import { resolveWebRoute, WebRoute, WebRouteKind } from './MusicWebRoutes';
import { MusicWebAudioFile, MusicWebHost } from './MusicWebHost';
import { generateWebQuiz, WebQuizDraft } from './MusicWebQuiz';
import {
  buildClearSessionCookie, buildSessionCookie, MUSIC_WEB_AUTH_COOKIE, MusicWebAuth, parseCookieValue,
  WebAnswerOutcome, WebAnswerResult, WebAuthRole, WebAuthSession, WebRateResult, webAuthRoleName,
  webAuthSessionTtlMs, WebRouteAccess, webRouteAccess
} from './MusicWebAuth';
import {
  MUSIC_WEB_SYSTEM_MAX_ID_LENGTH, MusicWebSystemAuth, WebSystemAuthPollResult, WebSystemAuthRequest,
  WebSystemAuthStartResult, WebSystemAuthStatus, webSystemAuthStatusName
} from './MusicWebSystemAuth';
import {
  generateWebPin, MusicWebPinAuth, WebPinVerifyOutcome, WebPinVerifyResult
} from './MusicWebPinAuth';

const MUSIC_WEB_COVER_READ_LIMIT_BYTES: number = 32 * 1024 * 1024;
const MUSIC_WEB_LOG_SCOPE: string = 'MusicWeb';
const MUSIC_WEB_HEX_DIGITS: string = '0123456789abcdef';

interface MusicWebFavoriteRequest {
  favorite?: boolean;
}

interface MusicWebAnswerRequest {
  quizId: string;
  selected: string[];
}

interface MusicWebSystemAuthCancelRequest {
  requestId?: string;
}

interface MusicWebPinRequest {
  pin?: string;
}

class MusicWebConnectionState {
  id: number;
  conn: socket.TCPSocketConnection;
  buffer: Uint8Array = new Uint8Array(0);
  headTimer: number = -1;
  handling: boolean = false;
  closed: boolean = false;
  finished: boolean = false;
  remoteIp: string = '';

  constructor(id: number, conn: socket.TCPSocketConnection) {
    this.id = id;
    this.conn = conn;
  }
}

/** 生成 32 位十六进制鉴权令牌（16 字节 CSPRNG）。 */
function generateAuthToken(): string {
  const random: cryptoFramework.Random = cryptoFramework.createRandom();
  const blob: cryptoFramework.DataBlob = random.generateRandomSync(16);
  const bytes: Uint8Array = blob.data;
  let out: string = '';
  for (let i = 0; i < bytes.length; i++) {
    const value: number = bytes[i] & 0xff;
    out += MUSIC_WEB_HEX_DIGITS.charAt((value >> 4) & 0x0f);
    out += MUSIC_WEB_HEX_DIGITS.charAt(value & 0x0f);
  }
  return out;
}

/** 生成 6 位十进制确认码（4 字节 CSPRNG 取模，不足补零），仅用于手机与网页人工比对。 */
function generateSystemAuthCode(): string {
  const random: cryptoFramework.Random = cryptoFramework.createRandom();
  const blob: cryptoFramework.DataBlob = random.generateRandomSync(4);
  const bytes: Uint8Array = blob.data;
  let value: number = 0;
  for (let i = 0; i < 4 && i < bytes.length; i++) {
    value = value * 256 + (bytes[i] & 0xff);
  }
  value = value % 1000000;
  let text: string = `${value}`;
  while (text.length < 6) {
    text = '0' + text;
  }
  return text;
}

/** 从 CSPRNG 生成 0..maxExclusive-1 的随机下标（用于 4 位 PIN 的字符选择）。 */
function randomPinIndex(maxExclusive: number): number {
  if (maxExclusive <= 1) {
    return 0;
  }
  const random: cryptoFramework.Random = cryptoFramework.createRandom();
  const blob: cryptoFramework.DataBlob = random.generateRandomSync(1);
  const bytes: Uint8Array = blob.data;
  const value: number = bytes.length > 0 ? (bytes[0] & 0xff) : 0;
  return value % maxExclusive;
}

function generateAccessPin(): string {
  return generateWebPin((maxExclusive: number): number => randomPinIndex(maxExclusive));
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
 * 鉴权：/api/auth/* 与静态页公开；数据接口需 Cookie 会话（会员 24h / 游客 2h），收藏仅会员可写，
 * 游客另有独立请求限流；会话与待答题跨 stop()/start() 保留（低功耗暂停恢复无需重答）。
 * 系统鉴权（/api/auth/system/*）由网页发起待确认请求，App 前台确认后签发同一会员会话；
 * 待确认请求在 stop()/clearAuth() 时清空，已签发会话按上述规则保留。
 * PIN 鉴权（/api/auth/pin）校验由 App 生成并展示的 4 位 PIN，成功后签发同一会员会话；
 * PIN 跨低功耗暂停/IP 变化重启保留，由 controller 在关闭/失败/释放时显式清空，stop() 不清 PIN。
 */
export class MusicWebServer {
  private server: socket.TCPSocketServer | undefined = undefined;
  private host: MusicWebHost | undefined = undefined;
  private readonly auth: MusicWebAuth;
  private readonly systemAuth: MusicWebSystemAuth;
  private readonly pinAuth: MusicWebPinAuth;
  private systemAuthListener: (() => void) | undefined = undefined;
  private connections: Map<number, MusicWebConnectionState> = new Map<number, MusicWebConnectionState>();
  private nextConnectionId: number = 1;
  private activeStreamCount: number = 0;
  private running: boolean = false;
  private lastActivityMs: number = 0;
  private libraryCacheKey: string = '';
  private libraryCacheJson: string = '';

  constructor() {
    this.auth = new MusicWebAuth((): number => Date.now(), (): string => generateAuthToken());
    this.systemAuth = new MusicWebSystemAuth(
      (): number => Date.now(),
      (): string => generateAuthToken(),
      (): WebAuthSession => this.auth.createSession(WebAuthRole.MEMBER),
      (): string => generateSystemAuthCode());
    this.pinAuth = new MusicWebPinAuth((): number => Date.now());
  }

  hasAccessPin(): boolean {
    return this.pinAuth.hasPin();
  }

  /** 生成并保存新的 4 位访问 PIN（数字+字母、无易混字符），返回大写 PIN。 */
  rotateAccessPin(): string {
    const pin: string = generateAccessPin();
    this.pinAuth.setPin(pin);
    return pin;
  }

  clearAccessPin(): void {
    this.pinAuth.clear();
  }

  setHost(host: MusicWebHost): void {
    this.host = host;
  }

  setSystemAuthListener(listener: (() => void) | undefined): void {
    this.systemAuthListener = listener;
  }

  /** 最早创建的待确认（PENDING）系统鉴权请求；没有返回 undefined。 */
  pendingSystemAuth(): WebSystemAuthRequest | undefined {
    return this.systemAuth.oldestPending();
  }

  isSystemAuthVerifying(requestId: string): boolean {
    return this.systemAuth.isVerifying(requestId);
  }

  beginSystemAuthVerify(requestId: string): boolean {
    const ok: boolean = this.systemAuth.beginVerify(requestId);
    if (ok) {
      this.notifySystemAuthChanged();
    }
    return ok;
  }

  approveSystemAuth(requestId: string): boolean {
    const session: WebAuthSession | undefined = this.systemAuth.approve(requestId);
    this.notifySystemAuthChanged();
    return session !== undefined;
  }

  denySystemAuth(requestId: string, error: string): boolean {
    const changed: boolean = this.systemAuth.deny(requestId, error);
    this.notifySystemAuthChanged();
    return changed;
  }

  /** 清空鉴权会话、待答题与 PIN 状态：仅在 App 释放服务器资源（doRelease）时调用；stop() 不清会话/PIN。 */
  clearAuth(): void {
    this.auth.clear();
    this.systemAuth.clearPending();
    this.pinAuth.clear();
    this.notifySystemAuthChanged();
  }

  private notifySystemAuthChanged(): void {
    const listener: (() => void) | undefined = this.systemAuthListener;
    if (listener === undefined) {
      return;
    }
    try {
      listener();
    } catch (error) {
      const err: BusinessError = error as BusinessError;
      Logger.warn(MUSIC_WEB_LOG_SCOPE, `system auth listener failed: ${err.message}`);
    }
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
    this.systemAuth.clearPending();
    this.notifySystemAuthChanged();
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

  private async remoteIpOf(state: MusicWebConnectionState): Promise<string> {
    if (state.remoteIp.length > 0) {
      return state.remoteIp;
    }
    try {
      const address: socket.NetAddress = await state.conn.getRemoteAddress();
      state.remoteIp = typeof address.address === 'string' ? address.address : '';
    } catch (err) { // silent-ok: 取对端地址失败时按空 IP 计答错限流，不影响正常请求
    }
    return state.remoteIp;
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
        case WebRouteKind.AUTH_STATUS:
          await this.handleAuthStatus(state, head);
          return;
        case WebRouteKind.AUTH_QUIZ:
          await this.handleAuthQuiz(state, host);
          return;
        case WebRouteKind.AUTH_ANSWER:
          await this.handleAuthAnswer(state, head, body);
          return;
        case WebRouteKind.AUTH_GUEST:
          await this.handleAuthGuest(state);
          return;
        case WebRouteKind.AUTH_SYSTEM_START:
          await this.handleAuthSystemStart(state);
          return;
        case WebRouteKind.AUTH_SYSTEM_STATUS:
          await this.handleAuthSystemStatus(state, route);
          return;
        case WebRouteKind.AUTH_SYSTEM_CANCEL:
          await this.handleAuthSystemCancel(state, head, body);
          return;
        case WebRouteKind.AUTH_PIN:
          await this.handleAuthPin(state, head, body);
          return;
        default:
          break;
      }
      const access: WebRouteAccess = webRouteAccess(route.kind);
      if (access !== WebRouteAccess.PUBLIC) {
        const session: WebAuthSession | undefined = this.auth.sessionFor(head.headers.get('cookie'));
        if (session === undefined) {
          await this.respondAuthResult(state, 401, false, false, '', 'unauthorized', 0, []);
          return;
        }
        if (access === WebRouteAccess.MEMBER && session.role !== WebAuthRole.MEMBER) {
          await this.respondAuthResult(state, 403, false, false, '', 'guest_forbidden', 0, []);
          return;
        }
        const rate: WebRateResult = this.auth.consumeRequest(session);
        if (!rate.allowed) {
          await this.respondAuthResult(state, 429, false, false, '', 'rate_limited', rate.retryAfterSec, []);
          return;
        }
      }
      switch (route.kind) {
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

  private sessionCookie(session: WebAuthSession): string {
    return buildSessionCookie(session.token, Math.floor(webAuthSessionTtlMs(session.role) / 1000));
  }

  private async respondAuthResult(state: MusicWebConnectionState, status: number, ok: boolean, authed: boolean,
    role: string, error: string, retryAfterSec: number, extraHeaders: string[]): Promise<void> {
    await this.respondJson(state, status, buildWebAuthResultJson(ok, authed, role, error, retryAfterSec),
      'no-store', false, extraHeaders);
  }

  private async handleAuthStatus(state: MusicWebConnectionState, head: HttpRequestHead): Promise<void> {
    const cookieHeader: string | undefined = head.headers.get('cookie');
    const session: WebAuthSession | undefined = this.auth.sessionFor(cookieHeader);
    if (session !== undefined) {
      await this.respondAuthResult(state, 200, true, true, webAuthRoleName(session.role), '', 0, []);
      return;
    }
    const extraHeaders: string[] = [];
    if (parseCookieValue(cookieHeader, MUSIC_WEB_AUTH_COOKIE).length > 0) {
      extraHeaders.push(buildClearSessionCookie());
    }
    await this.respondAuthResult(state, 200, true, false, '', '', 0, extraHeaders);
  }

  private async handleAuthQuiz(state: MusicWebConnectionState, host: MusicWebHost): Promise<void> {
    // 每次进入网页都需重新鉴权：即使浏览器仍带旧会话 Cookie 也不自动放行，始终出新题
    const draft: WebQuizDraft | undefined = generateWebQuiz(host.quizCatalog(), Date.now(), (): number => Math.random());
    if (draft === undefined) {
      // 曲库过小或无可用听歌统计：没有可保护数据，直接发放会员会话
      const created: WebAuthSession = this.auth.createSession(WebAuthRole.MEMBER);
      await this.respondAuthResult(state, 200, true, true, 'member', '', 0, [this.sessionCookie(created)]);
      return;
    }
    const correctIds: string[] = [];
    for (let i = 0; i < draft.options.length; i++) {
      if (draft.options[i].correct) {
        correctIds.push(draft.options[i].id);
      }
    }
    const quizId: string = this.auth.registerQuiz(correctIds, draft.multi);
    if (quizId.length === 0) {
      await this.respondErrorAndFinish(state, 500, 'internal_error');
      return;
    }
    await this.respondJson(state, 200, buildWebQuizResponseJson(quizId, draft), 'no-store', false);
  }

  private async handleAuthAnswer(state: MusicWebConnectionState, head: HttpRequestHead,
    body: Uint8Array): Promise<void> {
    const contentType: string = head.headers.get('content-type') ?? '';
    if (contentType.toLowerCase().indexOf('application/json') < 0) {
      await this.respondErrorAndFinish(state, 415, 'unsupported_media_type');
      return;
    }
    const bodyText: string = asciiDecodeBytes(body, 0, body.length);
    let parsed: MusicWebAnswerRequest | undefined = undefined;
    try {
      parsed = JSON.parse(bodyText) as MusicWebAnswerRequest;
    } catch (err) {
      parsed = undefined;
    }
    if (parsed === undefined || typeof parsed.quizId !== 'string' || parsed.quizId.length === 0 ||
      parsed.quizId.length > 64 || !Array.isArray(parsed.selected)) {
      await this.respondErrorAndFinish(state, 400, 'bad_request');
      return;
    }
    const rawSelected: string[] = parsed.selected;
    if (rawSelected.length === 0 || rawSelected.length > 6) {
      await this.respondErrorAndFinish(state, 400, 'bad_request');
      return;
    }
    const selected: string[] = [];
    for (let i = 0; i < rawSelected.length; i++) {
      const item: string = rawSelected[i];
      if (typeof item !== 'string' || item.length === 0 || item.length > 8) {
        await this.respondErrorAndFinish(state, 400, 'bad_request');
        return;
      }
      selected.push(item);
    }
    const ip: string = await this.remoteIpOf(state);
    const result: WebAnswerResult = this.auth.submitAnswer(parsed.quizId, selected, ip);
    switch (result.outcome) {
      case WebAnswerOutcome.OK: {
        const session: WebAuthSession = this.auth.createSession(WebAuthRole.MEMBER);
        await this.respondAuthResult(state, 200, true, true, 'member', '', 0, [this.sessionCookie(session)]);
        return;
      }
      case WebAnswerOutcome.WRONG:
        await this.respondAuthResult(state, 200, false, false, '', 'wrong_answer', 0, []);
        return;
      case WebAnswerOutcome.EXPIRED:
        await this.respondAuthResult(state, 400, false, false, '', 'quiz_expired', 0, []);
        return;
      case WebAnswerOutcome.RATE_LIMITED:
        await this.respondAuthResult(state, 429, false, false, '', 'rate_limited', result.retryAfterSec, []);
        return;
      default:
        await this.respondAuthResult(state, 400, false, false, '', 'bad_request', 0, []);
        return;
    }
  }

  private async handleAuthGuest(state: MusicWebConnectionState): Promise<void> {
    const session: WebAuthSession = this.auth.createSession(WebAuthRole.GUEST);
    await this.respondAuthResult(state, 200, true, true, 'guest', '', 0, [this.sessionCookie(session)]);
  }

  private async handleAuthPin(state: MusicWebConnectionState, head: HttpRequestHead,
    body: Uint8Array): Promise<void> {
    const contentType: string = head.headers.get('content-type') ?? '';
    if (contentType.toLowerCase().indexOf('application/json') < 0) {
      await this.respondErrorAndFinish(state, 415, 'unsupported_media_type');
      return;
    }
    const bodyText: string = asciiDecodeBytes(body, 0, body.length);
    let parsed: MusicWebPinRequest | undefined = undefined;
    try {
      parsed = JSON.parse(bodyText) as MusicWebPinRequest;
    } catch (err) {
      parsed = undefined;
    }
    if (parsed === undefined || typeof parsed.pin !== 'string' || parsed.pin.length === 0 ||
      parsed.pin.length > 16) {
      await this.respondErrorAndFinish(state, 400, 'bad_request');
      return;
    }
    const ip: string = await this.remoteIpOf(state);
    const result: WebPinVerifyResult = this.pinAuth.verify(parsed.pin, ip);
    switch (result.outcome) {
      case WebPinVerifyOutcome.OK: {
        const session: WebAuthSession = this.auth.createSession(WebAuthRole.MEMBER);
        await this.respondAuthResult(state, 200, true, true, 'member', '', 0, [this.sessionCookie(session)]);
        return;
      }
      case WebPinVerifyOutcome.WRONG:
        await this.respondAuthResult(state, 200, false, false, '', 'wrong_pin', 0, []);
        return;
      case WebPinVerifyOutcome.RATE_LIMITED:
        await this.respondAuthResult(state, 429, false, false, '', 'rate_limited', result.retryAfterSec, []);
        return;
      case WebPinVerifyOutcome.UNAVAILABLE:
        await this.respondAuthResult(state, 503, false, false, '', 'pin_unavailable', 0, []);
        return;
      default:
        await this.respondAuthResult(state, 500, false, false, '', 'internal_error', 0, []);
        return;
    }
  }

  private async handleAuthSystemStart(state: MusicWebConnectionState): Promise<void> {
    const ip: string = await this.remoteIpOf(state);
    const result: WebSystemAuthStartResult = this.systemAuth.createRequest(ip);
    if (result.ok) {
      this.notifySystemAuthChanged();
      await this.respondJson(state, 200, buildWebSystemAuthStartJson(true, result.requestId, result.code,
        result.expiresInSec, result.pollIntervalMs, '', 0), 'no-store', false);
      return;
    }
    if (result.error === 'rate_limited') {
      await this.respondJson(state, 429, buildWebSystemAuthStartJson(false, '', '', 0, result.pollIntervalMs,
        'rate_limited', result.retryAfterSec), 'no-store', false);
      return;
    }
    await this.respondJson(state, 503, buildWebSystemAuthStartJson(false, '', '', 0, result.pollIntervalMs,
      result.error, result.retryAfterSec), 'no-store', false);
  }

  private async handleAuthSystemStatus(state: MusicWebConnectionState, route: WebRoute): Promise<void> {
    const poll: WebSystemAuthPollResult = this.systemAuth.poll(route.id);
    const statusName: string = webSystemAuthStatusName(poll.status);
    if (poll.status === WebSystemAuthStatus.APPROVED && poll.session !== undefined) {
      const session: WebAuthSession = poll.session;
      await this.respondJson(state, 200, buildWebSystemAuthStatusJson(true, statusName, true,
        webAuthRoleName(session.role), '', 0), 'no-store', false, [this.sessionCookie(session)]);
      return;
    }
    await this.respondJson(state, 200, buildWebSystemAuthStatusJson(true, statusName, false, '',
      poll.error, poll.retryAfterSec), 'no-store', false);
  }

  private async handleAuthSystemCancel(state: MusicWebConnectionState, head: HttpRequestHead,
    body: Uint8Array): Promise<void> {
    const contentType: string = head.headers.get('content-type') ?? '';
    if (contentType.toLowerCase().indexOf('application/json') < 0) {
      await this.respondErrorAndFinish(state, 415, 'unsupported_media_type');
      return;
    }
    const bodyText: string = asciiDecodeBytes(body, 0, body.length);
    let parsed: MusicWebSystemAuthCancelRequest | undefined = undefined;
    try {
      parsed = JSON.parse(bodyText) as MusicWebSystemAuthCancelRequest;
    } catch (err) {
      parsed = undefined;
    }
    if (parsed === undefined || typeof parsed.requestId !== 'string' || parsed.requestId.length === 0 ||
      parsed.requestId.length > MUSIC_WEB_SYSTEM_MAX_ID_LENGTH) {
      await this.respondErrorAndFinish(state, 400, 'bad_request');
      return;
    }
    const result: WebSystemAuthPollResult | undefined = this.systemAuth.cancel(parsed.requestId);
    if (result === undefined) {
      await this.respondJson(state, 400, buildWebSystemAuthStatusJson(false, 'expired', false, '',
        'not_found', 0), 'no-store', false);
      return;
    }
    this.notifySystemAuthChanged();
    await this.respondJson(state, 200, buildWebSystemAuthStatusJson(true,
      webSystemAuthStatusName(result.status), false, '', result.error, 0), 'no-store', false);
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
    const isDynamicAsset: boolean = asset.rawPath === 'web/index.html' ||
      asset.rawPath === 'web/app.css' || asset.rawPath === 'web/app.js';
    const cacheControl: string = isDynamicAsset ? 'no-cache' : 'public, max-age=3600';
    const extraHeaders: string[] = [`X-NightSea-Web-Version: ${MUSIC_WEB_ASSET_VERSION}`];
    await this.respondBytes(state, 200, asset.contentType, bytes, cacheControl, head.method === 'HEAD',
      extraHeaders);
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
    const json: string | undefined = route.source.length > 0
      ? await host.sourceLyricsJson(route.id, route.source)
      : host.lyricsJson(route.id);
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
