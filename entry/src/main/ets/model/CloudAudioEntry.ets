import { PinyinHelper } from '../common/PinyinHelper';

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

/** 云端管理列表只展示已上传到云端的条目。 */
export function filterUploadedCloudAudioEntries(entries: CloudAudioEntry[]): CloudAudioEntry[] {
  return entries.filter((entry: CloudAudioEntry): boolean => entry.uploaded);
}

/** 按歌名或歌手过滤云端条目，支持原文、全拼与首字母。 */
export function filterCloudAudioEntriesByQuery(entries: CloudAudioEntry[], searchText: string): CloudAudioEntry[] {
  const query: string = PinyinHelper.normalizeQuery(searchText);
  if (query.length === 0) {
    return entries;
  }
  return entries.filter((entry: CloudAudioEntry): boolean => {
    return PinyinHelper.matchesNormalized(entry.title, query) ||
      PinyinHelper.matchesNormalized(entry.artist, query);
  });
}
