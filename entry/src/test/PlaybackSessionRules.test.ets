import { describe, expect, it } from '@ohos/hypium';
import {
  cardLyricDelay,
  isCardPlaying,
  isDesktopLyricShowable
} from '../main/ets/service/audio/PlaybackSessionRules';

export default function playbackSessionRulesTest() {
  describe('playback_session_rules', () => {
    it('desktop_lyric_visibility_matrix', 0, () => {
      const hasSong: boolean[] = [false, true, true, true, true, true, true];
      const statuses: string[] = ['playing', 'playing', 'paused', 'idle', 'idle', 'prepared', 'completed'];
      const displaySong: boolean[] = [true, false, false, true, false, true, true];
      const expected: boolean[] = [false, true, true, true, false, false, false];
      for (let i = 0; i < hasSong.length; i++) {
        expect(isDesktopLyricShowable(hasSong[i], statuses[i], displaySong[i])).assertEqual(expected[i]);
      }
    });

    it('card_playing_follows_state_and_queued_autoplay', 0, () => {
      expect(isCardPlaying('playing', false)).assertTrue();
      expect(isCardPlaying('idle', true)).assertTrue();
      expect(isCardPlaying('initialized', true)).assertTrue();
      expect(isCardPlaying('prepared', true)).assertTrue();
      expect(isCardPlaying('prepared', false)).assertFalse();
      expect(isCardPlaying('paused', true)).assertFalse();
      expect(isCardPlaying('completed', true)).assertFalse();
    });

    it('card_lyric_delay_throttles_line_updates', 0, () => {
      expect(cardLyricDelay(true, 10, 1000)).assertEqual(0);
      expect(cardLyricDelay(false, 300, 1000)).assertEqual(700);
      expect(cardLyricDelay(false, 1500, 1000)).assertEqual(0);
    });
  });
}
