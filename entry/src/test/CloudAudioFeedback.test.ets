import { describe, expect, it } from '@ohos/hypium';
import {
  CloudAudioActionResult,
  cloudAudioUploadResultKey
} from '../main/ets/model/CloudAudioActionResult';

export default function cloudAudioFeedbackTest() {
  describe('CloudAudioFeedback', () => {
    it('maps_success_to_upload_done', 0, () => {
      expect(cloudAudioUploadResultKey(CloudAudioActionResult.SUCCESS))
        .assertEqual('cloud_audio_upload_done');
    });

    it('maps_wifi_required', 0, () => {
      expect(cloudAudioUploadResultKey(CloudAudioActionResult.WIFI_REQUIRED))
        .assertEqual('cloud_audio_wifi_required');
    });

    it('maps_nothing_to_transfer', 0, () => {
      expect(cloudAudioUploadResultKey(CloudAudioActionResult.NOTHING_TO_TRANSFER))
        .assertEqual('cloud_audio_upload_no_local');
    });

    it('maps_not_logged_in', 0, () => {
      expect(cloudAudioUploadResultKey(CloudAudioActionResult.NOT_LOGGED_IN))
        .assertEqual('cloud_audio_not_logged_in');
    });

    it('maps_busy', 0, () => {
      expect(cloudAudioUploadResultKey(CloudAudioActionResult.BUSY))
        .assertEqual('cloud_audio_busy');
    });

    it('maps_cloud_storage_full', 0, () => {
      expect(cloudAudioUploadResultKey(CloudAudioActionResult.CLOUD_STORAGE_FULL))
        .assertEqual('cloud_audio_cloud_full');
    });

    it('maps_failed_and_local_storage_full_to_upload_failed', 0, () => {
      expect(cloudAudioUploadResultKey(CloudAudioActionResult.FAILED))
        .assertEqual('cloud_audio_upload_failed');
      expect(cloudAudioUploadResultKey(CloudAudioActionResult.LOCAL_STORAGE_FULL))
        .assertEqual('cloud_audio_upload_failed');
    });
  });
}
