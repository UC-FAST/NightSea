import { describe, expect, it } from '@ohos/hypium';
import { MusicFolderSyncResult, MusicFolderSyncSnapshot } from '../main/ets/common/MusicFolderSyncResult';

export default function musicFolderSyncResultTest() {
  describe('MusicFolderSyncResult', () => {
    it('merges_counts_and_flags', 0, () => {
      const a: MusicFolderSyncResult = new MusicFolderSyncResult();
      a.added = 2;
      a.failed = 1;
      a.keptEmpty = true;
      const b: MusicFolderSyncResult = new MusicFolderSyncResult();
      b.added = 3;
      b.skipped = 4;
      b.ok = false;
      b.error = 'denied';
      b.keptPartial = true;
      a.merge(b);
      expect(a.added).assertEqual(5);
      expect(a.failed).assertEqual(1);
      expect(a.skipped).assertEqual(4);
      expect(a.ok).assertFalse();
      expect(a.error).assertEqual('denied');
      expect(a.keptEmpty).assertTrue();
      expect(a.keptPartial).assertTrue();
    });

    it('keeps_first_error', 0, () => {
      const a: MusicFolderSyncResult = new MusicFolderSyncResult();
      a.error = 'first';
      const b: MusicFolderSyncResult = new MusicFolderSyncResult();
      b.error = 'second';
      a.merge(b);
      expect(a.error).assertEqual('first');
    });

    it('detects_library_changes', 0, () => {
      let result: MusicFolderSyncResult = new MusicFolderSyncResult();
      expect(result.hasLibraryChanges()).assertFalse();
      result.skipped = 3;
      result.lyricsImported = 2;
      result.blocked = 1;
      result.failed = 1;
      expect(result.hasLibraryChanges()).assertFalse();
      result.added = 1;
      expect(result.hasLibraryChanges()).assertTrue();

      result = new MusicFolderSyncResult();
      result.removed = 1;
      expect(result.hasLibraryChanges()).assertTrue();

      result = new MusicFolderSyncResult();
      result.updated = 1;
      expect(result.hasLibraryChanges()).assertTrue();
    });

    it('snapshot_defaults_are_editable', 0, () => {
      const snapshot: MusicFolderSyncSnapshot = new MusicFolderSyncSnapshot();
      snapshot.uri = 'file://music';
      snapshot.scannedKeys.add('a.mp3');
      snapshot.deletable = true;
      expect(snapshot.uri).assertEqual('file://music');
      expect(snapshot.scannedKeys.has('a.mp3')).assertTrue();
      expect(snapshot.deletable).assertTrue();
    });
  });
}
