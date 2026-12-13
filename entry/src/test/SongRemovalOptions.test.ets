import { describe, expect, it } from '@ohos/hypium';
import {
  SongRemovalOptions, SongRemovalReason, songRemovalOptions
} from '../main/ets/common/SongRemovalOptions';

export default function songRemovalOptionsTest() {
  describe('songRemovalOptions', () => {
    it('configures_user_delete', 0, () => {
      const options: SongRemovalOptions = songRemovalOptions(SongRemovalReason.USER);
      expect(options.deleteSongMetaRows).assertFalse();
      expect(options.tombstoneSongMetaRows).assertTrue();
      expect(options.deleteCoverRows).assertTrue();
      expect(options.deleteSongFileRows).assertTrue();
      expect(options.deleteSongLyricRows).assertTrue();
      expect(options.deleteCloudAudioBlobs).assertTrue();
      expect(options.deleteCloudAudioCopies).assertTrue();
      expect(options.deleteCloudLibraryCopies).assertTrue();
      expect(options.cloudLibraryCopiesRequireCloudPath).assertFalse();
      expect(options.removePlaylistRefs).assertTrue();
    });

    it('keeps_cloud_rows_when_sync_disabled', 0, () => {
      const options: SongRemovalOptions = songRemovalOptions(SongRemovalReason.USER, false);
      expect(options.deleteSongMetaRows).assertFalse();
      expect(options.tombstoneSongMetaRows).assertFalse();
      expect(options.deleteCoverRows).assertFalse();
      expect(options.deleteSongFileRows).assertFalse();
      expect(options.deleteSongLyricRows).assertFalse();
      expect(options.deleteCloudAudioBlobs).assertFalse();
      expect(options.deleteCloudAudioCopies).assertTrue();
      expect(options.deleteCloudLibraryCopies).assertTrue();
      expect(options.removePlaylistRefs).assertTrue();
    });

    it('keeps_cloud_rows_for_missing_file_when_sync_disabled', 0, () => {
      const options: SongRemovalOptions = songRemovalOptions(SongRemovalReason.MISSING_FILE, false);
      expect(options.deleteCoverRows).assertFalse();
      expect(options.deleteSongFileRows).assertFalse();
      expect(options.deleteSongLyricRows).assertFalse();
      expect(options.deleteCloudAudioBlobs).assertFalse();
      expect(options.deleteCloudAudioCopies).assertTrue();
    });

    it('configures_cloud_only_removal', 0, () => {
      const options: SongRemovalOptions = songRemovalOptions(SongRemovalReason.CLOUD_ONLY);
      expect(options.deleteSongMetaRows).assertFalse();
      expect(options.deleteCoverRows).assertFalse();
      expect(options.deleteSongFileRows).assertFalse();
      expect(options.deleteSongLyricRows).assertFalse();
      expect(options.deleteCloudAudioBlobs).assertFalse();
      expect(options.deleteCloudAudioCopies).assertTrue();
      expect(options.deleteCloudLibraryCopies).assertTrue();
      expect(options.cloudLibraryCopiesRequireCloudPath).assertTrue();
      expect(options.removePlaylistRefs).assertFalse();
    });

    it('configures_missing_file_prune', 0, () => {
      const options: SongRemovalOptions = songRemovalOptions(SongRemovalReason.MISSING_FILE);
      expect(options.deleteSongMetaRows).assertFalse();
      expect(options.deleteCoverRows).assertTrue();
      expect(options.deleteSongFileRows).assertTrue();
      expect(options.deleteSongLyricRows).assertFalse();
      expect(options.deleteCloudAudioBlobs).assertFalse();
      expect(options.deleteCloudAudioCopies).assertTrue();
      expect(options.deleteCloudLibraryCopies).assertFalse();
      expect(options.removePlaylistRefs).assertFalse();
    });

    it('configures_folder_sync_removal', 0, () => {
      const options: SongRemovalOptions = songRemovalOptions(SongRemovalReason.FOLDER_SYNC);
      expect(options.deleteSongMetaRows).assertFalse();
      expect(options.deleteCoverRows).assertFalse();
      expect(options.deleteSongFileRows).assertFalse();
      expect(options.deleteSongLyricRows).assertFalse();
      expect(options.deleteCloudAudioBlobs).assertFalse();
      expect(options.deleteCloudAudioCopies).assertFalse();
      expect(options.deleteCloudLibraryCopies).assertFalse();
      expect(options.removePlaylistRefs).assertTrue();
    });

    it('configures_remote_delete', 0, () => {
      const options: SongRemovalOptions = songRemovalOptions(SongRemovalReason.REMOTE_DELETE);
      expect(options.deleteSongMetaRows).assertFalse();
      expect(options.tombstoneSongMetaRows).assertFalse();
      expect(options.deleteCoverRows).assertFalse();
      expect(options.deleteSongFileRows).assertFalse();
      expect(options.deleteSongLyricRows).assertFalse();
      expect(options.deleteCloudAudioBlobs).assertFalse();
      expect(options.deleteCloudAudioCopies).assertTrue();
      expect(options.deleteCloudLibraryCopies).assertTrue();
      expect(options.cloudLibraryCopiesRequireCloudPath).assertFalse();
      expect(options.removePlaylistRefs).assertTrue();
    });

    it('configures_discard_additions', 0, () => {
      const options: SongRemovalOptions = songRemovalOptions(SongRemovalReason.DISCARD_ADDITIONS);
      expect(options.deleteSongMetaRows).assertFalse();
      expect(options.deleteCoverRows).assertFalse();
      expect(options.deleteSongFileRows).assertFalse();
      expect(options.deleteSongLyricRows).assertFalse();
      expect(options.deleteCloudAudioBlobs).assertFalse();
      expect(options.deleteCloudAudioCopies).assertFalse();
      expect(options.deleteCloudLibraryCopies).assertFalse();
      expect(options.removePlaylistRefs).assertFalse();
    });
  });
}
