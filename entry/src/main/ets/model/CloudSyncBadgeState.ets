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

/** 云端角标对应的本地化文案 key；HIDDEN 返回空串。 */
export function cloudSyncBadgeLabelKey(state: number): string {
  if (state === CloudSyncBadgeState.UPLOADING) {
    return 'cloud_sync_uploading';
  }
  if (state === CloudSyncBadgeState.UPLOADED) {
    return 'cloud_sync_uploaded';
  }
  if (state === CloudSyncBadgeState.NOT_UPLOADED) {
    return 'cloud_sync_not_uploaded';
  }
  if (state === CloudSyncBadgeState.DOWNLOADING) {
    return 'cloud_sync_downloading';
  }
  if (state === CloudSyncBadgeState.CLOUD_AND_LOCAL) {
    return 'cloud_sync_cloud_and_local';
  }
  if (state === CloudSyncBadgeState.LOADING) {
    return 'cloud_sync_syncing';
  }
  return state === CloudSyncBadgeState.HIDDEN ? '' : 'cloud_only_a11y';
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

/** 角标状态是否代表云端已有/正在同步该歌曲；用于删除确认文案。 */
export function cloudSyncBadgeHasCloudData(state: number): boolean {
  return state === CloudSyncBadgeState.UPLOADED || state === CloudSyncBadgeState.CLOUD_AND_LOCAL ||
    state === CloudSyncBadgeState.UPLOADING || state === CloudSyncBadgeState.DOWNLOADING ||
    state === CloudSyncBadgeState.LOADING;
}
