import { describe, expect, it } from '@ohos/hypium';
import {
  MUSIC_WEB_SYSTEM_MAX_REQUESTS,
  MUSIC_WEB_SYSTEM_POLL_INTERVAL_MS,
  MUSIC_WEB_SYSTEM_START_COOLDOWN_MS,
  MUSIC_WEB_SYSTEM_START_MAX_PER_WINDOW,
  MUSIC_WEB_SYSTEM_START_WINDOW_MS,
  MUSIC_WEB_SYSTEM_TTL_MS,
  MusicWebSystemAuth,
  WebSystemAuthPollResult,
  WebSystemAuthRequest,
  WebSystemAuthStartResult,
  WebSystemAuthStatus,
  webSystemAuthStatusName
} from '../main/ets/service/musicweb/MusicWebSystemAuth';
import {
  MUSIC_WEB_MEMBER_SESSION_TTL_MS,
  WebAuthRole,
  WebAuthSession
} from '../main/ets/service/musicweb/MusicWebAuth';

const START_CLOCK: number = 1000000;

function makeTokens(prefix: string): () => string {
  let seq: number = 0;
  return (): string => {
    seq += 1;
    return prefix + seq;
  };
}

function makeCodes(codes: string[]): () => string {
  let index: number = 0;
  return (): string => {
    const code: string = codes[index < codes.length ? index : codes.length - 1];
    index += 1;
    return code;
  };
}

function constantCode(code: string): () => string {
  return (): string => code;
}

function makeSessionFactory(clock: () => number): () => WebAuthSession {
  let seq: number = 0;
  return (): WebAuthSession => {
    seq += 1;
    const session: WebAuthSession = {
      token: `sess${seq}`,
      role: WebAuthRole.MEMBER,
      createdAt: clock(),
      expiresAt: clock() + MUSIC_WEB_MEMBER_SESSION_TTL_MS
    };
    return session;
  };
}

function isSixDigits(code: string): boolean {
  if (code.length !== 6) {
    return false;
  }
  for (let i = 0; i < code.length; i++) {
    const ch: string = code.charAt(i);
    if (ch < '0' || ch > '9') {
      return false;
    }
  }
  return true;
}

export default function musicWebSystemAuthTest() {
  describe('music_web_system_auth', () => {
    it('creates_requests_with_code_ttl_and_is_idempotent_per_ip', 0, () => {
      let clock: number = START_CLOCK;
      const auth: MusicWebSystemAuth = new MusicWebSystemAuth(
        (): number => clock,
        makeTokens('req'),
        makeSessionFactory((): number => clock),
        makeCodes(['123456', '654321']));
      const first: WebSystemAuthStartResult = auth.createRequest(' 192.168.3.10 ');
      expect(first.ok).assertTrue();
      expect(first.error).assertEqual('');
      expect(first.requestId).assertEqual('req1');
      expect(first.code).assertEqual('123456');
      expect(first.expiresInSec).assertEqual(120);
      expect(first.pollIntervalMs).assertEqual(MUSIC_WEB_SYSTEM_POLL_INTERVAL_MS);

      clock += 10000;
      const again: WebSystemAuthStartResult = auth.createRequest('192.168.3.10');
      expect(again.ok).assertTrue();
      expect(again.requestId).assertEqual('req1');
      expect(again.code).assertEqual('123456');
      expect(again.expiresInSec).assertEqual(110);

      const other: WebSystemAuthStartResult = auth.createRequest('192.168.3.11');
      expect(other.ok).assertTrue();
      expect(other.requestId).assertEqual('req2');
      expect(other.code).assertEqual('654321');
      expect(other.expiresInSec).assertEqual(120);

      const oldest: WebSystemAuthRequest | undefined = auth.oldestPending();
      expect(oldest !== undefined).assertTrue();
      if (oldest !== undefined) {
        expect(oldest.requestId).assertEqual('req1');
        expect(oldest.ip).assertEqual('192.168.3.10');
      }
      const pending: WebSystemAuthPollResult = auth.poll('req1');
      expect(pending.status).assertEqual(WebSystemAuthStatus.PENDING);
      expect(pending.error).assertEqual('');
      expect(pending.session).assertUndefined();
      expect(webSystemAuthStatusName(WebSystemAuthStatus.PENDING)).assertEqual('pending');
      expect(webSystemAuthStatusName(WebSystemAuthStatus.VERIFYING)).assertEqual('verifying');
      expect(webSystemAuthStatusName(WebSystemAuthStatus.APPROVED)).assertEqual('approved');
      expect(webSystemAuthStatusName(WebSystemAuthStatus.DENIED)).assertEqual('denied');
      expect(webSystemAuthStatusName(WebSystemAuthStatus.CANCELED)).assertEqual('canceled');
      expect(webSystemAuthStatusName(WebSystemAuthStatus.EXPIRED)).assertEqual('expired');
    });

    it('normalizes_confirm_codes_to_six_digits', 0, () => {
      let clock: number = START_CLOCK;
      const auth: MusicWebSystemAuth = new MusicWebSystemAuth(
        (): number => clock,
        makeTokens('c'),
        makeSessionFactory((): number => clock),
        makeCodes(['12', '1234567', 'abc', '000123']));
      expect(auth.createRequest('10.0.0.1').code).assertEqual('000012');
      expect(auth.createRequest('10.0.0.2').code).assertEqual('123456');
      expect(auth.createRequest('10.0.0.3').code).assertEqual('000000');
      expect(auth.createRequest('10.0.0.4').code).assertEqual('000123');

      const defaultAuth: MusicWebSystemAuth = new MusicWebSystemAuth(
        (): number => clock,
        makeTokens('d'),
        makeSessionFactory((): number => clock));
      const generated: WebSystemAuthStartResult = defaultAuth.createRequest('10.0.0.5');
      expect(generated.ok).assertTrue();
      expect(isSixDigits(generated.code)).assertTrue();
    });

    it('enforces_per_ip_cooldown_and_start_window', 0, () => {
      let clock: number = START_CLOCK;
      const auth: MusicWebSystemAuth = new MusicWebSystemAuth(
        (): number => clock,
        makeTokens('r'),
        makeSessionFactory((): number => clock),
        constantCode('111111'));
      let current: WebSystemAuthStartResult = auth.createRequest('10.0.0.2');
      expect(current.ok).assertTrue();
      expect(auth.deny(current.requestId, 'test')).assertTrue();

      clock += 1000;
      const cooldown: WebSystemAuthStartResult = auth.createRequest('10.0.0.2');
      expect(cooldown.ok).assertFalse();
      expect(cooldown.error).assertEqual('rate_limited');
      expect(cooldown.retryAfterSec).assertEqual(2);

      clock += MUSIC_WEB_SYSTEM_START_COOLDOWN_MS - 1000;
      current = auth.createRequest('10.0.0.2');
      expect(current.ok).assertTrue();
      expect(auth.deny(current.requestId, 'test')).assertTrue();

      for (let i = 2; i < MUSIC_WEB_SYSTEM_START_MAX_PER_WINDOW; i++) {
        clock += MUSIC_WEB_SYSTEM_START_COOLDOWN_MS;
        current = auth.createRequest('10.0.0.2');
        expect(current.ok).assertTrue();
        expect(auth.deny(current.requestId, 'test')).assertTrue();
      }
      clock += MUSIC_WEB_SYSTEM_START_COOLDOWN_MS;
      const windowLimited: WebSystemAuthStartResult = auth.createRequest('10.0.0.2');
      expect(windowLimited.ok).assertFalse();
      expect(windowLimited.error).assertEqual('rate_limited');
      expect(windowLimited.retryAfterSec).assertEqual(42);

      const otherIp: WebSystemAuthStartResult = auth.createRequest('10.0.0.3');
      expect(otherIp.ok).assertTrue();

      clock = START_CLOCK + MUSIC_WEB_SYSTEM_START_WINDOW_MS;
      const afterWindow: WebSystemAuthStartResult = auth.createRequest('10.0.0.2');
      expect(afterWindow.ok).assertTrue();
    });

    it('expires_requests_after_ttl', 0, () => {
      let clock: number = START_CLOCK;
      const auth: MusicWebSystemAuth = new MusicWebSystemAuth(
        (): number => clock,
        makeTokens('t'),
        makeSessionFactory((): number => clock),
        constantCode('222222'));
      const start: WebSystemAuthStartResult = auth.createRequest('10.0.0.8');
      expect(start.ok).assertTrue();
      expect(auth.beginVerify(start.requestId)).assertTrue();

      clock += MUSIC_WEB_SYSTEM_TTL_MS - 1;
      expect(auth.poll(start.requestId).status).assertEqual(WebSystemAuthStatus.VERIFYING);
      expect(auth.poll(start.requestId).session).assertUndefined();

      clock += 1;
      const expired: WebSystemAuthPollResult = auth.poll(start.requestId);
      expect(expired.status).assertEqual(WebSystemAuthStatus.EXPIRED);
      expect(expired.error).assertEqual('expired');
      expect(expired.session).assertUndefined();
      expect(auth.oldestPending()).assertUndefined();
      expect(auth.isVerifying(start.requestId)).assertFalse();
      expect(auth.approve(start.requestId)).assertUndefined();
      expect(auth.cancel(start.requestId)).assertUndefined();
      expect(auth.deny(start.requestId, 'x')).assertFalse();
    });

    it('verifies_and_approves_single_member_session_idempotently', 0, () => {
      let clock: number = START_CLOCK;
      const auth: MusicWebSystemAuth = new MusicWebSystemAuth(
        (): number => clock,
        makeTokens('a'),
        makeSessionFactory((): number => clock),
        constantCode('333333'));
      const a: WebSystemAuthStartResult = auth.createRequest('10.0.0.1');
      const b: WebSystemAuthStartResult = auth.createRequest('10.0.0.2');
      expect(auth.approve(a.requestId)).assertUndefined();
      expect(auth.beginVerify(a.requestId)).assertTrue();
      expect(auth.isVerifying(a.requestId)).assertTrue();
      expect(auth.beginVerify(a.requestId)).assertFalse();
      expect(auth.beginVerify(b.requestId)).assertFalse();
      expect(auth.approve(b.requestId)).assertUndefined();
      expect(auth.poll(a.requestId).status).assertEqual(WebSystemAuthStatus.VERIFYING);

      const session: WebAuthSession | undefined = auth.approve(a.requestId);
      expect(session !== undefined).assertTrue();
      if (session !== undefined) {
        expect(session.token).assertEqual('sess1');
        expect(session.role).assertEqual(WebAuthRole.MEMBER);
        expect(session.expiresAt - session.createdAt).assertEqual(MUSIC_WEB_MEMBER_SESSION_TTL_MS);
      }
      const approved: WebSystemAuthPollResult = auth.poll(a.requestId);
      expect(approved.status).assertEqual(WebSystemAuthStatus.APPROVED);
      expect(approved.error).assertEqual('');
      expect(approved.session !== undefined).assertTrue();
      if (approved.session !== undefined) {
        expect(approved.session.token).assertEqual('sess1');
      }
      const again: WebAuthSession | undefined = auth.approve(a.requestId);
      expect(again !== undefined).assertTrue();
      if (again !== undefined) {
        expect(again.token).assertEqual('sess1');
      }
      expect(auth.deny(a.requestId, 'late')).assertFalse();
      const cancelled: WebSystemAuthPollResult | undefined = auth.cancel(a.requestId);
      expect(cancelled !== undefined).assertTrue();
      if (cancelled !== undefined) {
        expect(cancelled.status).assertEqual(WebSystemAuthStatus.APPROVED);
        expect(cancelled.session !== undefined).assertTrue();
      }
      const stillPending: WebSystemAuthPollResult = auth.poll(b.requestId);
      expect(stillPending.status).assertEqual(WebSystemAuthStatus.PENDING);
      expect(stillPending.session).assertUndefined();
    });

    it('denies_and_cancels_requests', 0, () => {
      let clock: number = START_CLOCK;
      const auth: MusicWebSystemAuth = new MusicWebSystemAuth(
        (): number => clock,
        makeTokens('d'),
        makeSessionFactory((): number => clock),
        constantCode('444444'));
      const a: WebSystemAuthStartResult = auth.createRequest('10.0.0.1');
      expect(auth.beginVerify(a.requestId)).assertTrue();
      expect(auth.deny(a.requestId, 'not_enrolled')).assertTrue();
      const denied: WebSystemAuthPollResult = auth.poll(a.requestId);
      expect(denied.status).assertEqual(WebSystemAuthStatus.DENIED);
      expect(denied.error).assertEqual('not_enrolled');
      expect(denied.session).assertUndefined();
      expect(auth.approve(a.requestId)).assertUndefined();
      expect(auth.isVerifying(a.requestId)).assertFalse();

      const b: WebSystemAuthStartResult = auth.createRequest('10.0.0.2');
      expect(auth.beginVerify(b.requestId)).assertTrue();
      const cancelled: WebSystemAuthPollResult | undefined = auth.cancel(b.requestId);
      expect(cancelled !== undefined).assertTrue();
      if (cancelled !== undefined) {
        expect(cancelled.status).assertEqual(WebSystemAuthStatus.CANCELED);
        expect(cancelled.error).assertEqual('canceled');
        expect(cancelled.session).assertUndefined();
      }
      expect(auth.poll(b.requestId).status).assertEqual(WebSystemAuthStatus.CANCELED);
      expect(auth.approve(b.requestId)).assertUndefined();

      const unknown: WebSystemAuthPollResult = auth.poll('missing');
      expect(unknown.status).assertEqual(WebSystemAuthStatus.EXPIRED);
      expect(unknown.error).assertEqual('expired');
      expect(auth.cancel('missing')).assertUndefined();
      expect(auth.deny('missing', 'x')).assertFalse();
      expect(auth.approve('missing')).assertUndefined();
      expect(auth.isVerifying('missing')).assertFalse();
    });

    it('evicts_oldest_pending_when_capacity_reached', 0, () => {
      let clock: number = START_CLOCK;
      const auth: MusicWebSystemAuth = new MusicWebSystemAuth(
        (): number => clock,
        makeTokens('cap'),
        makeSessionFactory((): number => clock),
        constantCode('555555'));
      const ids: string[] = [];
      for (let i = 0; i < MUSIC_WEB_SYSTEM_MAX_REQUESTS; i++) {
        const started: WebSystemAuthStartResult = auth.createRequest(`10.0.1.${i + 1}`);
        expect(started.ok).assertTrue();
        ids.push(started.requestId);
      }
      const overflow: WebSystemAuthStartResult = auth.createRequest('10.0.1.99');
      expect(overflow.ok).assertTrue();
      expect(auth.poll(ids[0]).status).assertEqual(WebSystemAuthStatus.EXPIRED);
      const oldest: WebSystemAuthRequest | undefined = auth.oldestPending();
      expect(oldest !== undefined).assertTrue();
      if (oldest !== undefined) {
        expect(oldest.requestId).assertEqual(ids[1]);
      }
      expect(auth.poll(ids[1]).status).assertEqual(WebSystemAuthStatus.PENDING);
    });

    it('clear_pending_drops_requests_and_rate_state', 0, () => {
      let clock: number = START_CLOCK;
      const auth: MusicWebSystemAuth = new MusicWebSystemAuth(
        (): number => clock,
        makeTokens('clr'),
        makeSessionFactory((): number => clock),
        constantCode('666666'));
      const first: WebSystemAuthStartResult = auth.createRequest('10.0.0.1');
      expect(first.ok).assertTrue();
      auth.clearPending();
      expect(auth.poll(first.requestId).status).assertEqual(WebSystemAuthStatus.EXPIRED);
      expect(auth.oldestPending()).assertUndefined();
      const second: WebSystemAuthStartResult = auth.createRequest('10.0.0.1');
      expect(second.ok).assertTrue();
      expect(second.requestId === first.requestId).assertFalse();
    });
  });
}
