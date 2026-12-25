import { describe, expect, it } from '@ohos/hypium';
import { Song, SongSortMode } from '../main/ets/model/Song';
import { Playlist } from '../main/ets/model/Playlist';
import { LibraryView, SongGroup, SongSourceFilter } from '../main/ets/common/library/LibraryTypes';
import { IndexListHost, IndexListPresenter } from '../main/ets/pages/index/IndexListPresenter';

class ListPresenterState {
  songs: Song[] = [];
  blocklistIds: string[] = [];
  searchText: string = '';
  viewMode: number = LibraryView.SONGS;
  sourceFilter: number = SongSourceFilter.ALL;
  cloudAvailable: boolean = false;
  sortMode: SongSortMode = SongSortMode.ADDED_AT;
  sortAscending: boolean = true;
  groupSortAscending: boolean = true;
  coverCalls: number = 0;
  detail: boolean = false;
  groupDetail: boolean = false;
  playlists: Playlist[] = [];
  playlistSongs: Map<string, Song[]> = new Map<string, Song[]>();
  nasGroups: SongGroup[] = [];
}

function makeSong(id: string, title: string, artist: string, album: string, cloudOnly: boolean): Song {
  const song: Song = new Song();
  song.id = id;
  song.title = title;
  song.artist = artist;
  song.album = album;
  song.cloudOnly = cloudOnly;
  return song;
}

function buildHost(state: ListPresenterState): IndexListHost {
  const host: IndexListHost = {
    getSongs: (): Song[] => state.songs,
    getBlocklistIds: (): string[] => state.blocklistIds,
    getVisiblePlaylists: (): Playlist[] => state.playlists,
    getPlaylistSongs: (playlistId: string): Song[] => {
      const songs: Song[] | undefined = state.playlistSongs.get(playlistId);
      return songs !== undefined ? songs : [];
    },
    getAppliedSearchText: (): string => state.searchText,
    getViewMode: (): number => state.viewMode,
    getSourceFilter: (): number => state.sourceFilter,
    isCloudLibraryAvailable: (): boolean => state.cloudAvailable,
    getSortMode: (): SongSortMode => state.sortMode,
    getSortAscending: (): boolean => state.sortAscending,
    getGroupSortAscending: (): boolean => state.groupSortAscending,
    getCoverVersion: (): number => {
      state.coverCalls++;
      return 0;
    },
    getNasGroups: (): SongGroup[] => state.nasGroups,
    isDetailView: (mode: number): boolean => state.detail,
    isGroupDetail: (mode: number): boolean => state.groupDetail
  };
  return host;
}

function idsOf(songs: Song[]): string[] {
  const ids: string[] = [];
  for (let i = 0; i < songs.length; i++) {
    ids.push(songs[i].id);
  }
  return ids;
}

function groupIdsOf(groups: SongGroup[], key: string): string[] {
  for (let i = 0; i < groups.length; i++) {
    if (groups[i].key === key) {
      return idsOf(groups[i].songs);
    }
  }
  return [];
}

export default function indexListPresenterTest() {
  describe('IndexListPresenter', () => {
    it('hides_blocked_and_cloud_songs_when_cloud_unavailable', 0, () => {
      const state: ListPresenterState = new ListPresenterState();
      state.songs = [
        makeSong('s1', 'Alpha', 'A', 'Album', false),
        makeSong('s2', 'Beta', 'B', 'Album', false),
        makeSong('s3', 'Alpha Cloud', 'A', 'Album', true),
        makeSong('s4', 'Blocked', 'C', 'Album', false)
      ];
      state.blocklistIds = ['s4'];
      const presenter: IndexListPresenter = new IndexListPresenter(buildHost(state));
      const result: Song[] = presenter.filteredSongs(LibraryView.SONGS);
      expect(idsOf(result)).assertDeepEquals(['s1', 's2']);
    });

    it('applies_source_filter_to_song_and_category_roots', 0, () => {
      const state: ListPresenterState = new ListPresenterState();
      state.songs = [
        makeSong('s1', 'Alpha', 'A', 'Album', false),
        makeSong('s2', 'Beta', 'B', 'Album', false),
        makeSong('s3', 'Alpha Cloud', 'A', 'Album', true)
      ];
      state.cloudAvailable = true;
      state.sourceFilter = SongSourceFilter.CLOUD;
      state.searchText = 'Alpha';
      const presenter: IndexListPresenter = new IndexListPresenter(buildHost(state));
      expect(idsOf(presenter.filteredSongs(LibraryView.SONGS))).assertDeepEquals(['s3']);
      expect(idsOf(presenter.filteredSongs(LibraryView.ARTISTS))).assertDeepEquals(['s3']);
      expect(idsOf(presenter.filteredSongs(LibraryView.ALBUMS))).assertDeepEquals(['s3']);
      expect(idsOf(presenter.filteredSongs(LibraryView.FOLDERS))).assertDeepEquals(['s3']);
      expect(idsOf(presenter.filteredSongs(LibraryView.PLAYLISTS))).assertDeepEquals(['s1', 's3']);
      expect(idsOf(presenter.filteredSongs(LibraryView.NAS))).assertDeepEquals(['s1', 's3']);
    });

    it('build_groups_for_detail_ignores_source_filter', 0, () => {
      const state: ListPresenterState = new ListPresenterState();
      state.songs = [
        makeSong('s1', 'Alpha', 'A', 'Album', false),
        makeSong('s2', 'Beta', 'B', 'Album', false),
        makeSong('s3', 'Alpha Cloud', 'A', 'Album', true)
      ];
      state.cloudAvailable = true;
      state.sourceFilter = SongSourceFilter.CLOUD;
      const presenter: IndexListPresenter = new IndexListPresenter(buildHost(state));
      const filtered: SongGroup[] = presenter.buildGroups(LibraryView.ARTISTS);
      expect(filtered.length).assertEqual(1);
      expect(groupIdsOf(filtered, 'A')).assertDeepEquals(['s3']);
      const all: SongGroup[] = presenter.buildGroups(LibraryView.ARTISTS, false);
      expect(all.length).assertEqual(2);
      expect(groupIdsOf(all, 'A')).assertDeepEquals(['s1', 's3']);
      expect(groupIdsOf(all, 'B')).assertDeepEquals(['s2']);
    });

    it('group_root_play_all_respects_source_filter', 0, () => {
      const state: ListPresenterState = new ListPresenterState();
      state.songs = [
        makeSong('s1', 'Alpha', 'A', 'Album', false),
        makeSong('s2', 'Beta', 'B', 'Album', false),
        makeSong('s3', 'Alpha Cloud', 'A', 'Album', true)
      ];
      state.cloudAvailable = true;
      state.sourceFilter = SongSourceFilter.CLOUD;
      state.viewMode = LibraryView.ARTISTS;
      const presenter: IndexListPresenter = new IndexListPresenter(buildHost(state));
      expect(presenter.playAllCountForView()).assertEqual(1);
      expect(idsOf(presenter.playAllSongsForView())).assertDeepEquals(['s3']);
    });

    it('cloud_unavailable_hides_cloud_songs_in_category_roots', 0, () => {
      const state: ListPresenterState = new ListPresenterState();
      state.songs = [
        makeSong('s1', 'Alpha', 'A', 'Album', false),
        makeSong('s2', 'Beta', 'A', 'Album', false),
        makeSong('s3', 'Alpha Cloud', 'A', 'Album', true)
      ];
      state.blocklistIds = ['s2'];
      const presenter: IndexListPresenter = new IndexListPresenter(buildHost(state));
      expect(idsOf(presenter.filteredSongs(LibraryView.ARTISTS))).assertDeepEquals(['s1']);
      expect(idsOf(presenter.filteredSongs(LibraryView.ALBUMS))).assertDeepEquals(['s1']);
      expect(idsOf(presenter.filteredSongs(LibraryView.FOLDERS))).assertDeepEquals(['s1']);
    });

    it('group_cover_dependency_skips_song_root', 0, () => {
      const state: ListPresenterState = new ListPresenterState();
      state.songs = [
        makeSong('s1', 'Alpha', 'A', 'Album', false),
        makeSong('s2', 'Beta', 'B', 'Album', false)
      ];
      const presenter: IndexListPresenter = new IndexListPresenter(buildHost(state));
      state.coverCalls = 0;
      presenter.buildGroups(LibraryView.SONGS);
      expect(state.coverCalls).assertEqual(0);
      presenter.buildGroups(LibraryView.ARTISTS);
      expect(state.coverCalls).assertLarger(0);
    });

    it('grid_songs_flattens_and_indexes', 0, () => {
      const state: ListPresenterState = new ListPresenterState();
      state.songs = [
        makeSong('s1', 'Alpha', 'A', 'Album', false),
        makeSong('s2', 'Beta', 'B', 'Album', false),
        makeSong('s3', 'Gamma', 'C', 'Album', false)
      ];
      const presenter: IndexListPresenter = new IndexListPresenter(buildHost(state));
      expect(idsOf(presenter.gridSongs())).assertDeepEquals(['s1', 's2', 's3']);
      expect(presenter.flattenedIndexOf('s2')).assertEqual(1);
      expect(presenter.flattenedIndexOf('missing')).assertEqual(-1);
    });

    it('play_all_count_counts_visible_songs_without_building_groups', 0, () => {
      const state: ListPresenterState = new ListPresenterState();
      state.songs = [
        makeSong('s1', 'Alpha', 'A', 'Album', false),
        makeSong('s2', 'Beta', 'B', 'Album', false),
        makeSong('s3', 'Blocked', 'C', 'Album', false)
      ];
      state.blocklistIds = ['s3'];
      state.viewMode = LibraryView.SONGS;
      const presenter: IndexListPresenter = new IndexListPresenter(buildHost(state));
      state.coverCalls = 0;
      expect(presenter.playAllCountForView()).assertEqual(2);
      expect(state.coverCalls).assertEqual(0);
    });

    it('play_all_count_dedupes_playlist_songs', 0, () => {
      const state: ListPresenterState = new ListPresenterState();
      state.viewMode = LibraryView.PLAYLISTS;
      const p1: Playlist = new Playlist();
      p1.id = 'p1';
      const p2: Playlist = new Playlist();
      p2.id = 'p2';
      state.playlists = [p1, p2];
      state.playlistSongs.set('p1', [makeSong('s1', 'A', 'A', 'A', false), makeSong('s2', 'B', 'B', 'B', false)]);
      state.playlistSongs.set('p2', [makeSong('s2', 'B', 'B', 'B', false), makeSong('s3', 'C', 'C', 'C', false)]);
      const presenter: IndexListPresenter = new IndexListPresenter(buildHost(state));
      expect(presenter.playAllCountForView()).assertEqual(3);
    });

    it('play_all_count_sums_nas_groups', 0, () => {
      const state: ListPresenterState = new ListPresenterState();
      state.viewMode = LibraryView.NAS;
      const g1: SongGroup = new SongGroup();
      g1.songs = [makeSong('s1', 'A', 'A', 'A', false)];
      const g2: SongGroup = new SongGroup();
      g2.songs = [makeSong('s2', 'B', 'B', 'B', false), makeSong('s3', 'C', 'C', 'C', false)];
      state.nasGroups = [g1, g2];
      const presenter: IndexListPresenter = new IndexListPresenter(buildHost(state));
      expect(presenter.playAllCountForView()).assertEqual(3);
    });

    it('search_songs_ranked_by_relevance_and_ungrouped', 0, () => {
      const state: ListPresenterState = new ListPresenterState();
      state.songs = [
        makeSong('album', 'Other', 'X', 'moon', false),
        makeSong('artist', 'Other', 'moon', 'Y', false),
        makeSong('prefix', 'moonlight', '', '', false),
        makeSong('exact', 'Moon', '', '', false),
        makeSong('sub', 'Blue Moon', '', '', false)
      ];
      state.sortMode = SongSortMode.TITLE;
      state.searchText = 'moon';
      const presenter: IndexListPresenter = new IndexListPresenter(buildHost(state));
      const groups: SongGroup[] = presenter.buildGroups(LibraryView.SONGS);
      expect(groups.length).assertEqual(1);
      expect(idsOf(groups[0].songs)).assertDeepEquals(['exact', 'prefix', 'sub', 'artist', 'album']);
      expect(idsOf(presenter.gridSongs())).assertDeepEquals(['exact', 'prefix', 'sub', 'artist', 'album']);
      state.searchText = '';
      expect(presenter.buildGroups(LibraryView.SONGS).length).assertEqual(3);
    });

    it('index_letters_empty_when_searching_detail_or_too_few_groups', 0, () => {
      const state: ListPresenterState = new ListPresenterState();
      state.songs = [makeSong('s1', 'Alpha', 'A', 'Album', false)];
      const presenter: IndexListPresenter = new IndexListPresenter(buildHost(state));
      expect(presenter.indexLetters(LibraryView.SONGS).length).assertEqual(0);
      state.detail = true;
      expect(presenter.indexLetters(LibraryView.ARTISTS).length).assertEqual(0);
      state.detail = false;
      state.searchText = 'Alpha';
      expect(presenter.indexLetters(LibraryView.ARTISTS).length).assertEqual(0);
      state.searchText = '';
      expect(presenter.indexLetters(LibraryView.ARTISTS).length).assertEqual(0);
    });
  });
}
