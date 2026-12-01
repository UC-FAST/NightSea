import { describe, expect, it } from '@ohos/hypium';
import {
  estimateTimeline,
  findLineIndex,
  hasTimedLyrics,
  isInstrumentalLyrics,
  LyricsLine,
  parseLrc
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
