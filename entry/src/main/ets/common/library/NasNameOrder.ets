import { Song } from '../../model/Song';

/**
 * NAS 名称排序后的文件夹分组。
 *
 * 传入的 songs 已按名称当前方向排好序；升序时文件夹在前，
 * 降序时文件在前，组内顺序保持不变。
 */
export function orderNasNameResults(songs: Song[], ascending: boolean,
  isFolder: (song: Song) => boolean): Song[] {
  const folders: Song[] = [];
  const files: Song[] = [];
  for (let i = 0; i < songs.length; i++) {
    if (isFolder(songs[i])) {
      folders.push(songs[i]);
    } else {
      files.push(songs[i]);
    }
  }
  return ascending ? folders.concat(files) : files.concat(folders);
}

/**
 * 远端文件顺序：升序保持 WebDAV 返回的条目顺序，降序整体反向。
 */
export function orderNasRemoteResults(songs: Song[], ascending: boolean): Song[] {
  return ascending ? songs.slice() : songs.slice().reverse();
}
