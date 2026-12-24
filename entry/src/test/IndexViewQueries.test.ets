import { describe, expect, it } from '@ohos/hypium';
import { LibraryView } from '../main/ets/common/library/LibraryTypes';
import { SongSortMode } from '../main/ets/model/Song';
import { LibraryViewState } from '../main/ets/viewmodel/LibraryViewState';
import {
  firstNonNasMode,
  isDetailViewIn,
  isGroupDetailIn,
  isGroupListMode,
  isNasTabPageActive,
  isPlaylistDetailIn,
  libraryOverlayOpenIn,
  managesConnections,
  managesPlaylists,
  nasSortMode,
  sameTabOrder
} from '../main/ets/pages/index/IndexViewQueries';

export default function indexViewQueriesTest() {
  describe('index_view_queries', () => {
    it('group_list_modes_exclude_songs_and_playlists', 0, () => {
      expect(isGroupListMode(LibraryView.ARTISTS)).assertTrue();
      expect(isGroupListMode(LibraryView.ALBUMS)).assertTrue();
      expect(isGroupListMode(LibraryView.FOLDERS)).assertTrue();
      expect(isGroupListMode(LibraryView.NAS)).assertTrue();
      expect(isGroupListMode(LibraryView.SONGS)).assertFalse();
      expect(isGroupListMode(LibraryView.PLAYLISTS)).assertFalse();
    });

    it('group_detail_requires_selected_key', 0, () => {
      const state: LibraryViewState = new LibraryViewState();
      expect(isGroupDetailIn(state, LibraryView.ALBUMS)).assertFalse();
      const keys: string[] = state.selectedGroupKeys.slice();
      keys[LibraryView.ALBUMS] = 'album-a';
      state.selectedGroupKeys = keys;
      expect(isGroupDetailIn(state, LibraryView.ALBUMS)).assertTrue();
      expect(isGroupDetailIn(state, LibraryView.ARTISTS)).assertFalse();
    });

    it('detail_view_checks_playlist_on_page_mode', 0, () => {
      const state: LibraryViewState = new LibraryViewState();
      state.viewMode = LibraryView.PLAYLISTS;
      state.selectedPlaylistId = 'p1';
      expect(isPlaylistDetailIn(state, LibraryView.PLAYLISTS)).assertTrue();
      expect(isPlaylistDetailIn(state, LibraryView.SONGS)).assertFalse();
      // 二级页判定按页面 mode：歌单详情只作用于歌单页，不污染其他非激活页。
      expect(isDetailViewIn(state, LibraryView.PLAYLISTS)).assertTrue();
      expect(isDetailViewIn(state, LibraryView.ALBUMS)).assertFalse();
      state.viewMode = LibraryView.SONGS;
      expect(isDetailViewIn(state, LibraryView.SONGS)).assertFalse();
      expect(isDetailViewIn(state, LibraryView.PLAYLISTS)).assertTrue();
    });

    it('manage_targets_follow_root_pages', 0, () => {
      const state: LibraryViewState = new LibraryViewState();
      state.viewMode = LibraryView.PLAYLISTS;
      expect(managesPlaylists(state)).assertTrue();
      state.selectedPlaylistId = 'p1';
      expect(managesPlaylists(state)).assertFalse();
      state.viewMode = LibraryView.NAS;
      state.selectedPlaylistId = '';
      expect(managesConnections(state)).assertTrue();
      const keys: string[] = state.selectedGroupKeys.slice();
      keys[LibraryView.NAS] = 'conn';
      state.selectedGroupKeys = keys;
      expect(managesConnections(state)).assertFalse();
    });

    it('overlay_open_matches_detail_kind', 0, () => {
      const state: LibraryViewState = new LibraryViewState();
      expect(libraryOverlayOpenIn(state, LibraryView.PLAYLISTS)).assertFalse();
      state.viewMode = LibraryView.PLAYLISTS;
      state.selectedPlaylistId = 'p1';
      expect(libraryOverlayOpenIn(state, LibraryView.PLAYLISTS)).assertTrue();
      expect(libraryOverlayOpenIn(state, LibraryView.FOLDERS)).assertFalse();
      // 切到其他标签后歌单二级页状态保留，滑回歌单页时覆盖层直接打开。
      state.viewMode = LibraryView.SONGS;
      expect(libraryOverlayOpenIn(state, LibraryView.PLAYLISTS)).assertTrue();
      expect(libraryOverlayOpenIn(state, LibraryView.SONGS)).assertFalse();
    });

    it('tab_order_helpers', 0, () => {
      expect(sameTabOrder([0, 1, 2], [0, 1, 2])).assertTrue();
      expect(sameTabOrder([0, 1, 2], [0, 2, 1])).assertFalse();
      expect(sameTabOrder([0, 1], [0, 1, 2])).assertFalse();
      expect(firstNonNasMode([LibraryView.NAS, LibraryView.ALBUMS])).assertEqual(LibraryView.ALBUMS);
      expect(firstNonNasMode([LibraryView.NAS])).assertEqual(LibraryView.SONGS);
      expect(firstNonNasMode([])).assertEqual(LibraryView.SONGS);
    });

    it('nas_sort_mode_falls_back_to_added_at', 0, () => {
      expect(nasSortMode(SongSortMode.RECENT)).assertEqual(SongSortMode.ADDED_AT);
      expect(nasSortMode(SongSortMode.PLAY_COUNT)).assertEqual(SongSortMode.ADDED_AT);
      expect(nasSortMode(SongSortMode.TITLE)).assertEqual(SongSortMode.TITLE);
    });

    it('nas_tab_popup_visibility_requires_active_nas_page', 0, () => {
      expect(isNasTabPageActive(LibraryView.NAS, 0, true, false)).assertTrue();
      expect(isNasTabPageActive(LibraryView.NAS, 1, true, false)).assertFalse();
      expect(isNasTabPageActive(LibraryView.NAS, 2, true, false)).assertFalse();
      expect(isNasTabPageActive(LibraryView.SONGS, 0, true, false)).assertFalse();
      expect(isNasTabPageActive(LibraryView.NAS, 0, true, true)).assertFalse();
      expect(isNasTabPageActive(LibraryView.NAS, 0, false, false)).assertFalse();
    });
  });
}
