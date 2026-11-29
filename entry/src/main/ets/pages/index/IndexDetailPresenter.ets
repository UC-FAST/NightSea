import { Song, SongSortMode, sortModeFromNumber } from '../../model/Song';
import { FAVORITE_PLAYLIST_ID, Playlist } from '../../model/Playlist';
import { LibraryView, SongGroup } from '../../common/library/LibraryTypes';
import { comparePinyinAsc, matchesSongQuery } from '../../common/library/LibraryData';
import { computeDetailIndex } from '../../common/library/LibraryIndexLetters';
import { INDEX_MIN_GROUPS } from '../../common/library/LibraryConstants';
import { I18n } from '../../common/I18n';
import { PinyinHelper } from '../../common/PinyinHelper';
import { NightSeaPlaylistSummary, PlaylistSummaryCache } from './PlaylistSummaryCache';

export interface IndexDetailHost {
  getSourceDataKey: (mode: number) => string;
  getSelectedPlaylistId: () => string;
  getSelectedGroupKey: (mode: number) => string;
  getDetailSortMode: (mode: number) => number;
  getDetailSortAscending: (mode: number) => boolean;
  getPlaylistVersion: () => number;
  getPlaylistVersionMirror: () => number;
  getLibraryVersion: () => number;
  getLibraryVersionMirror: () => number;
  getBlockedVersion: () => number;
  getBlockedVersionMirror: () => number;
  getCoverVersion: () => number;
  getLanguageVersion: () => number;
  getPlaylistCoverVersion: () => number;
  getAppliedSearchText: () => string;
  getPlaylists: () => Playlist[];
  getPlaylistSongs: (playlistId: string) => Song[];
  getCurrentGroup: (mode: number) => SongGroup | undefined;
  isPlaylistDetail: (mode: number) => boolean;
  getPlaylistSortMode: () => number;
  getPlaylistSortAscending: () => boolean;
  isManageMode: () => boolean;
  applySourceFilter: (songs: Song[]) => Song[];
  sortSongList: (songs: Song[], mode: SongSortMode, ascending: boolean) => Song[];
}

/** 二级页歌曲派生与歌单列表派生缓存。 */
export class IndexDetailPresenter {
  private host: IndexDetailHost;
  private detailSourceKeys: string[] = ['', '', '', '', ''];
  private detailIndexKeys: string[] = ['', '', '', '', ''];
  private detailIndexCache: string[][] = [[], [], [], [], []];
  private detailLetterFirstIndexes: Map<string, number>[] = [
    new Map<string, number>(), new Map<string, number>(), new Map<string, number>(),
    new Map<string, number>(), new Map<string, number>()
  ];
  private detailCountKeys: string[] = ['', '', '', '', ''];
  private detailCounts: number[] = [0, 0, 0, 0, 0];
  private detailNoSourceCountKeys: string[] = ['', '', '', '', ''];
  private detailNoSourceCounts: number[] = [0, 0, 0, 0, 0];
  private visiblePlaylistsCache: Playlist[] = [];
  private visiblePlaylistsKey: string = '';
  private playlistSummaries: PlaylistSummaryCache = new PlaylistSummaryCache();

  constructor(host: IndexDetailHost) {
    this.host = host;
  }

  detailSourceDataKey(mode: number): string {
    let key: string = this.host.getSourceDataKey(mode) + '|' + this.host.getSelectedPlaylistId() + '|' +
      this.host.getSelectedGroupKey(mode) + '|' + this.host.getDetailSortMode(mode) + '|' +
      this.host.getDetailSortAscending(mode);
    if (this.host.isPlaylistDetail(mode)) {
      key += '|' + this.host.getPlaylistVersion();
    }
    return key;
  }

  shouldRefreshDetailSource(mode: number): boolean {
    const key: string = this.detailSourceDataKey(mode);
    if (key === this.detailSourceKeys[mode]) {
      return false;
    }
    this.detailSourceKeys[mode] = key;
    return true;
  }

  /** 二级页歌曲：必须按页面 mode 计算，避免非激活页用当前 viewMode 取到错误分组。*/
  detailSongs(mode: number, applySource: boolean): Song[] {
    let songs: Song[] = [];
    if (this.host.isPlaylistDetail(mode)) {
      songs = this.host.getPlaylistSongs(this.host.getSelectedPlaylistId());
      if (this.isSearching()) {
        songs = songs.filter((song: Song) => matchesSongQuery(song, this.host.getAppliedSearchText()));
      }
    } else {
      const group: SongGroup | undefined = this.host.getCurrentGroup(mode);
      songs = group !== undefined ? group.songs : [];
    }
    if (applySource) {
      songs = this.host.applySourceFilter(songs);
    }
    const sortMode: number = this.host.getDetailSortMode(mode);
    if (sortMode >= 0) {
      return this.host.sortSongList(songs, sortModeFromNumber(sortMode),
        this.host.getDetailSortAscending(mode));
    }
    return songs;
  }

  detailSongCountForUi(mode: number): number {
    if (mode < 0 || this.host.getPlaylistVersionMirror() < 0 ||
      this.host.getLibraryVersionMirror() < 0 || this.host.getBlockedVersionMirror() < 0) {
      return 0;
    }
    const key: string = this.detailSourceDataKey(mode);
    if (key === this.detailCountKeys[mode]) {
      return this.detailCounts[mode];
    }
    const count: number = this.detailSongs(mode, true).length;
    this.detailCountKeys[mode] = key;
    this.detailCounts[mode] = count;
    return count;
  }

  detailHasSongsNoSourceForUi(mode: number): boolean {
    if (mode < 0 || this.host.getPlaylistVersionMirror() < 0 ||
      this.host.getLibraryVersionMirror() < 0 || this.host.getBlockedVersionMirror() < 0) {
      return false;
    }
    const key: string = this.detailSourceDataKey(mode);
    if (key === this.detailNoSourceCountKeys[mode]) {
      return this.detailNoSourceCounts[mode] > 0;
    }
    const count: number = this.detailSongs(mode, false).length;
    this.detailNoSourceCountKeys[mode] = key;
    this.detailNoSourceCounts[mode] = count;
    return count > 0;
  }

  /** 二级页首字母：仅在详情页显式按歌名排序时显示，避免同字母歌曲不连续。*/
  detailIndexLetters(mode: number): string[] {
    if (!this.isDetailView(mode) || this.isSearching() || this.host.isManageMode()) {
      return [];
    }
    const localMode: number = this.host.getDetailSortMode(mode);
    if (localMode < 0 || sortModeFromNumber(localMode) !== SongSortMode.TITLE) {
      return [];
    }
    const key: string = this.detailSourceDataKey(mode);
    if (this.detailIndexKeys[mode] === key) {
      return this.detailIndexCache[mode];
    }
    this.detailIndexKeys[mode] = key;
    const result = computeDetailIndex(this.detailSongs(mode, true), INDEX_MIN_GROUPS);
    const firstIndex: Map<string, number> = this.detailLetterFirstIndexes[mode];
    firstIndex.clear();
    result.firstIndex.forEach((index: number, letter: string) => {
      firstIndex.set(letter, index);
    });
    this.detailIndexCache[mode] = result.letters;
    return result.letters;
  }

  detailLetterFirstIndex(mode: number, letter: string): number {
    const key: string = this.detailSourceDataKey(mode);
    if (this.detailIndexKeys[mode] !== key) {
      this.detailIndexLetters(mode);
    }
    const target: number | undefined = this.detailLetterFirstIndexes[mode].get(letter);
    return target !== undefined ? target : -1;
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
    const key: string =
      `${this.host.getPlaylistVersion()}|${this.host.getLanguageVersion()}|` +
      `${this.host.getAppliedSearchText()}|${this.host.getPlaylistSortMode()}|` +
      `${this.host.getPlaylistSortAscending() ? 1 : 0}`;
    if (key === this.visiblePlaylistsKey) {
      return this.visiblePlaylistsCache;
    }
    let result: Playlist[] = [];
    const all: Playlist[] = this.host.getPlaylists();
    if (!this.isSearching()) {
      result = this.sortPlaylistsForDisplay(all);
    } else {
      const query: string = this.host.getAppliedSearchText().trim();
      result = this.sortPlaylistsForDisplay(all.filter((playlist: Playlist) =>
        PinyinHelper.matches(I18n.displayPlaylistName(playlist), query) ||
        PinyinHelper.matches(playlist.name, query)));
    }
    this.visiblePlaylistsKey = key;
    this.visiblePlaylistsCache = result;
    return result;
  }

  playlistsEmptyForUi(): boolean {
    return this.host.getPlaylistVersionMirror() >= 0 && this.host.getPlaylists().length === 0;
  }

  visiblePlaylistsEmptyForUi(): boolean {
    return this.host.getPlaylistVersionMirror() >= 0 && this.visiblePlaylists().length === 0;
  }

  playlistsViewDataVersion(): string {
    if (this.host.getPlaylistVersionMirror() < 0) {
      return '';
    }
    return `${this.host.getPlaylistVersionMirror()}|${this.host.getBlockedVersionMirror()}|` +
      `${this.host.getLibraryVersionMirror()}|${this.host.getPlaylistCoverVersion()}`;
  }

  /** 歌单行数量与封面：按歌单/曲库/屏蔽/封面版本批量重算，避免逐行扫描。*/
  private ensurePlaylistSummaries(): void {
    const key: string = `${this.host.getPlaylistVersion()}|${this.host.getBlockedVersion()}|` +
      `${this.host.getLibraryVersion()}|${this.host.getCoverVersion()}`;
    this.playlistSummaries.ensure(key, this.host.getPlaylists(),
      (playlistId: string) => this.host.getPlaylistSongs(playlistId));
  }

  playlistSummary(playlist: Playlist): NightSeaPlaylistSummary {
    this.ensurePlaylistSummaries();
    return this.playlistSummaries.get(playlist);
  }

  invalidateDetails(): void {
    for (let i = 0; i < this.detailSourceKeys.length; i++) {
      this.detailSourceKeys[i] = '';
      this.detailIndexKeys[i] = '';
      this.detailIndexCache[i] = [];
      this.detailCountKeys[i] = '';
      this.detailNoSourceCountKeys[i] = '';
    }
  }

  invalidateDetail(mode: number): void {
    this.detailSourceKeys[mode] = '';
    this.detailIndexKeys[mode] = '';
    this.detailIndexCache[mode] = [];
    this.detailCountKeys[mode] = '';
    this.detailNoSourceCountKeys[mode] = '';
  }

  invalidateVisiblePlaylists(): void {
    this.visiblePlaylistsKey = '';
  }

  private isGroupDetail(mode: number): boolean {
    return this.isGroupListMode(mode) && this.host.getSelectedGroupKey(mode).length > 0;
  }

  private isGroupListMode(mode: number): boolean {
    return mode === LibraryView.ARTISTS || mode === LibraryView.ALBUMS ||
      mode === LibraryView.FOLDERS;
  }

  private isDetailView(mode: number): boolean {
    return this.host.isPlaylistDetail(mode) || this.isGroupDetail(mode);
  }

  private isSearching(): boolean {
    return this.host.getAppliedSearchText().trim().length > 0;
  }
}
