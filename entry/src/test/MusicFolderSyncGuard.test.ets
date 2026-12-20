import { describe, expect, it } from '@ohos/hypium';
import {
  shouldKeepEmptyScan,
  shouldKeepPartialScan,
  shouldReplaceLyrics
} from '../main/ets/common/MusicFolderSyncGuard';

export default function musicFolderSyncGuardTest() {
  describe('MusicFolderSyncGuard', () => {
    it('keeps_empty_scan_only_when_existing_songs', 0, () => {
      expect(shouldKeepEmptyScan(0, 3)).assertTrue();
      expect(shouldKeepEmptyScan(0, 0)).assertFalse();
      expect(shouldKeepEmptyScan(1, 3)).assertFalse();
    });

    it('keeps_partial_scan_below_ratio', 0, () => {
      // ratio 是分母：扫到不足 existingCount / ratio 时保护。
      expect(shouldKeepPartialScan(4, 10, 5, 2)).assertTrue();
      expect(shouldKeepPartialScan(6, 10, 5, 2)).assertFalse();
      expect(shouldKeepPartialScan(1, 4, 5, 2)).assertFalse();
      expect(shouldKeepPartialScan(0, 10, 5, 2)).assertTrue();
    });

    it('only_replaces_lyrics_when_missing_or_same_local_source', 0, () => {
      expect(shouldReplaceLyrics(false, 'online', 'a', 'b')).assertTrue();
      expect(shouldReplaceLyrics(true, 'online', 'a', 'b')).assertFalse();
      expect(shouldReplaceLyrics(true, 'local', 'a.lrc', 'a.lrc')).assertTrue();
      expect(shouldReplaceLyrics(true, 'local', 'a.lrc', 'b.lrc')).assertFalse();
      expect(shouldReplaceLyrics(true, 'local', '', 'b.lrc')).assertFalse();
    });
  });
}
