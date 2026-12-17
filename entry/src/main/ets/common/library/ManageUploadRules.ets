/** 管理栏合并上传按钮的点击决策。 */
export enum ManageUploadAction {
  NONE = 0,
  DIRECT_CLOUD = 1,
  DIRECT_NAS = 2,
  OPEN_MENU = 3
}

/** 云端批量上传对当前选中项是否可用。 */
export function isManageCloudUploadEnabled(cloudAvailable: boolean,
  cloudUploadableCount: number): boolean {
  return cloudAvailable && cloudUploadableCount > 0;
}

/** NAS 批量上传对当前选中项是否可用。 */
export function isManageNasUploadEnabled(nasConnectionCount: number,
  nasUploadableCount: number): boolean {
  return nasConnectionCount > 0 && nasUploadableCount > 0;
}

/** 根据云同步/NAS 可用性与选中项可上传数量、目标数量，决定合并上传按钮的行为。 */
export function resolveManageUploadAction(cloudAvailable: boolean, cloudUploadableCount: number,
  nasConnectionCount: number, nasUploadableCount: number): ManageUploadAction {
  const cloudEnabled: boolean = isManageCloudUploadEnabled(cloudAvailable, cloudUploadableCount);
  const nasEnabled: boolean = isManageNasUploadEnabled(nasConnectionCount, nasUploadableCount);
  if (!cloudEnabled && !nasEnabled) {
    return ManageUploadAction.NONE;
  }
  const destinationCount: number = (cloudEnabled ? 1 : 0) + (nasEnabled ? nasConnectionCount : 0);
  if (destinationCount > 1) {
    return ManageUploadAction.OPEN_MENU;
  }
  return cloudEnabled ? ManageUploadAction.DIRECT_CLOUD : ManageUploadAction.DIRECT_NAS;
}
