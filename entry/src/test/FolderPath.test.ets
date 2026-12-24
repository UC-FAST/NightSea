import { describe, expect, it } from '@ohos/hypium';
import { ROOT_FOLDER_NAME } from '../main/ets/common/Constants';
import {
  decodeUriComponentSafe,
  displayUserPath,
  ensureTrailingSlash,
  extensionWithDot,
  fileExtension,
  fileExtensionOr,
  fileExtensionRaw,
  fileNameOf,
  fileStem,
  folderName,
  isAudioPath,
  joinUri,
  normalizeRelative,
  parentFolderName,
  replaceInvalidFileNameChars,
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

    it('extracts_parent_folder_name_from_file_uri', 0, () => {
      expect(parentFolderName('file://docs/storage/Users/currentUser/Download/song.mp3'))
        .assertEqual('Download');
      expect(parentFolderName('file://docs/storage/Users/currentUser/Music/My%20Album/a.flac?token=1'))
        .assertEqual('My Album');
      expect(parentFolderName('file://docs/storage/Users/currentUser/Documents/a.mp3#part'))
        .assertEqual('Documents');
      expect(parentFolderName('/storage/users/currentuser/Music/Album/a.mp3')).assertEqual('Album');
      expect(parentFolderName('file://docs/storage/Users/currentUser/Music/Album/')).assertEqual('Music');
    });

    it('falls_back_to_root_folder_when_parent_is_unknown', 0, () => {
      expect(parentFolderName('')).assertEqual(ROOT_FOLDER_NAME);
      expect(parentFolderName('song.mp3')).assertEqual(ROOT_FOLDER_NAME);
      expect(parentFolderName('file://song.mp3')).assertEqual(ROOT_FOLDER_NAME);
      expect(parentFolderName('file://docs/storage/Users/currentUser/song.mp3'))
        .assertEqual(ROOT_FOLDER_NAME);
      expect(parentFolderName('file://media/Audio/12/song.mp3')).assertEqual(ROOT_FOLDER_NAME);
      expect(parentFolderName('file://docs/storage/Users/currentUser/')).assertEqual(ROOT_FOLDER_NAME);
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
      expect(fileStem('file://docs/My%20Song.mp3?token=1')).assertEqual('My Song');
    });

    it('extracts_file_names_and_extensions', 0, () => {
      expect(fileNameOf('file://docs/My%20Song.mp3?token=1')).assertEqual('My Song.mp3');
      expect(fileNameOf('/storage/music/a.flac#part')).assertEqual('a.flac');
      expect(fileExtensionRaw('/music/A.MP3')).assertEqual('MP3');
      expect(fileExtension('/music/A.MP3')).assertEqual('mp3');
      expect(fileExtension('/music/song')).assertEqual('');
      expect(fileExtension('/music/a.b/song')).assertEqual('');
      expect(fileExtensionOr('/music/song', 'mp3')).assertEqual('mp3');
      expect(extensionWithDot('/music/song.MP3')).assertEqual('.MP3');
      expect(extensionWithDot('/music/song')).assertEqual('');
    });

    it('recognizes_audio_suffixes', 0, () => {
      expect(isAudioPath('a.mp3')).assertTrue();
      expect(isAudioPath('a.flac')).assertTrue();
      expect(isAudioPath('a.txt')).assertFalse();
    });

    it('decodes_uri_and_sanitizes_file_names', 0, () => {
      expect(decodeUriComponentSafe('My%20Song')).assertEqual('My Song');
      expect(decodeUriComponentSafe('%E0%A4%A')).assertEqual('%E0%A4%A');
      expect(replaceInvalidFileNameChars('a:b/c\\d?e*f"g<h>i|j\u0001k\u007fl'))
        .assertEqual('a_b_c_d_e_f_g_h_i_j_k_l');
    });
  });
}
