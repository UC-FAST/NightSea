export enum CloudAudioActionResult {
  SUCCESS = 0,
  WIFI_REQUIRED = 1,
  NOTHING_TO_TRANSFER = 2,
  NOT_LOGGED_IN = 3,
  BUSY = 4,
  FAILED = 5,
  CLOUD_STORAGE_FULL = 6,
  LOCAL_STORAGE_FULL = 7
}

/** 上传结果对应的 Toast 文案 Key；单曲/批量入口共用。 */
export function cloudAudioUploadResultKey(result: CloudAudioActionResult): string {
  switch (result) {
    case CloudAudioActionResult.SUCCESS:
      return 'cloud_audio_upload_done';
    case CloudAudioActionResult.WIFI_REQUIRED:
      return 'cloud_audio_wifi_required';
    case CloudAudioActionResult.NOTHING_TO_TRANSFER:
      return 'cloud_audio_upload_no_local';
    case CloudAudioActionResult.NOT_LOGGED_IN:
      return 'cloud_audio_not_logged_in';
    case CloudAudioActionResult.BUSY:
      return 'cloud_audio_busy';
    case CloudAudioActionResult.CLOUD_STORAGE_FULL:
      return 'cloud_audio_cloud_full';
    default:
      return 'cloud_audio_upload_failed';
  }
}
