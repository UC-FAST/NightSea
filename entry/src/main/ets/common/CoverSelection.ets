import { Song } from '../model/Song';

/** 取歌曲集合中第一首有封面的歌曲封面，供分组/歌单封面统一使用。 */
export function firstAvailableCoverPath(songs: Song[]): string {
  for (let i = 0; i < songs.length; i++) {
    if (songs[i].coverPath.length > 0) {
      return songs[i].coverPath;
    }
  }
  return '';
}
