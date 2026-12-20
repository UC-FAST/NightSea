import { describe, expect, it } from '@ohos/hypium';
import {
  DEFAULT_TAB_ORDER,
  LibraryView,
  VIEW_TABS
} from '../main/ets/common/library/LibraryTypes';
import {
  adjacentIndexForSwipeOffset,
  adjacentTabIndices,
  mergeHiddenTabOrder,
  normalizeTabOrder,
  normalizeVisibleTabOrder,
  visibleTabOrder
} from '../main/ets/pages/index/LibraryTabOrder';

export default function libraryTabOrderTest() {
  describe('library_tab_order', () => {
    it('appends_nas_to_legacy_tab_order', 0, () => {
      const legacy: number[] = [
        LibraryView.SONGS,
        LibraryView.PLAYLISTS,
        LibraryView.FOLDERS,
        LibraryView.ARTISTS,
        LibraryView.ALBUMS
      ];
      const normalized: number[] = normalizeTabOrder(legacy, VIEW_TABS.length, DEFAULT_TAB_ORDER);
      expect(normalized.length).assertEqual(6);
      expect(normalized[5]).assertEqual(LibraryView.NAS);
      expect(normalized.indexOf(LibraryView.NAS)).assertEqual(5);
    });

    it('preserves_custom_six_mode_order', 0, () => {
      const custom: number[] = [
        LibraryView.NAS,
        LibraryView.SONGS,
        LibraryView.PLAYLISTS,
        LibraryView.FOLDERS,
        LibraryView.ARTISTS,
        LibraryView.ALBUMS
      ];
      const normalized: number[] = normalizeTabOrder(custom, VIEW_TABS.length, DEFAULT_TAB_ORDER);
      expect(normalized).assertDeepEquals(custom);
    });

    it('drops_duplicate_and_invalid_modes_then_appends_missing', 0, () => {
      const normalized: number[] = normalizeTabOrder([0, 0, 99, 2], VIEW_TABS.length,
        DEFAULT_TAB_ORDER);
      expect(normalized).assertDeepEquals([
        LibraryView.SONGS,
        LibraryView.FOLDERS,
        LibraryView.PLAYLISTS,
        LibraryView.ARTISTS,
        LibraryView.ALBUMS,
        LibraryView.NAS
      ]);
    });

    it('keeps_tab_labels_aligned_with_modes', 0, () => {
      expect(VIEW_TABS.length).assertEqual(DEFAULT_TAB_ORDER.length);
      expect(VIEW_TABS[LibraryView.NAS]).assertEqual('tab_nas');
    });

    it('hides_nas_when_no_connection', 0, () => {
      const visible: number[] = visibleTabOrder(DEFAULT_TAB_ORDER, false);
      expect(visible.length).assertEqual(5);
      expect(visible.indexOf(LibraryView.NAS)).assertEqual(-1);
    });

    it('keeps_full_order_when_nas_available', 0, () => {
      expect(visibleTabOrder(DEFAULT_TAB_ORDER, true)).assertDeepEquals(DEFAULT_TAB_ORDER);
    });

    it('normalizes_reorder_to_visible_tabs_only', 0, () => {
      const visible: number[] = visibleTabOrder(DEFAULT_TAB_ORDER, false);
      const reordered: number[] = normalizeVisibleTabOrder([
        LibraryView.FOLDERS,
        LibraryView.NAS,
        LibraryView.SONGS,
        LibraryView.FOLDERS
      ], visible);
      expect(reordered).assertDeepEquals([
        LibraryView.FOLDERS,
        LibraryView.SONGS,
        LibraryView.PLAYLISTS,
        LibraryView.ARTISTS,
        LibraryView.ALBUMS
      ]);
    });

    it('merges_hidden_nas_after_reordered_neighbors', 0, () => {
      const full: number[] = [
        LibraryView.SONGS,
        LibraryView.PLAYLISTS,
        LibraryView.NAS,
        LibraryView.FOLDERS,
        LibraryView.ARTISTS,
        LibraryView.ALBUMS
      ];
      const merged: number[] = mergeHiddenTabOrder(full, [
        LibraryView.FOLDERS,
        LibraryView.SONGS,
        LibraryView.PLAYLISTS,
        LibraryView.ARTISTS,
        LibraryView.ALBUMS
      ], LibraryView.NAS);
      expect(merged).assertDeepEquals([
        LibraryView.FOLDERS,
        LibraryView.SONGS,
        LibraryView.PLAYLISTS,
        LibraryView.NAS,
        LibraryView.ARTISTS,
        LibraryView.ALBUMS
      ]);
    });

    it('returns_adjacent_tab_indices_within_bounds', 0, () => {
      expect(adjacentTabIndices(0, 5)).assertDeepEquals([1]);
      expect(adjacentTabIndices(2, 5)).assertDeepEquals([1, 3]);
      expect(adjacentTabIndices(4, 5)).assertDeepEquals([3]);
      expect(adjacentTabIndices(0, 1)).assertDeepEquals([]);
      expect(adjacentTabIndices(-1, 5)).assertDeepEquals([]);
      expect(adjacentTabIndices(5, 5)).assertDeepEquals([]);
      expect(adjacentTabIndices(0, 0)).assertDeepEquals([]);
    });

    it('resolves_swipe_target_from_offset_direction', 0, () => {
      expect(adjacentIndexForSwipeOffset(2, -12, 5)).assertEqual(3);
      expect(adjacentIndexForSwipeOffset(2, 12, 5)).assertEqual(1);
      expect(adjacentIndexForSwipeOffset(0, 12, 5)).assertEqual(-1);
      expect(adjacentIndexForSwipeOffset(4, -12, 5)).assertEqual(-1);
      expect(adjacentIndexForSwipeOffset(2, 0, 5)).assertEqual(-1);
      expect(adjacentIndexForSwipeOffset(2, Number.NaN, 5)).assertEqual(-1);
      expect(adjacentIndexForSwipeOffset(0, -12, 1)).assertEqual(-1);
    });

    it('keeps_hidden_nas_at_start_when_no_predecessor', 0, () => {
      const full: number[] = [
        LibraryView.NAS,
        LibraryView.SONGS,
        LibraryView.PLAYLISTS,
        LibraryView.FOLDERS,
        LibraryView.ARTISTS,
        LibraryView.ALBUMS
      ];
      const merged: number[] = mergeHiddenTabOrder(full, [
        LibraryView.PLAYLISTS,
        LibraryView.SONGS,
        LibraryView.FOLDERS,
        LibraryView.ARTISTS,
        LibraryView.ALBUMS
      ], LibraryView.NAS);
      expect(merged[0]).assertEqual(LibraryView.NAS);
    });
  });
}
