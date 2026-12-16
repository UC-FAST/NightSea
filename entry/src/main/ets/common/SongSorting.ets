import { Song, SongSortMode } from '../model/Song';
import { PlayStat } from '../model/PlayStat';

/** 按指定方式比较两首歌；统计值由调用方提供，避免排序模块依赖 VM。 */
export function compareSongsWith(a: Song, b: Song, mode: SongSortMode, ascending: boolean,
  statForSong: (song: Song) => PlayStat | undefined): number {
  let result: number = 0;
  switch (mode) {
    case SongSortMode.TITLE:
      result = a.title.localeCompare(b.title, 'zh-Hans-CN');
      break;
    case SongSortMode.ADDED_AT:
      result = a.addedAt - b.addedAt;
      break;
    case SongSortMode.RECENT: {
      const aStat: PlayStat | undefined = statForSong(a);
      const bStat: PlayStat | undefined = statForSong(b);
      const aAt: number = aStat !== undefined ? aStat.lastPlayedAt : 0;
      const bAt: number = bStat !== undefined ? bStat.lastPlayedAt : 0;
      result = aAt - bAt;
      break;
    }
    case SongSortMode.PLAY_COUNT: {
      const aStat: PlayStat | undefined = statForSong(a);
      const bStat: PlayStat | undefined = statForSong(b);
      const aCount: number = aStat !== undefined ? aStat.count : 0;
      const bCount: number = bStat !== undefined ? bStat.count : 0;
      result = aCount - bCount;
      break;
    }
    case SongSortMode.TRACK_NO: {
      // 未知音轨号始终最后，不受升降序影响。
      if (a.trackNo > 0 && b.trackNo === 0) {
        return -1;
      }
      if (a.trackNo === 0 && b.trackNo > 0) {
        return 1;
      }
      result = a.trackNo - b.trackNo;
      break;
    }
    default:
      result = a.addedAt - b.addedAt;
      break;
  }
  if (result === 0 && mode === SongSortMode.TRACK_NO) {
    result = a.title.localeCompare(b.title, 'zh-Hans-CN');
  }
  if (result === 0) {
    result = a.addedAt - b.addedAt;
  }
  if (result === 0) {
    result = a.id.localeCompare(b.id);
  }
  return ascending ? result : -result;
}

/** 返回排序后的新数组，不修改入参。 */
export function sortSongsWith(songs: Song[], mode: SongSortMode, ascending: boolean,
  statForSong: (song: Song) => PlayStat | undefined): Song[] {
  const sorted: Song[] = songs.slice();
  if (mode === SongSortMode.RECENT || mode === SongSortMode.PLAY_COUNT) {
    const stats: Map<Song, PlayStat | undefined> = new Map<Song, PlayStat | undefined>();
    for (let i = 0; i < sorted.length; i++) {
      stats.set(sorted[i], statForSong(sorted[i]));
    }
    const lookup = (song: Song): PlayStat | undefined => stats.get(song);
    sorted.sort((a: Song, b: Song) => compareSongsWith(a, b, mode, ascending, lookup));
    return sorted;
  }
  sorted.sort((a: Song, b: Song) => compareSongsWith(a, b, mode, ascending, statForSong));
  return sorted;
}
