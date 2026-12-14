import { CloudSyncBadgeState } from './CloudSyncBadgeState';

/** 云角标 UI 快照；整体替换以触发 V2 观察，内部 Set 不可原地修改。 */
@ObservedV2
export class CloudBadgeUiState {
  @Trace songFileKeys: Set<string> = new Set<string>();
  @Trace songUploadingKeys: Set<string> = new Set<string>();
  @Trace songStatusReady: boolean = false;
  @Trace playlistKeys: Set<string> = new Set<string>();
  @Trace pendingPlaylistKeys: Set<string> = new Set<string>();
  @Trace pendingPlaylistMemberKeys: Set<string> = new Set<string>();
  @Trace playlistStatusReady: boolean = false;
  @Trace playlistMemberStatusReady: boolean = false;
  @Trace nasConnectionKeys: Set<string> = new Set<string>();
  @Trace pendingNasConnectionKeys: Set<string> = new Set<string>();
  @Trace nasConnectionStatusReady: boolean = false;
  @Trace syncing: boolean = false;
}

/** 歌单 badge 聚合状态：歌单行与成员关系全部完成才算已同步；歌曲音频状态不参与歌单角标。 */
export function resolvePlaylistBadgeState(ready: boolean, rowPending: boolean,
  memberPending: boolean, rowUploaded: boolean): number {
  if (!ready) {
    return CloudSyncBadgeState.LOADING;
  }
  if (rowPending || memberPending) {
    return CloudSyncBadgeState.UPLOADING;
  }
  if (rowUploaded) {
    return CloudSyncBadgeState.UPLOADED;
  }
  return CloudSyncBadgeState.NOT_UPLOADED;
}

/** 「我的收藏」没有云端 playlists 行：行状态视为已完成，只聚合成员关系。 */
export function resolveFavoriteBadgeState(ready: boolean, memberPending: boolean): number {
  return resolvePlaylistBadgeState(ready, false, memberPending, true);
}
