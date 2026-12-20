/**
 * LRCLIB 备用歌词源（https://lrclib.net）。
 *
 *   GET {BASE}/api/search?track_name=<歌名>&artist_name=<歌手>
 *   -> [ { trackName, artistName, duration, instrumental, plainLyrics, syncedLyrics } ]
 *
 * 开放接口、无需登录和密钥；只上传「歌名 + 歌手」，不上传音频或用户信息。
 * 返回 LRC 时优先使用 syncedLyrics（带时间轴），没有则退化为 plainLyrics。
 *
 * 解析失败一律返回空串；调用方通过 onParseError 区分「无匹配」与「接口返回结构变化」。
 */
import { containsText, isUnknownArtist, normalizeText, textOf } from './LyricsQuery';
import {
  MATCH_ARTIST_SCORE,
  MATCH_MIN_SCORE,
  MATCH_TITLE_SCORE,
  MATCH_UNMATCHED_SCORE,
  durationScore
} from './LyricsMatchScoring';

export class LrclibApi {
  static readonly BASE: string = 'https://lrclib.net';
  static readonly SEARCH_PATH: string = '/api/search';
  /** LRCLIB 要求请求方带可识别的 UA。 */
  static readonly USER_AGENT: string = 'NightSea/1.0';
}

class LrclibRecord {
  trackName?: string;
  artistName?: string;
  duration?: number;
  instrumental?: boolean;
  plainLyrics?: string;
  syncedLyrics?: string;
}

export function buildLrclibSearchUrl(title: string, artist: string): string {
  const params: string[] = [`track_name=${encodeURIComponent(title.trim())}`];
  if (!isUnknownArtist(artist)) {
    params.push(`artist_name=${encodeURIComponent(artist.trim())}`);
  }
  return `${LrclibApi.BASE}${LrclibApi.SEARCH_PATH}?${params.join('&')}`;
}

function scoreRecord(record: LrclibRecord, title: string, artist: string, durationSec: number): number {
  let score: number = 0;
  const trackName: string = textOf(record.trackName);
  if (!containsText(normalizeText(trackName), normalizeText(title))) {
    return MATCH_UNMATCHED_SCORE;
  }
  score += MATCH_TITLE_SCORE;
  const artistName: string = textOf(record.artistName);
  if (!isUnknownArtist(artist) && containsText(normalizeText(artistName), normalizeText(artist))) {
    score += MATCH_ARTIST_SCORE;
  }
  if (durationSec > 0 && record.duration !== undefined && record.duration > 0) {
    const diff: number = Math.abs(record.duration - durationSec);
    score += durationScore(diff);
  }
  return score;
}

/** 从搜索结果中挑最匹配的一条：优先带时间轴的 syncedLyrics，其次 plainLyrics。 */
export function parseLrclibLyrics(json: string, title: string, artist: string,
  durationSec: number, onParseError?: (detail: string) => void): string {
  try {
    const records: LrclibRecord[] = JSON.parse(json) as LrclibRecord[];
    if (records.length === 0) {
      return '';
    }
    let bestSynced: string = '';
    let bestSyncedScore: number = -1;
    let bestPlain: string = '';
    let bestPlainScore: number = -1;
    for (let i = 0; i < records.length; i++) {
      const record: LrclibRecord = records[i];
      if (record.instrumental === true) {
        continue;
      }
      const score: number = scoreRecord(record, title, artist, durationSec);
      if (score < MATCH_MIN_SCORE) {
        continue;
      }
      const synced: string = textOf(record.syncedLyrics);
      if (synced.length > 0 && score > bestSyncedScore) {
        bestSyncedScore = score;
        bestSynced = synced;
      }
      const plain: string = textOf(record.plainLyrics);
      if (plain.length > 0 && score > bestPlainScore) {
        bestPlainScore = score;
        bestPlain = plain;
      }
    }
    if (bestSynced.length > 0) {
      return bestSynced;
    }
    return bestPlain;
  } catch (err) {
    if (onParseError !== undefined) {
      onParseError((err as Error).message);
    }
    return '';
  }
}
