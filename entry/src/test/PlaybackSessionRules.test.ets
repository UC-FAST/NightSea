import { describe, expect, it } from '@ohos/hypium';
import {
  cardLyricDelay,
  isCardPlaying,
  isDesktopLyricShowable
} from '../main/ets/service/audio/PlaybackSessionRules';

export default function playbackSessionRulesTest() {
  describe('playback_session_rules', () => {
    it('desktop_lyric_hidden_without_song', 0, () => {
      expect(isDesktopLyricShowable(false, 'playing', true)).assertFalse();
    });

    it('desktop_lyric_shown_when_playing_or_paused', 0, () => {
      expect(isDesktopLyricShowable(true, 'playing', false)).assertTrue();
      expect(isDesktopLyricShowable(true, 'paused', false)).assertTrue();
    });

    it('desktop_lyric_idle_only_for_display_song', 0, () => {
      expect(isDesktopLyricShowable(true, 'idle', true)).assertTrue();
      expect(isDesktopLyricShowable(true, 'idle', false)).assertFalse();
      expect(isDesktopLyricShowable(true, 'prepared', true)).assertFalse();
      expect(isDesktopLyricShowable(true, 'completed', true)).assertFalse();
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
