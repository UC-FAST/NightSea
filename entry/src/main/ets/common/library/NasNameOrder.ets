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

/**
 * 用最新 Song 对象更新列表内容，但保持当前列表顺序；新出现的歌曲追加到末尾。
 * 用于 NAS 元数据补齐：只刷新行内容，不因标题变化重新排序。
 */
export function mergeNasSongsPreservingOrder(current: Song[], live: Song[]): Song[] {
  const liveById: Map<string, Song> = new Map<string, Song>();
  for (let i = 0; i < live.length; i++) {
    liveById.set(live[i].id, live[i]);
  }
  const next: Song[] = [];
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < current.length; i++) {
    const song: Song | undefined = liveById.get(current[i].id);
    if (song !== undefined) {
      next.push(song);
      seen.add(song.id);
    }
  }
  for (let i = 0; i < live.length; i++) {
    if (!seen.has(live[i].id)) {
      next.push(live[i]);
    }
  }
  return next;
}
