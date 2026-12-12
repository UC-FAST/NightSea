import { describe, expect, it } from '@ohos/hypium';
import { OnlineLyricsMemory } from '../main/ets/viewmodel/controllers/OnlineLyricsMemory';

export default function onlineLyricsMemoryTest() {
  describe('online_lyrics_memory', () => {
    it('stores_and_reads_session_lyrics', 0, () => {
      const memory: OnlineLyricsMemory = new OnlineLyricsMemory();
      expect(memory.has('nas:a:/song.mp3')).assertFalse();
      memory.remember('nas:a:/song.mp3', '[00:01.00]line', 'netease');
      expect(memory.has('nas:a:/song.mp3')).assertTrue();
      expect(memory.get('nas:a:/song.mp3')).assertEqual('[00:01.00]line');
      expect(memory.getSource('nas:a:/song.mp3')).assertEqual('netease');
      expect(memory.get('missing')).assertEqual('');
    });

    it('tracks_misses_and_clears_them_on_remember', 0, () => {
      const memory: OnlineLyricsMemory = new OnlineLyricsMemory();
      memory.markMiss('song');
      expect(memory.isMiss('song')).assertTrue();
      memory.remember('song', 'lyrics');
      expect(memory.isMiss('song')).assertFalse();
      memory.clearMiss('song');
      expect(memory.isMiss('song')).assertFalse();
    });

    it('evicts_oldest_content_after_capacity', 0, () => {
      const memory: OnlineLyricsMemory = new OnlineLyricsMemory();
      for (let i = 0; i < 32; i++) {
        memory.remember(`song-${i}`, `lyrics-${i}`);
      }
      expect(memory.has('song-0')).assertTrue();
      memory.remember('song-32', 'lyrics-32');
      expect(memory.has('song-0')).assertFalse();
      expect(memory.has('song-1')).assertTrue();
      expect(memory.has('song-32')).assertTrue();
    });

    it('refreshes_order_when_content_is_replaced', 0, () => {
      const memory: OnlineLyricsMemory = new OnlineLyricsMemory();
      memory.remember('a', 'one', 'netease');
      memory.remember('b', 'two', 'qq');
      memory.remember('a', 'updated', 'lrclib');
      for (let i = 0; i < 30; i++) {
        memory.remember(`c-${i}`, `lyrics-${i}`, 'lrclib');
      }
      memory.remember('d', 'last', 'qq');
      expect(memory.has('b')).assertFalse();
      expect(memory.has('a')).assertTrue();
      expect(memory.get('a')).assertEqual('updated');
      expect(memory.getSource('a')).assertEqual('lrclib');
      memory.forget('a');
      expect(memory.has('a')).assertFalse();
      expect(memory.getSource('a')).assertEqual('');
    });
  });
}
