/** 管理栏合并上传按钮的点击决策。 */
export enum ManageUploadAction {
  NONE = 0,
  DIRECT_CLOUD = 1,
  DIRECT_NAS = 2,
  OPEN_MENU = 3
}

/** 根据云端/NAS 可用性与选中项可上传数量，决定合并上传按钮的行为。 */
export function resolveManageUploadAction(cloudAvailable: boolean, cloudUploadableCount: number,
  nasAvailable: boolean, nasUploadableCount: number): ManageUploadAction {
  const cloudEnabled: boolean = cloudAvailable && cloudUploadableCount > 0;
  const nasEnabled: boolean = nasAvailable && nasUploadableCount > 0;
  if (!cloudEnabled && !nasEnabled) {
    return ManageUploadAction.NONE;
  }
  if (cloudAvailable && nasAvailable) {
    return ManageUploadAction.OPEN_MENU;
  }
  return cloudEnabled ? ManageUploadAction.DIRECT_CLOUD : ManageUploadAction.DIRECT_NAS;
}
