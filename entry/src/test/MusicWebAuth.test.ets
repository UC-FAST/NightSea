import { describe, expect, it } from '@ohos/hypium';
import { WebRouteKind } from '../main/ets/service/musicweb/MusicWebRoutes';
import {
  buildClearSessionCookie,
  buildSessionCookie,
  MUSIC_WEB_AUTH_LOCK_MS,
  MUSIC_WEB_AUTH_FAILURE_WINDOW_MS,
  MUSIC_WEB_AUTH_MAX_FAILURES,
  MUSIC_WEB_GUEST_REQUEST_LIMIT,
  MUSIC_WEB_GUEST_SESSION_TTL_MS,
  MUSIC_WEB_MAX_SESSIONS,
  MUSIC_WEB_MEMBER_SESSION_TTL_MS,
  MUSIC_WEB_QUIZ_TTL_MS,
  MusicWebAuth,
  parseCookieValue,
  WebAnswerOutcome,
  WebAnswerResult,
  WebAuthRole,
  webAuthRoleName,
  WebAuthSession,
  webAuthSessionTtlMs,
  WebRateResult,
  WebRouteAccess,
  webRouteAccess
} from '../main/ets/service/musicweb/MusicWebAuth';

const START_CLOCK: number = 1000000;

function makeTokens(prefix: string): () => string {
  let seq: number = 0;
  return (): string => {
    seq += 1;
    return prefix + seq;
  };
}

function answerOnce(auth: MusicWebAuth, correctIds: string[], multi: boolean, selected: string[],
  ip: string): WebAnswerOutcome {
  const quizId: string = auth.registerQuiz(correctIds, multi);
  const result: WebAnswerResult = auth.submitAnswer(quizId, selected, ip);
  return result.outcome;
}

export default function musicWebAuthTest() {
  describe('music_web_auth', () => {
    it('maps_route_access_levels', 0, () => {
      expect(webRouteAccess(WebRouteKind.STATIC)).assertEqual(WebRouteAccess.PUBLIC);
      expect(webRouteAccess(WebRouteKind.AUTH_STATUS)).assertEqual(WebRouteAccess.PUBLIC);
      expect(webRouteAccess(WebRouteKind.AUTH_QUIZ)).assertEqual(WebRouteAccess.PUBLIC);
      expect(webRouteAccess(WebRouteKind.AUTH_ANSWER)).assertEqual(WebRouteAccess.PUBLIC);
      expect(webRouteAccess(WebRouteKind.AUTH_GUEST)).assertEqual(WebRouteAccess.PUBLIC);
      expect(webRouteAccess(WebRouteKind.AUTH_SYSTEM_START)).assertEqual(WebRouteAccess.PUBLIC);
      expect(webRouteAccess(WebRouteKind.AUTH_SYSTEM_STATUS)).assertEqual(WebRouteAccess.PUBLIC);
      expect(webRouteAccess(WebRouteKind.AUTH_SYSTEM_CANCEL)).assertEqual(WebRouteAccess.PUBLIC);
      expect(webRouteAccess(WebRouteKind.AUTH_PIN)).assertEqual(WebRouteAccess.PUBLIC);
      expect(webRouteAccess(WebRouteKind.NOT_FOUND)).assertEqual(WebRouteAccess.PUBLIC);
      expect(webRouteAccess(WebRouteKind.METHOD_NOT_ALLOWED)).assertEqual(WebRouteAccess.PUBLIC);
      expect(webRouteAccess(WebRouteKind.BAD_REQUEST)).assertEqual(WebRouteAccess.PUBLIC);
      expect(webRouteAccess(WebRouteKind.LIBRARY)).assertEqual(WebRouteAccess.SESSION);
      expect(webRouteAccess(WebRouteKind.LYRICS)).assertEqual(WebRouteAccess.SESSION);
      expect(webRouteAccess(WebRouteKind.COVER)).assertEqual(WebRouteAccess.SESSION);
      expect(webRouteAccess(WebRouteKind.STREAM)).assertEqual(WebRouteAccess.SESSION);
      expect(webRouteAccess(WebRouteKind.FAVORITE)).assertEqual(WebRouteAccess.MEMBER);
    });

    it('parses_cookies_and_builds_set_cookie_headers', 0, () => {
      expect(parseCookieValue('a=1; ns_auth=abc123; b=2', 'ns_auth')).assertEqual('abc123');
      expect(parseCookieValue('ns_auth=tok=with=equals', 'ns_auth')).assertEqual('tok=with=equals');
      expect(parseCookieValue('ns_auth = spaced ', 'ns_auth')).assertEqual('spaced');
      expect(parseCookieValue('other=1', 'ns_auth')).assertEqual('');
      expect(parseCookieValue(undefined, 'ns_auth')).assertEqual('');
      expect(parseCookieValue('', 'ns_auth')).assertEqual('');
      expect(parseCookieValue('ns_auth=abc', '')).assertEqual('');
      expect(buildSessionCookie('tok', 86400)).assertEqual(
        'Set-Cookie: ns_auth=tok; Path=/; HttpOnly; SameSite=Lax; Max-Age=86400');
      expect(buildSessionCookie('tok', 7200)).assertEqual(
        'Set-Cookie: ns_auth=tok; Path=/; HttpOnly; SameSite=Lax; Max-Age=7200');
      expect(buildClearSessionCookie()).assertEqual(
        'Set-Cookie: ns_auth=; Path=/; HttpOnly; SameSite=Lax; Max-Age=0');
    });

    it('creates_role_sessions_with_member_24h_and_guest_2h_ttls', 0, () => {
      let clock: number = START_CLOCK;
      const auth: MusicWebAuth = new MusicWebAuth((): number => clock, makeTokens('m'));
      const member: WebAuthSession = auth.createSession(WebAuthRole.MEMBER);
      const guest: WebAuthSession = auth.createSession(WebAuthRole.GUEST);
      expect(webAuthRoleName(member.role)).assertEqual('member');
      expect(webAuthRoleName(guest.role)).assertEqual('guest');
      expect(webAuthSessionTtlMs(WebAuthRole.MEMBER)).assertEqual(MUSIC_WEB_MEMBER_SESSION_TTL_MS);
      expect(webAuthSessionTtlMs(WebAuthRole.GUEST)).assertEqual(MUSIC_WEB_GUEST_SESSION_TTL_MS);
      expect(member.expiresAt).assertEqual(START_CLOCK + MUSIC_WEB_MEMBER_SESSION_TTL_MS);
      expect(guest.expiresAt).assertEqual(START_CLOCK + MUSIC_WEB_GUEST_SESSION_TTL_MS);
      expect(auth.sessionFor('theme=dark; ns_auth=' + member.token + '; x=1') !== undefined).assertTrue();
      expect(auth.sessionFor('ns_auth=' + guest.token) !== undefined).assertTrue();
      expect(auth.sessionFor(undefined) === undefined).assertTrue();
      expect(auth.sessionFor('theme=dark') === undefined).assertTrue();
      clock += MUSIC_WEB_GUEST_SESSION_TTL_MS;
      expect(auth.sessionFor('ns_auth=' + guest.token) === undefined).assertTrue();
      expect(auth.sessionFor('ns_auth=' + member.token) !== undefined).assertTrue();
      clock += MUSIC_WEB_MEMBER_SESSION_TTL_MS - MUSIC_WEB_GUEST_SESSION_TTL_MS;
      expect(auth.sessionFor('ns_auth=' + member.token) === undefined).assertTrue();
    });

    it('evicts_oldest_session_when_cap_is_reached', 0, () => {
      let clock: number = START_CLOCK;
      const auth: MusicWebAuth = new MusicWebAuth((): number => clock, makeTokens('s'));
      let firstToken: string = '';
      for (let i = 0; i < MUSIC_WEB_MAX_SESSIONS; i++) {
        const session: WebAuthSession = auth.createSession(WebAuthRole.MEMBER);
        if (i === 0) {
          firstToken = session.token;
        }
        clock += 1;
      }
      expect(auth.sessionFor('ns_auth=' + firstToken) !== undefined).assertTrue();
      const extra: WebAuthSession = auth.createSession(WebAuthRole.MEMBER);
      expect(auth.sessionFor('ns_auth=' + firstToken) === undefined).assertTrue();
      expect(auth.sessionFor('ns_auth=' + extra.token) !== undefined).assertTrue();
    });

    it('registers_one_time_quizzes_with_ttl', 0, () => {
      let clock: number = START_CLOCK;
      const auth: MusicWebAuth = new MusicWebAuth((): number => clock, makeTokens('q'));
      expect(auth.registerQuiz([], true)).assertEqual('');
      const quizId: string = auth.registerQuiz(['a', 'b'], true);
      expect(quizId.length > 0).assertTrue();
      const first: WebAnswerResult = auth.submitAnswer(quizId, ['a', 'b'], 'ip1');
      expect(first.outcome).assertEqual(WebAnswerOutcome.OK);
      const replay: WebAnswerResult = auth.submitAnswer(quizId, ['a', 'b'], 'ip1');
      expect(replay.outcome).assertEqual(WebAnswerOutcome.EXPIRED);
      const expiring: string = auth.registerQuiz(['a'], false);
      clock += MUSIC_WEB_QUIZ_TTL_MS;
      const expired: WebAnswerResult = auth.submitAnswer(expiring, ['a'], 'ip1');
      expect(expired.outcome).assertEqual(WebAnswerOutcome.EXPIRED);
      const unknown: WebAnswerResult = auth.submitAnswer('no-such-quiz', ['a'], 'ip1');
      expect(unknown.outcome).assertEqual(WebAnswerOutcome.EXPIRED);
    });

    it('grades_multi_select_by_at_least_two_correct_and_no_wrong', 0, () => {
      const auth: MusicWebAuth = new MusicWebAuth((): number => START_CLOCK, makeTokens('g'));
      expect(answerOnce(auth, ['a', 'b', 'c'], true, ['a', 'b'], 'ip1')).assertEqual(WebAnswerOutcome.OK);
      expect(answerOnce(auth, ['a', 'b', 'c'], true, ['a', 'b', 'c'], 'ip1')).assertEqual(WebAnswerOutcome.OK);
      expect(answerOnce(auth, ['a', 'b', 'c'], true, ['a'], 'ip2')).assertEqual(WebAnswerOutcome.WRONG);
      expect(answerOnce(auth, ['a', 'b', 'c'], true, ['a', 'b', 'x'], 'ip3')).assertEqual(WebAnswerOutcome.WRONG);
      expect(answerOnce(auth, ['a', 'b', 'c'], true, ['a', 'a'], 'ip4')).assertEqual(WebAnswerOutcome.WRONG);
      expect(answerOnce(auth, ['a', 'b', 'c'], true, ['c', 'a', 'c'], 'ip5')).assertEqual(WebAnswerOutcome.OK);
      expect(answerOnce(auth, ['a', 'b'], true, ['a'], 'ip6')).assertEqual(WebAnswerOutcome.WRONG);
      expect(answerOnce(auth, ['a', 'b'], true, ['a', 'b'], 'ip7')).assertEqual(WebAnswerOutcome.OK);
      expect(answerOnce(auth, ['a', 'b'], true, ['a', 'x'], 'ip8')).assertEqual(WebAnswerOutcome.WRONG);
    });

    it('grades_single_select_with_exactly_one_correct_id', 0, () => {
      const auth: MusicWebAuth = new MusicWebAuth((): number => START_CLOCK, makeTokens('s'));
      expect(answerOnce(auth, ['a'], false, ['a'], 'ip1')).assertEqual(WebAnswerOutcome.OK);
      expect(answerOnce(auth, ['a'], false, ['a', 'b'], 'ip2')).assertEqual(WebAnswerOutcome.WRONG);
      expect(answerOnce(auth, ['a'], false, ['b'], 'ip3')).assertEqual(WebAnswerOutcome.WRONG);
      expect(answerOnce(auth, ['a'], false, ['a', 'a'], 'ip4')).assertEqual(WebAnswerOutcome.WRONG);
      expect(answerOnce(auth, ['a'], false, [], 'ip5')).assertEqual(WebAnswerOutcome.WRONG);
    });

    it('locks_ip_for_60s_after_three_wrong_answers_without_consuming_quiz', 0, () => {
      expect(MUSIC_WEB_AUTH_MAX_FAILURES).assertEqual(3);
      let clock: number = START_CLOCK;
      const auth: MusicWebAuth = new MusicWebAuth((): number => clock, makeTokens('l'));
      const ip: string = '10.0.0.9';
      for (let i = 0; i < MUSIC_WEB_AUTH_MAX_FAILURES; i++) {
        expect(answerOnce(auth, ['a'], false, ['b'], ip)).assertEqual(WebAnswerOutcome.WRONG);
      }
      expect(auth.lockRemainingMs(ip)).assertEqual(MUSIC_WEB_AUTH_LOCK_MS);
      const savedQuiz: string = auth.registerQuiz(['a'], false);
      const locked: WebAnswerResult = auth.submitAnswer(savedQuiz, ['a'], ip);
      expect(locked.outcome).assertEqual(WebAnswerOutcome.RATE_LIMITED);
      expect(locked.retryAfterSec >= 1 && locked.retryAfterSec <= 60).assertTrue();
      clock += 30 * 1000;
      const stillLocked: WebAnswerResult = auth.submitAnswer(savedQuiz, ['a'], ip);
      expect(stillLocked.outcome).assertEqual(WebAnswerOutcome.RATE_LIMITED);
      expect(stillLocked.retryAfterSec >= 1 && stillLocked.retryAfterSec <= 30).assertTrue();
      clock += 30 * 1000;
      const unlocked: WebAnswerResult = auth.submitAnswer(savedQuiz, ['a'], ip);
      expect(unlocked.outcome).assertEqual(WebAnswerOutcome.OK);
      expect(auth.lockRemainingMs(ip)).assertEqual(0);
    });

    it('resets_failure_counter_after_lock_expiry_window_or_success', 0, () => {
      let clock: number = START_CLOCK;
      const auth: MusicWebAuth = new MusicWebAuth((): number => clock, makeTokens('f'));

      const lockedIp: string = '10.0.0.10';
      for (let i = 0; i < MUSIC_WEB_AUTH_MAX_FAILURES; i++) {
        answerOnce(auth, ['a'], false, ['b'], lockedIp);
      }
      clock += MUSIC_WEB_AUTH_LOCK_MS;
      expect(auth.lockRemainingMs(lockedIp)).assertEqual(0);
      expect(answerOnce(auth, ['a'], false, ['b'], lockedIp)).assertEqual(WebAnswerOutcome.WRONG);
      expect(auth.lockRemainingMs(lockedIp)).assertEqual(0);

      const windowIp: string = '10.0.0.11';
      for (let i = 0; i < MUSIC_WEB_AUTH_MAX_FAILURES - 1; i++) {
        answerOnce(auth, ['a'], false, ['b'], windowIp);
      }
      expect(auth.lockRemainingMs(windowIp)).assertEqual(0);
      clock += MUSIC_WEB_AUTH_FAILURE_WINDOW_MS + 1;
      for (let i = 0; i < MUSIC_WEB_AUTH_MAX_FAILURES - 1; i++) {
        answerOnce(auth, ['a'], false, ['b'], windowIp);
      }
      expect(auth.lockRemainingMs(windowIp)).assertEqual(0);
      expect(answerOnce(auth, ['a'], false, ['b'], windowIp)).assertEqual(WebAnswerOutcome.WRONG);
      expect(auth.lockRemainingMs(windowIp) > 0).assertTrue();

      const successIp: string = '10.0.0.12';
      for (let i = 0; i < MUSIC_WEB_AUTH_MAX_FAILURES - 1; i++) {
        answerOnce(auth, ['a'], false, ['b'], successIp);
      }
      expect(answerOnce(auth, ['a'], false, ['a'], successIp)).assertEqual(WebAnswerOutcome.OK);
      for (let i = 0; i < MUSIC_WEB_AUTH_MAX_FAILURES - 1; i++) {
        answerOnce(auth, ['a'], false, ['b'], successIp);
      }
      expect(auth.lockRemainingMs(successIp)).assertEqual(0);
    });

    it('rate_limits_guest_requests_only_and_resets_window', 0, () => {
      let clock: number = START_CLOCK;
      const auth: MusicWebAuth = new MusicWebAuth((): number => clock, makeTokens('r'));
      const guest: WebAuthSession = auth.createSession(WebAuthRole.GUEST);
      for (let i = 0; i < MUSIC_WEB_GUEST_REQUEST_LIMIT; i++) {
        const allowed: WebRateResult = auth.consumeRequest(guest);
        expect(allowed.allowed).assertTrue();
      }
      const denied: WebRateResult = auth.consumeRequest(guest);
      expect(denied.allowed).assertFalse();
      expect(denied.retryAfterSec).assertEqual(60);
      clock += 30 * 1000;
      const deniedHalf: WebRateResult = auth.consumeRequest(guest);
      expect(deniedHalf.allowed).assertFalse();
      expect(deniedHalf.retryAfterSec).assertEqual(30);
      clock += 30 * 1000;
      expect(auth.consumeRequest(guest).allowed).assertTrue();
      const member: WebAuthSession = auth.createSession(WebAuthRole.MEMBER);
      for (let i = 0; i < MUSIC_WEB_GUEST_REQUEST_LIMIT + 10; i++) {
        expect(auth.consumeRequest(member).allowed).assertTrue();
      }
    });

    it('clear_resets_sessions_quizzes_and_failures', 0, () => {
      let clock: number = START_CLOCK;
      const auth: MusicWebAuth = new MusicWebAuth((): number => clock, makeTokens('c'));
      const session: WebAuthSession = auth.createSession(WebAuthRole.MEMBER);
      const quizId: string = auth.registerQuiz(['a'], false);
      const ip: string = '10.0.0.20';
      for (let i = 0; i < MUSIC_WEB_AUTH_MAX_FAILURES; i++) {
        answerOnce(auth, ['a'], false, ['b'], ip);
      }
      expect(auth.lockRemainingMs(ip) > 0).assertTrue();
      auth.clear();
      expect(auth.sessionFor('ns_auth=' + session.token) === undefined).assertTrue();
      expect(auth.lockRemainingMs(ip)).assertEqual(0);
      expect(auth.submitAnswer(quizId, ['a'], ip).outcome).assertEqual(WebAnswerOutcome.EXPIRED);
    });

    it('creates_distinct_session_tokens', 0, () => {
      const auth: MusicWebAuth = new MusicWebAuth((): number => START_CLOCK, makeTokens('u'));
      const a: WebAuthSession = auth.createSession(WebAuthRole.MEMBER);
      const b: WebAuthSession = auth.createSession(WebAuthRole.MEMBER);
      expect(a.token === b.token).assertFalse();
      expect(a.token.length > 0).assertTrue();
      expect(b.token.length > 0).assertTrue();
    });
  });
}
