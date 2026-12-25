import { fnv1aString } from '../../common/HashUtil';
import { estimateTimeline, Lyrics, LyricsLine, parseLrc } from '../../model/Lyrics';

/** 曲库接口中的单曲 DTO（展示字段已由宿主按 App 语言格式化）。 */
export interface WebLibrarySong {
  id: string;
  title: string;
  artist: string;
  album: string;
  durationMs: number;
  /** 封面文件名；空串表示无封面，网页走默认封面。 */
  cover: string;
  fav: boolean;
}

export interface WebLibraryFullPayload {
  rev: string;
  lowPower: boolean;
  songs: WebLibrarySong[];
}

export interface WebLibraryUnchangedPayload {
  rev: string;
  lowPower: boolean;
  unchanged: boolean;
}

export interface WebLyricLinePayload {
  t: number;
  text: string;
  tr: string;
  ro: string;
}

export interface WebLyricsPayload {
  songId: string;
  hasLyrics: boolean;
  hasTimeline: boolean;
  hasTranslation: boolean;
  hasRomaji: boolean;
  /** 首尾版权说明（与 App 同文案，可含换行）；无歌词为空串。 */
  copyright: string;
  lines: WebLyricLinePayload[];
}

export interface WebFavoritePayload {
  ok: boolean;
  favorite: boolean;
  rev: string;
  error: string;
}

export interface WebErrorPayload {
  ok: boolean;
  error: string;
}

/** 曲库修订号：曲库/歌单（含收藏）/屏蔽/可播数量任一变化都会得到不同 rev。 */
export function computeLibraryRev(libraryVersion: number, playlistVersion: number,
  blocklistCount: number, songCount: number): string {
  return fnv1aString(`${libraryVersion}|${playlistVersion}|${blocklistCount}|${songCount}`);
}

export function buildWebLibraryJson(rev: string, lowPower: boolean, songs: WebLibrarySong[]): string {
  const payload: WebLibraryFullPayload = {
    rev: rev,
    lowPower: lowPower,
    songs: songs
  };
  return JSON.stringify(payload);
}

export function buildWebLibraryUnchangedJson(rev: string, lowPower: boolean): string {
  const payload: WebLibraryUnchangedPayload = {
    rev: rev,
    lowPower: lowPower,
    unchanged: true
  };
  return JSON.stringify(payload);
}

function emptyLyricsPayload(songId: string): WebLyricsPayload {
  const payload: WebLyricsPayload = {
    songId: songId,
    hasLyrics: false,
    hasTimeline: false,
    hasTranslation: false,
    hasRomaji: false,
    copyright: '',
    lines: []
  };
  return payload;
}

/** 歌词 JSON：与 App 相同走 parseLrc；无时间轴时按歌曲时长均分估算；copyright 由宿主按 App 文案生成。 */
export function buildWebLyricsJson(songId: string, rawLrc: string, durationMs: number,
  copyright: string = ''): string {
  const payload: WebLyricsPayload = emptyLyricsPayload(songId);
  if (rawLrc.trim().length === 0) {
    return JSON.stringify(payload);
  }
  const parsed: Lyrics = parseLrc(rawLrc);
  if (parsed.lines.length === 0) {
    return JSON.stringify(payload);
  }
  const duration: number = Number.isFinite(durationMs) && durationMs > 0 ? Math.floor(durationMs) : 0;
  const sourceLines: LyricsLine[] = parsed.hasTimeline ? parsed.lines : estimateTimeline(parsed.lines, duration);
  const lines: WebLyricLinePayload[] = [];
  for (let i = 0; i < sourceLines.length; i++) {
    const line: LyricsLine = sourceLines[i];
    lines.push({
      t: Math.max(0, Math.round(line.startTime)),
      text: line.text,
      tr: line.translation,
      ro: line.romaji
    });
  }
  payload.hasLyrics = true;
  payload.hasTimeline = parsed.hasTimeline;
  payload.hasTranslation = parsed.hasTranslation;
  payload.hasRomaji = parsed.hasRomaji;
  payload.copyright = copyright;
  payload.lines = lines;
  return JSON.stringify(payload);
}

export function buildFavoriteJson(ok: boolean, favorite: boolean, rev: string, error: string): string {
  const payload: WebFavoritePayload = {
    ok: ok,
    favorite: favorite,
    rev: ok ? rev : '',
    error: ok ? '' : error
  };
  return JSON.stringify(payload);
}

export function buildErrorJson(error: string): string {
  const payload: WebErrorPayload = {
    ok: false,
    error: error
  };
  return JSON.stringify(payload);
}
