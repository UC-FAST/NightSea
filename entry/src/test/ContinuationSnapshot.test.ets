import { describe, expect, it } from '@ohos/hypium';
import { DEFAULT_PLAYBACK_SPEED, PLAYBACK_SPEEDS } from '../main/ets/model/PlaybackSpeed';
import {
  CONTINUE_SCHEMA_VERSION, ContinuationSnapshot, normalizeContinuationPlaybackSpeed
} from '../main/ets/model/ContinuationSnapshot';

export default function continuationSnapshotTest() {
  describe('ContinuationSnapshot', () => {
    it('uses_schema_version_1_and_default_speed', 0, () => {
      const snapshot: ContinuationSnapshot = new ContinuationSnapshot();
      expect(snapshot.schemaVersion).assertEqual(CONTINUE_SCHEMA_VERSION);
      expect(snapshot.playbackSpeed).assertEqual(DEFAULT_PLAYBACK_SPEED);
    });

    it('keeps_all_supported_speeds', 0, () => {
      for (let i = 0; i < PLAYBACK_SPEEDS.length; i++) {
        expect(normalizeContinuationPlaybackSpeed(PLAYBACK_SPEEDS[i]))
          .assertEqual(PLAYBACK_SPEEDS[i]);
      }
    });

    it('falls_back_for_unsupported_speeds', 0, () => {
      expect(normalizeContinuationPlaybackSpeed(0)).assertEqual(DEFAULT_PLAYBACK_SPEED);
      expect(normalizeContinuationPlaybackSpeed(1.1)).assertEqual(DEFAULT_PLAYBACK_SPEED);
      expect(normalizeContinuationPlaybackSpeed(3)).assertEqual(DEFAULT_PLAYBACK_SPEED);
      expect(normalizeContinuationPlaybackSpeed(Number.NaN)).assertEqual(DEFAULT_PLAYBACK_SPEED);
    });

    it('normalizes_old_snapshot_without_speed', 0, () => {
      const snapshot: ContinuationSnapshot =
        JSON.parse('{"schemaVersion":1,"songId":"old"}') as ContinuationSnapshot;
      expect(normalizeContinuationPlaybackSpeed(snapshot.playbackSpeed))
        .assertEqual(DEFAULT_PLAYBACK_SPEED);
    });
  });
}
