/**
 * 网页端鉴权状态与纯规则：会话（会员 24h / 游客 2h）、一次性待答题、答错限流、
 * 游客请求限流与路由访问级别。无 Kit 依赖，时间与令牌由构造函数注入，可直接单测。
 */
import { WebRouteKind } from './MusicWebRoutes';

export enum WebAuthRole {
  MEMBER = 0,
  GUEST = 1
}

export enum WebRouteAccess {
  PUBLIC = 0,
  SESSION = 1,
  MEMBER = 2
}

export enum WebAnswerOutcome {
  OK = 0,
  WRONG = 1,
  EXPIRED = 2,
  RATE_LIMITED = 3
}

export const MUSIC_WEB_AUTH_COOKIE: string = 'ns_auth';
export const MUSIC_WEB_MEMBER_SESSION_TTL_MS: number = 24 * 60 * 60 * 1000;
export const MUSIC_WEB_GUEST_SESSION_TTL_MS: number = 2 * 60 * 60 * 1000;
export const MUSIC_WEB_MAX_SESSIONS: number = 64;
export const MUSIC_WEB_QUIZ_TTL_MS: number = 180 * 1000;
export const MUSIC_WEB_QUIZ_MAX_PENDING: number = 64;
/** 答错冷却阈值：同一 IP 在窗口内累计答错达到该次数即锁定 60 秒。 */
export const MUSIC_WEB_AUTH_MAX_FAILURES: number = 3;
export const MUSIC_WEB_AUTH_FAILURE_WINDOW_MS: number = 5 * 60 * 1000;
export const MUSIC_WEB_AUTH_LOCK_MS: number = 60 * 1000;
export const MUSIC_WEB_QUIZ_MULTI_MIN_CORRECT: number = 2;
export const MUSIC_WEB_GUEST_REQUEST_LIMIT: number = 240;
export const MUSIC_WEB_GUEST_RATE_WINDOW_MS: number = 60 * 1000;

export interface WebAuthSession {
  token: string;
  role: WebAuthRole;
  createdAt: number;
  expiresAt: number;
}

export interface WebAnswerResult {
  outcome: WebAnswerOutcome;
  retryAfterSec: number;
}

export interface WebRateResult {
  allowed: boolean;
  retryAfterSec: number;
}

class PendingQuiz {
  correctIds: Set<string> = new Set<string>();
  multi: boolean = false;
  createdAt: number = 0;
  expiresAt: number = 0;
}

class FailureState {
  count: number = 0;
  windowStart: number = 0;
  lockedUntil: number = 0;
}

class RateWindow {
  windowStart: number = 0;
  count: number = 0;
}

export function webAuthRoleName(role: WebAuthRole): string {
  return role === WebAuthRole.GUEST ? 'guest' : 'member';
}

export function webAuthSessionTtlMs(role: WebAuthRole): number {
  return role === WebAuthRole.GUEST ? MUSIC_WEB_GUEST_SESSION_TTL_MS : MUSIC_WEB_MEMBER_SESSION_TTL_MS;
}

export function webRouteAccess(kind: WebRouteKind): WebRouteAccess {
  if (kind === WebRouteKind.STATIC || kind === WebRouteKind.AUTH_STATUS || kind === WebRouteKind.AUTH_QUIZ ||
    kind === WebRouteKind.AUTH_ANSWER || kind === WebRouteKind.AUTH_GUEST ||
    kind === WebRouteKind.AUTH_SYSTEM_START || kind === WebRouteKind.AUTH_SYSTEM_STATUS ||
    kind === WebRouteKind.AUTH_SYSTEM_CANCEL || kind === WebRouteKind.AUTH_PIN ||
    kind === WebRouteKind.BAD_REQUEST || kind === WebRouteKind.NOT_FOUND ||
    kind === WebRouteKind.METHOD_NOT_ALLOWED) {
    return WebRouteAccess.PUBLIC;
  }
  if (kind === WebRouteKind.FAVORITE) {
    return WebRouteAccess.MEMBER;
  }
  return WebRouteAccess.SESSION;
}

export function parseCookieValue(cookieHeader: string | undefined, name: string): string {
  if (cookieHeader === undefined || cookieHeader.length === 0 || name.length === 0) {
    return '';
  }
  const parts: string[] = cookieHeader.split(';');
  for (let i = 0; i < parts.length; i++) {
    const part: string = parts[i].trim();
    const eq: number = part.indexOf('=');
    if (eq <= 0) {
      continue;
    }
    const key: string = part.substring(0, eq).trim();
    if (key === name) {
      return part.substring(eq + 1).trim();
    }
  }
  return '';
}

export function buildSessionCookie(token: string, maxAgeSec: number): string {
  const age: number = Math.max(0, Math.floor(maxAgeSec));
  return `Set-Cookie: ${MUSIC_WEB_AUTH_COOKIE}=${token}; Path=/; HttpOnly; SameSite=Lax; Max-Age=${age}`;
}

export function buildClearSessionCookie(): string {
  return `Set-Cookie: ${MUSIC_WEB_AUTH_COOKIE}=; Path=/; HttpOnly; SameSite=Lax; Max-Age=0`;
}

export class MusicWebAuth {
  private now: () => number;
  private nextToken: () => string;
  private sessions: Map<string, WebAuthSession> = new Map<string, WebAuthSession>();
  private quizzes: Map<string, PendingQuiz> = new Map<string, PendingQuiz>();
  private failures: Map<string, FailureState> = new Map<string, FailureState>();
  private guestRates: Map<string, RateWindow> = new Map<string, RateWindow>();

  constructor(now: () => number, nextToken: () => string) {
    this.now = now;
    this.nextToken = nextToken;
  }

  clear(): void {
    this.sessions.clear();
    this.quizzes.clear();
    this.failures.clear();
    this.guestRates.clear();
  }

  sessionFor(cookieHeader: string | undefined): WebAuthSession | undefined {
    const token: string = parseCookieValue(cookieHeader, MUSIC_WEB_AUTH_COOKIE);
    if (token.length === 0) {
      return undefined;
    }
    const current: number = this.now();
    this.purgeSessions(current);
    const session: WebAuthSession | undefined = this.sessions.get(token);
    if (session === undefined) {
      return undefined;
    }
    if (session.expiresAt <= current) {
      this.sessions.delete(token);
      this.guestRates.delete(token);
      return undefined;
    }
    return session;
  }

  createSession(role: WebAuthRole): WebAuthSession {
    const current: number = this.now();
    this.purgeSessions(current);
    while (this.sessions.size >= MUSIC_WEB_MAX_SESSIONS) {
      const oldest: WebAuthSession | undefined = this.oldestSession();
      if (oldest === undefined) {
        break;
      }
      this.sessions.delete(oldest.token);
      this.guestRates.delete(oldest.token);
    }
    const token: string = this.uniqueSessionToken(current);
    const session: WebAuthSession = {
      token: token,
      role: role,
      createdAt: current,
      expiresAt: current + webAuthSessionTtlMs(role)
    };
    this.sessions.set(token, session);
    return session;
  }

  registerQuiz(correctOptionIds: string[], multi: boolean): string {
    if (correctOptionIds.length === 0) {
      return '';
    }
    const current: number = this.now();
    this.purgeQuizzes(current);
    while (this.quizzes.size >= MUSIC_WEB_QUIZ_MAX_PENDING) {
      const oldestId: string = this.oldestQuizId();
      if (oldestId.length === 0) {
        break;
      }
      this.quizzes.delete(oldestId);
    }
    const quizId: string = this.uniqueQuizToken();
    if (quizId.length === 0) {
      return '';
    }
    const pending: PendingQuiz = new PendingQuiz();
    pending.correctIds = new Set<string>(correctOptionIds);
    pending.multi = multi;
    pending.createdAt = current;
    pending.expiresAt = current + MUSIC_WEB_QUIZ_TTL_MS;
    this.quizzes.set(quizId, pending);
    return quizId;
  }

  lockRemainingMs(ip: string): number {
    const current: number = this.now();
    const state: FailureState | undefined = this.failures.get(ip);
    if (state === undefined) {
      return 0;
    }
    return state.lockedUntil > current ? state.lockedUntil - current : 0;
  }

  submitAnswer(quizId: string, selectedIds: string[], ip: string): WebAnswerResult {
    const current: number = this.now();
    const lockedMs: number = this.lockRemainingMs(ip);
    if (lockedMs > 0) {
      return this.answerResult(WebAnswerOutcome.RATE_LIMITED, Math.max(1, Math.ceil(lockedMs / 1000)));
    }
    const pending: PendingQuiz | undefined = this.quizzes.get(quizId);
    if (pending === undefined) {
      return this.answerResult(WebAnswerOutcome.EXPIRED, 0);
    }
    this.quizzes.delete(quizId);
    if (pending.expiresAt <= current) {
      return this.answerResult(WebAnswerOutcome.EXPIRED, 0);
    }
    const selected: Set<string> = new Set<string>();
    const uniqueIds: string[] = [];
    for (let i = 0; i < selectedIds.length; i++) {
      const id: string = selectedIds[i];
      if (!selected.has(id)) {
        selected.add(id);
        uniqueIds.push(id);
      }
    }
    let passed: boolean = false;
    if (pending.multi) {
      passed = uniqueIds.length >= MUSIC_WEB_QUIZ_MULTI_MIN_CORRECT;
    } else {
      passed = selectedIds.length === 1;
    }
    if (passed) {
      for (let i = 0; i < uniqueIds.length; i++) {
        if (!pending.correctIds.has(uniqueIds[i])) {
          passed = false;
          break;
        }
      }
    }
    if (passed) {
      this.failures.delete(ip);
      return this.answerResult(WebAnswerOutcome.OK, 0);
    }
    this.recordFailure(ip, current);
    return this.answerResult(WebAnswerOutcome.WRONG, 0);
  }

  consumeRequest(session: WebAuthSession): WebRateResult {
    if (session.role !== WebAuthRole.GUEST) {
      return { allowed: true, retryAfterSec: 0 };
    }
    const current: number = this.now();
    let window: RateWindow | undefined = this.guestRates.get(session.token);
    if (window === undefined || current - window.windowStart >= MUSIC_WEB_GUEST_RATE_WINDOW_MS) {
      const fresh: RateWindow = new RateWindow();
      fresh.windowStart = current;
      fresh.count = 1;
      this.guestRates.set(session.token, fresh);
      return { allowed: true, retryAfterSec: 0 };
    }
    if (window.count >= MUSIC_WEB_GUEST_REQUEST_LIMIT) {
      const retryAfterSec: number = Math.max(1,
        Math.ceil((window.windowStart + MUSIC_WEB_GUEST_RATE_WINDOW_MS - current) / 1000));
      const denied: WebRateResult = { allowed: false, retryAfterSec: retryAfterSec };
      return denied;
    }
    window.count += 1;
    return { allowed: true, retryAfterSec: 0 };
  }

  private purgeSessions(current: number): void {
    const expiredTokens: string[] = [];
    this.sessions.forEach((session: WebAuthSession, token: string): void => {
      if (session.expiresAt <= current) {
        expiredTokens.push(token);
      }
    });
    for (let i = 0; i < expiredTokens.length; i++) {
      this.sessions.delete(expiredTokens[i]);
      this.guestRates.delete(expiredTokens[i]);
    }
    const staleRates: string[] = [];
    this.guestRates.forEach((_window: RateWindow, token: string): void => {
      if (!this.sessions.has(token)) {
        staleRates.push(token);
      }
    });
    for (let i = 0; i < staleRates.length; i++) {
      this.guestRates.delete(staleRates[i]);
    }
  }

  private answerResult(outcome: WebAnswerOutcome, retryAfterSec: number): WebAnswerResult {
    const result: WebAnswerResult = {
      outcome: outcome,
      retryAfterSec: retryAfterSec
    };
    return result;
  }

  private oldestSession(): WebAuthSession | undefined {
    let oldestToken: string = '';
    let oldestCreatedAt: number = 0;
    this.sessions.forEach((session: WebAuthSession, token: string): void => {
      if (oldestToken.length === 0 || session.createdAt < oldestCreatedAt) {
        oldestToken = token;
        oldestCreatedAt = session.createdAt;
      }
    });
    return oldestToken.length > 0 ? this.sessions.get(oldestToken) : undefined;
  }

  private uniqueSessionToken(current: number): string {
    let token: string = '';
    for (let i = 0; i < 8; i++) {
      token = this.nextToken();
      if (token.length > 0 && !this.sessions.has(token)) {
        return token;
      }
    }
    return `${token}-${current}-${this.sessions.size}`;
  }

  private purgeQuizzes(current: number): void {
    const expired: string[] = [];
    this.quizzes.forEach((quiz: PendingQuiz, quizId: string): void => {
      if (quiz.expiresAt <= current) {
        expired.push(quizId);
      }
    });
    for (let i = 0; i < expired.length; i++) {
      this.quizzes.delete(expired[i]);
    }
  }

  private oldestQuizId(): string {
    let oldestId: string = '';
    let oldestCreatedAt: number = 0;
    this.quizzes.forEach((quiz: PendingQuiz, quizId: string): void => {
      if (oldestId.length === 0 || quiz.createdAt < oldestCreatedAt) {
        oldestId = quizId;
        oldestCreatedAt = quiz.createdAt;
      }
    });
    return oldestId;
  }

  private uniqueQuizToken(): string {
    for (let i = 0; i < 8; i++) {
      const token: string = this.nextToken();
      if (token.length > 0 && !this.quizzes.has(token)) {
        return token;
      }
    }
    return '';
  }

  private recordFailure(ip: string, current: number): void {
    const existing: FailureState | undefined = this.failures.get(ip);
    const state: FailureState = existing !== undefined ? existing : new FailureState();
    if (state.lockedUntil > current) {
      return;
    }
    if (state.windowStart <= 0 || current - state.windowStart >= MUSIC_WEB_AUTH_FAILURE_WINDOW_MS) {
      state.windowStart = current;
      state.count = 0;
    }
    state.count += 1;
    if (state.count >= MUSIC_WEB_AUTH_MAX_FAILURES) {
      state.lockedUntil = current + MUSIC_WEB_AUTH_LOCK_MS;
      state.count = 0;
      state.windowStart = 0;
    }
    this.failures.set(ip, state);
    if (this.failures.size > 128) {
      this.purgeFailures(current);
    }
  }

  private purgeFailures(current: number): void {
    const stale: string[] = [];
    this.failures.forEach((state: FailureState, ip: string): void => {
      const lockExpired: boolean = state.lockedUntil <= current;
      const windowExpired: boolean = state.windowStart <= 0 ||
        current - state.windowStart >= MUSIC_WEB_AUTH_FAILURE_WINDOW_MS;
      if (lockExpired && windowExpired) {
        stale.push(ip);
      }
    });
    for (let i = 0; i < stale.length; i++) {
      this.failures.delete(stale[i]);
    }
  }
}
