/**
 * 本地音乐 Web 服务器纯协议工具：HTTP/1.1 请求头解析、Range、静态资源白名单、
 * 地址格式与低功耗空闲判定。无 Kit 依赖，可直接单测。
 */

export const MUSIC_WEB_PORT: number = 8380;
export const MUSIC_WEB_CHUNK_BYTES: number = 128 * 1024;
export const MUSIC_WEB_MAX_HEAD_BYTES: number = 8192;
export const MUSIC_WEB_MAX_CONNECTIONS: number = 16;
export const MUSIC_WEB_MAX_STREAMS: number = 4;
export const MUSIC_WEB_MAX_BODY_BYTES: number = 1024;
export const MUSIC_WEB_MAX_ID_LENGTH: number = 128;
export const MUSIC_WEB_HEAD_TIMEOUT_MS: number = 10000;
export const MUSIC_WEB_IDLE_TIMEOUT_MS: number = 10 * 60 * 1000;
export const MUSIC_WEB_IDLE_TICK_MS: number = 30000;
/** 网页端曲库轮询间隔（非低功耗时）；网页 app.js 使用同名常量值。 */
export const MUSIC_WEB_POLL_INTERVAL_MS: number = 20000;
/** 网页静态资源版本：每次修改 rawfile/web 下 HTML/CSS/JS 时与 app.js 的 WEB_VERSION、index.html 查询串同步递增。 */
export const MUSIC_WEB_ASSET_VERSION: string = '1';

export enum HttpHeadStatus {
  INCOMPLETE = 0,
  COMPLETE = 1,
  INVALID = 2
}

export enum RangeKind {
  NONE = 0,
  PARTIAL = 1,
  UNSATISFIABLE = 2
}

export class RangeResolution {
  kind: RangeKind = RangeKind.NONE;
  /** 闭区间起始字节（仅 PARTIAL 有效）。 */
  start: number = 0;
  /** 闭区间结束字节（仅 PARTIAL 有效）。 */
  end: number = 0;
}

export class HttpRequestHead {
  method: string = '';
  target: string = '';
  path: string = '';
  query: Map<string, string> = new Map<string, string>();
  version: string = '';
  headers: Map<string, string> = new Map<string, string>();
  hasContentLength: boolean = false;
  contentLength: number = 0;
}

export class HttpHeadParseResult {
  status: HttpHeadStatus = HttpHeadStatus.INCOMPLETE;
  /** 含结尾 \r\n\r\n 的请求头字节数。 */
  headBytes: number = 0;
  request: HttpRequestHead = new HttpRequestHead();
}

export class StaticAssetSpec {
  urlPath: string = '';
  rawPath: string = '';
  contentType: string = '';

  constructor(urlPath: string, rawPath: string, contentType: string) {
    this.urlPath = urlPath;
    this.rawPath = rawPath;
    this.contentType = contentType;
  }
}

function isDigitsOnly(text: string): boolean {
  if (text.length === 0) {
    return false;
  }
  for (let i = 0; i < text.length; i++) {
    const code: number = text.charCodeAt(i);
    if (code < 48 || code > 57) {
      return false;
    }
  }
  return true;
}

function bytesToAscii(bytes: Uint8Array, start: number, end: number): string {
  let out: string = '';
  const limit: number = Math.min(end, bytes.length);
  for (let i = start; i < limit; i++) {
    out += String.fromCharCode(bytes[i]);
  }
  return out;
}

/** 返回 `\r\n\r\n` 之后的下标；未找到返回 -1。 */
export function findHttpHeaderEnd(bytes: Uint8Array): number {
  for (let i = 0; i + 3 < bytes.length; i++) {
    if (bytes[i] === 13 && bytes[i + 1] === 10 && bytes[i + 2] === 13 && bytes[i + 3] === 10) {
      return i + 4;
    }
  }
  return -1;
}

/** 尝试 URI 解码；非法百分号编码返回 undefined。 */
export function tryDecodeUriComponent(value: string): string | undefined {
  try {
    return decodeURIComponent(value);
  } catch (err) { // silent-ok: 非法百分号编码由调用方按 BAD_REQUEST 处理
    return undefined;
  }
}

export function parseQueryString(rawQuery: string): Map<string, string> {
  const result: Map<string, string> = new Map<string, string>();
  if (rawQuery.length === 0) {
    return result;
  }
  const pairs: string[] = rawQuery.split('&');
  for (let i = 0; i < pairs.length; i++) {
    const pair: string = pairs[i];
    if (pair.length === 0) {
      continue;
    }
    const eq: number = pair.indexOf('=');
    const rawKey: string = eq >= 0 ? pair.substring(0, eq) : pair;
    const rawValue: string = eq >= 0 ? pair.substring(eq + 1) : '';
    const key: string = tryDecodeUriComponent(rawKey.split('+').join(' ')) ?? rawKey;
    const value: string = tryDecodeUriComponent(rawValue.split('+').join(' ')) ?? rawValue;
    if (key.length > 0) {
      result.set(key, value);
    }
  }
  return result;
}

/** 解析 HTTP 请求头；只接受 GET/HEAD/POST 与 HTTP/1.x。 */
export function parseHttpRequestHead(bytes: Uint8Array): HttpHeadParseResult {
  const result: HttpHeadParseResult = new HttpHeadParseResult();
  const end: number = findHttpHeaderEnd(bytes);
  if (end < 0) {
    result.status = bytes.length > MUSIC_WEB_MAX_HEAD_BYTES ? HttpHeadStatus.INVALID : HttpHeadStatus.INCOMPLETE;
    return result;
  }
  if (end > MUSIC_WEB_MAX_HEAD_BYTES) {
    result.status = HttpHeadStatus.INVALID;
    return result;
  }
  const headText: string = bytesToAscii(bytes, 0, end - 4);
  const lines: string[] = headText.split('\r\n');
  if (lines.length === 0) {
    result.status = HttpHeadStatus.INVALID;
    return result;
  }
  const parts: string[] = lines[0].split(' ');
  if (parts.length !== 3) {
    result.status = HttpHeadStatus.INVALID;
    return result;
  }
  const method: string = parts[0].toUpperCase();
  if (method !== 'GET' && method !== 'HEAD' && method !== 'POST') {
    result.status = HttpHeadStatus.INVALID;
    return result;
  }
  const target: string = parts[1];
  if (target.length === 0 || target.charCodeAt(0) !== 47) {
    result.status = HttpHeadStatus.INVALID;
    return result;
  }
  const version: string = parts[2];
  if (!version.startsWith('HTTP/1.')) {
    result.status = HttpHeadStatus.INVALID;
    return result;
  }
  const headers: Map<string, string> = new Map<string, string>();
  for (let i = 1; i < lines.length; i++) {
    const line: string = lines[i];
    if (line.length === 0) {
      continue;
    }
    const colon: number = line.indexOf(':');
    if (colon <= 0) {
      result.status = HttpHeadStatus.INVALID;
      return result;
    }
    const name: string = line.substring(0, colon).trim().toLowerCase();
    const value: string = line.substring(colon + 1).trim();
    if (name.length === 0) {
      result.status = HttpHeadStatus.INVALID;
      return result;
    }
    headers.set(name, value);
  }
  const request: HttpRequestHead = new HttpRequestHead();
  request.method = method;
  request.target = target;
  request.version = version;
  const qIndex: number = target.indexOf('?');
  request.path = qIndex >= 0 ? target.substring(0, qIndex) : target;
  request.query = parseQueryString(qIndex >= 0 ? target.substring(qIndex + 1) : '');
  request.headers = headers;
  const contentLength: string | undefined = headers.get('content-length');
  if (contentLength !== undefined) {
    if (!isDigitsOnly(contentLength)) {
      result.status = HttpHeadStatus.INVALID;
      return result;
    }
    const parsed: number = Number(contentLength);
    if (!Number.isFinite(parsed) || parsed < 0) {
      result.status = HttpHeadStatus.INVALID;
      return result;
    }
    request.hasContentLength = true;
    request.contentLength = parsed;
  }
  result.request = request;
  result.headBytes = end;
  result.status = HttpHeadStatus.COMPLETE;
  return result;
}

/** 解析 Range 请求头（仅单段 bytes）；多段或语法非法忽略（NONE），越界返回 UNSATISFIABLE。 */
export function parseRangeHeader(value: string, totalSize: number): RangeResolution {
  const resolution: RangeResolution = new RangeResolution();
  const trimmed: string = value.trim();
  if (trimmed.length === 0 || trimmed.substring(0, 6).toLowerCase() !== 'bytes=') {
    return resolution;
  }
  const spec: string = trimmed.substring(6).trim();
  if (spec.length === 0 || spec.indexOf(',') >= 0) {
    return resolution;
  }
  const dash: number = spec.indexOf('-');
  if (dash < 0) {
    return resolution;
  }
  const startText: string = spec.substring(0, dash).trim();
  const endText: string = spec.substring(dash + 1).trim();
  if (startText.length === 0 && endText.length === 0) {
    return resolution;
  }
  if (startText.length === 0) {
    if (!isDigitsOnly(endText)) {
      return resolution;
    }
    const suffix: number = Number(endText);
    if (totalSize <= 0 || suffix <= 0) {
      resolution.kind = RangeKind.UNSATISFIABLE;
      return resolution;
    }
    resolution.kind = RangeKind.PARTIAL;
    resolution.start = Math.max(0, totalSize - suffix);
    resolution.end = totalSize - 1;
    return resolution;
  }
  if (!isDigitsOnly(startText)) {
    return resolution;
  }
  const start: number = Number(startText);
  if (endText.length === 0) {
    if (totalSize <= 0 || start >= totalSize) {
      resolution.kind = RangeKind.UNSATISFIABLE;
      return resolution;
    }
    resolution.kind = RangeKind.PARTIAL;
    resolution.start = start;
    resolution.end = totalSize - 1;
    return resolution;
  }
  if (!isDigitsOnly(endText)) {
    return resolution;
  }
  const end: number = Number(endText);
  if (end < start) {
    return resolution;
  }
  if (totalSize <= 0 || start >= totalSize) {
    resolution.kind = RangeKind.UNSATISFIABLE;
    return resolution;
  }
  resolution.kind = RangeKind.PARTIAL;
  resolution.start = start;
  resolution.end = Math.min(end, totalSize - 1);
  return resolution;
}

/** 静态资源白名单：只映射下列 URL 路径，其余一律 404（防目录穿越）。 */
export function resolveStaticAsset(path: string): StaticAssetSpec | undefined {
  if (path === '/' || path === '/index.html') {
    return new StaticAssetSpec(path, 'web/index.html', 'text/html; charset=utf-8');
  }
  if (path === '/assets/app.css') {
    return new StaticAssetSpec(path, 'web/app.css', 'text/css; charset=utf-8');
  }
  if (path === '/assets/app.js') {
    return new StaticAssetSpec(path, 'web/app.js', 'text/javascript; charset=utf-8');
  }
  if (path === '/assets/favicon.svg') {
    return new StaticAssetSpec(path, 'web/favicon.svg', 'image/svg+xml');
  }
  return undefined;
}

/** UTF-8 编码（含代理对），用于响应头与 JSON 响应体。 */
export function utf8Encode(text: string): Uint8Array {
  const bytes: number[] = [];
  for (let i = 0; i < text.length; i++) {
    let code: number = text.charCodeAt(i);
    if (code >= 0xd800 && code <= 0xdbff && i + 1 < text.length) {
      const low: number = text.charCodeAt(i + 1);
      if (low >= 0xdc00 && low <= 0xdfff) {
        code = 0x10000 + ((code - 0xd800) << 10) + (low - 0xdc00);
        i++;
      }
    }
    if (code < 0x80) {
      bytes.push(code);
    } else if (code < 0x800) {
      bytes.push(0xc0 | (code >> 6), 0x80 | (code & 0x3f));
    } else if (code < 0x10000) {
      bytes.push(0xe0 | (code >> 12), 0x80 | ((code >> 6) & 0x3f), 0x80 | (code & 0x3f));
    } else {
      bytes.push(0xf0 | (code >> 18), 0x80 | ((code >> 12) & 0x3f),
        0x80 | ((code >> 6) & 0x3f), 0x80 | (code & 0x3f));
    }
  }
  return new Uint8Array(bytes);
}

export function statusText(code: number): string {
  switch (code) {
    case 200:
      return 'OK';
    case 204:
      return 'No Content';
    case 206:
      return 'Partial Content';
    case 304:
      return 'Not Modified';
    case 400:
      return 'Bad Request';
    case 401:
      return 'Unauthorized';
    case 403:
      return 'Forbidden';
    case 404:
      return 'Not Found';
    case 405:
      return 'Method Not Allowed';
    case 413:
      return 'Payload Too Large';
    case 415:
      return 'Unsupported Media Type';
    case 416:
      return 'Range Not Satisfiable';
    case 429:
      return 'Too Many Requests';
    case 431:
      return 'Request Header Fields Too Large';
    case 500:
      return 'Internal Server Error';
    case 503:
      return 'Service Unavailable';
    default:
      return 'OK';
  }
}

/** 合法点分十进制 IPv4（不含前导零段）。 */
export function isIpv4Literal(raw: string): boolean {
  const parts: string[] = raw.split('.');
  if (parts.length !== 4) {
    return false;
  }
  for (let i = 0; i < 4; i++) {
    const part: string = parts[i];
    if (part.length === 0 || part.length > 3 || !isDigitsOnly(part)) {
      return false;
    }
    if (part.length > 1 && part.charCodeAt(0) === 48) {
      return false;
    }
    const value: number = Number(part);
    if (value < 0 || value > 255) {
      return false;
    }
  }
  return true;
}

/** RFC 1918 私有网段 IPv4（192.168/16、10/8、172.16–31/12）：仅此类地址可作为局域网音乐服务器地址。 */
export function isPrivateLanIpv4(ip: string): boolean {
  if (!isIpv4Literal(ip)) {
    return false;
  }
  const parts: string[] = ip.split('.');
  const first: number = Number(parts[0]);
  const second: number = Number(parts[1]);
  if (first === 10) {
    return true;
  }
  if (first === 192 && second === 168) {
    return true;
  }
  return first === 172 && second >= 16 && second <= 31;
}

/** 服务器地址固定格式：http://<ip>:<port>/；非法输入返回空串。 */
export function formatMusicWebAddress(ip: string, port: number): string {
  if (!isIpv4Literal(ip)) {
    return '';
  }
  if (!Number.isFinite(port) || port <= 0 || port > 65535 || Math.floor(port) !== port) {
    return '';
  }
  return `http://${ip}:${port}/`;
}

/** 低功耗模式（音乐服务器）下，超过 10 分钟没有任何请求活动即视为空闲可自动关闭。 */
export function isMusicWebIdle(lastActivityAt: number, now: number, lowPower: boolean): boolean {
  if (!lowPower || !Number.isFinite(lastActivityAt) || !Number.isFinite(now) || lastActivityAt <= 0) {
    return false;
  }
  return now - lastActivityAt >= MUSIC_WEB_IDLE_TIMEOUT_MS;
}
