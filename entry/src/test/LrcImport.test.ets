import { describe, expect, it } from '@ohos/hypium';
import {
  isLrcOpenUri, LRC_MIME_TYPE, LRC_UTD_TYPE
} from '../main/ets/common/LrcImport';

export default function lrcImportTest() {
  describe('LrcImport', () => {
    it('classifies_lrc_open_uris_by_extension_and_want_type', 0, () => {
      expect(isLrcOpenUri('file://docs/storage/Users/currentUser/Download/song.lrc', '')).assertTrue();
      expect(isLrcOpenUri('file://docs/storage/Users/currentUser/Download/song.LRC?token=1', '')).assertTrue();
      expect(isLrcOpenUri('file://docs/storage/Users/currentUser/Download/song.mp3', 'general.mp3'))
        .assertFalse();

      expect(isLrcOpenUri('file://media/12345', LRC_UTD_TYPE)).assertTrue();
      expect(isLrcOpenUri('content://media/12345', LRC_MIME_TYPE)).assertTrue();
      expect(isLrcOpenUri('content://media/12345', 'general.audio')).assertFalse();
      expect(isLrcOpenUri('file://docs/storage/Users/currentUser/Download/notes.txt',
        'general.plain-text')).assertFalse();
    });
  });
}
