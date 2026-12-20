/**
 * 在线歌词源：网易云音乐网页端公开接口（无需登录、无需密钥）。
 *
 *   GET {BASE}/api/search/get?s=<歌名 歌手>&type=1&offset=0&limit=10
 *   -> { result: { songs: [{ id, name, duration, artists: [{ name }] }] } }
 *   GET {BASE}/api/song/lyric?os=pc&id=<id>&lv=-1&kv=-1&tv=-1
 *   -> { lrc: { lyric: '[00:00.000]...' } }
 *
 * 只上传「歌名 + 歌手」用于检索，不上传音频或任何用户信息。
 * 若该接口后续不可用，只需替换本文件与 OnlineLyricsService 的解析逻辑。
 *
 * 解析失败一律返回空值；调用方通过 onParseError 区分「无匹配」与「接口返回结构变化」。
 */
import { MS_PER_SECOND } from './Constants';
import { containsText, isUnknownArtist, normalizeAlbumName, normalizeText } from './LyricsQuery';
import { MATCH_ARTIST_SCORE, MATCH_MIN_SCORE, MATCH_TITLE_SCORE, durationScore } from './LyricsMatchScoring';

export class LyricsApi {
  static readonly BASE: string = 'https://music.163.com';
  // /web 变体在频繁请求后会返回 code 405「操作频繁」，改用兼容同一返回结构的 /api/search/get
  static readonly SEARCH_PATH: string = '/api/search/get';
  static readonly LYRIC_PATH: string = '/api/song/lyric';
  static readonly SONG_DETAIL_PATH: string = '/api/song/detail';
  static readonly USER_AGENT: string =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36';
  static readonly REFERER: string = 'https://music.163.com/';
  static readonly LIMIT: number = 10;
}

class SearchArtist {
  name?: string;
}

class SearchAlbum {
  name?: string;
}

class SearchSong {
  id?: number;
  name?: string;
  duration?: number;
  artists?: SearchArtist[];
  album?: SearchAlbum;
}

class SearchSongs {
  songs?: SearchSong[];
}

class SearchRoot {
  result?: SearchSongs;
  data?: SearchSong[];
}

class LrcBody {
  lyric?: string;
}

class LyricRoot {
  lrc?: LrcBody;
  tlyric?: LrcBody;
  romalrc?: LrcBody;
  nolyric?: boolean;
  uncollected?: boolean;
}

class DetailAlbum {
  picUrl?: string;
}

class DetailSong {
  album?: DetailAlbum;
}

class DetailRoot {
  songs?: DetailSong[];
}

/**
 * 歌词源对高频请求返回 HTTP 200 + {"code":405,"msg":"操作频繁"}，需与「无匹配」区分。
 * 两个字符串是接口协议关键字，属于数据判定，不做 i18n。
 */
export function isApiRejected(json: string): boolean {
  return json.includes('"code":405') || json.includes('操作频繁');
}

export function buildSearchUrl(title: string, artist: string): string {
  const artistText: string = isUnknownArtist(artist) ? '' : artist.trim();
  const keywords: string = `${title.trim()} ${artistText}`.trim();
  return `${LyricsApi.BASE}${LyricsApi.SEARCH_PATH}?s=${encodeURIComponent(keywords)}&type=1&offset=0&limit=${LyricsApi.LIMIT}`;
}

export function buildLyricUrl(id: string): string {
  return `${LyricsApi.BASE}${LyricsApi.LYRIC_PATH}?os=pc&id=${encodeURIComponent(id)}&lv=-1&kv=-1&tv=-1&rv=-1`;
}

/** 从搜索结果中挑最匹配的一首，返回歌曲 id；找不到返回空串。 */
export function parseSongId(json: string, title: string, artist: string, durationSec: number,
  onParseError?: (detail: string) => void): string {
  try {
    const root: SearchRoot = JSON.parse(json) as SearchRoot;
    let songs: SearchSong[] = [];
    if (root.result !== undefined && root.result.songs !== undefined) {
      songs = root.result.songs;
    } else if (root.data !== undefined) {
      songs = root.data;
    }
    if (songs.length === 0) {
      return '';
    }

    let bestId: string = '';
    let bestScore: number = -1;
    for (let i = 0; i < songs.length; i++) {
      const song: SearchSong = songs[i];
      if (song.id === undefined) {
        continue;
      }
      let score: number = 0;
      const songName: string = song.name !== undefined ? song.name : '';
      // 歌名不匹配的结果一律丢弃，避免仅凭时长选中错误歌曲
      if (!containsText(normalizeText(songName), normalizeText(title))) {
        continue;
      }
      score += MATCH_TITLE_SCORE;
      if (song.artists !== undefined && !isUnknownArtist(artist)) {
        for (let j = 0; j < song.artists.length; j++) {
          const artistName: string = song.artists[j].name !== undefined ? song.artists[j].name as string : '';
          if (containsText(normalizeText(artistName), normalizeText(artist))) {
            score += MATCH_ARTIST_SCORE;
            break;
          }
        }
      }
      if (durationSec > 0 && song.duration !== undefined && song.duration > 0) {
        const diff: number = Math.abs(song.duration / MS_PER_SECOND - durationSec);
        score += durationScore(diff);
      }
      if (score > bestScore) {
        bestScore = score;
        bestId = song.id.toString();
      }
    }
    return bestScore >= MATCH_MIN_SCORE ? bestId : '';
  } catch (err) {
    if (onParseError !== undefined) {
      onParseError((err as Error).message);
    }
    return '';
  }
}

/**
 * 封面兜底：按专辑名在搜索结果里找同一张专辑，返回其中一首的 id。
 * 只认专辑名归一化后的包含关系，宁可放弃也不乱配。
 */
export function parseAlbumSongId(json: string, album: string, artist: string = '',
  onParseError?: (detail: string) => void): string {
  const target: string = normalizeAlbumName(album);
  if (target.length < 4) {
    return '';
  }
  const wantedArtist: string = normalizeText(artist);
  try {
    const root: SearchRoot = JSON.parse(json) as SearchRoot;
    let songs: SearchSong[] = [];
    if (root.result !== undefined && root.result.songs !== undefined) {
      songs = root.result.songs;
    } else if (root.data !== undefined) {
      songs = root.data;
    }
    for (let i = 0; i < songs.length; i++) {
      const song: SearchSong = songs[i];
      if (song.id === undefined || song.album === undefined || song.album.name === undefined) {
        continue;
      }
      if (wantedArtist.length > 0) {
        const artists: SearchArtist[] = song.artists !== undefined ? song.artists : [];
        let matched: boolean = false;
        for (let j = 0; j < artists.length; j++) {
          const name: string | undefined = artists[j].name;
          if (name !== undefined && containsText(normalizeText(name), wantedArtist)) {
            matched = true;
            break;
          }
        }
        if (!matched) {
          continue;
        }
      }
      const name: string = normalizeAlbumName(song.album.name);
      if (containsText(name, target)) {
        return song.id.toString();
      }
    }
    return '';
  } catch (err) {
    if (onParseError !== undefined) {
      onParseError((err as Error).message);
    }
    return '';
  }
}

/** 解析歌词接口返回，取出带时间轴的 LRC 文本。 */
export function parseLyricText(json: string, onParseError?: (detail: string) => void): string {
  try {
    const root: LyricRoot = JSON.parse(json) as LyricRoot;
    if (root.nolyric === true || root.uncollected === true) {
      return '';
    }
    if (root.lrc === undefined || root.lrc.lyric === undefined) {
      return '';
    }
    const text: string = root.lrc.lyric;
    return text.trim().length > 0 ? text : '';
  } catch (err) {
    if (onParseError !== undefined) {
      onParseError((err as Error).message);
    }
    return '';
  }
}

/** 解析歌词接口返回，取出译文 LRC（tlyric.lyric）；无译文返回空串。 */
export function parseLyricTranslation(json: string, onParseError?: (detail: string) => void): string {
  try {
    const root: LyricRoot = JSON.parse(json) as LyricRoot;
    if (root.nolyric === true || root.uncollected === true) {
      return '';
    }
    if (root.tlyric === undefined || root.tlyric.lyric === undefined) {
      return '';
    }
    const text: string = root.tlyric.lyric;
    return text.trim().length > 0 ? text : '';
  } catch (err) {
    if (onParseError !== undefined) {
      onParseError((err as Error).message);
    }
    return '';
  }
}

/** 解析歌词接口返回，取出罗马音 LRC（romalrc.lyric）；无罗马音返回空串。 */
export function parseLyricRomaji(json: string, onParseError?: (detail: string) => void): string {
  try {
    const root: LyricRoot = JSON.parse(json) as LyricRoot;
    if (root.nolyric === true || root.uncollected === true) {
      return '';
    }
    if (root.romalrc === undefined || root.romalrc.lyric === undefined) {
      return '';
    }
    const text: string = root.romalrc.lyric;
    return text.trim().length > 0 ? text : '';
  } catch (err) {
    if (onParseError !== undefined) {
      onParseError((err as Error).message);
    }
    return '';
  }
}

/** 歌曲详情接口：用歌曲 id 换取专辑封面地址。 */
export function buildSongDetailUrl(id: string): string {
  return `${LyricsApi.BASE}${LyricsApi.SONG_DETAIL_PATH}?ids=${encodeURIComponent(`[${id}]`)}`;
}

/** 从歌曲详情返回中取出专辑封面地址；没有封面返回空串。 */
export function parseSongCoverUrl(json: string, onParseError?: (detail: string) => void): string {
  try {
    const root: DetailRoot = JSON.parse(json) as DetailRoot;
    if (root.songs === undefined || root.songs.length === 0) {
      return '';
    }
    const album: DetailAlbum | undefined = root.songs[0].album;
    if (album === undefined || album.picUrl === undefined) {
      return '';
    }
    return album.picUrl.trim();
  } catch (err) {
    if (onParseError !== undefined) {
      onParseError((err as Error).message);
    }
    return '';
  }
}
