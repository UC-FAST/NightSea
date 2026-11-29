import { describe, expect, it } from '@ohos/hypium';
import { SongKey } from '../main/ets/common/SongKey';
import { Song } from '../main/ets/model/Song';
import {
  CLOUD_AUDIO_PATH_PREFIX, CLOUD_COVER_PATH_PREFIX, CLOUD_FILE_URI_PREFIX
} from '../main/ets/common/CloudConstants';
import { CONTENT_HASH_PREFIX, FINGERPRINT_VERSION } from '../main/ets/common/ContentFingerprint';

export default function coreContractTest() {
  describe('cloud_protocol', () => {
    it('keeps_path_prefixes_stable', 0, () => {
      expect(CLOUD_AUDIO_PATH_PREFIX).assertEqual('audio/');
      expect(CLOUD_COVER_PATH_PREFIX).assertEqual('covers/');
      expect(CLOUD_FILE_URI_PREFIX).assertEqual('cloud://');
    });

    it('keeps_fingerprint_prefix_stable', 0, () => {
      expect(FINGERPRINT_VERSION).assertEqual('v1');
      expect(CONTENT_HASH_PREFIX).assertEqual('v1:');
    });
  });

  describe('song_key', () => {
    it('normalizes_metadata_key', 0, () => {
      expect(SongKey.meta(' Title ', 'Artist', 'Album', 61000))
        .assertEqual('meta:title|artist|album|61');
    });

    it('rounds_metadata_seconds', 0, () => {
      expect(SongKey.metaSec('Title', 'Artist', 'Album', 61.6))
        .assertEqual('meta:title|artist|album|62');
    });

    it('prefers_content_hash', 0, () => {
      const song: Song = new Song();
      song.contentHash = 'v1:abc';
      song.title = 'Title';
      song.artist = 'Artist';
      song.album = 'Album';
      song.durationMs = 61000;
      expect(SongKey.of(song)).assertEqual('v1:abc');
    });

    it('falls_back_to_metadata', 0, () => {
      const song: Song = new Song();
      song.title = 'Title';
      song.artist = 'Artist';
      song.album = 'Album';
      song.durationMs = 61000;
      expect(SongKey.of(song)).assertEqual('meta:title|artist|album|61');
    });
  });
}
