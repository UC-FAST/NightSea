import { Playlist, FAVORITE_PLAYLIST_ID } from '../../model/Playlist';
import { Song } from '../../model/Song';
import { SongGroup } from './LibraryTypes';
import { PinyinHelper } from '../../common/PinyinHelper';
import { I18n } from '../../common/I18n';

/** 去重并按 A–Z 排序，'#' 始终排在最后。 */
export function sortInitialLetters(letters: Set<string>): string[] {
  const list: string[] = [];
  letters.forEach((letter: string) => {
    if (letter.length > 0) {
      list.push(letter);
    }
  });
  list.sort((a: string, b: string) => {
    if (a === '#') {
      return 1;
    }
    if (b === '#') {
      return -1;
    }
    return a.localeCompare(b);
  });
  return list;
}

/** 按实际分组生成首字母；歌曲页用分组 key，其余分类用标题拼音首字母。 */
export function initialLettersFromGroups(groups: SongGroup[], useTitle: boolean): string[] {
  const letters: Set<string> = new Set<string>();
  for (let i = 0; i < groups.length; i++) {
    const letter: string = useTitle ? PinyinHelper.initial(groups[i].title) : groups[i].key;
    if (letter.length > 0) {
      letters.add(letter);
    }
  }
  return sortInitialLetters(letters);
}

/** 歌单页首字母：排除置顶的「我的收藏」，按显示名称生成。 */
export function playlistInitialLetters(items: Playlist[]): string[] {
  const letters: Set<string> = new Set<string>();
  for (let i = 0; i < items.length; i++) {
    if (items[i].id === FAVORITE_PLAYLIST_ID) {
      continue;
    }
    letters.add(PinyinHelper.initial(I18n.displayPlaylistName(items[i])));
  }
  return sortInitialLetters(letters);
}

export class DetailIndexResult {
  letters: string[] = [];
  firstIndex: Map<string, number> = new Map<string, number>();
}

/** 二级页首字母：按歌名拼音生成，并缓存每个字母首次出现的下标。 */
export function computeDetailIndex(songs: Song[], minGroups: number): DetailIndexResult {
  const result: DetailIndexResult = new DetailIndexResult();
  const letters: Set<string> = new Set<string>();
  if (songs.length >= minGroups) {
    for (let i = 0; i < songs.length; i++) {
      const letter: string = PinyinHelper.initial(songs[i].title);
      if (letter.length > 0) {
        letters.add(letter);
        if (!result.firstIndex.has(letter)) {
          result.firstIndex.set(letter, i);
        }
      }
    }
  }
  const list: string[] = sortInitialLetters(letters);
  result.letters = list.length >= 2 ? list : [];
  return result;
}
