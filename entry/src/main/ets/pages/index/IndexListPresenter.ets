import { Song, SongSortMode } from '../../model/Song';
import { Playlist } from '../../model/Playlist';
import { LibraryView, SongGroup, SongSourceFilter } from '../../common/library/LibraryTypes';
import {
  filterSongs,
  groupSongs
} from '../../common/library/LibraryData';
import {
  initialLettersFromGroups,
  playlistInitialLetters
} from '../../common/library/LibraryIndexLetters';
import { INDEX_MIN_GROUPS } from '../../common/library/LibraryConstants';
import { songMatchesSource } from './LibrarySourceFilter';
import { LibraryListModel } from './LibraryListModel';

export interface IndexListHost {
  getLanguageVersion: () => number;
  getLibraryVersion: () => number;
  getLibraryVersionMirror: () => number;
  getBlockedVersion: () => number;
  getBlockedVersionMirror: () => number;
  getStatsVersion: () => number;
  getPlaylistVersion: () => number;
  getCoverVersion: () => number;
  getSongCount: () => number;
  getAppliedSearchText: () => string;
  getViewMode: () => number;
  getSourceFilter: () => number;
  isCloudSourceFilterAvailable: () => boolean;
  getSortMode: () => SongSortMode;
  getSortAscending: () => boolean;
  getGroupSortAscending: () => boolean;
  getSongs: () => Song[];
  getBlockedIds: () => string[];
  getVisiblePlaylists: () => Playlist[];
  getDisplayedSongs: () => Song[];
  getPlaylistSongs: (playlistId: string) => Song[];
  isDetailView: (mode: number) => boolean;
  isGroupDetail: (mode: number) => boolean;
}

/** 歌曲/分组列表的筛选、分组、索引与播放全部派生缓存。 */
export class IndexListPresenter {
  private host: IndexListHost;
  private listModel: LibraryListModel = new LibraryListModel();
  private indexLettersCache: string[][] = [[], [], [], [], []];
  private indexLettersKeys: string[] = ['', '', '', '', ''];
  private flattenedSongs: Song[] = [];
  private flattenedSongsKey: string = '';
  private songFlatIndex: Map<string, number> = new Map<string, number>();
  private playAllCountKey: string = '';
  private playAllCount: number = 0;

  constructor(host: IndexListHost) {
    this.host = host;
  }

  /** 列表缓存键：只有影响筛选/分组/封面的状态变化时才重算。*/
  listCacheKey(mode: number): string {
    return LibraryListModel.buildKey(this.host.getLanguageVersion(), this.host.getLibraryVersion(),
      this.host.getSongCount(), this.host.getAppliedSearchText(), mode,
      this.host.getSourceFilter(), this.host.isCloudSourceFilterAvailable(),
      this.host.getSortMode(), this.host.getSortAscending(), this.host.getStatsVersion(),
      this.host.getBlockedVersion(), this.host.getPlaylistVersion(), this.host.getCoverVersion(),
      this.cacheKeyNeedsCover(mode)) +
      `|${this.host.getGroupSortAscending()}`;
  }

  /** 分类根列表（文件夹/歌手/专辑）的分组封面依赖 coverVersion；歌曲页与详情页不依赖。*/
  private cacheKeyNeedsCover(mode: number): boolean {
    return LibraryListModel.needsCoverInKey(mode, this.host.isDetailView(mode));
  }

  sourceDataKey(mode: number): string {
    return `${this.host.getLanguageVersion()}|${this.host.getLibraryVersion()}|` +
      `${this.host.getSongCount()}|${this.host.getAppliedSearchText()}|${mode}|` +
      `${this.host.getSourceFilter()}|${this.host.isCloudSourceFilterAvailable()}|` +
      `${this.host.getSortMode()}|${this.host.getSortAscending()}|` +
      `${this.host.getStatsVersion()}|${this.host.getBlockedVersion()}|` +
      `${this.host.getGroupSortAscending()}`;
  }

  filteredSongs(mode: number): Song[] {
    // 读取曲库/屏蔽版本镜像建立 UI 依赖：同步、屏蔽、恢复后空态、计数与列表需要跟随重建。
    if (this.host.getLibraryVersionMirror() < 0 || this.host.getBlockedVersionMirror() < 0) {
      return [];
    }
    return this.listModel.songs(mode, this.listCacheKey(mode), () => this.computeFilteredSongs(mode));
  }

  private computeFilteredSongs(mode: number): Song[] {
    const base: Song[] = filterSongs(this.host.getSongs(), this.host.getAppliedSearchText(),
      this.host.getBlockedIds());
    // 云同步关闭/未登录时按本地模式统一隐藏 cloudOnly（含分组根列表）。
    if (!this.host.isCloudSourceFilterAvailable()) {
      return base.filter((song: Song): boolean => !song.cloudOnly);
    }
    // 根分类不按来源过滤，避免文件夹/歌手/专辑因筛选整体消失。
    return mode === LibraryView.SONGS ? this.applySourceFilter(base) : base;
  }

  private applySourceFilter(songs: Song[]): Song[] {
    if (!this.host.isCloudSourceFilterAvailable() ||
      this.host.getSourceFilter() === SongSourceFilter.ALL) {
      return songs;
    }
    const sourceFilter: number = this.host.getSourceFilter();
    return songs.filter((song: Song) => songMatchesSource(song, sourceFilter));
  }

  buildGroups(mode: number): SongGroup[] {
    return this.listModel.groups(mode, this.listCacheKey(mode), () => this.computeGroups(mode));
  }

  private computeGroups(mode: number): SongGroup[] {
    const ascending: boolean = this.isGroupListMode(mode) && !this.host.isGroupDetail(mode)
      ? this.host.getGroupSortAscending()
      : this.host.getSortAscending();
    return groupSongs(this.filteredSongs(mode), mode, this.host.getSortMode(), ascending);
  }

  private isGroupListMode(mode: number): boolean {
    return mode === LibraryView.ARTISTS || mode === LibraryView.ALBUMS ||
      mode === LibraryView.FOLDERS;
  }

  private isSearching(): boolean {
    return this.host.getAppliedSearchText().trim().length > 0;
  }

  gridSongs(): Song[] {
    const key: string = this.listCacheKey(LibraryView.SONGS);
    if (key !== this.flattenedSongsKey) {
      this.flattenedSongsKey = key;
      const groups: SongGroup[] = this.buildGroups(LibraryView.SONGS);
      const songs: Song[] = [];
      this.songFlatIndex.clear();
      for (let i = 0; i < groups.length; i++) {
        const groupSongs: Song[] = groups[i].songs;
        for (let j = 0; j < groupSongs.length; j++) {
          this.songFlatIndex.set(groupSongs[j].id, songs.length);
          songs.push(groupSongs[j]);
        }
      }
      this.flattenedSongs = songs;
    }
    return this.flattenedSongs;
  }

  flattenedIndexOf(songId: string): number {
    const index: number | undefined = this.songFlatIndex.get(songId);
    return index !== undefined ? index : -1;
  }

  indexLetters(mode: number): string[] {
    if (this.isSearching() || this.host.isDetailView(mode)) {
      return [];
    }
    const cacheKey: string = this.listCacheKey(mode);
    if (cacheKey === this.indexLettersKeys[mode]) {
      return this.indexLettersCache[mode];
    }
    const letters: string[] = this.computeIndexLetters(mode);
    this.indexLettersKeys[mode] = cacheKey;
    this.indexLettersCache[mode] = letters;
    return letters;
  }

  private computeIndexLetters(mode: number): string[] {
    if (mode === LibraryView.PLAYLISTS) {
      const lists: Playlist[] = this.host.getVisiblePlaylists();
      if (lists.length < INDEX_MIN_GROUPS) {
        return [];
      }
      const playlistLetters: string[] = playlistInitialLetters(lists);
      return playlistLetters.length >= 2 ? playlistLetters : [];
    }
    // 歌曲页只有按歌名排序时才会按首字母分组。
    if (mode === LibraryView.SONGS && this.host.getSortMode() !== SongSortMode.TITLE) {
      return [];
    }
    const groups: SongGroup[] = this.buildGroups(mode);
    if (groups.length < INDEX_MIN_GROUPS) {
      return [];
    }
    const letters: string[] = initialLettersFromGroups(groups, mode !== LibraryView.SONGS);
    return letters.length >= 2 ? letters : [];
  }

  playAllSongsForView(): Song[] {
    const mode: number = this.host.getViewMode();
    if (mode === LibraryView.SONGS) {
      const displayed: Song[] = this.host.getDisplayedSongs();
      return displayed.length > 0 ? displayed : this.gridSongs();
    }
    if (mode === LibraryView.PLAYLISTS) {
      return this.playAllSongsForPlaylists();
    }
    const groups: SongGroup[] = this.buildGroups(mode);
    const songs: Song[] = [];
    for (let i = 0; i < groups.length; i++) {
      for (let j = 0; j < groups[i].songs.length; j++) {
        songs.push(groups[i].songs[j]);
      }
    }
    return songs;
  }

  private playAllSongsForPlaylists(): Song[] {
    const result: Song[] = [];
    const seen: Set<string> = new Set<string>();
    const lists: Playlist[] = this.host.getVisiblePlaylists();
    for (let i = 0; i < lists.length; i++) {
      const songs: Song[] = this.host.getPlaylistSongs(lists[i].id);
      for (let j = 0; j < songs.length; j++) {
        if (!seen.has(songs[j].id)) {
          seen.add(songs[j].id);
          result.push(songs[j]);
        }
      }
    }
    return result;
  }

  playAllCountForView(): number {
    // 读取曲库/屏蔽版本镜像建立 UI 依赖：导入、同步、屏蔽、恢复后「播放全部」计数必定重算。
    const key: string = `${this.host.getViewMode()}|${this.host.getLibraryVersionMirror()}|` +
      `${this.host.getBlockedVersionMirror()}|${this.listCacheKey(this.host.getViewMode())}`;
    if (key === this.playAllCountKey) {
      return this.playAllCount;
    }
    this.playAllCountKey = key;
    this.playAllCount = this.playAllSongsForView().length;
    return this.playAllCount;
  }

  invalidate(): void {
    this.listModel.invalidate();
  }
}
