/** 云端音频管理列表条目。 */
export class CloudAudioEntry {
  songId: string = '';
  songKey: string = '';
  title: string = '';
  artist: string = '';
  coverPath: string = '';
  sizeBytes: number = 0;
  uploaded: boolean = false;
  canUpload: boolean = false;
  cloudOnly: boolean = false;
}

/** 云端音频占用汇总。 */
export class CloudAudioUsage {
  count: number = 0;
  bytes: number = 0;
}
