export enum SongRemovalReason {
  USER = 0,
  CLOUD_ONLY = 1,
  MISSING_FILE = 2,
  FOLDER_SYNC = 3,
  DISCARD_ADDITIONS = 4,
  REMOTE_DELETE = 5
}

export class SongRemovalOptions {
  deleteSongMetaRows: boolean = false;
  tombstoneSongMetaRows: boolean = false;
  deleteCoverRows: boolean = false;
  deleteSongFileRows: boolean = false;
  deleteSongLyricRows: boolean = false;
  deleteCloudAudioBlobs: boolean = false;
  deleteCloudAudioCopies: boolean = true;
  deleteCloudLibraryCopies: boolean = false;
  cloudLibraryCopiesRequireCloudPath: boolean = false;
  removePlaylistRefs: boolean = false;
}

export function songRemovalOptions(reason: SongRemovalReason,
  cloudSyncEnabled: boolean = true): SongRemovalOptions {
  const options: SongRemovalOptions = new SongRemovalOptions();
  switch (reason) {
    case SongRemovalReason.USER:
      options.tombstoneSongMetaRows = true;
      options.deleteCoverRows = true;
      options.deleteSongFileRows = true;
      options.deleteSongLyricRows = true;
      options.deleteCloudAudioBlobs = true;
      options.deleteCloudAudioCopies = true;
      options.deleteCloudLibraryCopies = true;
      options.cloudLibraryCopiesRequireCloudPath = false;
      options.removePlaylistRefs = true;
      break;
    case SongRemovalReason.CLOUD_ONLY:
      options.deleteCloudAudioCopies = true;
      options.deleteCloudLibraryCopies = true;
      options.cloudLibraryCopiesRequireCloudPath = true;
      break;
    case SongRemovalReason.MISSING_FILE:
      options.deleteCoverRows = true;
      options.deleteSongFileRows = true;
      options.deleteCloudAudioCopies = true;
      break;
    case SongRemovalReason.FOLDER_SYNC:
      options.deleteCloudAudioCopies = false;
      options.removePlaylistRefs = true;
      break;
    case SongRemovalReason.DISCARD_ADDITIONS:
      options.deleteCloudAudioCopies = false;
      break;
    case SongRemovalReason.REMOTE_DELETE:
      options.deleteCloudAudioCopies = true;
      options.deleteCloudLibraryCopies = true;
      options.cloudLibraryCopiesRequireCloudPath = false;
      options.removePlaylistRefs = true;
      break;
  }
  if (!cloudSyncEnabled && reason !== SongRemovalReason.REMOTE_DELETE) {
    // 云同步关闭：本地触发的删除不修改云端 meta/封面/歌词/songfiles/blob；
    // 本地音频副本与 playlist 引用仍按 reason 清理。
    options.deleteSongMetaRows = false;
    options.tombstoneSongMetaRows = false;
    options.deleteCoverRows = false;
    options.deleteSongFileRows = false;
    options.deleteSongLyricRows = false;
    options.deleteCloudAudioBlobs = false;
  }
  return options;
}
