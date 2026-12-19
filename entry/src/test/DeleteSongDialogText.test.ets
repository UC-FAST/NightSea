import { describe, expect, it } from '@ohos/hypium';
import { deleteSongMessageKey } from '../main/ets/common/DeleteSongDialogText';

export default function deleteSongDialogTextTest() {
  describe('deleteSongDialogText', () => {
    it('selects_single_local_key', 0, () => {
      expect(deleteSongMessageKey(true, false, false)).assertEqual('delete_song_message_one_local');
    });

    it('selects_single_local_owned_key', 0, () => {
      expect(deleteSongMessageKey(true, true, false)).assertEqual('delete_song_message_one_local_owned');
    });

    it('selects_single_cloud_key', 0, () => {
      expect(deleteSongMessageKey(true, false, true)).assertEqual('delete_song_message_one_cloud');
    });

    it('selects_single_cloud_owned_key', 0, () => {
      expect(deleteSongMessageKey(true, true, true)).assertEqual('delete_song_message_one_cloud_owned');
    });

    it('selects_many_local_key', 0, () => {
      expect(deleteSongMessageKey(false, false, false)).assertEqual('delete_song_message_many_local');
    });

    it('selects_many_local_owned_key', 0, () => {
      expect(deleteSongMessageKey(false, true, false)).assertEqual('delete_song_message_many_local_owned');
    });

    it('selects_many_cloud_key', 0, () => {
      expect(deleteSongMessageKey(false, false, true)).assertEqual('delete_song_message_many_cloud');
    });

    it('selects_many_cloud_owned_key', 0, () => {
      expect(deleteSongMessageKey(false, true, true)).assertEqual('delete_song_message_many_cloud_owned');
    });
  });
}
