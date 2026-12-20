import { Song } from '../model/Song';

/** 过滤掉屏蔽歌曲，保持原顺序。 */
export function filterUnblockedSongs(songs: Song[],
  isBlocked: (id: string) => boolean): Song[] {
  const result: Song[] = [];
  for (let i = 0; i < songs.length; i++) {
    if (!isBlocked(songs[i].id)) {
      result.push(songs[i]);
    }
  }
  return result;
}

/** 按 id 列表顺序取歌，跳过不存在或已屏蔽的条目。 */
export function unblockedSongsForIds(ids: string[], songById: (id: string) => Song | undefined,
  isBlocked: (id: string) => boolean): Song[] {
  const result: Song[] = [];
  for (let i = 0; i < ids.length; i++) {
    const song: Song | undefined = songById(ids[i]);
    if (song !== undefined && !isBlocked(song.id)) {
      result.push(song);
    }
  }
  return result;
}
