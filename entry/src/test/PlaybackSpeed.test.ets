import { describe, expect, it } from '@ohos/hypium';
import {
  DEFAULT_PLAYBACK_SPEED, isPlaybackSpeedSupported, PLAYBACK_SPEED_MAX, PLAYBACK_SPEED_MIN,
  PLAYBACK_SPEED_STEP, PLAYBACK_SPEEDS, playbackSpeedLabel, snapPlaybackSpeed
} from '../main/ets/model/PlaybackSpeed';

export default function playbackSpeedTest() {
  describe('playback_speed', () => {
    it('snaps_slider_values_to_seven_supported_speeds', 0, () => {
      expect(snapPlaybackSpeed(0.4)).assertEqual(0.5);
      expect(snapPlaybackSpeed(2.6)).assertEqual(2.0);
      expect(snapPlaybackSpeed(0.6)).assertEqual(0.5);
      expect(snapPlaybackSpeed(0.7)).assertEqual(0.75);
      expect(snapPlaybackSpeed(1.12)).assertEqual(1.0);
      expect(snapPlaybackSpeed(1.8)).assertEqual(1.75);
      expect(snapPlaybackSpeed(1.88)).assertEqual(2.0);
      expect(snapPlaybackSpeed(1.0)).assertEqual(1.0);
      expect(snapPlaybackSpeed(1.25)).assertEqual(1.25);
      expect(snapPlaybackSpeed(2.0)).assertEqual(2.0);
    });

    it('formats_labels_for_all_speeds_with_fallback', 0, () => {
      expect(playbackSpeedLabel(0.5)).assertEqual('0.5x');
      expect(playbackSpeedLabel(0.75)).assertEqual('0.75x');
      expect(playbackSpeedLabel(1.0)).assertEqual('1.0x');
      expect(playbackSpeedLabel(1.25)).assertEqual('1.25x');
      expect(playbackSpeedLabel(1.5)).assertEqual('1.5x');
      expect(playbackSpeedLabel(1.75)).assertEqual('1.75x');
      expect(playbackSpeedLabel(2.0)).assertEqual('2.0x');
      expect(playbackSpeedLabel(1.1)).assertEqual('1.0x');
    });

    it('keeps_speed_levels_consistent_with_range_constants', 0, () => {
      expect(PLAYBACK_SPEEDS.length).assertEqual(7);
      expect(PLAYBACK_SPEEDS[0]).assertEqual(PLAYBACK_SPEED_MIN);
      expect(PLAYBACK_SPEEDS[PLAYBACK_SPEEDS.length - 1]).assertEqual(PLAYBACK_SPEED_MAX);
      expect(PLAYBACK_SPEED_STEP).assertEqual(0.25);
      for (let i = 0; i < PLAYBACK_SPEEDS.length; i++) {
        expect(isPlaybackSpeedSupported(PLAYBACK_SPEEDS[i])).assertTrue();
      }
      expect(isPlaybackSpeedSupported(DEFAULT_PLAYBACK_SPEED)).assertTrue();
      expect(isPlaybackSpeedSupported(1.1)).assertFalse();
    });
  });
}
