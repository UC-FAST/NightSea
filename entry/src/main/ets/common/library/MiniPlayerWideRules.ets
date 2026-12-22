import { LyricsLine } from '../../model/Lyrics';

/** 迷你播放器中间文本区宽度达到该值（vp）时视为宽屏，可切换显示歌词。 */
export const MINI_PLAYER_LYRIC_MIN_TEXT_WIDTH: number = 280;

/** 切歌/起播后显示歌名与歌手的墙钟时长（ms）。 */
export const MINI_PLAYER_TRACK_INFO_DURATION_MS: number = 5000;

/** 按剔除封面、进度环与控件后的文本区实测宽度判断是否足够宽。 */
export function isMiniPlayerTextWide(textWidth: number): boolean {
  return !Number.isNaN(textWidth) && textWidth >= MINI_PLAYER_LYRIC_MIN_TEXT_WIDTH;
}

/** 读取当前歌词行原文；索引越界返回空串。 */
export function miniPlayerLyricLine(lines: LyricsLine[], index: number): string {
  if (index < 0 || index >= lines.length) {
    return '';
  }
  return lines[index].text.trim();
}

/** 仅在宽屏、正在播放、歌曲信息展示窗口结束、未在滑动切歌且存在非空当前歌词行时显示歌词；否则回退歌名+歌手。 */
export function shouldShowMiniPlayerLyric(wide: boolean, playing: boolean,
  trackInfoVisible: boolean, swiping: boolean, lyricText: string): boolean {
  return wide && playing && !trackInfoVisible && !swiping && lyricText.trim().length > 0;
}
