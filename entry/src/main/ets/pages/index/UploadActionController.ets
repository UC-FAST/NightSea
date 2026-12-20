import { BusinessError } from '@kit.BasicServicesKit';
import { I18n } from '../../common/I18n';
import { noteFailure } from '../../common/BackgroundFailure';
import { filterLocalOnlyUploadable } from '../../common/CloudUploadEligibility';
import { TOAST_DEFAULT_MS, TOAST_ERROR_MS } from '../../common/UiTiming';
import {
  CloudAudioActionResult,
  cloudAudioUploadResultKey
} from '../../model/CloudAudioActionResult';
import { CloudBadgeUiState } from '../../model/CloudBadgeUiState';
import { Song } from '../../model/Song';
import { filterNasUploadableIdsByLookup } from '../../service/nas/NasUploadRules';

export interface UploadActionHost {
  getSong: (id: string) => Song | undefined;
  getCloudBadge: () => CloudBadgeUiState;
  getSelectedIds: () => string[];
  exitSelection: () => void;
  closeActionSheet: () => void;
  uploadSongsToCloud: (ids: string[]) => Promise<CloudAudioActionResult>;
  openNasUpload: (ids: string[], connectionId: string) => void;
  toast: (message: string, duration: number) => void;
}

enum UploadOrigin {
  SONG = 0,
  SELECTION = 1
}

/** 管理栏多选、歌曲更多菜单与播放页菜单共用的上传动作编排。 */
export class UploadActionController {
  private readonly host: UploadActionHost;

  constructor(host: UploadActionHost) {
    this.host = host;
  }

  uploadCloudForSong(songId: string): Promise<void> {
    return this.uploadCloud([songId], UploadOrigin.SONG);
  }

  uploadNasForSong(songId: string, connectionId: string): void {
    this.uploadNas([songId], connectionId, UploadOrigin.SONG);
  }

  uploadCloudForSelection(): Promise<void> {
    return this.uploadCloud(this.host.getSelectedIds().slice(), UploadOrigin.SELECTION);
  }

  uploadNasForSelection(connectionId: string): void {
    this.uploadNas(this.host.getSelectedIds().slice(), connectionId, UploadOrigin.SELECTION);
  }

  /** 上传目标菜单：songId 非空为单曲来源，空串为管理栏多选来源。 */
  uploadMenuCloud(songId: string): Promise<void> {
    return songId.length > 0 ? this.uploadCloudForSong(songId) : this.uploadCloudForSelection();
  }

  /** 上传目标菜单：songId 非空为单曲来源，空串为管理栏多选来源。 */
  uploadMenuNas(songId: string, connectionId: string): void {
    if (songId.length > 0) {
      this.uploadNasForSong(songId, connectionId);
      return;
    }
    this.uploadNasForSelection(connectionId);
  }

  private finishSource(origin: UploadOrigin): void {
    if (origin === UploadOrigin.SONG) {
      this.host.closeActionSheet();
      return;
    }
    this.host.exitSelection();
  }

  private async uploadCloud(ids: string[], origin: UploadOrigin): Promise<void> {
    const valid: string[] = filterLocalOnlyUploadable(ids,
      (id: string): Song | undefined => this.host.getSong(id), this.host.getCloudBadge());
    this.finishSource(origin);
    if (valid.length === 0) {
      this.host.toast(I18n.t('cloud_audio_upload_no_local'), TOAST_ERROR_MS);
      return;
    }
    try {
      const result: CloudAudioActionResult = await this.host.uploadSongsToCloud(valid);
      const messageKey: string = cloudAudioUploadResultKey(result);
      this.host.toast(I18n.t(messageKey),
        result === CloudAudioActionResult.SUCCESS ? TOAST_DEFAULT_MS : TOAST_ERROR_MS);
    } catch (error) {
      const err = error as BusinessError;
      noteFailure('UploadAction', 'uploadCloud', err);
      this.host.toast(I18n.t('cloud_audio_upload_failed'), TOAST_ERROR_MS);
    }
  }

  private uploadNas(ids: string[], connectionId: string, origin: UploadOrigin): void {
    const valid: string[] = filterNasUploadableIdsByLookup(ids,
      (id: string): Song | undefined => this.host.getSong(id));
    if (origin === UploadOrigin.SONG) {
      if (valid.length === 0) {
        this.host.closeActionSheet();
        this.host.toast(I18n.t('nas_upload_no_local'), TOAST_ERROR_MS);
        return;
      }
      // 成功时由 openNasUpload 在原半模态内直接切到 NAS 上传面板；失败时由宿主关闭更多菜单。
      this.host.openNasUpload(valid, connectionId);
      return;
    }
    this.host.exitSelection();
    if (valid.length === 0) {
      this.host.toast(I18n.t('nas_upload_no_local'), TOAST_ERROR_MS);
      return;
    }
    this.host.openNasUpload(valid, connectionId);
  }
}
