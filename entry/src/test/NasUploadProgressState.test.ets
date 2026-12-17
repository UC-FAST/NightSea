import { describe, expect, it } from '@ohos/hypium';
import {
  NasUploadProgressState
} from '../main/ets/viewmodel/NasUploadProgressState';

export default function nasUploadProgressStateTest() {
  describe('nas_upload_progress_state', () => {
    it('tracks_queue_current_progress_and_completion', 0, () => {
      const state: NasUploadProgressState = new NasUploadProgressState();
      state.beginBatch(['a', 'b']);
      expect(state.isSongQueued('a')).assertTrue();
      expect(state.isSongQueued('b')).assertTrue();
      expect(state.isSongUploadActive('a')).assertTrue();
      expect(state.isSongUploadActive('b')).assertTrue();
      expect(state.isSongUploadActive('c')).assertFalse();
      expect(state.uploadProgressForSong('a')).assertEqual(-1);

      state.startSong('a');
      expect(state.isSongQueued('a')).assertFalse();
      expect(state.isSongQueued('b')).assertTrue();
      expect(state.isSongUploadActive('a')).assertTrue();
      expect(state.isSongUploadActive('b')).assertTrue();
      expect(state.uploadProgressForSong('a')).assertEqual(0);

      state.updateProgress(0.5);
      expect(state.uploadProgressForSong('a')).assertEqual(0.5);
      state.updateProgress(2);
      expect(state.uploadProgressForSong('a')).assertEqual(1);
      state.updateProgress(-1);
      expect(state.uploadProgressForSong('a')).assertEqual(0);

      state.finishSong('a', true);
      expect(state.uploadProgressForSong('a')).assertEqual(-1);
      expect(state.isSongCompleted('a')).assertTrue();
      expect(state.isSongUploadActive('a')).assertFalse();
      expect(state.isSongUploadActive('b')).assertTrue();

      state.startSong('b');
      state.finishSong('b', false);
      expect(state.uploadProgressForSong('b')).assertEqual(-1);
      expect(state.isSongCompleted('b')).assertFalse();
      expect(state.isSongUploadActive('b')).assertFalse();

      state.finishBatch();
      expect(state.isSongQueued('b')).assertFalse();
      expect(state.isSongUploadActive('b')).assertFalse();
      expect(state.currentSongId).assertEqual('');
      state.clear();
      expect(state.isSongCompleted('a')).assertFalse();
      expect(state.completedSongIds.length).assertEqual(0);
    });

    it('clears_previous_completion_when_new_batch_starts', 0, () => {
      const state: NasUploadProgressState = new NasUploadProgressState();
      state.beginBatch(['a']);
      state.startSong('a');
      state.finishSong('a', true);
      expect(state.isSongCompleted('a')).assertTrue();

      state.beginBatch(['b']);
      expect(state.isSongCompleted('a')).assertFalse();
      expect(state.isSongQueued('b')).assertTrue();
      expect(state.uploadProgressForSong('b')).assertEqual(-1);
      state.clear();
    });
  });
}
