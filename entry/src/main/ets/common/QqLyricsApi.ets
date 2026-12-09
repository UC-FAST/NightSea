/**
 * QQ 音乐备用歌词源（网页端公开接口，无需登录）。
 *
 *   GET {BASE}/soso/fcgi-bin/client_search_cp?w=<歌名 歌手>&format=json&n=10&p=1
 *   -> { data: { song: { list: [ { songmid, songname, interval, singer: [{ name }] } ] } } }
 *   GET {BASE}/lyric/fcgi-bin/fcg_query_lyric_new.fcg?songmid=<mid>&format=json&nobase64=1
 *   -> { retcode: 0, lyric: '[00:00.00]...' }
 *
 * 只上传「歌名 + 歌手」，不上传音频或用户信息。
 * 返回可能是 JSON 或 JSONP，且歌词里含 HTML 实体，解析前统一处理。
 *
 * 解析失败一律返回空值；调用方通过 onParseError 区分「无匹配」与「接口返回结构变化」。
 */
import { containsText, isUnknownArtist, normalizeText, textOf } from './LyricsQuery';
import { MATCH_ARTIST_SCORE, MATCH_MIN_SCORE, MATCH_TITLE_SCORE, durationScore } from './MatchScoring';

export class QqLyricsApi {
  static readonly BASE: string = 'https://c.y.qq.com';
  static readonly SEARCH_PATH: string = '/soso/fcgi-bin/client_search_cp';
  static readonly LYRIC_PATH: string = '/lyric/fcgi-bin/fcg_query_lyric_new.fcg';
  static readonly COVER_BASE: string = 'https://y.gtimg.cn';
  static readonly COVER_PATH: string = '/music/photo_new/T002R500x500M000';
  static readonly REFERER: string = 'https://y.qq.com/';
  static readonly USER_AGENT: string =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36';
  static readonly LIMIT: number = 10;
}

/** QQ 音乐 JSON 接口统一请求头。 */
export const QQ_JSON_HEADERS: Record<string, string> = {
  'User-Agent': QqLyricsApi.USER_AGENT,
  'Referer': QqLyricsApi.REFERER,
  'Accept': 'application/json'
};

class QqSinger {
  name?: string;
}

class QqSong {
  songmid?: string;
  mid?: string;
  songname?: string;
  name?: string;
  title?: string;
  albummid?: string;
  interval?: number;
  singer?: QqSinger[];
}

class QqSongList {
  list?: QqSong[];
}

class QqSearchData {
  song?: QqSongList;
}

class QqSearchRoot {
  data?: QqSearchData;
}

class QqLyricRoot {
  lyric?: string;
}

/** 去掉 JSONP 外壳（兼容 `callback({...})` 与纯 JSON）。 */
function unwrapJson(text: string): string {
  const trimmed: string = text.trim();
  if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
    return trimmed;
  }
  const start: number = trimmed.indexOf('(');
  const end: number = trimmed.lastIndexOf(')');
  if (start >= 0 && end > start) {
    return trimmed.substring(start + 1, end);
  }
  return trimmed;
}

/** QQ 歌词返回的是 HTML 实体转义文本。 */
function decodeHtmlEntities(text: string): string {
  let out: string = text;
  out = out.split('&#58;').join(':');
  out = out.split('&#10;').join('\n');
  out = out.split('&#13;').join('\r');
  out = out.split('&#39;').join('\'');
  out = out.split('&#46;').join('.');
  out = out.split('&#91;').join('[');
  out = out.split('&#93;').join(']');
  out = out.split('&amp;').join('&');
  out = out.split('&lt;').join('<');
  out = out.split('&gt;').join('>');
  out = out.split('&quot;').join('"');
  out = out.split('&apos;').join('\'');
  return out;
}

function songNameOf(song: QqSong): string {
  const songName: string = textOf(song.songname);
  if (songName.length > 0) {
    return songName;
  }
  const name: string = textOf(song.name);
  if (name.length > 0) {
    return name;
  }
  return textOf(song.title);
}

function songMidOf(song: QqSong): string {
  const songMid: string = textOf(song.songmid);
  if (songMid.length > 0) {
    return songMid;
  }
  return textOf(song.mid);
}

export function buildQqSearchUrl(keywords: string): string {
  const query: string = encodeURIComponent(keywords.trim());
  return `${QqLyricsApi.BASE}${QqLyricsApi.SEARCH_PATH}?w=${query}&format=json&n=${QqLyricsApi.LIMIT}` +
    '&p=1&cr=1&aggr=1&lossless=0&new_json=0&platform=yqq.json&needNewCode=0';
}

export function buildQqLyricUrl(songMid: string): string {
  const mid: string = encodeURIComponent(songMid);
  return `${QqLyricsApi.BASE}${QqLyricsApi.LYRIC_PATH}?songmid=${mid}&format=json&nobase64=1` +
    '&g_tk=5381&loginUin=0&hostUin=0&platform=yqq.json&needNewCode=0';
}

/** 从搜索结果中挑最匹配的一首；找不到返回 undefined。 */
function bestQqSong(json: string, title: string, artist: string, durationSec: number,
  onParseError?: (detail: string) => void): QqSong | undefined {
  try {
    const root: QqSearchRoot = JSON.parse(unwrapJson(json)) as QqSearchRoot;
    const data: QqSearchData | undefined = root.data;
    if (data === undefined || data.song === undefined || data.song.list === undefined) {
      return undefined;
    }
    const songs: QqSong[] = data.song.list;
    let bestSong: QqSong | undefined = undefined;
    let bestScore: number = -1;
    for (let i = 0; i < songs.length; i++) {
      const song: QqSong = songs[i];
      const mid: string = songMidOf(song);
      if (mid.length === 0) {
        continue;
      }
      let score: number = 0;
      if (!containsText(normalizeText(songNameOf(song)), normalizeText(title))) {
        continue;
      }
      score += MATCH_TITLE_SCORE;
      if (song.singer !== undefined && !isUnknownArtist(artist)) {
        for (let j = 0; j < song.singer.length; j++) {
          const singer: QqSinger = song.singer[j];
          const singerName: string = textOf(singer.name);
          if (containsText(normalizeText(singerName), normalizeText(artist))) {
            score += MATCH_ARTIST_SCORE;
            break;
          }
        }
      }
      if (durationSec > 0 && song.interval !== undefined && song.interval > 0) {
        const diff: number = Math.abs(song.interval - durationSec);
        score += durationScore(diff);
      }
      if (score > bestScore) {
        bestScore = score;
        bestSong = song;
      }
    }
    return bestScore >= MATCH_MIN_SCORE ? bestSong : undefined;
  } catch (err) {
    if (onParseError !== undefined) {
      onParseError((err as Error).message);
    }
    return undefined;
  }
}

/** 从搜索结果中挑最匹配的一首，返回 songmid；找不到返回空串。 */
export function parseQqSongMid(json: string, title: string, artist: string, durationSec: number,
  onParseError?: (detail: string) => void): string {
  const song: QqSong | undefined = bestQqSong(json, title, artist, durationSec, onParseError);
  return song !== undefined ? songMidOf(song) : '';
}

/** 从搜索结果中挑最匹配的一首，返回 albummid；找不到返回空串。 */
export function parseQqAlbumMid(json: string, title: string, artist: string, durationSec: number,
  onParseError?: (detail: string) => void): string {
  const song: QqSong | undefined = bestQqSong(json, title, artist, durationSec, onParseError);
  return song !== undefined ? textOf(song.albummid) : '';
}

/** 用 albummid 拼接 QQ 专辑封面地址。 */
export function buildQqCoverUrl(albumMid: string): string {
  return `${QqLyricsApi.COVER_BASE}${QqLyricsApi.COVER_PATH}${encodeURIComponent(albumMid)}.jpg`;
}

/** 解析 QQ 歌词接口返回，取出 LRC 文本；无歌词返回空串。 */
export function parseQqLyricText(json: string, onParseError?: (detail: string) => void): string {
  try {
    const root: QqLyricRoot = JSON.parse(unwrapJson(json)) as QqLyricRoot;
    const text: string = decodeHtmlEntities(textOf(root.lyric));
    return text.length > 0 ? text : '';
  } catch (err) {
    if (onParseError !== undefined) {
      onParseError((err as Error).message);
    }
    return '';
  }
}
