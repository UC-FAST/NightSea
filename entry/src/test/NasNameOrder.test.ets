import { describe, expect, it } from '@ohos/hypium';
import {
  mergeNasSongsPreservingOrder,
  orderNasNameResults,
  orderNasRemoteResults
} from '../main/ets/common/library/NasNameOrder';
import { Song } from '../main/ets/model/Song';

function testSong(id: string, title: string): Song {
  const song: Song = new Song();
  song.id = id;
  song.title = title;
  return song;
}

function isFolderSong(song: Song): boolean {
  return song.id.startsWith('folder-');
}

export default function nasNameOrderTest() {
  describe('nas_name_order', () => {
    it('puts_folders_before_files_when_ascending', 0, () => {
      const songs: Song[] = [
        testSong('folder-a', 'A Folder'),
        testSong('folder-b', 'B Folder'),
        testSong('file-a', 'A File'),
        testSong('file-b', 'B File')
      ];
      const ordered: Song[] = orderNasNameResults(songs, true, isFolderSong);
      const ids: string[] = ordered.map((song: Song): string => song.id);
      expect(ids).assertDeepEquals(['folder-a', 'folder-b', 'file-a', 'file-b']);
    });

    it('puts_files_before_folders_when_descending', 0, () => {
      const songs: Song[] = [
        testSong('folder-b', 'B Folder'),
        testSong('folder-a', 'A Folder'),
        testSong('file-b', 'B File'),
        testSong('file-a', 'A File')
      ];
      const ordered: Song[] = orderNasNameResults(songs, false, isFolderSong);
      const ids: string[] = ordered.map((song: Song): string => song.id);
      expect(ids).assertDeepEquals(['file-b', 'file-a', 'folder-b', 'folder-a']);
    });

    it('keeps_file_order_when_no_folders', 0, () => {
      const songs: Song[] = [
        testSong('file-a', 'A File'),
        testSong('file-b', 'B File')
      ];
      const ordered: Song[] = orderNasNameResults(songs, true, isFolderSong);
      const ids: string[] = ordered.map((song: Song): string => song.id);
      expect(ids).assertDeepEquals(['file-a', 'file-b']);
    });

    it('keeps_folder_order_when_no_files', 0, () => {
      const songs: Song[] = [
        testSong('folder-b', 'B Folder'),
        testSong('folder-a', 'A Folder')
      ];
      const ordered: Song[] = orderNasNameResults(songs, false, isFolderSong);
      const ids: string[] = ordered.map((song: Song): string => song.id);
      expect(ids).assertDeepEquals(['folder-b', 'folder-a']);
    });

    it('keeps_current_order_when_merging_metadata', 0, () => {
      const current: Song[] = [
        testSong('c', 'C'), testSong('a', 'A'), testSong('b', 'B')
      ];
      const liveC: Song = testSong('c', 'C Live');
      const liveA: Song = testSong('a', 'A Live');
      const liveB: Song = testSong('b', 'B Live');
      const merged: Song[] = mergeNasSongsPreservingOrder(current, [liveA, liveB, liveC]);
      const ids: string[] = merged.map((song: Song): string => song.id);
      expect(ids).assertDeepEquals(['c', 'a', 'b']);
      expect(merged[0].title).assertEqual('C Live');
      expect(merged[1].title).assertEqual('A Live');
      expect(merged[2].title).assertEqual('B Live');
    });

    it('appends_new_matches_and_drops_missing_ones', 0, () => {
      const current: Song[] = [
        testSong('a', 'A'), testSong('b', 'B'), testSong('c', 'C')
      ];
      const live: Song[] = [
        testSong('c', 'C Live'), testSong('a', 'A Live'), testSong('d', 'D')
      ];
      const merged: Song[] = mergeNasSongsPreservingOrder(current, live);
      const ids: string[] = merged.map((song: Song): string => song.id);
      expect(ids).assertDeepEquals(['a', 'c', 'd']);
    });

    it('uses_live_order_when_current_is_empty', 0, () => {
      const live: Song[] = [
        testSong('b', 'B'), testSong('a', 'A')
      ];
      const merged: Song[] = mergeNasSongsPreservingOrder([], live);
      const ids: string[] = merged.map((song: Song): string => song.id);
      expect(ids).assertDeepEquals(['b', 'a']);
    });

    it('keeps_remote_order_when_ascending', 0, () => {
      const songs: Song[] = [
        testSong('folder-x', 'Folder X'), testSong('file-y', 'Y'), testSong('file-a', 'A')
      ];
      const ordered: Song[] = orderNasRemoteResults(songs, true);
      const ids: string[] = ordered.map((song: Song): string => song.id);
      expect(ids).assertDeepEquals(['folder-x', 'file-y', 'file-a']);
    });

    it('reverses_remote_order_when_descending', 0, () => {
      const songs: Song[] = [
        testSong('folder-x', 'Folder X'), testSong('file-y', 'Y'), testSong('file-a', 'A')
      ];
      const ordered: Song[] = orderNasRemoteResults(songs, false);
      const ids: string[] = ordered.map((song: Song): string => song.id);
      expect(ids).assertDeepEquals(['file-a', 'file-y', 'folder-x']);
    });

    it('returns_empty_remote_order_for_empty_input', 0, () => {
      expect(orderNasRemoteResults([], true).length).assertEqual(0);
    });
  });
}
