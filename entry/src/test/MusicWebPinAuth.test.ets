import { describe, expect, it } from '@ohos/hypium';
import {
  generateWebPin,
  isWebPinFormat,
  MUSIC_WEB_PIN_ALPHABET,
  MUSIC_WEB_PIN_DIGITS,
  MUSIC_WEB_PIN_FAILURE_WINDOW_MS,
  MUSIC_WEB_PIN_LENGTH,
  MUSIC_WEB_PIN_LETTERS,
  MUSIC_WEB_PIN_LOCK_MS,
  MUSIC_WEB_PIN_MAX_FAILURES,
  MusicWebPinAuth,
  normalizeWebPin,
  WebPinVerifyOutcome,
  WebPinVerifyResult
} from '../main/ets/service/musicweb/MusicWebPinAuth';

const START_CLOCK: number = 1000000;

function constantIndex(value: number): (maxExclusive: number) => number {
  return (_maxExclusive: number): number => value;
}

function sequenceIndex(values: number[]): (maxExclusive: number) => number {
  let index: number = 0;
  return (_maxExclusive: number): number => {
    const value: number = values[index < values.length ? index : values.length - 1];
    index += 1;
    return value;
  };
}

function hasDigitAndLetter(pin: string): boolean {
  let digits: number = 0;
  let letters: number = 0;
  for (let i = 0; i < pin.length; i++) {
    const ch: string = pin.charAt(i);
    if (MUSIC_WEB_PIN_DIGITS.indexOf(ch) >= 0) {
      digits += 1;
    } else if (MUSIC_WEB_PIN_LETTERS.indexOf(ch) >= 0) {
      letters += 1;
    } else {
      return false;
    }
  }
  return digits > 0 && letters > 0;
}

export default function musicWebPinAuthTest() {
  describe('music_web_pin_auth', () => {
    it('excludes_ambiguous_characters_and_normalizes_case', 0, () => {
      expect(MUSIC_WEB_PIN_ALPHABET.length).assertEqual(31);
      expect(MUSIC_WEB_PIN_DIGITS.indexOf('0')).assertEqual(-1);
      expect(MUSIC_WEB_PIN_DIGITS.indexOf('1')).assertEqual(-1);
      expect(MUSIC_WEB_PIN_LETTERS.indexOf('I')).assertEqual(-1);
      expect(MUSIC_WEB_PIN_LETTERS.indexOf('L')).assertEqual(-1);
      expect(MUSIC_WEB_PIN_LETTERS.indexOf('O')).assertEqual(-1);
      for (let i = 0; i < MUSIC_WEB_PIN_ALPHABET.length; i++) {
        const ch: string = MUSIC_WEB_PIN_ALPHABET.charAt(i);
        expect(ch >= 'A' && ch <= 'Z' || ch >= '2' && ch <= '9').assertTrue();
        expect('0O1IL'.indexOf(ch)).assertEqual(-1);
      }
      expect(normalizeWebPin(' ab3k ')).assertEqual('AB3K');
      expect(isWebPinFormat(normalizeWebPin('ab3k'))).assertTrue();
      expect(isWebPinFormat('AB3K')).assertTrue();
      expect(isWebPinFormat('AB3')).assertFalse();
      expect(isWebPinFormat('AB3KX')).assertFalse();
      expect(isWebPinFormat('0AB2')).assertFalse();
      expect(isWebPinFormat('OAB2')).assertFalse();
      expect(isWebPinFormat('1AB2')).assertFalse();
      expect(isWebPinFormat('IAB2')).assertFalse();
      expect(isWebPinFormat('LAB2')).assertFalse();
      expect(isWebPinFormat('AB-K')).assertFalse();
    });

    it('generates_mixed_four_character_pins', 0, () => {
      expect(generateWebPin(constantIndex(0))).assertEqual('222A');
      expect(generateWebPin(constantIndex(8))).assertEqual('AAA2');
      let calls: number = 0;
      const mixed: string = generateWebPin((_maxExclusive: number): number => {
        const values: number[] = [0, 8, 1, 9];
        const value: number = values[calls < values.length ? calls : values.length - 1];
        calls += 1;
        return value;
      });
      expect(mixed).assertEqual('2A3B');
      expect(calls).assertEqual(4);
      expect(generateWebPin(sequenceIndex([-1, 31, 0, 8]))).assertEqual('Z22A');
      expect(hasDigitAndLetter(generateWebPin(sequenceIndex([0, 1, 2, 3])))).assertTrue();
      expect(hasDigitAndLetter(generateWebPin(sequenceIndex([8, 9, 10, 11])))).assertTrue();
      expect(generateWebPin(sequenceIndex([0, 1, 2, 3])).length).assertEqual(MUSIC_WEB_PIN_LENGTH);
    });

    it('verifies_case_insensitively_and_locks_after_three_failures', 0, () => {
      let clock: number = START_CLOCK;
      const auth: MusicWebPinAuth = new MusicWebPinAuth((): number => clock);
      const unavailable: WebPinVerifyResult = auth.verify('AB3K', '10.0.0.1');
      expect(unavailable.outcome).assertEqual(WebPinVerifyOutcome.UNAVAILABLE);
      expect(unavailable.retryAfterSec).assertEqual(0);
      expect(auth.hasPin()).assertFalse();

      auth.setPin(' ab3k ');
      expect(auth.hasPin()).assertTrue();
      expect(MUSIC_WEB_PIN_MAX_FAILURES).assertEqual(3);
      expect(auth.verify('AB3K', '10.0.0.1').outcome).assertEqual(WebPinVerifyOutcome.OK);
      expect(auth.verify('aB3k', '10.0.0.1').outcome).assertEqual(WebPinVerifyOutcome.OK);
      expect(auth.verify('ab3k', '10.0.0.2').outcome).assertEqual(WebPinVerifyOutcome.OK);

      const ip: string = '10.0.0.3';
      expect(auth.verify('ZZZZ', ip).outcome).assertEqual(WebPinVerifyOutcome.WRONG);
      expect(auth.verify('0000', ip).outcome).assertEqual(WebPinVerifyOutcome.WRONG);
      expect(auth.verify('AB3', ip).outcome).assertEqual(WebPinVerifyOutcome.WRONG);
      const locked: WebPinVerifyResult = auth.verify('AB3K', ip);
      expect(locked.outcome).assertEqual(WebPinVerifyOutcome.RATE_LIMITED);
      expect(locked.retryAfterSec).assertEqual(60);
      expect(auth.verify('AB3K', '10.0.0.4').outcome).assertEqual(WebPinVerifyOutcome.OK);

      clock += MUSIC_WEB_PIN_LOCK_MS - 1;
      const almost: WebPinVerifyResult = auth.verify('AB3K', ip);
      expect(almost.outcome).assertEqual(WebPinVerifyOutcome.RATE_LIMITED);
      expect(almost.retryAfterSec).assertEqual(1);

      clock += 1;
      expect(auth.verify('ab3k', ip).outcome).assertEqual(WebPinVerifyOutcome.OK);
      expect(auth.verify('ZZZZ', ip).outcome).assertEqual(WebPinVerifyOutcome.WRONG);
    });

    it('resets_failure_window_and_rotates_or_clears_pin', 0, () => {
      let clock: number = START_CLOCK;
      const auth: MusicWebPinAuth = new MusicWebPinAuth((): number => clock);
      auth.setPin('AB3K');
      const ip: string = '10.0.0.9';
      expect(auth.verify('ZZZZ', ip).outcome).assertEqual(WebPinVerifyOutcome.WRONG);
      expect(auth.verify('ZZZZ', ip).outcome).assertEqual(WebPinVerifyOutcome.WRONG);
      clock += MUSIC_WEB_PIN_FAILURE_WINDOW_MS;
      expect(auth.verify('ZZZZ', ip).outcome).assertEqual(WebPinVerifyOutcome.WRONG);
      expect(auth.verify('ZZZZ', ip).outcome).assertEqual(WebPinVerifyOutcome.WRONG);
      expect(auth.verify('AB3K', ip).outcome).assertEqual(WebPinVerifyOutcome.OK);

      expect(auth.verify('ZZZZ', ip).outcome).assertEqual(WebPinVerifyOutcome.WRONG);
      expect(auth.verify('ZZZZ', ip).outcome).assertEqual(WebPinVerifyOutcome.WRONG);
      expect(auth.verify('ZZZZ', ip).outcome).assertEqual(WebPinVerifyOutcome.WRONG);
      expect(auth.verify('AB3K', ip).outcome).assertEqual(WebPinVerifyOutcome.RATE_LIMITED);

      auth.setPin('CD45');
      expect(auth.hasPin()).assertTrue();
      expect(auth.verify('cd45', ip).outcome).assertEqual(WebPinVerifyOutcome.OK);
      expect(auth.verify('AB3K', ip).outcome).assertEqual(WebPinVerifyOutcome.WRONG);

      auth.clearFailures();
      expect(auth.verify('cd45', ip).outcome).assertEqual(WebPinVerifyOutcome.OK);

      auth.clear();
      expect(auth.hasPin()).assertFalse();
      expect(auth.verify('CD45', ip).outcome).assertEqual(WebPinVerifyOutcome.UNAVAILABLE);
      auth.setPin('INVALID');
      expect(auth.hasPin()).assertFalse();
    });
  });
}
