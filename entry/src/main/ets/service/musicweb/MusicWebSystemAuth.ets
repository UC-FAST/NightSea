/**
 * 网页端系统鉴权待确认请求状态机：随机 requestId + 6 位确认码、TTL、同 IP 幂等与限流、
 * 单活跃验证、批准时创建会员会话。无 Kit 依赖，时间/令牌/确认码/会话创建均注入，可直接单测。
 */
import { WebAuthSession } from './MusicWebAuth';

export const MUSIC_WEB_SYSTEM_TTL_MS: number = 120 * 1000;
export const MUSIC_WEB_SYSTEM_CODE_LENGTH: number = 6;
export const MUSIC_WEB_SYSTEM_MAX_REQUESTS: number = 8;
export const MUSIC_WEB_SYSTEM_START_COOLDOWN_MS: number = 3000;
export const MUSIC_WEB_SYSTEM_START_WINDOW_MS: number = 60 * 1000;
export const MUSIC_WEB_SYSTEM_START_MAX_PER_WINDOW: number = 6;
export const MUSIC_WEB_SYSTEM_POLL_INTERVAL_MS: number = 1500;
export const MUSIC_WEB_SYSTEM_MAX_ID_LENGTH: number = 64;
const MUSIC_WEB_SYSTEM_MAX_RATE_ENTRIES: number = 128;
const MUSIC_WEB_SYSTEM_MAX_STORED_REQUESTS: number = 128;

export enum WebSystemAuthStatus {
  PENDING = 0,
  VERIFYING = 1,
  APPROVED = 2,
  DENIED = 3,
  CANCELED = 4,
  EXPIRED = 5
}

export function webSystemAuthStatusName(status: WebSystemAuthStatus): string {
  switch (status) {
    case WebSystemAuthStatus.PENDING:
      return 'pending';
    case WebSystemAuthStatus.VERIFYING:
      return 'verifying';
    case WebSystemAuthStatus.APPROVED:
      return 'approved';
    case WebSystemAuthStatus.DENIED:
      return 'denied';
    case WebSystemAuthStatus.CANCELED:
      return 'canceled';
    default:
      return 'expired';
  }
}

export class WebSystemAuthRequest {
  requestId: string = '';
  code: string = '';
  ip: string = '';
  createdAt: number = 0;
  expiresAt: number = 0;
  status: WebSystemAuthStatus = WebSystemAuthStatus.PENDING;
  error: string = '';
  session: WebAuthSession | undefined = undefined;
}

export interface WebSystemAuthStartResult {
  ok: boolean;
  error: string;
  retryAfterSec: number;
  requestId: string;
  code: string;
  expiresInSec: number;
  pollIntervalMs: number;
}

export interface WebSystemAuthPollResult {
  status: WebSystemAuthStatus;
  error: string;
  retryAfterSec: number;
  session: WebAuthSession | undefined;
}

class SystemAuthRateState {
  lastStartAt: number = 0;
  windowStart: number = 0;
  count: number = 0;
}

function padConfirmCode(raw: string): string {
  let digits: string = '';
  for (let i = 0; i < raw.length; i++) {
    const ch: string = raw.charAt(i);
    if (ch >= '0' && ch <= '9') {
      digits += ch;
    }
  }
  if (digits.length === 0) {
    digits = '0';
  }
  if (digits.length > MUSIC_WEB_SYSTEM_CODE_LENGTH) {
    return digits.substring(0, MUSIC_WEB_SYSTEM_CODE_LENGTH);
  }
  let out: string = digits;
  while (out.length < MUSIC_WEB_SYSTEM_CODE_LENGTH) {
    out = '0' + out;
  }
  return out;
}

function startFailure(error: string, retryAfterSec: number): WebSystemAuthStartResult {
  const result: WebSystemAuthStartResult = {
    ok: false,
    error: error,
    retryAfterSec: retryAfterSec,
    requestId: '',
    code: '',
    expiresInSec: 0,
    pollIntervalMs: MUSIC_WEB_SYSTEM_POLL_INTERVAL_MS
  };
  return result;
}

function startSuccess(request: WebSystemAuthRequest, current: number): WebSystemAuthStartResult {
  const remainingMs: number = Math.max(0, request.expiresAt - current);
  const result: WebSystemAuthStartResult = {
    ok: true,
    error: '',
    retryAfterSec: 0,
    requestId: request.requestId,
    code: request.code,
    expiresInSec: Math.max(1, Math.ceil(remainingMs / 1000)),
    pollIntervalMs: MUSIC_WEB_SYSTEM_POLL_INTERVAL_MS
  };
  return result;
}

function pollResultFor(request: WebSystemAuthRequest): WebSystemAuthPollResult {
  const result: WebSystemAuthPollResult = {
    status: request.status,
    error: request.error,
    retryAfterSec: 0,
    session: request.status === WebSystemAuthStatus.APPROVED ? request.session : undefined
  };
  return result;
}

function expiredPollResult(): WebSystemAuthPollResult {
  const result: WebSystemAuthPollResult = {
    status: WebSystemAuthStatus.EXPIRED,
    error: 'expired',
    retryAfterSec: 0,
    session: undefined
  };
  return result;
}

export class MusicWebSystemAuth {
  private now: () => number;
  private nextToken: () => string;
  private createMemberSession: () => WebAuthSession;
  private nextSystemCode: (() => string) | undefined = undefined;
  private requests: Map<string, WebSystemAuthRequest> = new Map<string, WebSystemAuthRequest>();
  private rates: Map<string, SystemAuthRateState> = new Map<string, SystemAuthRateState>();

  constructor(now: () => number, nextToken: () => string, createMemberSession: () => WebAuthSession,
    nextCode?: () => string) {
    this.now = now;
    this.nextToken = nextToken;
    this.createMemberSession = createMemberSession;
    this.nextSystemCode = nextCode;
  }

  clearPending(): void {
    this.requests.clear();
    this.rates.clear();
  }

  createRequest(ip: string): WebSystemAuthStartResult {
    const current: number = this.now();
    this.purge(current);
    const safeIp: string = ip.trim().substring(0, MUSIC_WEB_SYSTEM_MAX_ID_LENGTH);
    if (safeIp.length > 0) {
      const existing: WebSystemAuthRequest | undefined = this.findActiveForIp(safeIp);
      if (existing !== undefined) {
        return startSuccess(existing, current);
      }
    }
    const retryAfterSec: number = this.rateLimitFor(safeIp, current);
    if (retryAfterSec > 0) {
      return startFailure('rate_limited', retryAfterSec);
    }
    if (this.activeCount() >= MUSIC_WEB_SYSTEM_MAX_REQUESTS) {
      const oldestPending: WebSystemAuthRequest | undefined = this.oldestWithStatus(WebSystemAuthStatus.PENDING);
      if (oldestPending === undefined) {
        return startFailure('busy', 1);
      }
      this.requests.delete(oldestPending.requestId);
    }
    const requestId: string = this.uniqueRequestId();
    if (requestId.length === 0) {
      return startFailure('busy', 1);
    }
    const request: WebSystemAuthRequest = new WebSystemAuthRequest();
    request.requestId = requestId;
    request.code = this.generateCode();
    request.ip = safeIp;
    request.createdAt = current;
    request.expiresAt = current + MUSIC_WEB_SYSTEM_TTL_MS;
    request.status = WebSystemAuthStatus.PENDING;
    request.error = '';
    request.session = undefined;
    this.requests.set(requestId, request);
    this.recordStart(safeIp, current);
    this.pruneStoredRequests();
    return startSuccess(request, current);
  }

  beginVerify(requestId: string): boolean {
    const current: number = this.now();
    this.purge(current);
    const request: WebSystemAuthRequest | undefined = this.requests.get(requestId);
    if (request === undefined || request.status !== WebSystemAuthStatus.PENDING) {
      return false;
    }
    const verifying: WebSystemAuthRequest | undefined = this.oldestWithStatus(WebSystemAuthStatus.VERIFYING);
    if (verifying !== undefined && verifying.requestId !== requestId) {
      return false;
    }
    request.status = WebSystemAuthStatus.VERIFYING;
    return true;
  }

  isVerifying(requestId: string): boolean {
    this.purge(this.now());
    const request: WebSystemAuthRequest | undefined = this.requests.get(requestId);
    return request !== undefined && request.status === WebSystemAuthStatus.VERIFYING;
  }

  approve(requestId: string): WebAuthSession | undefined {
    this.purge(this.now());
    const request: WebSystemAuthRequest | undefined = this.requests.get(requestId);
    if (request === undefined) {
      return undefined;
    }
    if (request.status === WebSystemAuthStatus.APPROVED) {
      return request.session;
    }
    if (request.status !== WebSystemAuthStatus.VERIFYING) {
      return undefined;
    }
    const session: WebAuthSession = this.createMemberSession();
    request.session = session;
    request.status = WebSystemAuthStatus.APPROVED;
    request.error = '';
    return session;
  }

  deny(requestId: string, error: string): boolean {
    this.purge(this.now());
    const request: WebSystemAuthRequest | undefined = this.requests.get(requestId);
    if (request === undefined) {
      return false;
    }
    if (request.status !== WebSystemAuthStatus.PENDING &&
      request.status !== WebSystemAuthStatus.VERIFYING) {
      return false;
    }
    request.status = WebSystemAuthStatus.DENIED;
    request.error = error.length > 0 ? error : 'denied';
    request.session = undefined;
    return true;
  }

  cancel(requestId: string): WebSystemAuthPollResult | undefined {
    this.purge(this.now());
    const request: WebSystemAuthRequest | undefined = this.requests.get(requestId);
    if (request === undefined) {
      return undefined;
    }
    if (request.status === WebSystemAuthStatus.PENDING ||
      request.status === WebSystemAuthStatus.VERIFYING) {
      request.status = WebSystemAuthStatus.CANCELED;
      request.error = 'canceled';
      request.session = undefined;
    }
    return pollResultFor(request);
  }

  poll(requestId: string): WebSystemAuthPollResult {
    this.purge(this.now());
    const request: WebSystemAuthRequest | undefined = this.requests.get(requestId);
    if (request === undefined) {
      return expiredPollResult();
    }
    return pollResultFor(request);
  }

  oldestPending(): WebSystemAuthRequest | undefined {
    this.purge(this.now());
    return this.oldestWithStatus(WebSystemAuthStatus.PENDING);
  }

  private generateCode(): string {
    const raw: string = this.nextSystemCode !== undefined ? this.nextSystemCode() : this.defaultCode();
    return padConfirmCode(raw);
  }

  private defaultCode(): string {
    const token: string = this.nextToken();
    let value: number = 0;
    for (let i = 0; i < token.length; i++) {
      value = (value * 31 + token.charCodeAt(i)) % 1000000;
    }
    return `${value}`;
  }

  private activeCount(): number {
    let count: number = 0;
    this.requests.forEach((request: WebSystemAuthRequest): void => {
      if (request.status === WebSystemAuthStatus.PENDING ||
        request.status === WebSystemAuthStatus.VERIFYING) {
        count += 1;
      }
    });
    return count;
  }

  private findActiveForIp(ip: string): WebSystemAuthRequest | undefined {
    let found: WebSystemAuthRequest | undefined = undefined;
    this.requests.forEach((request: WebSystemAuthRequest): void => {
      if (request.ip !== ip) {
        return;
      }
      if (request.status !== WebSystemAuthStatus.PENDING &&
        request.status !== WebSystemAuthStatus.VERIFYING) {
        return;
      }
      if (found === undefined || request.createdAt < found.createdAt) {
        found = request;
      }
    });
    return found;
  }

  private oldestWithStatus(status: WebSystemAuthStatus): WebSystemAuthRequest | undefined {
    let oldest: WebSystemAuthRequest | undefined = undefined;
    this.requests.forEach((request: WebSystemAuthRequest): void => {
      if (request.status !== status) {
        return;
      }
      if (oldest === undefined || request.createdAt < oldest.createdAt) {
        oldest = request;
      }
    });
    return oldest;
  }

  private uniqueRequestId(): string {
    for (let i = 0; i < 8; i++) {
      const token: string = this.nextToken().trim();
      if (token.length > 0 && token.length <= MUSIC_WEB_SYSTEM_MAX_ID_LENGTH &&
        !this.requests.has(token)) {
        return token;
      }
    }
    return '';
  }

  private rateKeyFor(ip: string): string {
    return ip.length > 0 ? ip : 'unknown';
  }

  private rateLimitFor(ip: string, current: number): number {
    const state: SystemAuthRateState | undefined = this.rates.get(this.rateKeyFor(ip));
    if (state === undefined) {
      return 0;
    }
    let retryMs: number = 0;
    if (state.lastStartAt > 0 && current - state.lastStartAt < MUSIC_WEB_SYSTEM_START_COOLDOWN_MS) {
      retryMs = state.lastStartAt + MUSIC_WEB_SYSTEM_START_COOLDOWN_MS - current;
    }
    if (state.windowStart > 0 && current - state.windowStart < MUSIC_WEB_SYSTEM_START_WINDOW_MS &&
      state.count >= MUSIC_WEB_SYSTEM_START_MAX_PER_WINDOW) {
      const windowRetry: number = state.windowStart + MUSIC_WEB_SYSTEM_START_WINDOW_MS - current;
      if (windowRetry > retryMs) {
        retryMs = windowRetry;
      }
    }
    return retryMs > 0 ? Math.max(1, Math.ceil(retryMs / 1000)) : 0;
  }

  private recordStart(ip: string, current: number): void {
    const key: string = this.rateKeyFor(ip);
    let state: SystemAuthRateState | undefined = this.rates.get(key);
    if (state === undefined) {
      state = new SystemAuthRateState();
      this.rates.set(key, state);
    }
    if (state.windowStart <= 0 || current - state.windowStart >= MUSIC_WEB_SYSTEM_START_WINDOW_MS) {
      state.windowStart = current;
      state.count = 0;
    }
    state.count += 1;
    state.lastStartAt = current;
    this.pruneRates(current);
  }

  private pruneRates(current: number): void {
    if (this.rates.size <= MUSIC_WEB_SYSTEM_MAX_RATE_ENTRIES) {
      return;
    }
    const stale: string[] = [];
    this.rates.forEach((state: SystemAuthRateState, key: string): void => {
      const windowExpired: boolean = state.windowStart <= 0 ||
        current - state.windowStart >= MUSIC_WEB_SYSTEM_START_WINDOW_MS;
      const cooldownExpired: boolean = state.lastStartAt <= 0 ||
        current - state.lastStartAt >= MUSIC_WEB_SYSTEM_START_COOLDOWN_MS;
      if (windowExpired && cooldownExpired) {
        stale.push(key);
      }
    });
    for (let i = 0; i < stale.length; i++) {
      this.rates.delete(stale[i]);
    }
  }

  private pruneStoredRequests(): void {
    while (this.requests.size > MUSIC_WEB_SYSTEM_MAX_STORED_REQUESTS) {
      const oldestTerminal: WebSystemAuthRequest | undefined =
        this.oldestTerminal();
      if (oldestTerminal === undefined) {
        break;
      }
      this.requests.delete(oldestTerminal.requestId);
    }
  }

  private oldestTerminal(): WebSystemAuthRequest | undefined {
    let oldest: WebSystemAuthRequest | undefined = undefined;
    this.requests.forEach((request: WebSystemAuthRequest): void => {
      if (request.status === WebSystemAuthStatus.PENDING ||
        request.status === WebSystemAuthStatus.VERIFYING) {
        return;
      }
      if (oldest === undefined || request.createdAt < oldest.createdAt) {
        oldest = request;
      }
    });
    return oldest;
  }

  private purge(current: number): void {
    const expired: string[] = [];
    this.requests.forEach((request: WebSystemAuthRequest, requestId: string): void => {
      if (request.expiresAt <= current) {
        expired.push(requestId);
      }
    });
    for (let i = 0; i < expired.length; i++) {
      this.requests.delete(expired[i]);
    }
  }
}
