/** 管理栏合并上传按钮的点击决策。 */
export enum ManageUploadAction {
  NONE = 0,
  DIRECT_NAS = 2,
  OPEN_MENU = 3
}

/** 根据云同步/NAS 可用性与选中项可上传数量，决定合并上传按钮的行为。 */
export function resolveManageUploadAction(cloudAvailable: boolean, cloudUploadableCount: number,
  nasConnectionCount: number, nasUploadableCount: number): ManageUploadAction {
  const cloudEnabled: boolean = cloudAvailable && cloudUploadableCount > 0;
  const nasEnabled: boolean = nasConnectionCount > 0 && nasUploadableCount > 0;
  if (!cloudEnabled && !nasEnabled) {
    return ManageUploadAction.NONE;
  }
  if (!cloudAvailable && nasConnectionCount === 1 && nasEnabled) {
    return ManageUploadAction.DIRECT_NAS;
  }
  return ManageUploadAction.OPEN_MENU;
}
