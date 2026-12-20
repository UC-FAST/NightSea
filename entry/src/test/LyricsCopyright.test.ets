import { describe, expect, it } from '@ohos/hypium';
import { I18n } from '../main/ets/common/I18n';
import {
  hasLyricsTranslationContent,
  lyricsCopyrightSourceLabel,
  lyricsCopyrightText
} from '../main/ets/common/LyricsCopyright';
import { LyricsLine } from '../main/ets/model/Lyrics';

function makeLine(text: string, translation: string = '', romaji: string = ''): LyricsLine {
  const line: LyricsLine = new LyricsLine();
  line.text = text;
  line.translation = translation;
  line.romaji = romaji;
  return line;
}

export default function lyricsCopyrightTest() {
  describe('lyrics_copyright', () => {
    it('maps_lyrics_source_to_display_label', 0, () => {
      expect(lyricsCopyrightSourceLabel('api', 'netease')).assertEqual(I18n.t('source_netease'));
      expect(lyricsCopyrightSourceLabel('api', 'qq')).assertEqual(I18n.t('source_qq'));
      expect(lyricsCopyrightSourceLabel('api', 'lrclib')).assertEqual(I18n.t('source_lrclib'));
      expect(lyricsCopyrightSourceLabel('local', '/storage/a.lrc'))
        .assertEqual(I18n.t('lyrics_copyright_source_local'));
      expect(lyricsCopyrightSourceLabel('api', 'unknown'))
        .assertEqual(I18n.t('lyrics_copyright_source_unknown'));
      expect(lyricsCopyrightSourceLabel('', ''))
        .assertEqual(I18n.t('lyrics_copyright_source_unknown'));
    });

    it('detects_translation_but_ignores_romaji', 0, () => {
      expect(hasLyricsTranslationContent([])).assertFalse();
      expect(hasLyricsTranslationContent([makeLine('原文')])).assertFalse();
      expect(hasLyricsTranslationContent([makeLine('原文', '', 'romaji')])).assertFalse();
      expect(hasLyricsTranslationContent([makeLine('原文', '  ', 'romaji')])).assertFalse();
      expect(hasLyricsTranslationContent([makeLine('原文', '译文')])).assertTrue();
      expect(hasLyricsTranslationContent([
        makeLine('原文一'),
        makeLine('原文二', '译文二', 'romaji')
      ])).assertTrue();
    });

    it('joins_copyright_lines_by_translation_flag', 0, () => {
      const source: string = I18n.t('source_netease');
      expect(lyricsCopyrightText(source, false)).assertEqual(I18n.t('lyrics_copyright_main', source));
      expect(lyricsCopyrightText(source, true)).assertEqual(
        `${I18n.t('lyrics_copyright_main', source)}\n${I18n.t('lyrics_copyright_translation', source)}`);
    });
  });
}
