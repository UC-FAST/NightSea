/**
 * QQ 音乐备用歌词源（网页端公开接口，无需登录）。
 *
 *   GET {BASE}/soso/fcgi-bin/client_search_cp?w=<歌名 歌手>&format=json&n=10&p=1
 *   -> { data: { song: { list: [ { songmid, songname, interval, singer: [{ name }] } ] } } }
 *   POST https://u.y.qq.com/cgi-bin/musicu.fcg（music.musichallSong.PlayLyricInfo.GetPlayLyricInfo）
 *   -> { req_0: { data: { lyric, trans, roma } } }
 *   GET {BASE}/lyric/fcgi-bin/fcg_query_lyric_new.fcg?songmid=<mid>&format=json&nobase64=1（回退）
 *   -> { retcode: 0, lyric: '[00:00.00]...', trans, roma }
 *
 * 只上传「歌名 + 歌手」，不上传音频或用户信息。
 * 歌词字段可能是明文、HTML 实体转义或 Base64 编码的 LRC，解析前统一解码。
 *
 * 解析失败一律返回空值；调用方通过 onParseError 区分「无匹配」与「接口返回结构变化」。
 */
import { containsText, isUnknownArtist, normalizeText, textOf } from './LyricsQuery';
import { MATCH_ARTIST_SCORE, MATCH_MIN_SCORE, MATCH_TITLE_SCORE, durationScore } from './MatchScoring';
import { decodeUtf8Bytes, isQqQrcHex } from './QqQrcCodec';

export class QqLyricsApi {
  static readonly BASE: string = 'https://c.y.qq.com';
  static readonly SEARCH_PATH: string = '/soso/fcgi-bin/client_search_cp';
  static readonly LYRIC_PATH: string = '/lyric/fcgi-bin/fcg_query_lyric_new.fcg';
  static readonly MUSICU_BASE: string = 'https://u.y.qq.com';
  static readonly MUSICU_PATH: string = '/cgi-bin/musicu.fcg';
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

/** QQ 音乐 musicu.fcg POST 请求头。 */
export const QQ_MUSICU_HEADERS: Record<string, string> = {
  'User-Agent': QqLyricsApi.USER_AGENT,
  'Referer': QqLyricsApi.REFERER,
  'Accept': 'application/json',
  'Content-Type': 'application/json'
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
  trans?: string;
  tlyric?: string;
  roma?: string;
  romalrc?: string;
}

class QqMusicuLyricData {
  lyric?: string;
  trans?: string;
  tlyric?: string;
  roma?: string;
  romalrc?: string;
}

class QqMusicuModule {
  code?: number;
  data?: QqMusicuLyricData;
}

class QqMusicuRoot {
  code?: number;
  req_0?: QqMusicuModule;
  req?: QqMusicuModule;
  data?: QqMusicuLyricData;
}

/** QQ 歌词解析结果：原文、译文、罗马音。 */
export class QqLyricBundle {
  lyric: string = '';
  trans: string = '';
  roma: string = '';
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

const BASE64_PATTERN: RegExp = /^[A-Za-z0-9+/]+={0,2}$/;

/** QQ 歌词返回可能是 HTML 实体转义文本（十进制/十六进制数字实体与常见命名实体）。 */
function decodeHtmlEntities(text: string): string {
  let out: string = text;
  out = out.replace(/&#(\d+);/g, (match: string, digits: string): string => {
    const code: number = Number(digits);
    if (!Number.isFinite(code) || code < 0 || code > 0x10FFFF) {
      return match;
    }
    return String.fromCodePoint(code);
  });
  out = out.replace(/&#x([0-9a-fA-F]+);/g, (match: string, hex: string): string => {
    const code: number = parseInt(hex, 16);
    if (!Number.isFinite(code) || code < 0 || code > 0x10FFFF) {
      return match;
    }
    return String.fromCodePoint(code);
  });
  out = out.split('&amp;').join('&');
  out = out.split('&lt;').join('<');
  out = out.split('&gt;').join('>');
  out = out.split('&quot;').join('"');
  out = out.split('&apos;').join('\'');
  out = out.split('&nbsp;').join(' ');
  return out;
}

function looksLikeBase64(text: string): boolean {
  return text.length >= 8 && text.length % 4 === 0 && BASE64_PATTERN.test(text);
}

const BASE64_INVALID: number = -1;

function base64Value(code: number): number {
  if (code >= 65 && code <= 90) {
    return code - 65;
  }
  if (code >= 97 && code <= 122) {
    return code - 71;
  }
  if (code >= 48 && code <= 57) {
    return code + 4;
  }
  if (code === 43) {
    return 62;
  }
  if (code === 47) {
    return 63;
  }
  return BASE64_INVALID;
}

function decodeBase64Bytes(text: string): Uint8Array | undefined {
  const clean: string = text.replace(/=+$/, '');
  const values: number[] = [];
  let buffer: number = 0;
  let bits: number = 0;
  for (let i = 0; i < clean.length; i++) {
    const value: number = base64Value(clean.charCodeAt(i));
    if (value === BASE64_INVALID) {
      return undefined;
    }
    buffer = (buffer << 6) | value;
    bits += 6;
    if (bits >= 8) {
      bits -= 8;
      values.push((buffer >> bits) & 0xFF);
    }
  }
  const bytes: Uint8Array = new Uint8Array(values.length);
  for (let i = 0; i < values.length; i++) {
    bytes[i] = values[i];
  }
  return bytes;
}

function decodeBase64Text(text: string): string {
  const bytes: Uint8Array | undefined = decodeBase64Bytes(text);
  if (bytes === undefined || bytes.length === 0) {
    return '';
  }
  return decodeUtf8Bytes(bytes);
}

/** QQ 罗马音字段：加密 QRC 十六进制串保留原文待异步解密；其余按明文/Base64 解码。 */
export function decodeQqRomaField(raw: string): string {
  const trimmed: string = raw.trim();
  if (trimmed.length === 0) {
    return '';
  }
  if (isQqQrcHex(trimmed)) {
    return trimmed;
  }
  return decodeQqLyricField(trimmed);
}

/**
 * 统一解码 QQ 歌词字段：支持明文 LRC、HTML 实体转义文本、Base64 编码的 LRC。
 * Base64 解码失败或解码结果不像歌词时返回空串，交由上层回退。
 */
export function decodeQqLyricField(raw: string): string {
  const trimmed: string = raw.trim();
  if (trimmed.length === 0) {
    return '';
  }
  if (looksLikeBase64(trimmed)) {
    const decoded: string = decodeHtmlEntities(decodeBase64Text(trimmed)).trim();
    if (decoded.indexOf('[') >= 0 || decoded.indexOf('\n') >= 0) {
      return decoded;
    }
    return '';
  }
  return decodeHtmlEntities(trimmed).trim();
}

function pickField(primary: string | undefined, fallback: string | undefined): string {
  const first: string = textOf(primary).trim();
  if (first.length > 0) {
    return first;
  }
  return textOf(fallback).trim();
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

export function buildQqMusicuUrl(): string {
  return `${QqLyricsApi.MUSICU_BASE}${QqLyricsApi.MUSICU_PATH}`;
}

/** musicu.fcg 的 PlayLyricInfo.GetPlayLyricInfo 请求体（songMid 仅保留字母数字）。 */
export function buildQqMusicuBody(songMid: string): string {
  const mid: string = songMid.replace(/[^A-Za-z0-9]/g, '');
  return '{"comm":{"ct":24,"cv":0,"uin":"0"},' +
    '"req_0":{"module":"music.musichallSong.PlayLyricInfo","method":"GetPlayLyricInfo",' +
    `"param":{"songMID":"${mid}","songID":0,"format":"json","inCharset":"GB2312",` +
    '"outCharset":"utf-8","platform":"yqq.json","needNewCode":0,"trans":1,"roma":1}}}';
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

/** 解析旧版 QQ 歌词接口返回（{ lyric, trans, roma }），统一解码所有字段。 */
export function parseQqLyricBundle(json: string, onParseError?: (detail: string) => void): QqLyricBundle {
  const bundle = new QqLyricBundle();
  try {
    const root: QqLyricRoot = JSON.parse(unwrapJson(json)) as QqLyricRoot;
    bundle.lyric = decodeQqLyricField(textOf(root.lyric));
    bundle.trans = decodeQqLyricField(pickField(root.trans, root.tlyric));
    bundle.roma = decodeQqRomaField(pickField(root.roma, root.romalrc));
  } catch (err) {
    if (onParseError !== undefined) {
      onParseError((err as Error).message);
    }
    return new QqLyricBundle();
  }
  return bundle;
}

/** 解析 musicu.fcg PlayLyricInfo.GetPlayLyricInfo 返回；容错 req_0/req/顶层 data 包装。 */
export function parseQqMusicuLyrics(json: string, onParseError?: (detail: string) => void): QqLyricBundle {
  try {
    const root: QqMusicuRoot = JSON.parse(unwrapJson(json)) as QqMusicuRoot;
    let module: QqMusicuModule | undefined = root.req_0;
    if (module === undefined) {
      module = root.req;
    }
    let data: QqMusicuLyricData | undefined = undefined;
    if (module !== undefined) {
      if (module.code !== undefined && module.code !== 0) {
        return new QqLyricBundle();
      }
      data = module.data;
    }
    if (data === undefined) {
      data = root.data;
    }
    if (data === undefined) {
      return new QqLyricBundle();
    }
    const bundle = new QqLyricBundle();
    bundle.lyric = decodeQqLyricField(textOf(data.lyric));
    bundle.trans = decodeQqLyricField(pickField(data.trans, data.tlyric));
    bundle.roma = decodeQqRomaField(pickField(data.roma, data.romalrc));
    return bundle;
  } catch (err) {
    if (onParseError !== undefined) {
      onParseError((err as Error).message);
    }
    return new QqLyricBundle();
  }
}

/** 解析 QQ 歌词接口返回，取出 LRC 文本；无歌词返回空串。 */
export function parseQqLyricText(json: string, onParseError?: (detail: string) => void): string {
  return parseQqLyricBundle(json, onParseError).lyric;
}

/** 解析 QQ 歌词接口返回，取出译文 LRC（trans）；无译文返回空串。 */
export function parseQqLyricTranslation(json: string, onParseError?: (detail: string) => void): string {
  return parseQqLyricBundle(json, onParseError).trans;
}

/** 解析 QQ 歌词接口返回，取出罗马音 LRC（roma）；无罗马音返回空串。 */
export function parseQqLyricRomaji(json: string, onParseError?: (detail: string) => void): string {
  return parseQqLyricBundle(json, onParseError).roma;
}
