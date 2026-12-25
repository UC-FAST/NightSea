import { Song } from '../../model/Song';
import { PinyinHelper } from '../PinyinHelper';
import { fileNameOf } from '../FolderPath';

/** 字段权重：歌名 > 文件名 > 歌手 > 专辑；权重差 ≥ 200，保证低字段完全匹配不会超过高字段拼音命中。 */
const TITLE_WEIGHT: number = 1000;
const FILE_WEIGHT: number = 600;
const ARTIST_WEIGHT: number = 400;
const ALBUM_WEIGHT: number = 200;

/** 文件名：依次尝试 sourcePath、filePath、cloudPath，取最后一段（去 query/fragment 并解码）。 */
export function songFileName(song: Song): string {
  const candidates: string[] = [song.sourcePath, song.filePath, song.cloudPath];
  for (let i = 0; i < candidates.length; i++) {
    const path: string = candidates[i];
    if (path.length === 0) {
      continue;
    }
    const name: string = fileNameOf(path);
    if (name.length > 0 && name.indexOf(':') < 0) {
      return name;
    }
  }
  return '';
}

/** 搜索评分：0=未命中；命中字段权重 + 档位（1..4），取各字段最大值。 */
export function songSearchScore(song: Song, normalizedQuery: string): number {
  if (normalizedQuery.length === 0) {
    return 0;
  }
  let best: number = 0;
  const titleTier: number = PinyinHelper.matchTier(song.title, normalizedQuery);
  if (titleTier > 0) {
    best = Math.max(best, TITLE_WEIGHT + titleTier);
  }
  const fileTier: number = PinyinHelper.matchTier(songFileName(song), normalizedQuery);
  if (fileTier > 0) {
    best = Math.max(best, FILE_WEIGHT + fileTier);
  }
  const artistTier: number = PinyinHelper.matchTier(song.artist, normalizedQuery);
  if (artistTier > 0) {
    best = Math.max(best, ARTIST_WEIGHT + artistTier);
  }
  const albumTier: number = PinyinHelper.matchTier(song.album, normalizedQuery);
  if (albumTier > 0) {
    best = Math.max(best, ALBUM_WEIGHT + albumTier);
  }
  return best;
}

/** 空查询视为命中；否则歌名/文件名/歌手/专辑任一命中（查询已归一化且为简体）。 */
export function songMatchesSearchQuery(song: Song, normalizedQuery: string): boolean {
  if (normalizedQuery.length === 0) {
    return true;
  }
  return songSearchScore(song, normalizedQuery) > 0;
}

/** 仅文件名命中（歌名/歌手/专辑均未命中且文件名命中）时返回文件名，否则返回空串。 */
export function songSearchSubtitleOverride(song: Song, normalizedQuery: string): string {
  if (normalizedQuery.length === 0) {
    return '';
  }
  const fileName: string = songFileName(song);
  if (fileName.length === 0 || PinyinHelper.matchTier(fileName, normalizedQuery) === 0) {
    return '';
  }
  if (PinyinHelper.matchTier(song.title, normalizedQuery) > 0 ||
    PinyinHelper.matchTier(song.artist, normalizedQuery) > 0 ||
    PinyinHelper.matchTier(song.album, normalizedQuery) > 0) {
    return '';
  }
  return fileName;
}

class SongSearchRankEntry {
  song: Song;
  score: number;
  index: number;

  constructor(song: Song, score: number, index: number) {
    this.song = song;
    this.score = score;
    this.index = index;
  }
}

/** 过滤出命中歌曲并按评分降序稳定排序（同分保持原顺序）；空查询返回原顺序副本。 */
export function rankSongsBySearch(songs: Song[], normalizedQuery: string): Song[] {
  if (normalizedQuery.length === 0) {
    return songs.slice();
  }
  const entries: SongSearchRankEntry[] = [];
  for (let i = 0; i < songs.length; i++) {
    const score: number = songSearchScore(songs[i], normalizedQuery);
    if (score > 0) {
      entries.push(new SongSearchRankEntry(songs[i], score, i));
    }
  }
  entries.sort((a: SongSearchRankEntry, b: SongSearchRankEntry): number => {
    if (a.score !== b.score) {
      return b.score - a.score;
    }
    return a.index - b.index;
  });
  const ranked: Song[] = [];
  for (let i = 0; i < entries.length; i++) {
    ranked.push(entries[i].song);
  }
  return ranked;
}
