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
    getLibrarySortMode: (): SongSortMode => SongSortMode.ADDED_AT,
    getLibrarySortAscending: (): boolean => false,
    getPlaylistVersion: (): number => 1,
    getLibraryVersion: (): number => 1,
    getBlockedIds: (): string[] => [],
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
    isManageMode: (): boolean => false,
    applySourceFilter: (songs: Song[]): Song[] => {
      if (state.sourceFilter === SongSourceFilter.LOCAL) {
        return songs.filter((song: Song): boolean => !song.cloudOnly);
      }
      if (state.sourceFilter === SongSourceFilter.CLOUD) {
        return songs.filter((song: Song): boolean => song.cloudOnly);
      }
      return songs;
    },
    sortSongList: (songs: Song[], mode: SongSortMode, ascending: boolean): Song[] => songs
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
  });
}
