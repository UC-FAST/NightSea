import { describe, expect, it } from '@ohos/hypium';
import { LyricsLine } from '../main/ets/model/Lyrics';
import {
  isMiniPlayerTextWide, MINI_PLAYER_LYRIC_MIN_TEXT_WIDTH, miniPlayerLyricDisplay,
  miniPlayerLyricLine, shouldShowMiniPlayerLyric
} from '../main/ets/common/library/MiniPlayerWideRules';

function makeLine(text: string): LyricsLine {
  const line = new LyricsLine();
  line.text = text;
  return line;
}

function makeAnnotatedLine(text: string, translation: string, romaji: string): LyricsLine {
  const line = new LyricsLine();
  line.text = text;
  line.translation = translation;
  line.romaji = romaji;
  return line;
}

export default function miniPlayerWideRulesTest() {
  describe('mini_player_wide_rules', () => {
    it('detects_wide_text_width', 0, () => {
      expect(isMiniPlayerTextWide(0)).assertFalse();
      expect(isMiniPlayerTextWide(NaN)).assertFalse();
      expect(isMiniPlayerTextWide(MINI_PLAYER_LYRIC_MIN_TEXT_WIDTH - 1)).assertFalse();
      expect(isMiniPlayerTextWide(MINI_PLAYER_LYRIC_MIN_TEXT_WIDTH)).assertTrue();
      expect(isMiniPlayerTextWide(MINI_PLAYER_LYRIC_MIN_TEXT_WIDTH + 40)).assertTrue();
    });

    it('only_shows_lyric_after_track_info_window_on_wide', 0, () => {
      expect(shouldShowMiniPlayerLyric(false, true, false, false, '当前歌词')).assertFalse();
      expect(shouldShowMiniPlayerLyric(true, true, true, false, '当前歌词')).assertFalse();
      expect(shouldShowMiniPlayerLyric(true, true, false, false, '当前歌词')).assertTrue();
    });

    it('falls_back_when_lyric_missing_or_blank', 0, () => {
      expect(shouldShowMiniPlayerLyric(true, true, false, false, '')).assertFalse();
      expect(shouldShowMiniPlayerLyric(true, true, false, false, '   ')).assertFalse();
    });

    it('falls_back_to_track_info_when_paused', 0, () => {
      expect(shouldShowMiniPlayerLyric(true, false, false, false, '当前歌词')).assertFalse();
      expect(shouldShowMiniPlayerLyric(true, false, true, false, '当前歌词')).assertFalse();
      expect(shouldShowMiniPlayerLyric(true, true, false, false, '当前歌词')).assertTrue();
      expect(shouldShowMiniPlayerLyric(false, true, false, false, '当前歌词')).assertFalse();
    });

    it('falls_back_to_track_info_while_swiping_tracks', 0, () => {
      expect(shouldShowMiniPlayerLyric(true, true, false, true, '当前歌词')).assertFalse();
      expect(shouldShowMiniPlayerLyric(true, true, false, false, '当前歌词')).assertTrue();
      expect(shouldShowMiniPlayerLyric(true, true, true, true, '当前歌词')).assertFalse();
      expect(shouldShowMiniPlayerLyric(false, true, false, true, '当前歌词')).assertFalse();
    });

    it('reads_current_lyric_line_with_bounds_check', 0, () => {
      const lines: LyricsLine[] = [makeLine(' 第一句 '), makeLine('第二句')];
      expect(miniPlayerLyricLine(lines, -1)).assertEqual('');
      expect(miniPlayerLyricLine(lines, 2)).assertEqual('');
      expect(miniPlayerLyricLine(lines, 0)).assertEqual('第一句');
      expect(miniPlayerLyricLine(lines, 1)).assertEqual('第二句');
      expect(miniPlayerLyricLine([], 0)).assertEqual('');
    });

    it('reads_current_aux_by_toggle_and_trims', 0, () => {
      const lines: LyricsLine[] = [
        makeAnnotatedLine(' 原文 ', ' 译文 ', ' romaji '),
        makeAnnotatedLine('只有原文', '', ''),
        makeAnnotatedLine('仅罗马音', '', ' r2 ')
      ];
      const both = miniPlayerLyricDisplay(lines, 0, true, true);
      expect(both.original).assertEqual('原文');
      expect(both.romaji).assertEqual('romaji');
      expect(both.translation).assertEqual('译文');
      const noRomaji = miniPlayerLyricDisplay(lines, 0, false, true);
      expect(noRomaji.original).assertEqual('原文');
      expect(noRomaji.romaji).assertEqual('');
      expect(noRomaji.translation).assertEqual('译文');
      const noTranslation = miniPlayerLyricDisplay(lines, 0, true, false);
      expect(noTranslation.romaji).assertEqual('romaji');
      expect(noTranslation.translation).assertEqual('');
      const none = miniPlayerLyricDisplay(lines, 0, false, false);
      expect(none.original).assertEqual('原文');
      expect(none.romaji).assertEqual('');
      expect(none.translation).assertEqual('');
      const emptyAux = miniPlayerLyricDisplay(lines, 1, true, true);
      expect(emptyAux.original).assertEqual('只有原文');
      expect(emptyAux.romaji).assertEqual('');
      expect(emptyAux.translation).assertEqual('');
      const romajiOnly = miniPlayerLyricDisplay(lines, 2, true, true);
      expect(romajiOnly.romaji).assertEqual('r2');
      expect(romajiOnly.translation).assertEqual('');
      expect(miniPlayerLyricDisplay(lines, -1, true, true).original).assertEqual('');
      expect(miniPlayerLyricDisplay(lines, 3, true, true).romaji).assertEqual('');
      expect(miniPlayerLyricDisplay([], 0, true, true).translation).assertEqual('');
    });
  });
}
