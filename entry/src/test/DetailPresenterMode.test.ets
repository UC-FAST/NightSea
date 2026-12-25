import { describe, expect, it } from '@ohos/hypium';
import { Song, SongSortMode } from '../main/ets/model/Song';
import { Playlist } from '../main/ets/model/Playlist';
import { LibraryView, SongGroup, SongSourceFilter } from '../main/ets/common/library/LibraryTypes';
import { IndexDetailHost, IndexDetailPresenter } from '../main/ets/pages/index/IndexDetailPresenter';

class DetailState {
  sourceFilter: number = SongSourceFilter.ALL;
  artistSongs: Song[] = [];
  searchText: string = '';
  sourceKey: number = 0;
  librarySortMode: SongSortMode = SongSortMode.ADDED_AT;
}

function makeSong(id: string, title: string = ''): Song {
  const song: Song = new Song();
  song.id = id;
  song.title = title;
  song.cloudOnly = false;
  return song;
}

function makeGroup(): SongGroup {
  const group: SongGroup = new SongGroup();
  group.key = 'tara';
  group.title = 'Tara';
  return group;
}

function buildHost(state: DetailState): IndexDetailHost {
  const host: IndexDetailHost = {
    getSelectedPlaylistId: (): string => '',
    getSelectedGroupKey: (mode: number): string => mode === LibraryView.ARTISTS ? 'tara' : '',
    getDetailSortMode: (mode: number): number => -1,
    getDetailSortAscending: (mode: number): boolean => true,
    getLibrarySortMode: (): SongSortMode => state.librarySortMode,
    getLibrarySortAscending: (): boolean => false,
    getPlaylistVersion: (): number => 1,
    getLibraryVersion: (): number => 1,
    getBlocklistIds: (): string[] => [],
    getCoverVersion: (): number => 0,
    getLanguageVersion: (): number => 0,
    getAppliedSearchText: (): string => state.searchText,
    getPlaylists: (): Playlist[] => [],
    getPlaylistSongs: (playlistId: string): Song[] => [],
    getCurrentGroup: (mode: number): SongGroup | undefined => {
      if (mode !== LibraryView.ARTISTS) {
        return undefined;
      }
      const group: SongGroup = makeGroup();
      group.songs = state.artistSongs;
      return group;
    },
    isPlaylistDetail: (mode: number): boolean => false,
    getPlaylistSortMode: (): number => 0,
    getPlaylistSortAscending: (): boolean => true,
    applySourceFilter: (songs: Song[]): Song[] => {
      if (state.sourceFilter === SongSourceFilter.LOCAL) {
        return songs.filter((song: Song): boolean => !song.cloudOnly);
      }
      if (state.sourceFilter === SongSourceFilter.CLOUD) {
        return songs.filter((song: Song): boolean => song.cloudOnly);
      }
      return songs;
    },
    sortSongList: (songs: Song[], mode: SongSortMode, ascending: boolean, pageMode: number): Song[] => songs
  };
  return host;
}

export default function detailPresenterModeTest() {
  describe('IndexDetailPresenterMode', () => {
    it('counts_follow_page_mode_not_active_tab', 0, () => {
      const state: DetailState = new DetailState();
      state.artistSongs = [makeSong('a'), makeSong('b'), makeSong('c')];
      const presenter: IndexDetailPresenter = new IndexDetailPresenter(buildHost(state));
      expect(presenter.detailSongCountForUi(LibraryView.ARTISTS)).assertEqual(3);
      expect(presenter.detailHasSongsNoSourceForUi(LibraryView.ARTISTS)).assertTrue();
      expect(presenter.detailSongCountForUi(LibraryView.ALBUMS)).assertEqual(0);
      expect(presenter.detailSongCountForUi(LibraryView.SONGS)).assertEqual(0);
    });

    it('recovers_after_source_filter_round_trip', 0, () => {
      const state: DetailState = new DetailState();
      state.artistSongs = [makeSong('a'), makeSong('b'), makeSong('c')];
      const presenter: IndexDetailPresenter = new IndexDetailPresenter(buildHost(state));
      expect(presenter.detailSongCountForUi(LibraryView.ARTISTS)).assertEqual(3);
      state.sourceFilter = SongSourceFilter.CLOUD;
      expect(presenter.detailSongCountForUi(LibraryView.ARTISTS)).assertEqual(0);
      expect(presenter.detailHasSongsNoSourceForUi(LibraryView.ARTISTS)).assertTrue();
      state.sourceFilter = SongSourceFilter.ALL;
      expect(presenter.detailSongCountForUi(LibraryView.ARTISTS)).assertEqual(3);
      expect(presenter.detailHasSongsNoSourceForUi(LibraryView.ARTISTS)).assertTrue();
    });

    it('reads_latest_source_without_cache', 0, () => {
      const state: DetailState = new DetailState();
      state.artistSongs = [makeSong('a'), makeSong('b'), makeSong('c')];
      const presenter: IndexDetailPresenter = new IndexDetailPresenter(buildHost(state));
      expect(presenter.detailSongCountForUi(LibraryView.ARTISTS)).assertEqual(3);
      state.artistSongs = [makeSong('a')];
      expect(presenter.detailSongCountForUi(LibraryView.ARTISTS)).assertEqual(1);
    });

    it('filters_group_detail_songs_by_search', 0, () => {
      const state: DetailState = new DetailState();
      state.artistSongs = [makeSong('a', 'Alpha'), makeSong('b', 'Beta'), makeSong('c', 'Alpha Live')];
      const presenter: IndexDetailPresenter = new IndexDetailPresenter(buildHost(state));
      state.searchText = 'Alpha';
      expect(presenter.detailSongCountForUi(LibraryView.ARTISTS)).assertEqual(2);
      expect(presenter.detailSongs(LibraryView.ARTISTS, true).length).assertEqual(2);
      state.searchText = '';
      expect(presenter.detailSongCountForUi(LibraryView.ARTISTS)).assertEqual(3);
    });

    it('snapshot_matches_detail_counts_and_flags', 0, () => {
      const state: DetailState = new DetailState();
      const songs: Song[] = [makeSong('a', 'Alpha'), makeSong('b', 'Beta'), makeSong('c', 'Alpha Live')];
      songs[1].cloudOnly = true;
      state.artistSongs = songs;
      const presenter: IndexDetailPresenter = new IndexDetailPresenter(buildHost(state));
      state.sourceFilter = SongSourceFilter.LOCAL;
      let snapshot = presenter.detailSnapshot(LibraryView.ARTISTS);
      expect(snapshot.songCount).assertEqual(2);
      expect(snapshot.hasSongsNoSource).assertTrue();
      state.sourceFilter = SongSourceFilter.CLOUD;
      snapshot = presenter.detailSnapshot(LibraryView.ARTISTS);
      expect(snapshot.songCount).assertEqual(1);
      expect(snapshot.hasSongsNoSource).assertTrue();
      state.searchText = 'Alpha';
      snapshot = presenter.detailSnapshot(LibraryView.ARTISTS);
      expect(snapshot.songCount).assertEqual(0);
      expect(snapshot.hasSongsNoSource).assertTrue();
      state.searchText = '';
      state.sourceFilter = SongSourceFilter.ALL;
      snapshot = presenter.detailSnapshot(LibraryView.ALBUMS);
      expect(snapshot.songCount).assertEqual(0);
      expect(snapshot.hasSongsNoSource).assertFalse();
    });

    it('search_detail_songs_ranked_by_relevance', 0, () => {
      const state: DetailState = new DetailState();
      const albumMatch: Song = makeSong('album', 'Other');
      albumMatch.album = 'moon';
      const artistMatch: Song = makeSong('artist', 'Other');
      artistMatch.artist = 'moon';
      const prefix: Song = makeSong('prefix', 'moonlight');
      const exact: Song = makeSong('exact', 'Moon');
      state.artistSongs = [albumMatch, artistMatch, prefix, exact];
      state.searchText = 'moon';
      const presenter: IndexDetailPresenter = new IndexDetailPresenter(buildHost(state));
      const songs: Song[] = presenter.detailSongs(LibraryView.ARTISTS, true);
      expect(songs.length).assertEqual(4);
      expect(songs[0].id).assertEqual('exact');
      expect(songs[1].id).assertEqual('prefix');
      expect(songs[2].id).assertEqual('artist');
      expect(songs[3].id).assertEqual('album');
      state.searchText = '';
      expect(presenter.detailSongs(LibraryView.ARTISTS, true).length).assertEqual(4);
    });

    it('snapshot_letters_only_show_for_title_sort_without_search', 0, () => {
      const state: DetailState = new DetailState();
      const songs: Song[] = [];
      for (let i = 0; i < 10; i++) {
        songs.push(makeSong(`s${i}`, `${String.fromCharCode(65 + i)} Song`));
      }
      state.artistSongs = songs;
      state.librarySortMode = SongSortMode.TITLE;
      const presenter: IndexDetailPresenter = new IndexDetailPresenter(buildHost(state));
      const snapshot = presenter.detailSnapshot(LibraryView.ARTISTS);
      expect(snapshot.songCount).assertEqual(10);
      expect(snapshot.letters.length > 0).assertTrue();
      state.searchText = 'Song';
      expect(presenter.detailSnapshot(LibraryView.ARTISTS).letters.length).assertEqual(0);
      state.searchText = '';
      state.librarySortMode = SongSortMode.ADDED_AT;
      expect(presenter.detailSnapshot(LibraryView.ARTISTS).letters.length).assertEqual(0);
    });
  });
}
