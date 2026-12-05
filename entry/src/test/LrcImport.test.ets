import { describe, expect, it } from '@ohos/hypium';
import {
  isLrcOpenUri, lrcFileName, LRC_MIME_TYPE, LRC_UTD_TYPE
} from '../main/ets/common/LrcImport';

export default function lrcImportTest() {
  describe('LrcImport', () => {
    it('detects_lrc_by_extension', 0, () => {
      expect(isLrcOpenUri('file://docs/storage/Users/currentUser/Download/song.lrc', '')).assertTrue();
      expect(isLrcOpenUri('file://docs/storage/Users/currentUser/Download/song.LRC?token=1', '')).assertTrue();
      expect(isLrcOpenUri('file://docs/storage/Users/currentUser/Download/song.mp3', 'general.mp3'))
        .assertFalse();
    });

    it('detects_lrc_by_want_type', 0, () => {
      expect(isLrcOpenUri('file://media/12345', LRC_UTD_TYPE)).assertTrue();
      expect(isLrcOpenUri('content://media/12345', LRC_MIME_TYPE)).assertTrue();
      expect(isLrcOpenUri('content://media/12345', 'general.audio')).assertFalse();
    });

    it('ignores_plain_text_without_lrc_suffix', 0, () => {
      expect(isLrcOpenUri('file://docs/storage/Users/currentUser/Download/notes.txt',
        'general.plain-text')).assertFalse();
    });

    it('extracts_decoded_file_name', 0, () => {
      expect(lrcFileName('file://docs/storage/Users/currentUser/Download/%E6%99%B4%E5%A4%A9.lrc?x=1'))
        .assertEqual('晴天.lrc');
    });
  });
}
