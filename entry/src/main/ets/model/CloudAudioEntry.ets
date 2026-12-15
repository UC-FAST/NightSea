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

/** 云端管理列表只展示已上传到云端的条目。 */
export function filterUploadedCloudAudioEntries(entries: CloudAudioEntry[]): CloudAudioEntry[] {
  return entries.filter((entry: CloudAudioEntry): boolean => entry.uploaded);
}
