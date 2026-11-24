/** 歌曲封面右下角云端角标状态。 */
export enum CloudSyncBadgeState {
  HIDDEN = -1,
  UPLOADING = 0,
  UPLOADED = 1,
  NOT_UPLOADED = 2,
  DOWNLOADING = 3,
  CLOUD_AND_LOCAL = 4,
  LOADING = 5
}

export function cloudSyncBadgeIconName(state: number): string {
  if (state === CloudSyncBadgeState.UPLOADING) {
    return 'cloud-uploading';
  }
  if (state === CloudSyncBadgeState.UPLOADED) {
    return 'cloud-uploaded';
  }
  if (state === CloudSyncBadgeState.NOT_UPLOADED) {
    return 'cloud-not-uploaded';
  }
  if (state === CloudSyncBadgeState.DOWNLOADING) {
    return 'cloud-downloading';
  }
  if (state === CloudSyncBadgeState.CLOUD_AND_LOCAL) {
    return 'cloud-local';
  }
  if (state === CloudSyncBadgeState.LOADING) {
    return 'cloud-syncing';
  }
  return 'cloud';
}
