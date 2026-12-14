import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { I18n } from '../../common/I18n';
import { Logger } from '../../common/Logger';
import { TOAST_DEFAULT_MS } from '../../common/Timing';
import { Song } from '../../model/Song';
import { SongLibraryStore } from '../../service/cache/SongLibraryStore';
import { ShareService } from '../../service/ShareService';
import { SongSaveService, SongSaveStatus } from '../../service/SongSaveService';
import { SongSourceService } from '../../service/SongSourceService';

export interface SongShareHost {
  isInitialized: () => boolean;
  getContext: () => common.UIAbilityContext | undefined;
  showToast: (message: string, durationMs?: number) => void;
  ensureLyricsForSave: (song: Song) => Promise<string>;
}

/** 歌曲文件分享与另存为；只读 VM 状态，经 host 提示。 */
export class SongShareController {
  private cache: SongLibraryStore;
  private host: SongShareHost;

  constructor(cache: SongLibraryStore, host: SongShareHost) {
    this.cache = cache;
    this.host = host;
  }

  /** 分享歌曲文件到系统分享面板；失败时提示，不影响当前播放。 */
  async shareSong(song: Song): Promise<void> {
    if (!this.host.isInitialized() || song.onlineOnly) {
      return;
    }
    if (!ShareService.isSupported()) {
      this.host.showToast(I18n.t('share_unsupported'), TOAST_DEFAULT_MS);
      return;
    }
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    await SongSourceService.ensureAccess(song);
    if (context === undefined || !this.cache.hasFile(song.filePath)) {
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
    if (!this.host.isInitialized() || song.onlineOnly) {
      return;
    }
    if (!SongSaveService.isSupported()) {
      this.host.showToast(I18n.t('save_as_unsupported'), TOAST_DEFAULT_MS);
      return;
    }
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    await SongSourceService.ensureAccess(song);
    if (context === undefined || !this.cache.hasFile(song.filePath)) {
      this.host.showToast(I18n.t('save_as_failed'), TOAST_DEFAULT_MS);
      return;
    }
    try {
      const lyrics: string = await this.host.ensureLyricsForSave(song);
      const status: SongSaveStatus = await SongSaveService.saveAs(context, song, lyrics);
      if (status === SongSaveStatus.SAVED) {
        this.host.showToast(I18n.t('save_as_done'), TOAST_DEFAULT_MS);
      } else if (status === SongSaveStatus.SAVED_AUDIO_ONLY) {
        this.host.showToast(I18n.t('save_as_audio_only'), TOAST_DEFAULT_MS);
      }
    } catch (err) {
      Logger.warn('Save', `save as failed: ${(err as BusinessError).message}`);
      this.host.showToast(I18n.t('save_as_failed'), TOAST_DEFAULT_MS);
    }
  }
}
