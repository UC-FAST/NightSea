import { MS_PER_SECOND, SECONDS_PER_MINUTE } from '../../common/Constants';
import { hasTimedLyrics, LyricsLine, readLrcOffset } from '../../model/Lyrics';

/** 云不可用时同一首歌自动补拉歌词的最小间隔。 */
export const LYRICS_AUTO_LOAD_THROTTLE_MS: number = 1000;

/** 末句第二行前瞻行的远期时间偏移，避免播放过程中系统把它当作当前行。 */
const DESKTOP_LRC_LOOKAHEAD_MS: number = 3600000;

function pad2(value: number): string {
  return value < 10 ? `0${value}` : `${value}`;
}

function lrcTimestamp(timeMs: number): string {
  const startMs: number = Math.max(0, timeMs);
  const totalSec: number = Math.floor(startMs / MS_PER_SECOND);
  const minute: number = Math.floor(totalSec / SECONDS_PER_MINUTE);
  const second: number = totalSec % SECONDS_PER_MINUTE;
  const centi: number = Math.floor((startMs % MS_PER_SECOND) / 10);
  return `[${pad2(minute)}:${pad2(second)}.${pad2(centi)}]`;
}

/**
 * 播控中心/系统桌面歌词使用的 LRC（\r\n 换行）。
 * 系统桌面歌词只展示「当前时间戳最后一行 + 文件中下一行」，因此每个时间戳先输出
 * 上一句的第二行（译文/罗马音/下一句原文，供系统作为下一行展示），再输出本句原文；
 * 末句第二行追加在远期时间戳，避免当前行被提前占用。
 */
export function buildStandardLrc(lines: LyricsLine[], includeTranslation: boolean = false,
  includeRomaji: boolean = false): string {
  let out: string = '';
  const count: number = lines.length;
  for (let i = 0; i < count; i++) {
    const stamp: string = lrcTimestamp(lines[i].startTime);
    if (i > 0) {
      const secondary: string = cardSecondaryLyricText(lines, i - 1, includeTranslation, includeRomaji);
      out += `${stamp}${secondary}\r\n`;
    }
    out += `${stamp}${lines[i].text}\r\n`;
  }
  if (count > 0) {
    const lastSecondary: string = cardSecondaryLyricText(lines, count - 1, includeTranslation, includeRomaji);
    if (lastSecondary.length > 0) {
      const lastStamp: string = lrcTimestamp(lines[count - 1].startTime + DESKTOP_LRC_LOOKAHEAD_MS);
      out += `${lastStamp}${lastSecondary}\r\n`;
    }
  }
  return out;
}

/** 指定行的歌词文本；越界返回空串。 */
export function lyricTextAt(lines: LyricsLine[], index: number): string {
  if (index >= 0 && index < lines.length) {
    return lines[index].text;
  }
  return '';
}

/** 指定行之后第一条非空且不重复的歌词，用于卡片第二行与桌面歌词下一句预览。 */
export function nextDistinctLyricText(lines: LyricsLine[], index: number): string {
  if (index < 0 || index >= lines.length) {
    return '';
  }
  const current: string = lines[index].text.trim();
  for (let i = index + 1; i < lines.length; i++) {
    const text: string = lines[i].text.trim();
    if (text.length === 0 || text === current) {
      continue;
    }
    return text;
  }
  return '';
}

/** 指定行的译文；未开启翻译显示或无译文时返回空串。 */
export function translationAt(lines: LyricsLine[], index: number, includeTranslation: boolean): string {
  if (!includeTranslation || index < 0 || index >= lines.length) {
    return '';
  }
  return lines[index].translation.trim();
}

/** 指定行的罗马音；未开启罗马音显示或无罗马音时返回空串。 */
export function romajiAt(lines: LyricsLine[], index: number, includeRomaji: boolean): string {
  if (!includeRomaji || index < 0 || index >= lines.length) {
    return '';
  }
  return lines[index].romaji.trim();
}

/**
 * 卡片第二行文本：优先显示当前行译文（开启且有），其次罗马音（开启且有），
 * 都没有时显示下一句原文。
 */
export function cardSecondaryLyricText(lines: LyricsLine[], index: number,
  includeTranslation: boolean, includeRomaji: boolean = false): string {
  const translation: string = translationAt(lines, index, includeTranslation);
  if (translation.length > 0) {
    return translation;
  }
  const romaji: string = romajiAt(lines, index, includeRomaji);
  if (romaji.length > 0) {
    return romaji;
  }
  return nextDistinctLyricText(lines, index);
}

function joinDesktopLines(parts: string[]): string {
  const kept: string[] = [];
  for (const part of parts) {
    if (part.trim().length > 0) {
      kept.push(part);
    }
  }
  return kept.join('\n');
}

/**
 * 桌面歌词文本（AVMetadata.singleLyricText，两行）：
 * 第一行当前原文；第二行优先当前译文（开启且有）、其次罗马音（开启且有）、
 * 都无时显示下一句原文。
 */
export function desktopLyricText(lines: LyricsLine[], index: number,
  includeTranslation: boolean, includeRomaji: boolean): string {
  const original: string = lyricTextAt(lines, index);
  const secondary: string = cardSecondaryLyricText(lines, index, includeTranslation, includeRomaji);
  return joinDesktopLines([original, secondary]);
}

/** 无时间轴歌词估算时间用的时长：播放器时长就绪优先，否则用曲库记录。 */
export function resolveTimelineDuration(playerDurationMs: number, songDurationMs: number): number {
  return playerDurationMs > 0 ? playerDurationMs : songDurationMs;
}

/** 偏移只对带时间码的歌词有意义。 */
export function canAdjustLyricsOffset(content: string): boolean {
  return content.length > 0 && hasTimedLyrics(content);
}

/** 歌词文件级偏移；无歌词返回 0。 */
export function lyricsOffsetOf(content: string): number {
  return content.length > 0 ? readLrcOffset(content) : 0;
}

/** 手动偏好源结果是否直接采用：被取消或已命中时不再回退多源搜索。 */
export function isPreferredSourceFinal(cancelled: boolean, content: string): boolean {
  return cancelled || content.length > 0;
}

/** 云不可用时同曲自动补拉是否仍处于节流窗口内。 */
export function isAutoLoadThrottled(songId: string, lastSongId: string, lastAt: number,
  now: number): boolean {
  return songId === lastSongId && now - lastAt < LYRICS_AUTO_LOAD_THROTTLE_MS;
}
