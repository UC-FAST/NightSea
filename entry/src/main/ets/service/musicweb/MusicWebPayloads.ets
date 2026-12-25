import { extensionWithDot, fileNameOf, replaceInvalidFileNameChars } from '../../common/FolderPath';
import { fnv1aString } from '../../common/HashUtil';
import { estimateTimeline, Lyrics, LyricsLine, parseLrc } from '../../model/Lyrics';
import { WebQuizDraft, webQuizKindKey } from './MusicWebQuiz';

/** 曲库接口中的单曲 DTO（展示字段已由宿主按 App 语言格式化）。 */
export interface WebLibrarySong {
  id: string;
  title: string;
  artist: string;
  album: string;
  durationMs: number;
  /** 封面文件名；空串表示无封面，网页走默认封面。 */
  cover: string;
  /** 下载建议文件名（原音频文件名含扩展名，已清理非法字符）；网页用作 <a download> 文件名。 */
  downloadName: string;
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
  /** 歌词来源：''=App 已保存歌词，netease / qq=网页临时指定的在线源。 */
  source: string;
  /** 在线源查询网络/限流失败且无结果时为 true；命中或明确无匹配为 false。 */
  networkFailed: boolean;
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

export interface WebAuthResultPayload {
  ok: boolean;
  authed: boolean;
  role: string;
  error: string;
  retryAfterSec: number;
}

export interface WebQuizOptionPayload {
  id: string;
  label: string;
  sub: string;
}

export interface WebQuizPayload {
  quizId: string;
  kind: string;
  multi: boolean;
  options: WebQuizOptionPayload[];
}

export interface WebQuizResponsePayload {
  ok: boolean;
  authed: boolean;
  role: string;
  error: string;
  retryAfterSec: number;
  quiz: WebQuizPayload;
}

export interface WebSystemAuthStartPayload {
  ok: boolean;
  requestId: string;
  code: string;
  expiresInSec: number;
  pollIntervalMs: number;
  error: string;
  retryAfterSec: number;
}

export interface WebSystemAuthStatusPayload {
  ok: boolean;
  status: string;
  authed: boolean;
  role: string;
  error: string;
  retryAfterSec: number;
}

/**
 * 网页下载建议文件名：优先原始文件名（沙箱副本名为 <songId>.<ext> 时回退 sourcePath），
 * 清理非法字符；无效时回退 nightsea_<songId><ext>。不含路径分隔符或控制字符。
 */
export function buildWebDownloadName(songId: string, filePath: string, sourcePath: string): string {
  const normalizedPath: string = filePath.split('\\').join('/');
  const idMarker: string = `/${songId}.`;
  const looksGenerated: boolean = songId.length > 0 &&
    (normalizedPath.endsWith(`/${songId}`) || normalizedPath.indexOf(idMarker) >= 0);
  let source: string = filePath;
  if (looksGenerated && sourcePath.length > 0) {
    source = sourcePath;
  } else if (source.length === 0) {
    source = sourcePath;
  }
  const normalizedSource: string = source.split('\\').join('/');
  let name: string = replaceInvalidFileNameChars(fileNameOf(normalizedSource)).trim();
  if (name === '.' || name === '..') {
    name = '';
  }
  if (name.length === 0) {
    const fallbackPath: string = filePath.length > 0 ? filePath : sourcePath;
    const extension: string = extensionWithDot(fallbackPath.split('\\').join('/'));
    const safeId: string = replaceInvalidFileNameChars(songId).trim();
    name = `nightsea_${safeId.length > 0 ? safeId : 'song'}${extension}`;
  }
  return name;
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

function emptyLyricsPayload(songId: string, source: string = '',
  networkFailed: boolean = false): WebLyricsPayload {
  const payload: WebLyricsPayload = {
    songId: songId,
    hasLyrics: false,
    hasTimeline: false,
    hasTranslation: false,
    hasRomaji: false,
    copyright: '',
    source: source,
    networkFailed: networkFailed,
    lines: []
  };
  return payload;
}

/**
 * 歌词 JSON：与 App 相同走 parseLrc；无时间轴时按歌曲时长均分估算；copyright 由宿主按 App 文案生成。
 * source/networkFailed 用于网页区分默认歌词与临时在线源查询结果。
 */
export function buildWebLyricsJson(songId: string, rawLrc: string, durationMs: number,
  copyright: string = '', source: string = '', networkFailed: boolean = false): string {
  const payload: WebLyricsPayload = emptyLyricsPayload(songId, source, networkFailed);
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
  payload.networkFailed = false;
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

export function buildWebAuthResultJson(ok: boolean, authed: boolean, role: string, error: string,
  retryAfterSec: number): string {
  const payload: WebAuthResultPayload = {
    ok: ok,
    authed: authed,
    role: role,
    error: error,
    retryAfterSec: retryAfterSec
  };
  return JSON.stringify(payload);
}

export function buildWebSystemAuthStartJson(ok: boolean, requestId: string, code: string,
  expiresInSec: number, pollIntervalMs: number, error: string, retryAfterSec: number): string {
  const payload: WebSystemAuthStartPayload = {
    ok: ok,
    requestId: ok ? requestId : '',
    code: ok ? code : '',
    expiresInSec: ok ? expiresInSec : 0,
    pollIntervalMs: pollIntervalMs,
    error: ok ? '' : error,
    retryAfterSec: ok ? 0 : retryAfterSec
  };
  return JSON.stringify(payload);
}

export function buildWebSystemAuthStatusJson(ok: boolean, status: string, authed: boolean, role: string,
  error: string, retryAfterSec: number): string {
  const payload: WebSystemAuthStatusPayload = {
    ok: ok,
    status: status,
    authed: authed,
    role: role,
    error: error,
    retryAfterSec: retryAfterSec
  };
  return JSON.stringify(payload);
}

/** 构造题目响应 JSON；选项只含 {id,label,sub}，绝不输出 correct 标记。 */
export function buildWebQuizResponseJson(quizId: string, draft: WebQuizDraft, authed: boolean = false,
  role: string = ''): string {
  const options: WebQuizOptionPayload[] = [];
  for (let i = 0; i < draft.options.length; i++) {
    const option = draft.options[i];
    options.push({
      id: option.id,
      label: option.label,
      sub: option.sub
    });
  }
  const quiz: WebQuizPayload = {
    quizId: quizId,
    kind: webQuizKindKey(draft.kind),
    multi: draft.multi,
    options: options
  };
  const payload: WebQuizResponsePayload = {
    ok: true,
    authed: authed,
    role: role,
    error: '',
    retryAfterSec: 0,
    quiz: quiz
  };
  return JSON.stringify(payload);
}
