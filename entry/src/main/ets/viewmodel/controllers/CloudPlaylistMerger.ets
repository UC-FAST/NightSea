import { Playlist, FAVORITE_PLAYLIST_ID } from '../../model/Playlist';
import { CloudBadgeUiState } from '../../model/CloudBadgeUiState';
import { PlaylistStore } from '../../service/storage/PlaylistStore';
import { mergeCloudPlaylists, PlaylistMergeResult } from '../../service/cloud/CloudLibraryMerge';
import { CloudBadgeController } from './CloudBadgeController';
import { CloudLibraryHost } from './CloudLibraryHost';

/**
 * 云端歌单合并落地：合并决策为纯函数 mergeCloudPlaylists；
 * pendingPlaylistIds 与 CloudLibraryController 共享同一个 Set 实例（只做增删，不重新赋值）。
 */
export class CloudPlaylistMerger {
  private playlistStore: PlaylistStore;
  private host: CloudLibraryHost;
  private badges: CloudBadgeController;
  private pendingPlaylistIds: Set<string>;

  constructor(playlistStore: PlaylistStore, host: CloudLibraryHost, badges: CloudBadgeController,
    pendingPlaylistIds: Set<string>) {
    this.playlistStore = playlistStore;
    this.host = host;
    this.badges = badges;
    this.pendingPlaylistIds = pendingPlaylistIds;
  }

  applyCloudPlaylistMerge(rows: Playlist[], previousSyncAt: number): void {
    const result: PlaylistMergeResult =
      mergeCloudPlaylists(this.host.getPlaylists(), rows, previousSyncAt, FAVORITE_PLAYLIST_ID);
    result.cloudKeys.forEach((id: string) => {
      this.pendingPlaylistIds.delete(id);
    });
    this.badges.patchBadge((next: CloudBadgeUiState) => {
      next.playlistKeys = new Set<string>(result.cloudKeys);
      next.playlistStatusReady = true;
    });
    this.host.setPlaylists(result.merged);
    this.host.bumpPlaylistVersion();
    this.playlistStore.savePlaylists(result.merged);
  }
}
