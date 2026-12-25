import { Song, SongSortMode, sortModeFromNumber } from '../../model/Song';
import { FAVORITE_PLAYLIST_ID, Playlist } from '../../model/Playlist';
import { LibraryView, SongGroup } from '../../common/library/LibraryTypes';
import { comparePinyinAsc } from '../../common/library/LibraryData';
import { rankSongsBySearch } from '../../common/library/SongSearch';
import { computeDetailIndex } from '../../common/library/LibraryIndexLetters';
import { INDEX_MIN_GROUPS } from '../../common/library/LibraryConstants';
import { I18n } from '../../common/I18n';
import { PinyinHelper } from '../../common/PinyinHelper';
import { firstAvailableCoverPath } from '../../common/CoverSelection';
import { PlaylistSummary } from './PlaylistSummary';
import { DetailSongsSnapshot } from './DetailViewData';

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
  getBlocklistIds: () => string[];
  getCoverVersion: () => number;
  getLanguageVersion: () => number;
  applySourceFilter: (songs: Song[]) => Song[];
  sortSongList: (songs: Song[], mode: SongSortMode, ascending: boolean, pageMode: number) => Song[];
}

/**
 * 二级页歌曲派生与歌单列表派生。
 *
 * 不再持有任何字符串缓存键与摘要缓存：每次即时计算，
 * 由 Index 在 build 中按当前状态即时派生。
 */
export class IndexDetailPresenter {
  private host: IndexDetailHost;

  constructor(host: IndexDetailHost) {
    this.host = host;
  }

  /** 二级页搜索过滤后的歌曲（未按来源过滤/排序）。 */
  private searchBaseSongs(mode: number): Song[] {
    // 读取歌单/曲库/屏蔽版本建立 UI 依赖：成员变化、删除歌曲后详情立即重算。
    this.host.getPlaylistVersion();
    this.host.getLibraryVersion();
    this.host.getBlocklistIds();
    let songs: Song[] = [];
    if (this.host.isPlaylistDetail(mode)) {
      songs = this.host.getPlaylistSongs(this.host.getSelectedPlaylistId());
    } else {
      const group: SongGroup | undefined = this.host.getCurrentGroup(mode);
      songs = group !== undefined ? group.songs : [];
    }
    // 歌单与歌手/专辑/文件夹二级页使用同一套搜索匹配规则；搜索时直接按相关度排序。
    if (this.isSearching()) {
      const query: string = PinyinHelper.normalizeQuery(this.host.getAppliedSearchText());
      return rankSongsBySearch(songs, query);
    }
    return songs;
  }

  /** 来源过滤 + 按有效排序返回二级页显示歌曲；搜索时保留相关度顺序。 */
  private displaySongsFromBase(mode: number, base: Song[], applySource: boolean): Song[] {
    let songs: Song[] = base;
    if (applySource && mode !== LibraryView.NAS) {
      songs = this.host.applySourceFilter(songs);
    }
    if (this.isSearching()) {
      return songs;
    }
    return this.host.sortSongList(songs, this.effectiveSortMode(mode),
      this.effectiveSortAscending(mode), mode);
  }

  /** 二级页歌曲：必须按页面 mode 计算，避免非激活页用当前 viewMode 取到错误分组。*/
  detailSongs(mode: number, applySource: boolean): Song[] {
    return this.displaySongsFromBase(mode, this.searchBaseSongs(mode), applySource);
  }

  /** 一次渲染只算一次：搜索、来源、排序、字母都由同一份 base 派生。 */
  detailSnapshot(mode: number): DetailSongsSnapshot {
    const snapshot: DetailSongsSnapshot = new DetailSongsSnapshot();
    if (mode < 0) {
      return snapshot;
    }
    const base: Song[] = this.searchBaseSongs(mode);
    snapshot.hasSongsNoSource = base.length > 0;
    const displaySongs: Song[] = this.displaySongsFromBase(mode, base, true);
    snapshot.songCount = displaySongs.length;
    if (this.isDetailView(mode) && !this.isSearching() &&
      this.effectiveSortMode(mode) === SongSortMode.TITLE) {
      snapshot.letters = computeDetailIndex(displaySongs, INDEX_MIN_GROUPS).letters;
    }
    return snapshot;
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
    const displayNames: Map<Playlist, string> = new Map<Playlist, string>();
    for (let i = 0; i < rest.length; i++) {
      displayNames.set(rest[i], I18n.displayPlaylistName(rest[i]));
    }
    rest.sort((a: Playlist, b: Playlist) => {
      let result: number = 0;
      if (byCreated) {
        result = a.createdAt - b.createdAt;
      }
      if (result === 0) {
        const nameA: string | undefined = displayNames.get(a);
        const nameB: string | undefined = displayNames.get(b);
        result = comparePinyinAsc(nameA !== undefined ? nameA : '', nameB !== undefined ? nameB : '');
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
    const query: string = PinyinHelper.normalizeQuery(this.host.getAppliedSearchText());
    return this.sortPlaylistsForDisplay(all.filter((playlist: Playlist) =>
      PinyinHelper.matchesNormalized(I18n.displayPlaylistName(playlist), query) ||
      PinyinHelper.matchesNormalized(playlist.name, query)));
  }

  playlistsEmptyForUi(): boolean {
    return this.host.getPlaylists().length === 0;
  }

  visiblePlaylistsEmptyForUi(): boolean {
    return this.visiblePlaylists().length === 0;
  }

  /** 单个歌单的数量与封面摘要：由行组件按需调用一次。 */
  playlistSummary(playlist: Playlist): PlaylistSummary {
    // 成员/屏蔽/曲库/封面版本变化时重建摘要。
    this.host.getPlaylistVersion();
    this.host.getBlocklistIds();
    this.host.getLibraryVersion();
    this.host.getCoverVersion();
    const songs: Song[] = this.host.getPlaylistSongs(playlist.id);
    const summary: PlaylistSummary = new PlaylistSummary();
    summary.count = songs.length;
    summary.cover = playlist.id === FAVORITE_PLAYLIST_ID ? '' : firstAvailableCoverPath(songs);
    return summary;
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
