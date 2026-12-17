import { describe, expect, it } from '@ohos/hypium';
import { Song } from '../main/ets/model/Song';
import {
  remainingUploadSongs,
  uploadExistingNames
} from '../main/ets/service/webdav/WebDavUploadRules';

function makeSong(id: string): Song {
  const song: Song = new Song();
  song.id = id;
  song.title = id;
  return song;
}

export default function webDavUploadAuthRulesTest() {
  describe('web_dav_upload_auth_rules', () => {
    it('slices_remaining_songs_from_auth_failed_index', 0, () => {
      const songs: Song[] = [makeSong('a'), makeSong('b'), makeSong('c')];
      const remaining: Song[] = remainingUploadSongs(songs, 1);
      expect(remaining.length).assertEqual(2);
      expect(remaining[0].id).assertEqual('b');
      expect(remaining[1].id).assertEqual('c');
      expect(remainingUploadSongs(songs, -1).length).assertEqual(0);
      expect(remainingUploadSongs(songs, 3).length).assertEqual(0);
    });

    it('builds_existing_names_from_entries_and_uploaded_paths', 0, () => {
      const taken: Set<string> = uploadExistingNames(
        ['Music', 'Song.MP3', '  '],
        ['/upload/Song (1).mp3', '/upload/FLAC.FLAC']
      );
      expect(taken.has('music')).assertTrue();
      expect(taken.has('song.mp3')).assertTrue();
      expect(taken.has('song (1).mp3')).assertTrue();
      expect(taken.has('flac.flac')).assertTrue();
      expect(taken.size).assertEqual(4);
    });
  });
}
