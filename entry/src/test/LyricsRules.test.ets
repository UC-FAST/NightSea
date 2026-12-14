import { describe, expect, it } from '@ohos/hypium';
import { LyricsLine } from '../main/ets/model/Lyrics';
import {
  buildStandardLrc,
  canAdjustLyricsOffset,
  isAutoLoadThrottled,
  isPreferredSourceFinal,
  LYRICS_AUTO_LOAD_THROTTLE_MS,
  lyricsOffsetOf,
  lyricTextAt,
  nextDistinctLyricText,
  resolveTimelineDuration
} from '../main/ets/viewmodel/controllers/LyricsRules';

function line(startTime: number, text: string): LyricsLine {
  const item: LyricsLine = new LyricsLine();
  item.startTime = startTime;
  item.text = text;
  return item;
}

export default function lyricsRulesTest() {
  describe('lyrics_rules', () => {
    it('standard_lrc_pads_and_uses_crlf', 0, () => {
      const out: string = buildStandardLrc([line(0, 'a'), line(65432, 'b'), line(-20, 'c')]);
      expect(out).assertEqual('[00:00.00]a\r\n[01:05.43]b\r\n[00:00.00]c\r\n');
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
  });
}
