import { I18n } from '../../common/I18n';
import { NetworkState } from '../../common/NetworkState';
import { StorageSpace } from '../../common/StorageSpace';
import { TOAST_DEFAULT_MS } from '../../common/UiTiming';
import { isLocalStorageShort, requiredDownloadBytes, shouldRecheckStorage } from './CloudTransferRules';

export interface CloudTransferGateHost {
  getAudioWifiOnlyEnabled: () => boolean;
  showToast: (message: string, durationMs?: number) => void;
}

/**
 * 云端音频传输门控：仅 Wi-Fi 网络检查与本地剩余空间检查。
 * 只做判定，不持有可观察状态；判定后的流程（中止/提示/回滚）仍由 CloudAudioController 负责。
 */
export class CloudTransferGate {
  private host: CloudTransferGateHost;

  constructor(host: CloudTransferGateHost) {
    this.host = host;
  }

  async canTransferCloudAudio(notifyWifiBlocked: boolean): Promise<boolean> {
    if (!this.host.getAudioWifiOnlyEnabled()) {
      return true;
    }
    const wifi: boolean = await NetworkState.isWifi();
    if (wifi) {
      return true;
    }
    if (notifyWifiBlocked) {
      this.host.showToast(I18n.t('cloud_audio_wifi_required'), TOAST_DEFAULT_MS);
    }
    return false;
  }

  /** 直接返回 StorageSpace 的 Promise，不额外包一层 async。 */
  queryFreeBytes(): Promise<number> {
    return StorageSpace.freeBytes();
  }

  requiredDownloadBytes(songSize: number): number {
    return requiredDownloadBytes(songSize);
  }

  isLocalStorageShort(freeBytes: number, requiredBytes: number): boolean {
    return isLocalStorageShort(freeBytes, requiredBytes);
  }

  shouldRecheckStorage(attempt: number): boolean {
    return shouldRecheckStorage(attempt);
  }
}
