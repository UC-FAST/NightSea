import { describe, expect, it } from '@ohos/hypium';
import { Song } from '../main/ets/model/Song';
import { normalizeSongFields } from '../main/ets/model/SongNormalize';

export default function songNormalizeTest() {
  describe('song_normalize', () => {
    it('normalizes_invalid_numbers', 0, () => {
      const song: Song = new Song();
      song.trackNo = -3;
      song.durationMs = Number.NaN;
      song.addedAt = Number.NaN;
      song.size = Number.NaN;
      song.modifiedAt = Number.NaN;
      song.loudnessGainDb = Number.NaN;
      song.loudnessPeak = -1;
      normalizeSongFields(song);
      expect(song.trackNo).assertEqual(0);
      expect(song.durationMs).assertEqual(0);
      expect(song.addedAt).assertEqual(0);
      expect(song.size).assertEqual(0);
      expect(song.modifiedAt).assertEqual(0);
      expect(song.loudnessGainDb).assertEqual(0);
      expect(song.loudnessPeak).assertEqual(0);
    });

    it('keeps_valid_values_and_floors_track_number', 0, () => {
      const song: Song = new Song();
      song.trackNo = 3.9;
      song.durationMs = 120000;
      song.addedAt = 10;
      song.size = 2048;
      song.modifiedAt = 20;
      song.loudnessGainDb = -5.5;
      song.loudnessPeak = 0.8;
      song.loudnessReady = true;
      song.cloudOnly = true;
      normalizeSongFields(song);
      expect(song.trackNo).assertEqual(3);
      expect(song.durationMs).assertEqual(120000);
      expect(song.addedAt).assertEqual(10);
      expect(song.size).assertEqual(2048);
      expect(song.modifiedAt).assertEqual(20);
      expect(song.loudnessGainDb).assertEqual(-5.5);
      expect(song.loudnessPeak).assertEqual(0.8);
      expect(song.loudnessReady).assertTrue();
      expect(song.cloudOnly).assertTrue();
    });
  });
}
