import { Song } from '../model/Song';
import { pathKeyOf } from './PathKey';

/** 一次性扫描曲库，按文件夹去重键统计已登记文件夹的歌曲数。 */
export function countSongsByFolderKey(songs: Song[], musicFolderUris: string[]): Map<string, number> {
  const counts: Map<string, number> = new Map<string, number>();
  for (let i = 0; i < musicFolderUris.length; i++) {
    const key: string = pathKeyOf(musicFolderUris[i]);
    if (key.length > 0 && !counts.has(key)) {
      counts.set(key, 0);
    }
  }
  for (let i = 0; i < songs.length; i++) {
    const key: string = pathKeyOf(songs[i].sourceFolder);
    if (key.length === 0 || !counts.has(key)) {
      continue;
    }
    const current: number | undefined = counts.get(key);
    counts.set(key, (current !== undefined ? current : 0) + 1);
  }
  return counts;
}
