import { describe, expect, it } from '@ohos/hypium';
import { Song } from '../main/ets/model/Song';
import { countSongsByFolderKey } from '../main/ets/common/FolderSongCounts';
import { pathKeyOf } from '../main/ets/common/PathKey';

function makeSong(id: string, sourceFolder: string): Song {
  const song: Song = new Song();
  song.id = id;
  song.sourceFolder = sourceFolder;
  return song;
}

export default function folderSongCountsTest() {
  describe('countSongsByFolderKey', () => {
    it('counts_each_registered_folder_in_one_pass', 0, () => {
      const folderA: string = '/media/Photo/1/music';
      const folderB: string = '/media/Photo/2/music';
      const songs: Song[] = [
        makeSong('s1', folderA),
        makeSong('s2', folderB),
        makeSong('s3', folderA + '/'),
        makeSong('s4', '/media/Photo/3/other')
      ];
      const counts: Map<string, number> = countSongsByFolderKey(songs, [folderA, folderB, '/media/Photo/9/empty']);
      expect(counts.get(pathKeyOf(folderA))).assertEqual(2);
      expect(counts.get(pathKeyOf(folderB))).assertEqual(1);
      expect(counts.get(pathKeyOf('/media/Photo/9/empty'))).assertEqual(0);
      expect(counts.size).assertEqual(3);
    });

    it('handles_empty_inputs', 0, () => {
      expect(countSongsByFolderKey([], ['/media/x']).get(pathKeyOf('/media/x'))).assertEqual(0);
      expect(countSongsByFolderKey([makeSong('s1', '/media/x')], []).size).assertEqual(0);
    });
  });
}
