import { describe, expect, it } from '@ohos/hypium';
import {
  CloudAudioActionResult,
  cloudAudioUploadResultKey
} from '../main/ets/model/CloudAudioActionResult';

export default function cloudAudioFeedbackTest() {
  describe('CloudAudioFeedback', () => {
    it('maps_every_upload_result_to_message_key', 0, () => {
      const actions: CloudAudioActionResult[] = [
        CloudAudioActionResult.SUCCESS,
        CloudAudioActionResult.WIFI_REQUIRED,
        CloudAudioActionResult.NOTHING_TO_TRANSFER,
        CloudAudioActionResult.NOT_LOGGED_IN,
        CloudAudioActionResult.BUSY,
        CloudAudioActionResult.CLOUD_STORAGE_FULL,
        CloudAudioActionResult.FAILED,
        CloudAudioActionResult.LOCAL_STORAGE_FULL
      ];
      const keys: string[] = [
        'cloud_audio_upload_done',
        'cloud_audio_wifi_required',
        'cloud_audio_upload_no_local',
        'cloud_audio_not_logged_in',
        'cloud_audio_busy',
        'cloud_audio_cloud_full',
        'cloud_audio_upload_failed',
        'cloud_audio_upload_failed'
      ];
      for (let i = 0; i < actions.length; i++) {
        expect(cloudAudioUploadResultKey(actions[i])).assertEqual(keys[i]);
      }
    });
  });
}
