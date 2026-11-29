import { Song } from '../../model/Song';
import { LibraryView, SongGroup } from '../../common/library/LibraryTypes';

/** 曲库列表按分类缓存筛选结果与分组，键变化时重算。 */
export class LibraryListModel {
  /** 分类根列表（文件夹/歌手/专辑）的分组封面依赖封面版本。 */
  static needsCoverInKey(mode: number, isDetail: boolean): boolean {
    if (isDetail) {
      return false;
    }
    return mode === LibraryView.FOLDERS || mode === LibraryView.ARTISTS || mode === LibraryView.ALBUMS;
  }

  static buildKey(languageVersion: number, libraryVersion: number, songCount: number,
    search: string, mode: number, sourceFilter: number, cloudAvailable: boolean,
    sortMode: number, sortAscending: boolean, statsVersion: number, blockedVersion: number,
    playlistVersion: number, coverVersion: number, needsCover: boolean): string {
    let key: string = `${languageVersion}|${libraryVersion}|${songCount}|${search}|${mode}|` +
      `${sourceFilter}|${cloudAvailable}|${sortMode}|${sortAscending}|${blockedVersion}|${statsVersion}`;
    if (mode === LibraryView.PLAYLISTS) {
      key += `|${playlistVersion}`;
    }
    if (needsCover) {
      return `${key}|${coverVersion}`;
    }
    return key;
  }

  private cachedSongs: Song[][] = [[], [], [], [], []];
  private cachedGroups: SongGroup[][] = [[], [], [], [], []];
  private cachedSongsKey: string[] = ['', '', '', '', ''];
  private cachedGroupsKey: string[] = ['', '', '', '', ''];

  invalidate(): void {
    for (let i = 0; i < this.cachedSongsKey.length; i++) {
      this.cachedSongsKey[i] = '';
      this.cachedGroupsKey[i] = '';
    }
  }

  songs(mode: number, key: string, compute: () => Song[]): Song[] {
    if (key === this.cachedSongsKey[mode]) {
      return this.cachedSongs[mode];
    }
    const result: Song[] = compute();
    this.cachedSongs[mode] = result;
    this.cachedSongsKey[mode] = key;
    return result;
  }

  groups(mode: number, key: string, compute: () => SongGroup[]): SongGroup[] {
    if (key === this.cachedGroupsKey[mode]) {
      return this.cachedGroups[mode];
    }
    const groups: SongGroup[] = compute();
    this.cachedGroups[mode] = groups;
    this.cachedGroupsKey[mode] = key;
    return groups;
  }
}
