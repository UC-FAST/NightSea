import { LyricsLine } from '../model/Lyrics';
import { I18n } from './I18n';

/** 歌词来源展示名：在线源用产品名，本地来源用「本地文件」，其余回退未知来源。 */
export function lyricsCopyrightSourceLabel(sourceType: string, sourceDetail: string): string {
  if (sourceType === 'api') {
    if (sourceDetail === 'netease') {
      return I18n.t('source_netease');
    }
    if (sourceDetail === 'qq') {
      return I18n.t('source_qq');
    }
    if (sourceDetail === 'lrclib') {
      return I18n.t('source_lrclib');
    }
    return I18n.t('lyrics_copyright_source_unknown');
  }
  if (sourceType === 'local') {
    return I18n.t('lyrics_copyright_source_local');
  }
  return I18n.t('lyrics_copyright_source_unknown');
}

/** 歌词是否包含翻译；罗马音不声明著作权，不参与判断。 */
export function hasLyricsTranslationContent(lines: LyricsLine[]): boolean {
  for (let i = 0; i < lines.length; i++) {
    if (lines[i].translation.trim().length > 0) {
      return true;
    }
  }
  return false;
}

/** 歌词首尾版权说明：基础行 + 含翻译时追加翻译著作权行。 */
export function lyricsCopyrightText(sourceName: string, hasTranslation: boolean): string {
  const main: string = I18n.t('lyrics_copyright_main', sourceName);
  if (!hasTranslation) {
    return main;
  }
  return `${main}\n${I18n.t('lyrics_copyright_translation', sourceName)}`;
}
