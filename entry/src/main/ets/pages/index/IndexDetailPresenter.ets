import { Song, SongSortMode, sortModeFromNumber } from '../../model/Song';
import { FAVORITE_PLAYLIST_ID, Playlist } from '../../model/Playlist';
import { LibraryView, SongGroup } from '../../common/library/LibraryTypes';
import { comparePinyinAsc, matchesSongQuery } from '../../common/library/LibraryData';
import { computeDetailIndex } from '../../common/library/LibraryIndexLetters';
import { INDEX_MIN_GROUPS } from '../../common/library/LibraryConstants';
import { I18n } from '../../common/I18n';
import { PinyinHelper } from '../../common/PinyinHelper';
import { firstCoverPath } from '../../common/CoverUtil';
import { NightSeaPlaylistSummary } from './PlaylistSummaryCache';

export interface IndexDetailHost {
  getSelectedPlaylistId: () => string;
  getSelectedGroupKey: (mode: number) => string;
  getDetailSortMode: (mode: number) => number;
  getDetailSortAscending: (mode: number) => boolean;
  getLibrarySortMode: () => SongSortMode;
  getLibrarySortAscending: () => boolean;
  getAppliedSearchText: () => string;
  getPlaylists: () => Playlist[];
  getPlaylistSongs: (playlistId: string) => Song[];
  getCurrentGroup: (mode: number) => SongGroup | undefined;
  isPlaylistDetail: (mode: number) => boolean;
  getPlaylistSortMode: () => number;
  getPlaylistSortAscending: () => boolean;
  getPlaylistVersion: () => number;
  getLibraryVersion: () => number;
  getBlockedIds: () => string[];
  getCoverVersion: () => number;
  getLanguageVersion: () => number;
  applySourceFilter: (songs: Song[]) => Song[];
  sortSongList: (songs: Song[], mode: SongSortMode, ascending: boolean) => Song[];
}

/**
 * 二级页歌曲派生与歌单列表派生。
 *
 * 不再持有任何字符串缓存键与摘要缓存：每次即时计算，
 * 由 Index 的 @Computed 负责缓存计算结果。
 */
export class IndexDetailPresenter {
  private host: IndexDetailHost;

  constructor(host: IndexDetailHost) {
    this.host = host;
  }

  /** 二级页歌曲：必须按页面 mode 计算，避免非激活页用当前 viewMode 取到错误分组。*/
  detailSongs(mode: number, applySource: boolean): Song[] {
    // 读取歌单/曲库/屏蔽版本建立 UI 依赖：成员变化、删除歌曲后详情立即重算。
    this.host.getPlaylistVersion();
    this.host.getLibraryVersion();
    this.host.getBlockedIds();
    let songs: Song[] = [];
    if (this.host.isPlaylistDetail(mode)) {
      songs = this.host.getPlaylistSongs(this.host.getSelectedPlaylistId());
    } else {
      const group: SongGroup | undefined = this.host.getCurrentGroup(mode);
      songs = group !== undefined ? group.songs : [];
    }
    // 歌单与歌手/专辑/文件夹二级页使用同一套搜索匹配规则。
    if (this.isSearching()) {
      const query: string = this.host.getAppliedSearchText();
      songs = songs.filter((song: Song): boolean => matchesSongQuery(song, query));
    }
    if (applySource && mode !== LibraryView.NAS) {
      songs = this.host.applySourceFilter(songs);
    }
    return this.host.sortSongList(songs, this.effectiveSortMode(mode),
      this.effectiveSortAscending(mode));
  }

  detailSongCountForUi(mode: number): number {
    if (mode < 0) {
      return 0;
    }
    return this.detailSongs(mode, true).length;
  }

  detailHasSongsNoSourceForUi(mode: number): boolean {
    if (mode < 0) {
      return false;
    }
    return this.detailSongs(mode, false).length > 0;
  }

  /** 二级页首字母：按当前有效排序（局部优先，否则曲库）；仅歌名排序时显示，避免同字母歌曲不连续。*/
  detailIndexLetters(mode: number, displaySongs?: Song[]): string[] {
    if (!this.isDetailView(mode) || this.isSearching()) {
      return [];
    }
    if (this.effectiveSortMode(mode) !== SongSortMode.TITLE) {
      return [];
    }
    const songs: Song[] = displaySongs !== undefined ? displaySongs : this.detailSongs(mode, true);
    return computeDetailIndex(songs, INDEX_MIN_GROUPS).letters;
  }

  detailLetterFirstIndex(mode: number, letter: string, displaySongs?: Song[]): number {
    if (!this.isDetailView(mode) || this.isSearching()) {
      return -1;
    }
    if (this.effectiveSortMode(mode) !== SongSortMode.TITLE) {
      return -1;
    }
    const songs: Song[] = displaySongs !== undefined ? displaySongs : this.detailSongs(mode, true);
    const result = computeDetailIndex(songs, INDEX_MIN_GROUPS);
    const target: number | undefined = result.firstIndex.get(letter);
    return target !== undefined ? target : -1;
  }

  private effectiveSortMode(mode: number): SongSortMode {
    const local: number = this.host.getDetailSortMode(mode);
    return local >= 0 ? sortModeFromNumber(local) : this.host.getLibrarySortMode();
  }

  private effectiveSortAscending(mode: number): boolean {
    const local: number = this.host.getDetailSortMode(mode);
    return local >= 0 ? this.host.getDetailSortAscending(mode) : this.host.getLibrarySortAscending();
  }

  /** 我的收藏固定第一，其余按名称拼音升序；仅改变显示顺序，不影响持久化。*/
  private sortPlaylistsForDisplay(list: Playlist[]): Playlist[] {
    const pinned: Playlist[] = [];
    const rest: Playlist[] = [];
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === FAVORITE_PLAYLIST_ID) {
        pinned.push(list[i]);
      } else {
        rest.push(list[i]);
      }
    }
    const ascending: boolean = this.host.getPlaylistSortAscending();
    const byCreated: boolean = this.host.getPlaylistSortMode() === 1;
    rest.sort((a: Playlist, b: Playlist) => {
      let result: number = 0;
      if (byCreated) {
        result = a.createdAt - b.createdAt;
      }
      if (result === 0) {
        result = comparePinyinAsc(I18n.displayPlaylistName(a), I18n.displayPlaylistName(b));
      }
      return ascending ? result : -result;
    });
    return pinned.concat(rest);
  }

  visiblePlaylists(): Playlist[] {
    // 歌单改名/排序/语言变化时重建；读取版本建立 UI 依赖。
    this.host.getPlaylistVersion();
    this.host.getLanguageVersion();
    const all: Playlist[] = this.host.getPlaylists();
    if (!this.isSearching()) {
      return this.sortPlaylistsForDisplay(all);
    }
    const query: string = this.host.getAppliedSearchText().trim();
    return this.sortPlaylistsForDisplay(all.filter((playlist: Playlist) =>
      PinyinHelper.matches(I18n.displayPlaylistName(playlist), query) ||
      PinyinHelper.matches(playlist.name, query)));
  }

  playlistsEmptyForUi(): boolean {
    return this.host.getPlaylists().length === 0;
  }

  visiblePlaylistsEmptyForUi(): boolean {
    return this.visiblePlaylists().length === 0;
  }

  /** 歌单行数量与封面摘要：一次性按全部歌单计算，供 Index 的 @Computed 缓存。*/
  playlistSummaries(): Map<string, NightSeaPlaylistSummary> {
    // 成员/屏蔽/曲库/封面版本变化时重建摘要。
    this.host.getPlaylistVersion();
    this.host.getBlockedIds();
    this.host.getLibraryVersion();
    this.host.getCoverVersion();
    const result: Map<string, NightSeaPlaylistSummary> = new Map<string, NightSeaPlaylistSummary>();
    const playlists: Playlist[] = this.host.getPlaylists();
    for (let i = 0; i < playlists.length; i++) {
      const playlist: Playlist = playlists[i];
      const songs: Song[] = this.host.getPlaylistSongs(playlist.id);
      const summary: NightSeaPlaylistSummary = new NightSeaPlaylistSummary();
      summary.count = songs.length;
      summary.cover = playlist.id === FAVORITE_PLAYLIST_ID ? '' : firstCoverPath(songs);
      result.set(playlist.id, summary);
    }
    return result;
  }

  private isGroupDetail(mode: number): boolean {
    return this.isGroupListMode(mode) && this.host.getSelectedGroupKey(mode).length > 0;
  }

  private isGroupListMode(mode: number): boolean {
    return mode === LibraryView.ARTISTS || mode === LibraryView.ALBUMS ||
      mode === LibraryView.FOLDERS || mode === LibraryView.NAS;
  }

  private isDetailView(mode: number): boolean {
    return this.host.isPlaylistDetail(mode) || this.isGroupDetail(mode);
  }

  private isSearching(): boolean {
    return this.host.getAppliedSearchText().trim().length > 0;
  }
}
