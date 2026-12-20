import { BusinessError } from '@kit.BasicServicesKit';
import { noteFailure } from '../../common/BackgroundFailure';
import { SongLibraryStore } from '../../service/storage/SongLibraryStore';
import { cloudTableSyncService } from '../../service/CloudTableSyncService';

/** 云同步监听桥接需要的宿主能力；可观察字段与控制器实例仍归 PlayerViewModel 持有。 */
export interface CloudUiBridgeHost {
  scheduleCloudSyncChanged: () => void;
  onCloudSyncCompleted: () => void;
  refreshNasImportConnections: () => void;
  getNasConnectionCount: () => number;
  refreshNasBrowseConnections: () => void;
  bumpNasConnectionsSeq: () => void;
  onCloudSyncSucceeded: (syncedTables: string[]) => void;
  onCloudSyncFailed: (failedTables: string[]) => void;
  updateSyncBadge: () => void;
  setAudioWifiOnlyEnabled: (enabled: boolean) => void;
  setAutoUploadImportedEnabled: (enabled: boolean) => void;
  refreshSourceFilterAvailable: () => void;
  pullPlaylistsFromCloud: () => Promise<void>;
  syncCloudAudioAndReconcile: () => Promise<void>;
  cloudAccountLoggedIn: () => boolean;
  refreshCloudFileStatusFromDb: () => Promise<void>;
  isRestoringLibrary: () => boolean;
  pushSongMeta: () => void;
  pushSongCovers: (force?: boolean) => void;
}

/**
 * 云同步 UI 桥接：注册云同步/状态/曲库变更监听并转发给既有控制器。
 * 同步完成回调保持「按本轮表快照立即判定」的调用顺序，避免被后续单表同步覆盖。
 */
export class CloudUiBridgeController {
  private songs: SongLibraryStore;
  private host: CloudUiBridgeHost;

  constructor(songs: SongLibraryStore, host: CloudUiBridgeHost) {
    this.songs = songs;
    this.host = host;
  }

  /** 注册云同步/状态/曲库变更监听，并触发启动时的云端拉取与封面推送。 */
  attachListeners(): void {
    cloudTableSyncService.setSyncListener((succeededTables: string[], failedTables: string[]): void => {
      if (failedTables.length > 0) {
        this.host.onCloudSyncFailed(failedTables);
      }
      if (succeededTables.length === 0) {
        return;
      }
      this.host.scheduleCloudSyncChanged();
      this.host.onCloudSyncCompleted();
      this.host.refreshNasImportConnections();
      const previousNasCount: number = this.host.getNasConnectionCount();
      this.host.refreshNasBrowseConnections();
      if (this.host.getNasConnectionCount() !== previousNasCount) {
        this.host.bumpNasConnectionsSeq();
      }
      // 在同步完成回调内按本轮成功表快照立即判定，避免防抖后被后续单表同步覆盖全局状态。
      this.host.onCloudSyncSucceeded(succeededTables);
    });
    cloudTableSyncService.setSyncStatusListener((): void => {
      this.host.updateSyncBadge();
    });
    cloudTableSyncService.setStateListener((recovered: boolean): void => {
      this.host.setAudioWifiOnlyEnabled(cloudTableSyncService.audioWifiOnlyEnabled);
      this.host.setAutoUploadImportedEnabled(cloudTableSyncService.autoUploadImportedEnabled);
      this.host.refreshSourceFilterAvailable();
      if (recovered) {
        // 首轮读取失败后重试成功：补跑启动云同步，避免开关恢复但本轮不拉取。
        this.host.pullPlaylistsFromCloud()
          .then(() => this.host.syncCloudAudioAndReconcile())
          .catch((err: BusinessError) => {
            noteFailure('PlayerVM', 'restore cloud library after state reload', err);
          });
      }
    });
    this.host.setAudioWifiOnlyEnabled(cloudTableSyncService.audioWifiOnlyEnabled);
    this.host.setAutoUploadImportedEnabled(cloudTableSyncService.autoUploadImportedEnabled);
    this.host.refreshSourceFilterAvailable();
    if (this.host.cloudAccountLoggedIn()) {
      this.host.refreshCloudFileStatusFromDb().catch((err: BusinessError) => {
        noteFailure('PlayerVM', 'refreshCloudFileStatusFromDb', err);
      });
    }
    this.songs.setSongsChangedListener((): void => {
      if (this.host.isRestoringLibrary()) {
        return;
      }
      this.host.pushSongMeta();
      this.host.pushSongCovers();
    });
    this.host.pullPlaylistsFromCloud()
      .then(() => this.host.syncCloudAudioAndReconcile())
      .catch((err: BusinessError) => {
        noteFailure('PlayerVM', 'initial cloud library pull', err);
      });
    this.host.pushSongCovers(true);
  }
}
