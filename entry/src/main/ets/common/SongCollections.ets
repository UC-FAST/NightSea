import { Song } from '../model/Song';

function collectDistinctSorted(songs: Song[], valueOf: (song: Song) => string): string[] {
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < songs.length; i++) {
    seen.add(valueOf(songs[i]));
  }
  const result: string[] = [];
  seen.forEach((value: string) => {
    result.push(value);
  });
  result.sort((a: string, b: string) => a.localeCompare(b, 'zh-Hans-CN'));
  return result;
}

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
export function songsForIds(ids: string[], songById: (id: string) => Song | undefined,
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

/** 曲库中出现的文件夹（空值归入根目录），去重并按中文排序。 */
export function collectFolders(songs: Song[], rootFolderName: string): string[] {
  return collectDistinctSorted(songs,
    (song: Song): string => song.folder.length > 0 ? song.folder : rootFolderName);
}

/** 曲库中出现的歌手（空值归入未知歌手），去重并按中文排序。 */
export function collectArtists(songs: Song[], unknownArtist: string): string[] {
  return collectDistinctSorted(songs,
    (song: Song): string => song.artist.length > 0 ? song.artist : unknownArtist);
}

/** 曲库中出现的专辑（空值归入未知专辑），去重并按中文排序。 */
export function collectAlbums(songs: Song[], unknownAlbum: string): string[] {
  return collectDistinctSorted(songs,
    (song: Song): string => song.album.length > 0 ? song.album : unknownAlbum);
}
