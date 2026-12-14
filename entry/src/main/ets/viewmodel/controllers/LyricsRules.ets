import { MS_PER_SECOND, SECONDS_PER_MINUTE } from '../../common/Constants';
import { hasTimedLyrics, LyricsLine, readLrcOffset } from '../../model/Lyrics';

/** 云不可用时同一首歌自动补拉歌词的最小间隔。 */
export const LYRICS_AUTO_LOAD_THROTTLE_MS: number = 1000;

function pad2(value: number): string {
  return value < 10 ? `0${value}` : `${value}`;
}

/** 播控中心要求标准 LRC：两位毫秒/厘秒时间戳 + \r\n 换行。 */
export function buildStandardLrc(lines: LyricsLine[]): string {
  let out: string = '';
  for (let i = 0; i < lines.length; i++) {
    const startMs: number = Math.max(0, lines[i].startTime);
    const totalSec: number = Math.floor(startMs / MS_PER_SECOND);
    const minute: number = Math.floor(totalSec / SECONDS_PER_MINUTE);
    const second: number = totalSec % SECONDS_PER_MINUTE;
    const centi: number = Math.floor((startMs % MS_PER_SECOND) / 10);
    out += `[${pad2(minute)}:${pad2(second)}.${pad2(centi)}]${lines[i].text}\r\n`;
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

/** 指定行之后第一条非空且不重复的歌词，用于卡片第二行预览。 */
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
