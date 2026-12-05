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
  @Trace syncing: boolean = false;
}

/** 歌单 badge 聚合状态：行、成员、歌曲任意一项未完成都不显示已同步。 */
export function resolvePlaylistBadgeState(ready: boolean, rowPending: boolean,
  memberPending: boolean, rowUploaded: boolean, anySongUploading: boolean,
  anySongMissing: boolean): number {
  if (!ready) {
    return CloudSyncBadgeState.LOADING;
  }
  if (rowPending || memberPending || anySongUploading) {
    return CloudSyncBadgeState.UPLOADING;
  }
  if (rowUploaded && !anySongMissing) {
    return CloudSyncBadgeState.UPLOADED;
  }
  return CloudSyncBadgeState.NOT_UPLOADED;
}

/** 「我的收藏」没有云端 playlists 行：行状态视为已完成，只聚合成员与歌曲。 */
export function resolveFavoriteBadgeState(ready: boolean, memberPending: boolean,
  anySongUploading: boolean, anySongMissing: boolean): number {
  return resolvePlaylistBadgeState(ready, false, memberPending, true,
    anySongUploading, anySongMissing);
}
