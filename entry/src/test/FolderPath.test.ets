import { describe, expect, it } from '@ohos/hypium';
import { ROOT_FOLDER_NAME } from '../main/ets/common/Constants';
import {
  displayUserPath,
  ensureTrailingSlash,
  folderName,
  isAudioPath,
  joinUri,
  normalizeRelative,
  stripExtension
} from '../main/ets/common/FolderPath';

export default function folderPathTest() {
  describe('FolderPath', () => {
    it('shortens_user_storage_paths', 0, () => {
      expect(displayUserPath('file://docs/storage/users/currentuser/Music'))
        .assertEqual('~/Music');
      expect(displayUserPath('/storage/users/currentuser/Music/Mix'))
        .assertEqual('~/Music/Mix');
      expect(displayUserPath('/data/local/tmp')).assertEqual('/data/local/tmp');
      expect(displayUserPath('file://docs/storage/users/currentuser')).assertEqual('~/');
    });

    it('extracts_folder_name_from_uri', 0, () => {
      expect(folderName('file://docs/storage/users/currentuser/Music/?token=1'))
        .assertEqual('Music');
      expect(folderName('file://docs/My%20Music')).assertEqual('My Music');
      expect(folderName('')).assertEqual(ROOT_FOLDER_NAME);
    });

    it('keeps_single_trailing_slash', 0, () => {
      expect(ensureTrailingSlash('~/Music')).assertEqual('~/Music/');
      expect(ensureTrailingSlash('~/Music/')).assertEqual('~/Music/');
      expect(ensureTrailingSlash('')).assertEqual('');
    });

    it('joins_relative_paths', 0, () => {
      expect(joinUri('file://x/', 'a/b.mp3')).assertEqual('file://x/a/b.mp3');
      expect(joinUri('file://x', '/a/b.mp3')).assertEqual('file://x/a/b.mp3');
      expect(normalizeRelative('///a/b')).assertEqual('a/b');
    });

    it('strips_last_extension_only', 0, () => {
      expect(stripExtension('song.name.mp3')).assertEqual('song.name');
      expect(stripExtension('.hidden')).assertEqual('.hidden');
      expect(stripExtension('noext')).assertEqual('noext');
    });

    it('recognizes_audio_suffixes', 0, () => {
      expect(isAudioPath('a.mp3')).assertTrue();
      expect(isAudioPath('a.flac')).assertTrue();
      expect(isAudioPath('a.txt')).assertFalse();
    });
  });
}
