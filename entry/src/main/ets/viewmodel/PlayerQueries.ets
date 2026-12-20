import { Song, SongSortMode } from '../model/Song';
import { PlayStat } from '../model/PlayStat';
import { filterUnblockedSongs, unblockedSongsForIds } from '../common/SongCollections';
import { sortSongsWith } from '../common/SongSorting';

/** 曲库可见歌曲：屏蔽名单过滤 + 云端隐藏时排除 cloudOnly；保持原顺序。 */
export function deriveVisibleSongs(songs: Song[], blocklistIds: string[], cloudHidden: boolean): Song[] {
  const blocked: Set<string> = new Set<string>(blocklistIds);
  let result: Song[] = filterUnblockedSongs(songs,
    (id: string): boolean => blocked.has(id));
  if (cloudHidden) {
    result = result.filter((song: Song): boolean => !song.cloudOnly);
  }
  return result;
}

/**
 * 当前播放队列：有队列时按队列顺序，队列为空回退可见歌曲；
 * clearedByUser 时保持空态；cloudHidden 时排除 cloudOnly。
 */
export function deriveQueueSongs(queueIds: string[], queueCleared: boolean, visibleSongs: Song[],
  songById: (id: string) => Song | undefined, blocked: Set<string>, cloudHidden: boolean): Song[] {
  if (queueCleared) {
    return [];
  }
  if (queueIds.length === 0) {
    return visibleSongs;
  }
  let result: Song[] = unblockedSongsForIds(queueIds, songById,
    (id: string): boolean => blocked.has(id));
  if (cloudHidden) {
    result = result.filter((song: Song): boolean => !song.cloudOnly);
  }
  return result;
}

/** 歌单歌曲：按 songIds 顺序；屏蔽或云端隐藏时跳过。 */
export function derivePlaylistSongs(songIds: string[],
  songById: (id: string) => Song | undefined, isBlocklisted: (id: string) => boolean,
  cloudHidden: boolean): Song[] {
  return unblockedSongsForIds(songIds, songById, (songId: string): boolean => {
    if (isBlocklisted(songId)) {
      return true;
    }
    if (!cloudHidden) {
      return false;
    }
    const song: Song | undefined = songById(songId);
    return song !== undefined && song.cloudOnly;
  });
}

/** 按指定方式排序一组歌曲，不修改原数组。 */
export function deriveSortedSongs(songs: Song[], mode: SongSortMode, ascending: boolean,
  statForSong: (song: Song) => PlayStat | undefined): Song[] {
  return sortSongsWith(songs, mode, ascending, statForSong);
}

/**
 * 删除当前歌曲后，从 startIndex 起向后找最近的可见歌曲，找不到再向前找；
 * 跳过屏蔽与云端隐藏时的 cloudOnly；全部不可见返回 -1。
 */
export function nearestVisibleIndex(songs: Song[], blocklistIds: string[], cloudHidden: boolean,
  startIndex: number): number {
  if (songs.length === 0) {
    return -1;
  }
  const blocked: Set<string> = new Set<string>(blocklistIds);
  const from: number = Math.max(0, Math.min(startIndex, songs.length - 1));
  for (let i = from; i < songs.length; i++) {
    if (!blocked.has(songs[i].id) && (!cloudHidden || !songs[i].cloudOnly)) {
      return i;
    }
  }
  for (let i = from - 1; i >= 0; i--) {
    if (!blocked.has(songs[i].id) && (!cloudHidden || !songs[i].cloudOnly)) {
      return i;
    }
  }
  return -1;
}
