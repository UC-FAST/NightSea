import { describe, expect, it } from '@ohos/hypium';
import { LyricsLine } from '../main/ets/model/Lyrics';
import {
  buildStandardLrc,
  canAdjustLyricsOffset,
  cardSecondaryLyricText,
  desktopLyricText,
  isAutoLoadThrottled,
  isPreferredSourceFinal,
  LYRICS_AUTO_LOAD_THROTTLE_MS,
  lyricsOffsetOf,
  lyricTextAt,
  nextDistinctLyricText,
  resolveTimelineDuration,
  romajiAt,
  translationAt
} from '../main/ets/viewmodel/controllers/LyricsRules';

function line(startTime: number, text: string): LyricsLine {
  const item: LyricsLine = new LyricsLine();
  item.startTime = startTime;
  item.text = text;
  return item;
}

function translatedLine(startTime: number, text: string, translation: string): LyricsLine {
  const item: LyricsLine = line(startTime, text);
  item.translation = translation;
  return item;
}

function annotatedLine(startTime: number, text: string, translation: string, romaji: string): LyricsLine {
  const item: LyricsLine = line(startTime, text);
  item.translation = translation;
  item.romaji = romaji;
  return item;
}

export default function lyricsRulesTest() {
  describe('lyrics_rules', () => {
    it('standard_lrc_pads_and_uses_crlf', 0, () => {
      const out: string = buildStandardLrc([line(0, 'a'), line(65432, 'b'), line(-20, 'c')]);
      expect(out).assertEqual(
        '[00:00.00]a\r\n[01:05.43]b\r\n[01:05.43]b\r\n[00:00.00]c\r\n[00:00.00]c\r\n');
      expect(buildStandardLrc([])).assertEqual('');
    });

    it('lyric_text_at_handles_bounds', 0, () => {
      const lines: LyricsLine[] = [line(0, 'x'), line(10, 'y')];
      expect(lyricTextAt(lines, 1)).assertEqual('y');
      expect(lyricTextAt(lines, -1)).assertEqual('');
      expect(lyricTextAt(lines, 2)).assertEqual('');
    });

    it('next_text_skips_blank_and_duplicate', 0, () => {
      const lines: LyricsLine[] = [line(0, ' la '), line(1, ''), line(2, 'la'), line(3, ' next '), line(4, 'z')];
      expect(nextDistinctLyricText(lines, 0)).assertEqual('next');
      expect(nextDistinctLyricText(lines, 4)).assertEqual('');
      expect(nextDistinctLyricText(lines, -1)).assertEqual('');
      expect(nextDistinctLyricText(lines, 5)).assertEqual('');
    });

    it('timeline_duration_prefers_player', 0, () => {
      expect(resolveTimelineDuration(2000, 1000)).assertEqual(2000);
      expect(resolveTimelineDuration(0, 1000)).assertEqual(1000);
      expect(resolveTimelineDuration(-1, 1000)).assertEqual(1000);
    });

    it('offset_requires_timed_content', 0, () => {
      expect(canAdjustLyricsOffset('')).assertFalse();
      expect(canAdjustLyricsOffset('plain text only')).assertFalse();
      expect(canAdjustLyricsOffset('[00:01.00]hello')).assertTrue();
      expect(lyricsOffsetOf('')).assertEqual(0);
      expect(lyricsOffsetOf('[offset:250]\n[00:01.00]hello')).assertEqual(250);
    });

    it('preferred_source_final_when_cancelled_or_hit', 0, () => {
      expect(isPreferredSourceFinal(true, '')).assertTrue();
      expect(isPreferredSourceFinal(false, 'x')).assertTrue();
      expect(isPreferredSourceFinal(false, '')).assertFalse();
    });

    it('auto_load_throttle_same_song_within_window', 0, () => {
      expect(LYRICS_AUTO_LOAD_THROTTLE_MS).assertEqual(1000);
      expect(isAutoLoadThrottled('a', 'a', 1000, 1999)).assertTrue();
      expect(isAutoLoadThrottled('a', 'a', 1000, 2000)).assertFalse();
      expect(isAutoLoadThrottled('b', 'a', 1000, 1001)).assertFalse();
    });

    it('standard_lrc_includes_translation_when_enabled', 0, () => {
      const lines: LyricsLine[] = [translatedLine(1000, 'a', '甲'), translatedLine(2000, 'b', '')];
      expect(buildStandardLrc(lines)).assertEqual('[00:01.00]a\r\n[00:02.00]b\r\n[00:02.00]b\r\n');
      expect(buildStandardLrc(lines, false))
        .assertEqual('[00:01.00]a\r\n[00:02.00]b\r\n[00:02.00]b\r\n');
      expect(buildStandardLrc(lines, true)).assertEqual('[00:01.00]a\r\n[00:02.00]甲\r\n[00:02.00]b\r\n');
    });

    it('translation_lookup_and_card_secondary_text', 0, () => {
      const lines: LyricsLine[] = [
        translatedLine(0, 'a', '甲'), translatedLine(10, 'b', '乙'), translatedLine(20, 'c', '')
      ];
      expect(translationAt(lines, 0, true)).assertEqual('甲');
      expect(translationAt(lines, 0, false)).assertEqual('');
      expect(translationAt(lines, 2, true)).assertEqual('');
      expect(translationAt(lines, -1, true)).assertEqual('');
      expect(cardSecondaryLyricText(lines, 0, true)).assertEqual('甲');
      expect(cardSecondaryLyricText(lines, 1, true)).assertEqual('乙');
      expect(cardSecondaryLyricText(lines, 0, false)).assertEqual('b');
      expect(cardSecondaryLyricText(lines, 2, true)).assertEqual('');
      expect(cardSecondaryLyricText(lines, -1, true)).assertEqual('');
    });

    it('standard_lrc_prioritizes_translation_over_romaji', 0, () => {
      const lines: LyricsLine[] = [
        annotatedLine(1000, 'a', '甲', 'a-ro'),
        annotatedLine(2000, 'b', '', 'b-ro'),
        annotatedLine(3000, 'c', '丙', '')
      ];
      expect(buildStandardLrc(lines)).assertEqual(
        '[00:01.00]a\r\n[00:02.00]b\r\n[00:02.00]b\r\n[00:03.00]c\r\n[00:03.00]c\r\n');
      expect(buildStandardLrc(lines, true, false)).assertEqual(
        '[00:01.00]a\r\n[00:02.00]甲\r\n[00:02.00]b\r\n[00:03.00]c\r\n[00:03.00]c\r\n' +
        '[60:03.00]丙\r\n');
      expect(buildStandardLrc(lines, false, true)).assertEqual(
        '[00:01.00]a\r\n[00:02.00]a-ro\r\n[00:02.00]b\r\n[00:03.00]b-ro\r\n[00:03.00]c\r\n');
      expect(buildStandardLrc(lines, true, true)).assertEqual(
        '[00:01.00]a\r\n[00:02.00]甲\r\n[00:02.00]b\r\n[00:03.00]b-ro\r\n[00:03.00]c\r\n' +
        '[60:03.00]丙\r\n');
    });

    it('romaji_lookup_and_card_secondary_priority', 0, () => {
      const lines: LyricsLine[] = [
        annotatedLine(0, 'a', '甲', 'a-ro'),
        annotatedLine(10, 'b', '', 'b-ro'),
        annotatedLine(20, 'c', '', '')
      ];
      expect(romajiAt(lines, 0, true)).assertEqual('a-ro');
      expect(romajiAt(lines, 0, false)).assertEqual('');
      expect(romajiAt(lines, 2, true)).assertEqual('');
      expect(romajiAt(lines, -1, true)).assertEqual('');
      expect(cardSecondaryLyricText(lines, 0, true, true)).assertEqual('甲');
      expect(cardSecondaryLyricText(lines, 1, true, true)).assertEqual('b-ro');
      expect(cardSecondaryLyricText(lines, 1, true, false)).assertEqual('c');
      expect(cardSecondaryLyricText(lines, 1, false, true)).assertEqual('b-ro');
      expect(cardSecondaryLyricText(lines, 0, false, false)).assertEqual('b');
      expect(cardSecondaryLyricText(lines, 2, true, true)).assertEqual('');
      expect(cardSecondaryLyricText(lines, -1, true, true)).assertEqual('');
    });

    it('desktop_lyric_text_matrix', 0, () => {
      const lines: LyricsLine[] = [
        annotatedLine(0, 'a', '甲', 'ro-a'),
        annotatedLine(10, 'b', '乙', 'ro-b'),
        translatedLine(20, 'c', ''),
        line(30, 'd')
      ];
      expect(desktopLyricText(lines, 0, false, false)).assertEqual('a\nb');
      expect(desktopLyricText(lines, 0, true, false)).assertEqual('a\n甲');
      expect(desktopLyricText(lines, 0, false, true)).assertEqual('a\nro-a');
      expect(desktopLyricText(lines, 0, true, true)).assertEqual('a\n甲');
      expect(desktopLyricText(lines, 2, true, false)).assertEqual('c\nd');
      expect(desktopLyricText(lines, 2, false, true)).assertEqual('c\nd');
      expect(desktopLyricText(lines, 2, true, true)).assertEqual('c\nd');
      expect(desktopLyricText(lines, 3, false, false)).assertEqual('d');
      expect(desktopLyricText(lines, 3, true, false)).assertEqual('d');
      expect(desktopLyricText(lines, 3, true, true)).assertEqual('d');
      expect(desktopLyricText(lines, -1, true, true)).assertEqual('');
      expect(desktopLyricText(lines, 4, false, false)).assertEqual('');
      const spaced: LyricsLine[] = [
        annotatedLine(0, 'x', '  ', ' '), line(10, ''), line(20, 'x'), line(30, ' y ')
      ];
      expect(desktopLyricText(spaced, 0, true, false)).assertEqual('x\ny');
      expect(desktopLyricText(spaced, 0, true, true)).assertEqual('x\ny');
    });
  });
}
