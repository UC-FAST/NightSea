/**
 * 网页端 PIN 码鉴权纯规则：4 位字母数字 PIN 字符集、生成、归一化校验与每 IP 失败冷却。
 * 字符集排除 0/1 与 I/L/O（大小写不敏感）；无 Kit 依赖，可直接单测。
 */

export const MUSIC_WEB_PIN_LENGTH: number = 4;
export const MUSIC_WEB_PIN_DIGITS: string = '23456789';
export const MUSIC_WEB_PIN_LETTERS: string = 'ABCDEFGHJKMNPQRSTUVWXYZ';
export const MUSIC_WEB_PIN_ALPHABET: string = MUSIC_WEB_PIN_DIGITS + MUSIC_WEB_PIN_LETTERS;
export const MUSIC_WEB_PIN_MAX_FAILURES: number = 3;
export const MUSIC_WEB_PIN_FAILURE_WINDOW_MS: number = 5 * 60 * 1000;
export const MUSIC_WEB_PIN_LOCK_MS: number = 60 * 1000;
const MUSIC_WEB_PIN_MAX_FAILURE_ENTRIES: number = 128;

export enum WebPinVerifyOutcome {
  OK = 0,
  WRONG = 1,
  RATE_LIMITED = 2,
  UNAVAILABLE = 3
}

export interface WebPinVerifyResult {
  outcome: WebPinVerifyOutcome;
  retryAfterSec: number;
}

class WebPinFailureState {
  count: number = 0;
  windowStart: number = 0;
  lockedUntil: number = 0;
}

/** 去除首尾空白并转大写，使比较大小写不敏感。 */
export function normalizeWebPin(raw: string): string {
  return raw.trim().toUpperCase();
}

/** 归一化后的 PIN 是否恰好为 4 位且全部属于无歧义字符集。 */
export function isWebPinFormat(normalized: string): boolean {
  if (normalized.length !== MUSIC_WEB_PIN_LENGTH) {
    return false;
  }
  for (let i = 0; i < normalized.length; i++) {
    if (MUSIC_WEB_PIN_ALPHABET.indexOf(normalized.charAt(i)) < 0) {
      return false;
    }
  }
  return true;
}

function safeIndex(raw: number, maxExclusive: number): number {
  if (!Number.isFinite(raw) || maxExclusive <= 0) {
    return 0;
  }
  const value: number = Math.floor(raw);
  return ((value % maxExclusive) + maxExclusive) % maxExclusive;
}

/**
 * 生成 4 位 PIN：从数字+字母混合字符集取字符；若全为数字或全为字母，
 * 则把第 4 位替换为另一类字符，保证同时含数字与字母。
 */
export function generateWebPin(pickIndex: (maxExclusive: number) => number): string {
  const alphabetLength: number = MUSIC_WEB_PIN_ALPHABET.length;
  const chars: string[] = [];
  for (let i = 0; i < MUSIC_WEB_PIN_LENGTH; i++) {
    const index: number = safeIndex(pickIndex(alphabetLength), alphabetLength);
    chars.push(MUSIC_WEB_PIN_ALPHABET.charAt(index));
  }
  let digitCount: number = 0;
  for (let i = 0; i < chars.length; i++) {
    if (MUSIC_WEB_PIN_DIGITS.indexOf(chars[i]) >= 0) {
      digitCount += 1;
    }
  }
  if (digitCount === 0) {
    const letterIndex: number = safeIndex(pickIndex(MUSIC_WEB_PIN_DIGITS.length),
      MUSIC_WEB_PIN_DIGITS.length);
    chars[MUSIC_WEB_PIN_LENGTH - 1] = MUSIC_WEB_PIN_DIGITS.charAt(letterIndex);
  } else if (digitCount === MUSIC_WEB_PIN_LENGTH) {
    const letterIndex: number = safeIndex(pickIndex(MUSIC_WEB_PIN_LETTERS.length),
      MUSIC_WEB_PIN_LETTERS.length);
    chars[MUSIC_WEB_PIN_LENGTH - 1] = MUSIC_WEB_PIN_LETTERS.charAt(letterIndex);
  }
  let out: string = '';
  for (let i = 0; i < chars.length; i++) {
    out += chars[i];
  }
  return out;
}

/** 当前 PIN 值 + 按 IP 的失败计数/冷却窗口。 */
export class MusicWebPinAuth {
  private now: () => number;
  private pin: string = '';
  private failures: Map<string, WebPinFailureState> = new Map<string, WebPinFailureState>();

  constructor(now: () => number) {
    this.now = now;
  }

  /** 设置/轮换 PIN 并清空失败计数；非法格式等价于清空 PIN。 */
  setPin(pin: string): void {
    const normalized: string = normalizeWebPin(pin);
    this.pin = isWebPinFormat(normalized) ? normalized : '';
    this.failures.clear();
  }

  clear(): void {
    this.pin = '';
    this.failures.clear();
  }

  clearFailures(): void {
    this.failures.clear();
  }

  hasPin(): boolean {
    return this.pin.length > 0;
  }

  verify(input: string, ip: string): WebPinVerifyResult {
    if (this.pin.length === 0) {
      return this.result(WebPinVerifyOutcome.UNAVAILABLE, 0);
    }
    const current: number = this.now();
    const lockedMs: number = this.lockRemainingMs(ip, current);
    if (lockedMs > 0) {
      return this.result(WebPinVerifyOutcome.RATE_LIMITED, Math.max(1, Math.ceil(lockedMs / 1000)));
    }
    const normalized: string = normalizeWebPin(input);
    if (isWebPinFormat(normalized) && normalized === this.pin) {
      this.failures.delete(ip);
      return this.result(WebPinVerifyOutcome.OK, 0);
    }
    this.recordFailure(ip, current);
    return this.result(WebPinVerifyOutcome.WRONG, 0);
  }

  private result(outcome: WebPinVerifyOutcome, retryAfterSec: number): WebPinVerifyResult {
    const result: WebPinVerifyResult = {
      outcome: outcome,
      retryAfterSec: retryAfterSec
    };
    return result;
  }

  private lockRemainingMs(ip: string, current: number): number {
    const state: WebPinFailureState | undefined = this.failures.get(ip);
    if (state === undefined) {
      return 0;
    }
    return state.lockedUntil > current ? state.lockedUntil - current : 0;
  }

  private recordFailure(ip: string, current: number): void {
    const existing: WebPinFailureState | undefined = this.failures.get(ip);
    const state: WebPinFailureState = existing !== undefined ? existing : new WebPinFailureState();
    if (state.lockedUntil > current) {
      return;
    }
    if (state.windowStart <= 0 || current - state.windowStart >= MUSIC_WEB_PIN_FAILURE_WINDOW_MS) {
      state.windowStart = current;
      state.count = 0;
    }
    state.count += 1;
    if (state.count >= MUSIC_WEB_PIN_MAX_FAILURES) {
      state.lockedUntil = current + MUSIC_WEB_PIN_LOCK_MS;
      state.count = 0;
      state.windowStart = 0;
    }
    this.failures.set(ip, state);
    if (this.failures.size > MUSIC_WEB_PIN_MAX_FAILURE_ENTRIES) {
      this.purgeFailures(current);
    }
  }

  private purgeFailures(current: number): void {
    const stale: string[] = [];
    this.failures.forEach((state: WebPinFailureState, key: string): void => {
      const lockExpired: boolean = state.lockedUntil <= current;
      const windowExpired: boolean = state.windowStart <= 0 ||
        current - state.windowStart >= MUSIC_WEB_PIN_FAILURE_WINDOW_MS;
      if (lockExpired && windowExpired) {
        stale.push(key);
      }
    });
    for (let i = 0; i < stale.length; i++) {
      this.failures.delete(stale[i]);
    }
  }
}
