import { UNKNOWN_ALBUM, UNKNOWN_ARTIST, ROOT_FOLDER_NAME } from '../Constants';
import { firstCoverPath } from '../CoverUtil';
import { I18n } from '../I18n';
import { PinyinHelper } from '../PinyinHelper';
import { hashLastOrder } from './SortKeys';
import { Song, SongSortMode } from '../../model/Song';
import { LibraryView, SongGroup } from './LibraryTypes';

export function matchesSongQueryPrepared(song: Song, normalizedQuery: string): boolean {
  if (normalizedQuery.length === 0) {
    return true;
  }
  return PinyinHelper.matchesNormalized(song.title, normalizedQuery) ||
    PinyinHelper.matchesNormalized(song.artist, normalizedQuery) ||
    PinyinHelper.matchesNormalized(song.album, normalizedQuery);
}

export function matchesSongQuery(song: Song, searchText: string): boolean {
  return matchesSongQueryPrepared(song, PinyinHelper.normalizeQuery(searchText));
}

export function filterSongs(songs: Song[], searchText: string, blockedIds: string[]): Song[] {
  const query: string = PinyinHelper.normalizeQuery(searchText);
  const blocked: Set<string> = new Set<string>();
  for (let i = 0; i < blockedIds.length; i++) {
    blocked.add(blockedIds[i]);
  }
  const result: Song[] = [];
  for (let i = 0; i < songs.length; i++) {
    const song: Song = songs[i];
    if (query.length > 0 && !matchesSongQueryPrepared(song, query)) {
      continue;
    }
    if (blocked.has(song.id)) {
      continue;
    }
    result.push(song);
  }
  return result;
}

export function hasCloudOnlySongs(songs: Song[]): boolean {
  for (let i = 0; i < songs.length; i++) {
    if (songs[i].cloudOnly) {
      return true;
    }
  }
  return false;
}

/** 云同步关闭且无查询时，列表为空是否只是因为 cloudOnly 歌曲被隐藏。 */
export function isCloudOnlyHiddenEmpty(songs: Song[], searchText: string, cloudHidden: boolean): boolean {
  return searchText.trim().length === 0 && cloudHidden && hasCloudOnlySongs(songs);
}

export function filterPickerSongs(
  songs: Song[], searchText: string, blockedIds: string[], cloudHidden: boolean
): Song[] {
  const filtered: Song[] = filterSongs(songs, searchText, blockedIds);
  return cloudHidden ? filtered.filter((song: Song): boolean => !song.cloudOnly) : filtered;
}

/** 歌曲视图：按歌名排序时按拼音首字母分组。 */
function songSectionField(mode: number, sortMode: SongSortMode): string {
  if (mode !== LibraryView.SONGS) {
    return '';
  }
  if (sortMode === SongSortMode.TITLE) {
    return 'title';
  }
  return '';
}

/** 歌曲在指定分类下的分组键；空值使用与分类根列表一致的未知值兜底。 */
export function groupKeyOfSong(song: Song, mode: number): string {
  if (mode === LibraryView.FOLDERS) {
    return song.folder.length > 0 ? song.folder : ROOT_FOLDER_NAME;
  }
  if (mode === LibraryView.ARTISTS) {
    return song.artist.length > 0 ? song.artist : UNKNOWN_ARTIST;
  }
  if (mode === LibraryView.ALBUMS) {
    return song.album.length > 0 ? song.album : UNKNOWN_ALBUM;
  }
  return '';
}

export function groupSongs(songs: Song[], mode: number, sortMode: SongSortMode,
  ascending: boolean = true): SongGroup[] {
  const groups: SongGroup[] = [];
  if (mode === LibraryView.PLAYLISTS) {
    return groups;
  }
  if (mode === LibraryView.SONGS && songSectionField(mode, sortMode).length === 0) {
    const group: SongGroup = new SongGroup();
    group.songs = songs;
    group.coverPath = firstCoverPath(songs);
    groups.push(group);
    return groups;
  }

  const map: Map<string, SongGroup> = new Map<string, SongGroup>();
  for (let i = 0; i < songs.length; i++) {
    const song: Song = songs[i];
    let key: string = '';
    let title: string = '';
    if (mode === LibraryView.FOLDERS || mode === LibraryView.ARTISTS ||
      mode === LibraryView.ALBUMS) {
      key = groupKeyOfSong(song, mode);
      if (mode === LibraryView.FOLDERS) {
        title = I18n.displayFolderName(key);
      } else if (mode === LibraryView.ARTISTS) {
        title = I18n.displayArtist(key);
      } else {
        title = I18n.displayAlbum(key);
      }
    } else {
      key = PinyinHelper.initial(song.title);
      title = key;
    }

    let group: SongGroup | undefined = map.get(key);
    if (group === undefined) {
      group = new SongGroup();
      group.key = key;
      group.title = title;
      map.set(key, group);
      groups.push(group);
    }
    group.songs.push(song);
  }

  for (let i = 0; i < groups.length; i++) {
    groups[i].coverPath = firstCoverPath(groups[i].songs);
  }
  if (mode === LibraryView.ALBUMS) {
    applyAlbumSubtitles(groups);
  } else if (mode === LibraryView.ARTISTS) {
    applyArtistSubtitles(groups);
  }
  sortGroups(groups, mode, ascending);
  return groups;
}

/** 歌手视图副标题：只有一张专辑时显示专辑名，多张时显示张数。 */
function applyArtistSubtitles(groups: SongGroup[]): void {
  for (let i = 0; i < groups.length; i++) {
    const group: SongGroup = groups[i];
    const albums: Set<string> = new Set<string>();
    for (let j = 0; j < group.songs.length; j++) {
      const name: string = group.songs[j].album.length > 0 ? group.songs[j].album : UNKNOWN_ALBUM;
      albums.add(name);
    }
    if (albums.size <= 1) {
      let first: string = '';
      albums.forEach((name: string) => {
        if (first.length === 0) {
          first = name;
        }
      });
      group.subtitle = first.length > 0 ? I18n.displayAlbum(first) : I18n.t('unknown_album');
    } else {
      group.subtitle = I18n.plural('album_count', albums.size);
    }
  }
}

function applyAlbumSubtitles(groups: SongGroup[]): void {
  for (let i = 0; i < groups.length; i++) {
    const group: SongGroup = groups[i];
    let artist: string = '';
    let multi: boolean = false;
    for (let j = 0; j < group.songs.length; j++) {
      const name: string = group.songs[j].artist.length > 0 ? group.songs[j].artist : UNKNOWN_ARTIST;
      if (artist.length === 0) {
        artist = name;
      } else if (artist !== name) {
        multi = true;
      }
    }
    group.subtitle = multi ? I18n.t('multiple_artists') : I18n.displayArtist(artist);
  }
}

/** 显示名拼音升序；无法生成拼音首字母的 # 组始终排在最后。 */
export function comparePinyinAsc(a: string, b: string): number {
  const initialA: string = PinyinHelper.initial(a);
  const initialB: string = PinyinHelper.initial(b);
  const hashOrder: number = hashLastOrder(initialA, initialB);
  if (hashOrder !== 0) {
    return hashOrder;
  }
  const latinA: string = PinyinHelper.latin(a);
  const latinB: string = PinyinHelper.latin(b);
  const result: number = latinA.localeCompare(latinB);
  return result !== 0 ? result : a.localeCompare(b, 'zh-Hans-CN');
}

/** 分组排序键：先一次性生成拼音，避免比较器内重复转换。 */
class NightSeaSongGroupSortEntry {
  group: SongGroup;
  initial: string;
  latin: string;
  title: string;

  constructor(group: SongGroup, initial: string, latin: string, title: string) {
    this.group = group;
    this.initial = initial;
    this.latin = latin;
    this.title = title;
  }
}

function sortGroups(groups: SongGroup[], mode: number, ascending: boolean): void {
  if (mode === LibraryView.SONGS) {
    groups.sort((a: SongGroup, b: SongGroup) => {
      const hashOrder: number = hashLastOrder(a.key, b.key);
      if (hashOrder !== 0) {
        return hashOrder;
      }
      return a.key.localeCompare(b.key);
    });
    if (!ascending) {
      // 仅歌曲首字母分组保留方向反转；# 组反转后回到最前。
      groups.reverse();
    }
    return;
  }
  // 歌手/专辑/文件夹按显示名拼音排序；# 组始终保持最后。
  const entries: NightSeaSongGroupSortEntry[] = [];
  for (let i = 0; i < groups.length; i++) {
    const title: string = groups[i].title;
    entries.push(new NightSeaSongGroupSortEntry(groups[i], PinyinHelper.initial(title),
      PinyinHelper.latin(title), title));
  }
  entries.sort((a: NightSeaSongGroupSortEntry, b: NightSeaSongGroupSortEntry) => {
    const hashOrder: number = hashLastOrder(a.initial, b.initial);
    if (hashOrder !== 0) {
      return hashOrder;
    }
    const result: number = a.latin.localeCompare(b.latin);
    const ordered: number = result !== 0 ? result : a.title.localeCompare(b.title, 'zh-Hans-CN');
    return ascending ? ordered : -ordered;
  });
  for (let i = 0; i < entries.length; i++) {
    groups[i] = entries[i].group;
  }
}

/** 分组 key 为完整名称、需要按名称首字母定位的分类。 */
export function isInitialGroupedMode(mode: number): boolean {
  return mode === LibraryView.FOLDERS || mode === LibraryView.ARTISTS ||
    mode === LibraryView.ALBUMS || mode === LibraryView.NAS;
}

export function flattenSongGroups(groups: SongGroup[]): Song[] {
  const songs: Song[] = [];
  for (let i = 0; i < groups.length; i++) {
    const groupSongs: Song[] = groups[i].songs;
    for (let j = 0; j < groupSongs.length; j++) {
      songs.push(groupSongs[j]);
    }
  }
  return songs;
}
