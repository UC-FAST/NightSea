import { Song, SongSortMode } from '../../model/Song';
import { Playlist } from '../../model/Playlist';
import { LibraryView, SongGroup, SongSourceFilter } from '../../common/library/LibraryTypes';
import { filterUnblockedSongs, groupSongs } from '../../common/library/LibraryData';
import { rankSongsBySearch } from '../../common/library/SongSearch';
import { initialLettersFromGroups, playlistInitialLetters } from '../../common/library/LibraryIndexLetters';
import { INDEX_MIN_GROUPS } from '../../common/library/LibraryConstants';
import { PinyinHelper } from '../../common/PinyinHelper';
import { songMatchesSource } from './LibrarySourceFilter';

export interface IndexListHost {
  getSongs: () => Song[];
  getBlocklistIds: () => string[];
  getVisiblePlaylists: () => Playlist[];
  getPlaylistSongs: (playlistId: string) => Song[];
  getAppliedSearchText: () => string;
  getViewMode: () => number;
  getSourceFilter: () => number;
  isCloudLibraryAvailable: () => boolean;
  getSortMode: () => SongSortMode;
  getSortAscending: () => boolean;
  getGroupSortAscending: (mode: number) => boolean;
  getCoverVersion: () => number;
  getNasGroups: () => SongGroup[];
  isDetailView: (mode: number) => boolean;
  isGroupDetail: (mode: number) => boolean;
}

/**
 * 歌曲/分组列表的筛选、分组、索引与播放全部派生。
 *
 * 不再持有任何字符串缓存键：每次从 @Trace 数据即时计算，
 * 由 Index 在 build 中按当前状态即时派生。
 */
export class IndexListPresenter {
  private host: IndexListHost;
  private songFlatIndex: Map<string, number> = new Map<string, number>();

  constructor(host: IndexListHost) {
    this.host = host;
  }

  filteredSongs(mode: number): Song[] {
    return this.songsForMode(mode, true);
  }

  /** 云同步关闭/未登录时隐藏 cloudOnly；按页面分类应用来源筛选并保持原顺序。 */
  private visibleSongs(base: Song[], mode: number, applySource: boolean): Song[] {
    // 云同步关闭/未登录时按本地模式统一隐藏 cloudOnly（含分组根列表）。
    if (!this.host.isCloudLibraryAvailable()) {
      return base.filter((song: Song): boolean => !song.cloudOnly);
    }
    if (!applySource || !this.modeAppliesSourceFilter(mode)) {
      return base;
    }
    return this.applySourceFilter(base);
  }

  private songsForMode(mode: number, applySource: boolean): Song[] {
    const base: Song[] = filterUnblockedSongs(this.host.getSongs(), this.host.getAppliedSearchText(),
      this.host.getBlocklistIds());
    return this.visibleSongs(base, mode, applySource);
  }

  /** 搜索时的歌曲根列表：先按屏蔽/可见性过滤，再按相关度稳定排序。 */
  private rankedSongsForMode(mode: number, applySource: boolean): Song[] {
    const unblocked: Song[] = filterUnblockedSongs(this.host.getSongs(), '', this.host.getBlocklistIds());
    const visible: Song[] = this.visibleSongs(unblocked, mode, applySource);
    return rankSongsBySearch(visible, PinyinHelper.normalizeQuery(this.host.getAppliedSearchText()));
  }

  /** 歌曲根页与专辑/歌手/文件夹根分类按来源筛选；歌单与 NAS 不适用歌曲来源。 */
  private modeAppliesSourceFilter(mode: number): boolean {
    return mode === LibraryView.SONGS || mode === LibraryView.ARTISTS ||
      mode === LibraryView.ALBUMS || mode === LibraryView.FOLDERS;
  }

  private applySourceFilter(songs: Song[]): Song[] {
    if (!this.host.isCloudLibraryAvailable() ||
      this.host.getSourceFilter() === SongSourceFilter.ALL) {
      return songs;
    }
    const sourceFilter: number = this.host.getSourceFilter();
    return songs.filter((song: Song) => songMatchesSource(song, sourceFilter));
  }

  buildGroups(mode: number, applySource: boolean = true): SongGroup[] {
    if (mode === LibraryView.NAS) {
      return this.host.getNasGroups();
    }
    this.noteGroupCoverDependency(mode);
    if (mode === LibraryView.SONGS && this.isSearching()) {
      const group: SongGroup = new SongGroup();
      group.songs = this.rankedSongsForMode(mode, applySource);
      return [group];
    }
    const ascending: boolean = this.isGroupListMode(mode) && !this.host.isGroupDetail(mode)
      ? this.host.getGroupSortAscending(mode)
      : this.host.getSortAscending();
    return groupSongs(this.songsForMode(mode, applySource), mode, this.host.getSortMode(), ascending);
  }

  /** 分类根列表的分组封面来自歌曲；歌曲页不依赖封面版本（云封面分批恢复不触发全库重算）。 */
  private noteGroupCoverDependency(mode: number): void {
    if (!this.isGroupListMode(mode)) {
      return;
    }
    this.host.getCoverVersion();
  }

  private isGroupListMode(mode: number): boolean {
    return mode === LibraryView.ARTISTS || mode === LibraryView.ALBUMS ||
      mode === LibraryView.FOLDERS || mode === LibraryView.NAS;
  }

  private isSearching(): boolean {
    return this.host.getAppliedSearchText().trim().length > 0;
  }

  /** 歌曲页按分组顺序铺平后的完整列表，同时重建 id→下标索引。 */
  gridSongs(): Song[] {
    const groups: SongGroup[] = this.buildGroups(LibraryView.SONGS);
    const songs: Song[] = [];
    this.songFlatIndex.clear();
    for (let i = 0; i < groups.length; i++) {
      const groupSongsOfGroup: Song[] = groups[i].songs;
      for (let j = 0; j < groupSongsOfGroup.length; j++) {
        this.songFlatIndex.set(groupSongsOfGroup[j].id, songs.length);
        songs.push(groupSongsOfGroup[j]);
      }
    }
    return songs;
  }

  flattenedIndexOf(songId: string): number {
    if (this.songFlatIndex.size === 0) {
      this.gridSongs();
    }
    const index: number | undefined = this.songFlatIndex.get(songId);
    return index !== undefined ? index : -1;
  }

  indexLetters(mode: number): string[] {
    if (this.isSearching() || this.host.isDetailView(mode)) {
      return [];
    }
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
      return this.gridSongs();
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
    const mode: number = this.host.getViewMode();
    if (mode === LibraryView.PLAYLISTS) {
      const seen: Set<string> = new Set<string>();
      const lists: Playlist[] = this.host.getVisiblePlaylists();
      for (let i = 0; i < lists.length; i++) {
        const songs: Song[] = this.host.getPlaylistSongs(lists[i].id);
        for (let j = 0; j < songs.length; j++) {
          seen.add(songs[j].id);
        }
      }
      return seen.size;
    }
    if (mode === LibraryView.NAS) {
      const groups: SongGroup[] = this.host.getNasGroups();
      let total: number = 0;
      for (let i = 0; i < groups.length; i++) {
        total += groups[i].songs.length;
      }
      return total;
    }
    return this.filteredSongs(mode).length;
  }
}
