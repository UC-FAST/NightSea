/** 云角标 UI 快照；整体替换以触发 V2 观察，内部 Set 不可原地修改。 */
@ObservedV2
export class CloudBadgeUiState {
  @Trace songFileKeys: Set<string> = new Set<string>();
  @Trace songUploadingKeys: Set<string> = new Set<string>();
  @Trace songStatusReady: boolean = false;
  @Trace playlistKeys: Set<string> = new Set<string>();
  @Trace pendingPlaylistKeys: Set<string> = new Set<string>();
  @Trace playlistStatusReady: boolean = false;
  @Trace syncing: boolean = false;
}
