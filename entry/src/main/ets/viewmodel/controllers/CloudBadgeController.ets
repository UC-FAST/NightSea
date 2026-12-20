import { common } from '@kit.AbilityKit';
import { SongKey } from '../../common/SongKey';
import { Song } from '../../model/Song';
import { Playlist } from '../../model/Playlist';
import { SongMetaRow } from '../../model/SongMetaRow';
import { SongFileRow } from '../../model/SongFileRow';
import { CoverFileRow } from '../../model/CoverFileRow';
import { CloudBadgeUiState } from '../../model/CloudBadgeUiState';
import { CloudSyncBadgeState } from '../../model/CloudSyncBadgeState';
import { CloudSyncPhase } from '../../model/CloudSyncState';
import { cloudTableSyncService } from '../../service/CloudTableSyncService';
import { CloudAudioController } from './CloudAudioController';
import { CloudLibraryHost } from './CloudLibraryHost';
import {
  addPendingKeys, addUploadingKeys, CloudFileSummary, collectDeletedMetaKeys, copyCloudBadge,
  resolveNasConnectionBadge, resolvePlaylistCloudBadge, resolveSongCloudBadge, retainUploadingKeys,
  summarizeCloudFiles
} from './CloudLibraryRules';

/**
 * 云角标快照：读写宿主持有的同一个 CloudBadgeUiState（整体替换），本类不持有副本。
 * 角标判定的快照部分在 CloudLibraryRules 中为纯函数。
 */
export class CloudBadgeController {
  private host: CloudLibraryHost;
  private cloudAudio: CloudAudioController;

  constructor(host: CloudLibraryHost, cloudAudio: CloudAudioController) {
    this.host = host;
    this.cloudAudio = cloudAudio;
  }

  badge(): CloudBadgeUiState {
    return this.host.getCloudBadge();
  }

  copyBadge(): CloudBadgeUiState {
    return copyCloudBadge(this.badge());
  }

  patchBadge(mutator: (next: CloudBadgeUiState) => void): void {
    const next: CloudBadgeUiState = this.copyBadge();
    mutator(next);
    this.host.setCloudBadge(next);
  }

  /** 账号/同步状态变化时强制替换一次快照，触发角标重算。 */
  touchBadge(): void {
    this.host.setCloudBadge(this.copyBadge());
  }

  /** 封面右下角云端角标状态；未开启音频同步或未登录时隐藏。 */
  cloudSyncBadgeState(song: Song, badge: CloudBadgeUiState): number {
    // NAS 在线条目不属于本地曲库，不参与云同步角标计算。
    if (song.remoteOnly) {
      return CloudSyncBadgeState.HIDDEN;
    }
    if (!this.host.cloudAccountLoggedIn()) {
      return CloudSyncBadgeState.HIDDEN;
    }
    if (this.cloudAudio.isDownloading(song.id)) {
      return CloudSyncBadgeState.DOWNLOADING;
    }
    return resolveSongCloudBadge(song, badge);
  }

  /** NAS 连接行云同步状态：只从快照派生；按连接 ID 独立反映待上传/已上传。 */
  nasConnectionCloudBadgeState(connectionId: string, badge: CloudBadgeUiState): number {
    if (!this.host.cloudAccountLoggedIn()) {
      return CloudSyncBadgeState.HIDDEN;
    }
    return resolveNasConnectionBadge(connectionId, badge);
  }

  /** 本地 NAS 连接变更（保存/强制上传）后进入待同步；含 nasconnections 的成功同步后清除。 */
  markNasConnectionsPending(ids: string[]): void {
    if (ids.length === 0) {
      return;
    }
    const current: CloudBadgeUiState = this.badge();
    const next: Set<string> | undefined = addPendingKeys(current.pendingNasConnectionKeys, ids);
    if (next === undefined) {
      return;
    }
    const pending: Set<string> = next;
    this.patchBadge((state: CloudBadgeUiState) => {
      state.pendingNasConnectionKeys = pending;
    });
  }

  /** 连接删除后立即从待上传与已上传集合中移除对应 ID。 */
  onNasConnectionRemoved(connectionId: string): void {
    if (connectionId.length === 0) {
      return;
    }
    const current: CloudBadgeUiState = this.badge();
    const pending: Set<string> = new Set<string>(current.pendingNasConnectionKeys);
    const keys: Set<string> = new Set<string>(current.nasConnectionKeys);
    const pendingRemoved: boolean = pending.delete(connectionId);
    const keyRemoved: boolean = keys.delete(connectionId);
    if (!pendingRemoved && !keyRemoved) {
      return;
    }
    this.patchBadge((state: CloudBadgeUiState) => {
      state.pendingNasConnectionKeys = pending;
      state.nasConnectionKeys = keys;
    });
  }

  /** 歌单封面右下角云同步状态：只反映歌单行与成员关系；歌曲上传状态由歌曲行/卡片单独展示。 */
  playlistCloudState(playlist: Playlist, badge: CloudBadgeUiState): number {
    if (!this.host.cloudAccountLoggedIn()) {
      return CloudSyncBadgeState.HIDDEN;
    }
    return resolvePlaylistCloudBadge(playlist.id, badge);
  }

  /** 歌单成员变更后进入待同步；playlistmembers 表同步成功后清除。 */
  markPlaylistMembershipPending(playlistId: string): void {
    if (playlistId.length === 0) {
      return;
    }
    const current: CloudBadgeUiState = this.badge();
    const next: Set<string> = new Set<string>(current.pendingPlaylistMemberKeys);
    next.add(playlistId);
    this.patchBadge((state: CloudBadgeUiState) => {
      state.pendingPlaylistMemberKeys = next;
    });
  }

  markCloudUploading(rows: SongFileRow[]): void {
    const badge: CloudBadgeUiState = this.badge();
    const next: Set<string> | undefined =
      addUploadingKeys(badge.songFileKeys, badge.songUploadingKeys, rows);
    if (next !== undefined) {
      const uploading: Set<string> = next;
      this.patchBadge((state: CloudBadgeUiState) => {
        state.songUploadingKeys = uploading;
      });
    }
  }

  clearCloudStatusForKeys(keys: string[]): void {
    const badge: CloudBadgeUiState = this.badge();
    const files: Set<string> = new Set<string>(badge.songFileKeys);
    const uploading: Set<string> = new Set<string>(badge.songUploadingKeys);
    let changed: boolean = false;
    for (const key of keys) {
      if (files.delete(key)) {
        changed = true;
      }
      if (uploading.delete(key)) {
        changed = true;
      }
    }
    if (changed) {
      this.patchBadge((next: CloudBadgeUiState) => {
        next.songFileKeys = files;
        next.songUploadingKeys = uploading;
      });
    }
  }

  clearCloudUploadingForSongs(songs: Song[]): void {
    const badge: CloudBadgeUiState = this.badge();
    const uploading: Set<string> = new Set<string>(badge.songUploadingKeys);
    let changed: boolean = false;
    for (const song of songs) {
      const key: string = SongKey.of(song);
      if (key.length > 0 && uploading.delete(key)) {
        changed = true;
      }
    }
    if (changed) {
      this.patchBadge((next: CloudBadgeUiState) => {
        next.songUploadingKeys = uploading;
      });
    }
  }

  async refreshCloudFileStatusFromDb(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return;
    }
    const ready: boolean = await cloudTableSyncService.init(context);
    if (!ready) {
      return;
    }
    const rows: SongFileRow[] = await cloudTableSyncService.tables.querySongFiles();
    const coverRows: CoverFileRow[] = await cloudTableSyncService.tables.queryCoverFiles();
    const metas: SongMetaRow[] = await cloudTableSyncService.tables.querySongMeta();
    const deletedKeys: Set<string> = collectDeletedMetaKeys(metas);
    this.refreshCloudFileKeys(rows, coverRows, deletedKeys);
  }

  async refreshCloudAudioUsage(): Promise<void> {
    await this.refreshCloudFileStatusFromDb();
  }

  /** 同步开始/结束时更新快照中的 syncing。 */
  updateSyncBadge(): void {
    const syncing: boolean = cloudTableSyncService.syncing ||
      cloudTableSyncService.phase === CloudSyncPhase.SYNCING;
    if (this.badge().syncing === syncing) {
      return;
    }
    this.patchBadge((next: CloudBadgeUiState) => {
      next.syncing = syncing;
    });
  }

  refreshCloudFileKeys(rows: SongFileRow[], coverRows: CoverFileRow[] = [],
    excludedKeys: Set<string> = new Set<string>()): void {
    const summary: CloudFileSummary = summarizeCloudFiles(rows, coverRows, excludedKeys);
    const nextFiles: Set<string> = summary.fileKeys;
    this.host.setCloudAudioCount(summary.count);
    this.host.setCloudAudioBytes(summary.bytes);
    const badge: CloudBadgeUiState = this.badge();
    const uploading: Set<string> = retainUploadingKeys(badge.songUploadingKeys, nextFiles);
    this.patchBadge((next: CloudBadgeUiState) => {
      next.songFileKeys = nextFiles;
      next.songUploadingKeys = uploading;
      next.songStatusReady = true;
    });
  }
}
