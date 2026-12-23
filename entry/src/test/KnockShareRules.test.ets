import { describe, expect, it } from '@ohos/hypium';
import { isKnockShareableSong } from '../main/ets/common/KnockShareRules';
import { Song } from '../main/ets/model/Song';

function localSong(filePath: string): Song {
  const song: Song = new Song();
  song.id = 'song-1';
  song.title = 'Song';
  song.filePath = filePath;
  return song;
}

export default function knockShareRulesTest() {
  describe('knock_share_rules', () => {
    it('rejects_missing_song', 0, () => {
      expect(isKnockShareableSong(undefined)).assertFalse();
    });

    it('accepts_local_song_with_file', 0, () => {
      expect(isKnockShareableSong(localSong('/data/song.mp3'))).assertTrue();
    });

    it('rejects_remote_only_song', 0, () => {
      const song: Song = localSong('/data/song.mp3');
      song.remoteOnly = true;
      expect(isKnockShareableSong(song)).assertFalse();
    });

    it('rejects_cloud_only_song', 0, () => {
      const song: Song = localSong('/data/song.mp3');
      song.cloudOnly = true;
      expect(isKnockShareableSong(song)).assertFalse();
    });

    it('rejects_song_without_file_path', 0, () => {
      expect(isKnockShareableSong(localSong(''))).assertFalse();
    });
  });
}
