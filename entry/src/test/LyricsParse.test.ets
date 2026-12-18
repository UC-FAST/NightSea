import { describe, expect, it } from '@ohos/hypium';
import {
  clampLrcOffset,
  estimateTimeline,
  findLineIndex,
  formatLrcOffset,
  hasLyricsRomaji,
  hasLyricsTranslation,
  hasTimedLyrics,
  isInstrumentalLyrics,
  LRC_OFFSET_MAX_MS,
  LRC_OFFSET_MIN_MS,
  Lyrics,
  LyricsLine,
  lyricLineWithAux,
  lyricLineWithTranslation,
  mergeLyricsRomaji,
  mergeLyricsTranslation,
  parseLrc,
  readLrcOffset,
  stripLyricsAuxSections,
  stripLyricsRomaji,
  stripLyricsTranslation,
  writeLrcOffset
} from '../main/ets/model/Lyrics';

/** 常见 LRC：头部元数据 + 三行时间码。 */
const BASIC_LRC: string =
  '[ti:Test Song]\n[ar:Some Artist]\n[offset:0]\n' +
  '[00:01.00]first line\n[00:03.50]second line\n[00:05.00]third line\n';

/** 同一行多个时间标签：应展开成多行并按时间排序。 */
const MULTI_TAG_LRC: string = '[00:02.00][00:01.00]chorus\n[00:03.00]verse\n';

/** 无时间码的纯文本歌词：保留文本、标记 hasTimeline=false。 */
const PLAIN_LYRICS: string = 'line a\nline b\nline c\n';

/** 纯音乐占位（带括号的写法由 isNoiseText 直接过滤）。 */
const INSTRUMENTAL_LRC: string = '[00:00.00](纯音乐，请欣赏)\n';

export default function lyricsParseTest() {
  describe('parseLrc', () => {
    it('parses_timed_lines', 0, () => {
      const lyrics = parseLrc(BASIC_LRC);
      expect(lyrics.hasTimeline).assertTrue();
      expect(lyrics.lines.length).assertEqual(3);
      expect(lyrics.lines[0].text).assertEqual('first line');
      expect(lyrics.lines[0].startTime).assertEqual(1000);
      expect(lyrics.lines[1].startTime).assertEqual(3500);
      expect(lyrics.lines[2].startTime).assertEqual(5000);
    });

    it('drops_metadata_lines', 0, () => {
      const lyrics = parseLrc(BASIC_LRC);
      for (let i = 0; i < lyrics.lines.length; i++) {
        expect(lyrics.lines[i].text.indexOf('[ti:')).assertEqual(-1);
      }
    });

    it('expands_multiple_time_tags_in_one_line', 0, () => {
      const lyrics = parseLrc(MULTI_TAG_LRC);
      expect(lyrics.lines.length).assertEqual(3);
      // 展开后必须按时间升序，而不是按标签出现顺序
      expect(lyrics.lines[0].startTime).assertEqual(1000);
      expect(lyrics.lines[1].startTime).assertEqual(2000);
      expect(lyrics.lines[2].startTime).assertEqual(3000);
      expect(lyrics.lines[0].text).assertEqual('chorus');
    });

    it('applies_offset_tag', 0, () => {
      const lyrics = parseLrc('[offset:-500]\n[00:01.00]shifted\n');
      expect(lyrics.lines.length).assertEqual(1);
      expect(lyrics.lines[0].startTime).assertEqual(500);
    });

    it('keeps_untimed_text_without_timeline', 0, () => {
      const lyrics = parseLrc(PLAIN_LYRICS);
      expect(lyrics.hasTimeline).assertFalse();
      expect(lyrics.lines.length).assertEqual(3);
      expect(lyrics.lines[0].text).assertEqual('line a');
    });

    it('filters_instrumental_placeholder', 0, () => {
      const lyrics = parseLrc(INSTRUMENTAL_LRC);
      expect(lyrics.lines.length).assertEqual(0);
    });

    it('keeps_bare_instrumental_text_but_detects_it', 0, () => {
      // 不带括号的占位不会被行级过滤，交给整段判定 isInstrumentalLyrics 处理
      const lyrics = parseLrc('[00:00.00]纯音乐，请欣赏\n');
      expect(lyrics.lines.length).assertEqual(1);
      expect(isInstrumentalLyrics('[00:00.00]纯音乐，请欣赏\n')).assertTrue();
    });

    it('handles_empty_content', 0, () => {
      const lyrics = parseLrc('');
      expect(lyrics.lines.length).assertEqual(0);
      expect(lyrics.hasTimeline).assertFalse();
    });

    it('detects_timed_lyrics', 0, () => {
      expect(hasTimedLyrics(BASIC_LRC)).assertTrue();
      expect(hasTimedLyrics(PLAIN_LYRICS)).assertFalse();
    });
  });

  describe('lrcOffset', () => {
    it('reads_existing_offset_tag', 0, () => {
      expect(readLrcOffset('[ti:Test]\n[OFFSET: +1200]\n')).assertEqual(1200);
      expect(readLrcOffset('[offset:-500]\n')).assertEqual(-500);
    });

    it('returns_zero_without_or_with_invalid_tag', 0, () => {
      expect(readLrcOffset('[ti:Test]\n')).assertEqual(0);
      expect(readLrcOffset('[offset:abc]\n')).assertEqual(0);
    });

    it('clamps_out_of_range_offset', 0, () => {
      expect(readLrcOffset('[offset:99999]\n')).assertEqual(LRC_OFFSET_MAX_MS);
      expect(readLrcOffset('[offset:-99999]\n')).assertEqual(LRC_OFFSET_MIN_MS);
      const high: Lyrics = parseLrc('[offset:99999]\n[00:01.00]a\n');
      expect(high.lines[0].startTime).assertEqual(11000);
      const low: Lyrics = parseLrc('[offset:-99999]\n[00:01.00]a\n');
      expect(low.lines[0].startTime).assertEqual(0);
    });

    it('defaults_missing_offset_to_zero', 0, () => {
      expect(readLrcOffset('[00:01.00]a\n')).assertEqual(0);
      expect(clampLrcOffset(0)).assertEqual(0);
    });

    it('writes_single_canonical_tag_and_shifts_times', 0, () => {
      const next: string = writeLrcOffset(
        '[ti:Test]\n[offset:500]\n[offset:300]\n[00:01.00]a\n', 1000);
      expect(next.startsWith('[offset:1000]\n')).assertTrue();
      expect(next.split('[offset:').length - 1).assertEqual(1);
      const lyrics = parseLrc(next);
      expect(lyrics.lines.length).assertEqual(1);
      expect(lyrics.lines[0].startTime).assertEqual(2000);
    });

    it('resets_offset_to_zero', 0, () => {
      const next: string = writeLrcOffset('[offset:1000]\n[00:01.00]a\n', 0);
      expect(readLrcOffset(next)).assertEqual(0);
      const lyrics = parseLrc(next);
      expect(lyrics.lines[0].startTime).assertEqual(1000);
    });

    it('clamps_offset_to_supported_range', 0, () => {
      const high: string = writeLrcOffset('[00:01.00]a\n', 999999);
      expect(readLrcOffset(high)).assertEqual(LRC_OFFSET_MAX_MS);
      const low: string = writeLrcOffset('[00:01.00]a\n', -999999);
      expect(readLrcOffset(low)).assertEqual(LRC_OFFSET_MIN_MS);
    });

    it('formats_offset_for_display', 0, () => {
      expect(formatLrcOffset(500)).assertEqual('+0.5s');
      expect(formatLrcOffset(-100)).assertEqual('-0.1s');
      expect(formatLrcOffset(0)).assertEqual('0.0s');
      expect(formatLrcOffset(333)).assertEqual('+0.33s');
    });
  });

  describe('isInstrumentalLyrics', () => {
    it('treats_credit_only_lyrics_as_instrumental', 0, () => {
      expect(isInstrumentalLyrics('作词 : A\n作曲 : B\n编曲 : C\n')).assertTrue();
    });

    it('keeps_lyrics_with_real_content', 0, () => {
      expect(isInstrumentalLyrics('作词 : A\n[00:01.00]这是真正的歌词\n')).assertFalse();
    });

    it('treats_blank_as_instrumental', 0, () => {
      expect(isInstrumentalLyrics('   \n\n')).assertTrue();
    });
  });

  describe('findLineIndex', () => {
    const lines: LyricsLine[] = buildLines([0, 1000, 2000]);

    it('returns_minus_one_for_empty', 0, () => {
      expect(findLineIndex([], 500)).assertEqual(-1);
    });

    it('returns_minus_one_before_first_line', 0, () => {
      expect(findLineIndex(buildLines([1000]), 999)).assertEqual(-1);
    });

    it('matches_exact_boundary', 0, () => {
      expect(findLineIndex(lines, 1000)).assertEqual(1);
      expect(findLineIndex(lines, 0)).assertEqual(0);
    });

    it('matches_previous_line_between_timestamps', 0, () => {
      expect(findLineIndex(lines, 1999)).assertEqual(1);
    });

    it('matches_last_line_after_end', 0, () => {
      expect(findLineIndex(lines, 99999)).assertEqual(2);
    });
  });

  describe('findLineIndex preferred', () => {
    /** 同一时间戳多行：0/0/0 后再接一行 1000，模拟作词/作曲/编曲共用时间码。 */
    const dup: LyricsLine[] = buildLines([0, 0, 0, 1000]);

    it('keeps_selected_line_inside_same_timestamp', 0, () => {
      expect(findLineIndex(dup, 0, 1)).assertEqual(1);
      expect(findLineIndex(dup, 0, 0)).assertEqual(0);
    });

    it('falls_back_to_group_end_when_preferred_time_differs', 0, () => {
      expect(findLineIndex(dup, 0, 3)).assertEqual(2);
    });

    it('keeps_default_behavior_without_preferred', 0, () => {
      expect(findLineIndex(dup, 0)).assertEqual(2);
    });

    it('advances_to_next_group', 0, () => {
      expect(findLineIndex(dup, 1000, 1)).assertEqual(3);
    });

    it('ignores_preferred_for_large_untimed_group', 0, () => {
      const untimed: LyricsLine[] = buildLines([0, 0, 0, 0, 0, 0, 0, 0, 0, 0]);
      expect(findLineIndex(untimed, 0, 1)).assertEqual(9);
    });

    it('ignores_out_of_range_preferred', 0, () => {
      expect(findLineIndex(dup, 0, -1)).assertEqual(2);
      expect(findLineIndex(dup, 0, 99)).assertEqual(2);
    });
  });

  describe('estimateTimeline', () => {
    it('spreads_lines_evenly', 0, () => {
      const lines: LyricsLine[] = buildLines([0, 0, 0]);
      const estimated: LyricsLine[] = estimateTimeline(lines, 4000);
      expect(estimated.length).assertEqual(3);
      expect(estimated[0].startTime).assertEqual(1000);
      expect(estimated[1].startTime).assertEqual(2000);
      expect(estimated[2].startTime).assertEqual(3000);
    });

    it('leaves_lines_untouched_without_duration', 0, () => {
      const lines: LyricsLine[] = buildLines([0, 0]);
      const estimated: LyricsLine[] = estimateTimeline(lines, 0);
      expect(estimated[0].startTime).assertEqual(0);
    });
  });

  describe('lyricsTranslation', () => {
    const SOURCE_LRC: string = '[00:01.00]first line\n[00:03.50]second line\n[00:05.00]third line\n';
    const TRANS_LRC: string = '[00:01.00]第一行\n[00:03.50]第二行\n[00:05.00]第三行\n';

    it('merges_translation_and_attaches_by_timestamp', 0, () => {
      const merged: string = mergeLyricsTranslation(SOURCE_LRC, TRANS_LRC);
      expect(merged.indexOf('[translation]') > 0).assertTrue();
      const lyrics: Lyrics = parseLrc(merged);
      expect(lyrics.lines.length).assertEqual(3);
      expect(lyrics.hasTranslation).assertTrue();
      expect(lyrics.lines[0].text).assertEqual('first line');
      expect(lyrics.lines[0].translation).assertEqual('第一行');
      expect(lyrics.lines[1].translation).assertEqual('第二行');
      expect(lyrics.lines[2].translation).assertEqual('第三行');
      expect(hasLyricsTranslation(merged)).assertTrue();
      expect(hasLyricsTranslation(SOURCE_LRC)).assertFalse();
    });

    it('merge_ignores_empty_or_untimed_translation_and_is_idempotent', 0, () => {
      expect(mergeLyricsTranslation(SOURCE_LRC, '')).assertEqual(SOURCE_LRC);
      expect(mergeLyricsTranslation(SOURCE_LRC, '   \n ')).assertEqual(SOURCE_LRC);
      expect(mergeLyricsTranslation(SOURCE_LRC, 'plain translation')).assertEqual(SOURCE_LRC);
      const once: string = mergeLyricsTranslation(SOURCE_LRC, TRANS_LRC);
      expect(mergeLyricsTranslation(once, TRANS_LRC)).assertEqual(once);
      expect(mergeLyricsTranslation('', TRANS_LRC)).assertEqual('');
    });

    it('strips_translation_section_back_to_original', 0, () => {
      const merged: string = mergeLyricsTranslation(SOURCE_LRC, TRANS_LRC);
      const stripped: string = stripLyricsTranslation(merged);
      expect(stripped.trim()).assertEqual(SOURCE_LRC.trim());
      expect(stripped.indexOf('[translation]')).assertEqual(-1);
      expect(hasLyricsTranslation(stripped)).assertFalse();
      expect(stripLyricsTranslation(SOURCE_LRC)).assertEqual(SOURCE_LRC);
    });

    it('keeps_translation_pairing_after_offset', 0, () => {
      const merged: string = mergeLyricsTranslation(SOURCE_LRC, TRANS_LRC);
      const shifted: string = writeLrcOffset(merged, 500);
      const lyrics: Lyrics = parseLrc(shifted);
      expect(lyrics.lines[0].startTime).assertEqual(1500);
      expect(lyrics.lines[0].translation).assertEqual('第一行');
      expect(lyrics.hasTranslation).assertTrue();
    });

    it('falls_back_to_index_pairing_when_timestamps_drift', 0, () => {
      const drifted: string = '[translation]\n[00:01.10]第一行\n[00:03.60]第二行\n[00:05.10]第三行\n';
      const lyrics: Lyrics = parseLrc(mergeLyricsTranslation(SOURCE_LRC, drifted));
      expect(lyrics.lines.length).assertEqual(3);
      expect(lyrics.lines[0].translation).assertEqual('第一行');
      expect(lyrics.lines[1].translation).assertEqual('第二行');
      expect(lyrics.lines[2].translation).assertEqual('第三行');
    });

    it('ignores_unmatched_translation_when_counts_differ', 0, () => {
      const partial: string = '[00:01.00]第一行\n[00:09.00]孤行\n';
      const lyrics: Lyrics = parseLrc(mergeLyricsTranslation(SOURCE_LRC, partial));
      expect(lyrics.lines.length).assertEqual(3);
      expect(lyrics.lines[0].translation).assertEqual('第一行');
      expect(lyrics.lines[1].translation).assertEqual('');
      expect(lyrics.hasTranslation).assertTrue();
    });

    it('joins_original_and_translation_for_single_line_output', 0, () => {
      expect(lyricLineWithTranslation('hello', ' 你好 ')).assertEqual('hello\n你好');
      expect(lyricLineWithTranslation('hello', '   ')).assertEqual('hello');
    });
  });

  describe('lyricsRomaji', () => {
    const SOURCE_LRC: string = '[00:01.00]こんにちは\n[00:03.50]さようなら\n';
    const ROMAJI_LRC: string = '[00:01.00]konnichiwa\n[00:03.50]sayounara\n';
    const TRANS_LRC: string = '[00:01.00]你好\n[00:03.50]再见\n';

    it('merges_romaji_and_attaches_by_timestamp', 0, () => {
      const merged: string = mergeLyricsRomaji(SOURCE_LRC, ROMAJI_LRC);
      const lyrics: Lyrics = parseLrc(merged);
      expect(lyrics.lines.length).assertEqual(2);
      expect(lyrics.hasRomaji).assertTrue();
      expect(lyrics.hasTranslation).assertFalse();
      expect(lyrics.lines[0].text).assertEqual('こんにちは');
      expect(lyrics.lines[0].romaji).assertEqual('konnichiwa');
      expect(lyrics.lines[1].romaji).assertEqual('sayounara');
      expect(lyrics.lines[0].translation).assertEqual('');
      expect(hasLyricsRomaji(merged)).assertTrue();
      expect(hasLyricsRomaji(SOURCE_LRC)).assertFalse();
    });

    it('merge_ignores_empty_or_untimed_romaji_and_is_idempotent', 0, () => {
      expect(mergeLyricsRomaji(SOURCE_LRC, '')).assertEqual(SOURCE_LRC);
      expect(mergeLyricsRomaji(SOURCE_LRC, '  \n ')).assertEqual(SOURCE_LRC);
      expect(mergeLyricsRomaji(SOURCE_LRC, 'plain romaji')).assertEqual(SOURCE_LRC);
      const once: string = mergeLyricsRomaji(SOURCE_LRC, ROMAJI_LRC);
      expect(mergeLyricsRomaji(once, ROMAJI_LRC)).assertEqual(once);
    });

    it('keeps_translation_and_romaji_sections_independent', 0, () => {
      const translated: string = mergeLyricsTranslation(SOURCE_LRC, TRANS_LRC);
      const both: string = mergeLyricsRomaji(translated, ROMAJI_LRC);
      const lyrics: Lyrics = parseLrc(both);
      expect(lyrics.lines.length).assertEqual(2);
      expect(lyrics.hasTranslation).assertTrue();
      expect(lyrics.hasRomaji).assertTrue();
      expect(lyrics.lines[0].translation).assertEqual('你好');
      expect(lyrics.lines[0].romaji).assertEqual('konnichiwa');
      expect(lyrics.lines[1].translation).assertEqual('再见');
      expect(lyrics.lines[1].romaji).assertEqual('sayounara');

      // 反向合并顺序同样可解析
      const romajiFirst: string = mergeLyricsTranslation(mergeLyricsRomaji(SOURCE_LRC, ROMAJI_LRC), TRANS_LRC);
      const reverseLyrics: Lyrics = parseLrc(romajiFirst);
      expect(reverseLyrics.lines.length).assertEqual(2);
      expect(reverseLyrics.lines[0].translation).assertEqual('你好');
      expect(reverseLyrics.lines[0].romaji).assertEqual('konnichiwa');

      // 重复合并某一分节不影响另一分节
      const updatedTranslation: string = mergeLyricsTranslation(both, '[00:01.00]您好\n[00:03.50]再会\n');
      const updatedLyrics: Lyrics = parseLrc(updatedTranslation);
      expect(updatedLyrics.lines[0].translation).assertEqual('您好');
      expect(updatedLyrics.lines[0].romaji).assertEqual('konnichiwa');
    });

    it('strips_sections_independently_and_all_aux_sections', 0, () => {
      const both: string = mergeLyricsRomaji(mergeLyricsTranslation(SOURCE_LRC, TRANS_LRC), ROMAJI_LRC);
      const withoutRomaji: string = stripLyricsRomaji(both);
      const noRomajiLyrics: Lyrics = parseLrc(withoutRomaji);
      expect(noRomajiLyrics.hasRomaji).assertFalse();
      expect(noRomajiLyrics.hasTranslation).assertTrue();
      expect(noRomajiLyrics.lines[0].translation).assertEqual('你好');

      const withoutTranslation: string = stripLyricsTranslation(both);
      const noTranslationLyrics: Lyrics = parseLrc(withoutTranslation);
      expect(noTranslationLyrics.hasTranslation).assertFalse();
      expect(noTranslationLyrics.hasRomaji).assertTrue();
      expect(noTranslationLyrics.lines[0].romaji).assertEqual('konnichiwa');

      const originalOnly: string = stripLyricsAuxSections(both);
      expect(originalOnly.trim()).assertEqual(SOURCE_LRC.trim());
      expect(hasLyricsTranslation(originalOnly)).assertFalse();
      expect(hasLyricsRomaji(originalOnly)).assertFalse();
      expect(stripLyricsAuxSections(SOURCE_LRC)).assertEqual(SOURCE_LRC);
    });

    it('keeps_both_sections_paired_after_offset', 0, () => {
      const both: string = mergeLyricsRomaji(mergeLyricsTranslation(SOURCE_LRC, TRANS_LRC), ROMAJI_LRC);
      const shifted: string = writeLrcOffset(both, 500);
      const lyrics: Lyrics = parseLrc(shifted);
      expect(lyrics.lines[0].startTime).assertEqual(1500);
      expect(lyrics.lines[0].translation).assertEqual('你好');
      expect(lyrics.lines[0].romaji).assertEqual('konnichiwa');
      expect(lyrics.hasRomaji).assertTrue();
    });

    it('falls_back_to_index_pairing_for_romaji_when_timestamps_drift', 0, () => {
      const drifted: string = '[00:01.10]konnichiwa\n[00:03.60]sayounara\n';
      const lyrics: Lyrics = parseLrc(mergeLyricsRomaji(SOURCE_LRC, drifted));
      expect(lyrics.lines[0].romaji).assertEqual('konnichiwa');
      expect(lyrics.lines[1].romaji).assertEqual('sayounara');
    });

    it('joins_original_romaji_translation_for_single_line_output', 0, () => {
      expect(lyricLineWithAux('こんにちは', ' konnichiwa ', ' 你好 ')).assertEqual('こんにちは\nkonnichiwa\n你好');
      expect(lyricLineWithAux('こんにちは', 'konnichiwa', '   ')).assertEqual('こんにちは\nkonnichiwa');
      expect(lyricLineWithAux('こんにちは', '  ', '你好')).assertEqual('こんにちは\n你好');
      expect(lyricLineWithAux('こんにちは', '', '')).assertEqual('こんにちは');
    });
  });
}

function buildLines(times: number[]): LyricsLine[] {
  const lines: LyricsLine[] = [];
  for (let i = 0; i < times.length; i++) {
    const line = new LyricsLine();
    line.startTime = times[i];
    line.text = `line ${i}`;
    lines.push(line);
  }
  return lines;
}
