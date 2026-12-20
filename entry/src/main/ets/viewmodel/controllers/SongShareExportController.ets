import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { I18n } from '../../common/I18n';
import { Logger } from '../../common/Logger';
import { TOAST_DEFAULT_MS } from '../../common/UiTiming';
import { Song } from '../../model/Song';
import { SongLibraryStore } from '../../service/storage/SongLibraryStore';
import { ShareService } from '../../service/ShareService';
import { SongExportService, SongExportStatus } from '../../service/SongExportService';
import { SongSourceService } from '../../service/SongSourceService';

export interface SongShareExportHost {
  isInitialized: () => boolean;
  getContext: () => common.UIAbilityContext | undefined;
  showToast: (message: string, durationMs?: number) => void;
  prepareLyricsForSave: (song: Song) => Promise<string>;
}

/** 歌曲文件分享与另存为；只读 VM 状态，经 host 提示。 */
export class SongShareExportController {
  private songStore: SongLibraryStore;
  private host: SongShareExportHost;

  constructor(songStore: SongLibraryStore, host: SongShareExportHost) {
    this.songStore = songStore;
    this.host = host;
  }

  /** 分享歌曲文件到系统分享面板；失败时提示，不影响当前播放。 */
  async shareSong(song: Song): Promise<void> {
    if (!this.host.isInitialized() || song.remoteOnly) {
      return;
    }
    if (!ShareService.isSupported()) {
      this.host.showToast(I18n.t('share_unsupported'), TOAST_DEFAULT_MS);
      return;
    }
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    await SongSourceService.ensureAccess(song);
    if (context === undefined || !this.songStore.hasFile(song.filePath)) {
      this.host.showToast(I18n.t('share_failed'), TOAST_DEFAULT_MS);
      return;
    }
    try {
      await ShareService.shareSong(context, song);
    } catch (err) {
      Logger.warn('Share', `share failed: ${(err as BusinessError).message}`);
      this.host.showToast(I18n.t('share_failed'), TOAST_DEFAULT_MS);
    }
  }

  /** 另存为：把音频与缓存歌词写入用户选择的本地文件夹。 */
  async saveSongAs(song: Song): Promise<void> {
    if (!this.host.isInitialized() || song.remoteOnly) {
      return;
    }
    if (!SongExportService.isSupported()) {
      this.host.showToast(I18n.t('save_as_unsupported'), TOAST_DEFAULT_MS);
      return;
    }
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    await SongSourceService.ensureAccess(song);
    if (context === undefined || !this.songStore.hasFile(song.filePath)) {
      this.host.showToast(I18n.t('save_as_failed'), TOAST_DEFAULT_MS);
      return;
    }
    try {
      const lyrics: string = await this.host.prepareLyricsForSave(song);
      const status: SongExportStatus = await SongExportService.saveAs(context, song, lyrics);
      if (status === SongExportStatus.SAVED) {
        this.host.showToast(I18n.t('save_as_done'), TOAST_DEFAULT_MS);
      } else if (status === SongExportStatus.SAVED_AUDIO_ONLY) {
        this.host.showToast(I18n.t('save_as_audio_only'), TOAST_DEFAULT_MS);
      }
    } catch (err) {
      Logger.warn('Save', `save as failed: ${(err as BusinessError).message}`);
      this.host.showToast(I18n.t('save_as_failed'), TOAST_DEFAULT_MS);
    }
  }
}
