import { CLOUD_FILE_URI_PREFIX } from './CloudConstants';
import { SongKey } from './SongKey';
import { CloudBadgeUiState } from '../model/CloudBadgeUiState';
import { Song } from '../model/Song';

/** 仅本地可上传：有本地音频、云端未上传、未在上传、云状态已就绪。 */
export function isLocalOnlyUploadable(song: Song | undefined,
  badge: CloudBadgeUiState): boolean {
  if (song === undefined || song.cloudOnly || !badge.songStatusReady) {
    return false;
  }
  if (song.filePath.length === 0 || song.filePath.startsWith(CLOUD_FILE_URI_PREFIX)) {
    return false;
  }
  const key: string = SongKey.of(song);
  if (key.length === 0) {
    return false;
  }
  return !badge.songFileKeys.has(key) && !badge.songUploadingKeys.has(key);
}

/** 按选中顺序过滤出仅本地可上传的歌曲 id。 */
export function filterLocalOnlyUploadable(ids: string[],
  songById: (id: string) => Song | undefined,
  badge: CloudBadgeUiState): string[] {
  const result: string[] = [];
  for (let i = 0; i < ids.length; i++) {
    const song: Song | undefined = songById(ids[i]);
    if (isLocalOnlyUploadable(song, badge)) {
      result.push(ids[i]);
    }
  }
  return result;
}
