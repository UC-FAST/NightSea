import { describe, expect, it } from '@ohos/hypium';
import { Song } from '../main/ets/model/Song';
import {
  appendFolderAddedSongs,
  folderStatsKey,
  hasFolderLibraryChanges,
  hasFolderStats,
  isMissingFromFolderScan,
  shouldRefreshScannedFile,
  shouldRemoveAfterFolderScan
} from '../main/ets/viewmodel/controllers/MusicFolderSyncRules';

function keys(values: string[]): Set<string> {
  return new Set<string>(values);
}

function songWithId(id: string): Song {
  const song: Song = new Song();
  song.id = id;
  return song;
}

export default function musicFolderSyncRulesTest() {
  describe('music_folder_sync_rules', () => {
    it('stats_key_joins_size_and_mtime', 0, () => {
      expect(folderStatsKey(1024, 1700000000)).assertEqual('1024|1700000000');
      expect(folderStatsKey(0, 0)).assertEqual('0|0');
    });

    it('refresh_requires_size_and_change', 0, () => {
      expect(shouldRefreshScannedFile(100, 5, 100, 5)).assertFalse();
      expect(shouldRefreshScannedFile(200, 5, 100, 5)).assertTrue();
      expect(shouldRefreshScannedFile(100, 6, 100, 5)).assertTrue();
      // 扫描项没有大小信息时不刷新，即使 mtime 不同。
      expect(shouldRefreshScannedFile(0, 6, 100, 5)).assertFalse();
    });

    it('missing_candidate_needs_folder_key_and_unscanned', 0, () => {
      const scanned: Set<string> = keys(['/m/a.mp3']);
      expect(isMissingFromFolderScan('/m', '/m', '/m/b.mp3', scanned)).assertTrue();
      expect(isMissingFromFolderScan('/m', '/m', '/m/a.mp3', scanned)).assertFalse();
      expect(isMissingFromFolderScan('/other', '/m', '/m/b.mp3', scanned)).assertFalse();
      expect(isMissingFromFolderScan('/m', '/m', '', scanned)).assertFalse();
    });

    it('stats_present_when_size_or_mtime', 0, () => {
      expect(hasFolderStats(0, 0)).assertFalse();
      expect(hasFolderStats(1, 0)).assertTrue();
      expect(hasFolderStats(0, 1)).assertTrue();
    });

    it('remove_only_unscanned_unmoved_non_deferred_in_folder', 0, () => {
      const scanned: Set<string> = keys(['/m/a.mp3']);
      expect(shouldRemoveAfterFolderScan('/m', '/m', '/m/b.mp3', scanned, false, false)).assertTrue();
      expect(shouldRemoveAfterFolderScan('/m', '/m', '/m/a.mp3', scanned, false, false)).assertFalse();
      expect(shouldRemoveAfterFolderScan('/x', '/m', '/m/b.mp3', scanned, false, false)).assertFalse();
      expect(shouldRemoveAfterFolderScan('/m', '/m', '/m/b.mp3', scanned, true, false)).assertFalse();
      expect(shouldRemoveAfterFolderScan('/m', '/m', '/m/b.mp3', scanned, false, true)).assertFalse();
      // 与缺失候选不同：删除判定不要求路径键非空（保持原行为）。
      expect(shouldRemoveAfterFolderScan('/m', '/m', '', scanned, false, false)).assertTrue();
    });

    it('library_changes_when_any_count_positive', 0, () => {
      expect(hasFolderLibraryChanges(0, 0, 0, 0)).assertFalse();
      expect(hasFolderLibraryChanges(1, 0, 0, 0)).assertTrue();
      expect(hasFolderLibraryChanges(0, 1, 0, 0)).assertTrue();
      expect(hasFolderLibraryChanges(0, 0, 1, 0)).assertTrue();
      expect(hasFolderLibraryChanges(0, 0, 0, 1)).assertTrue();
    });

    it('appends_added_songs_after_existing_with_id_dedup', 0, () => {
      const existing: Song[] = [songWithId('a'), songWithId('b')];
      const next: Song[] = existing.slice();
      appendFolderAddedSongs(next, [songWithId('c'), songWithId('a'), songWithId('d'), songWithId('c')]);
      expect(next.length).assertEqual(4);
      expect(next[0].id).assertEqual('a');
      expect(next[1].id).assertEqual('b');
      expect(next[2].id).assertEqual('c');
      expect(next[3].id).assertEqual('d');
      // 无新增时不改变列表。
      const unchanged: Song[] = [songWithId('x')];
      appendFolderAddedSongs(unchanged, []);
      expect(unchanged.length).assertEqual(1);
      // 空 id 的新增直接追加，不去重。
      const withEmpty: Song[] = [];
      appendFolderAddedSongs(withEmpty, [songWithId(''), songWithId('')]);
      expect(withEmpty.length).assertEqual(2);
    });
  });
}
