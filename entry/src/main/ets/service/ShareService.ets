import { common } from '@kit.AbilityKit';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { systemShare } from '@kit.ShareKit';
import { display, window } from '@kit.ArkUI';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Song } from '../model/Song';
import { I18n } from '../common/I18n';
import { Logger } from '../common/Logger';
import { SongInfoService } from './SongInfoService';

const SHARE_DIR_NAME: string = 'share';
const SHARE_NAME_MAX_LENGTH: number = 80;
const INVALID_NAME_CHARS: string = '\\/:*?"<>|';

/** 系统分享面板封装：把沙箱音频以可读文件名分享到其他应用或附近设备。 */
export class ShareService {
  /** 当前设备是否提供系统分享能力。 */
  static isSupported(): boolean {
    try {
      return canIUse('SystemCapability.Collaboration.SystemShare');
    } catch (err) {
      return false;
    }
  }

  /** 清理上次运行留下的分享副本，避免缓存持续增长。 */
  static cleanup(context: common.UIAbilityContext): void {
    const dir: string = `${context.cacheDir}/${SHARE_DIR_NAME}`;
    try {
      if (!fileIo.accessSync(dir)) {
        return;
      }
      const names: string[] = fileIo.listFileSync(dir);
      for (let i = 0; i < names.length; i++) {
        try {
          fileIo.unlinkSync(`${dir}/${names[i]}`);
        } catch (err) {
          Logger.warn('Share', `cleanup file failed: ${(err as BusinessError).message}`);
        }
      }
    } catch (err) {
      Logger.warn('Share', `cleanup failed: ${(err as BusinessError).message}`);
    }
  }

  /** 分享当前歌曲文件；面板与设备发现由系统负责。 */
  static async shareSong(context: common.UIAbilityContext, song: Song): Promise<void> {
    if (!ShareService.isSupported()) {
      throw new Error('share unsupported');
    }
    const sharedPath: string = await ShareService.prepareShareFile(context, song);
    const record: systemShare.SharedRecord = {
      utd: uniformTypeDescriptor.UniformDataType.AUDIO,
      uri: fileUri.getUriFromPath(sharedPath),
      title: SongInfoService.fileName(sharedPath),
      description: I18n.displayArtist(song.artist)
    };
    const data: systemShare.SharedData = new systemShare.SharedData(record);
    const controller: systemShare.ShareController = new systemShare.ShareController(data);
    const options: systemShare.ShareControllerOptions = {
      selectionMode: systemShare.SelectionMode.SINGLE,
      previewMode: systemShare.SharePreviewMode.DEFAULT
    };
    try {
      // 智慧多窗下应用窗口可能只占屏幕一部分，分享面板应锚定窗口中心。
      const win: window.Window = await window.getLastWindow(context);
      const rect: window.Rect = win.getWindowProperties().windowRect;
      const anchor: systemShare.ShareControllerAnchor = {
        windowOffset: {
          x: Math.max(0, Math.floor(rect.width / 2)),
          y: Math.max(0, Math.floor(rect.height / 2))
        }
      };
      options.anchor = anchor;
    } catch (err) {
      try {
        const screen: display.Display = display.getDefaultDisplaySync();
        const anchor: systemShare.ShareControllerAnchor = {
          windowOffset: {
            x: Math.max(0, Math.floor(screen.width / 2)),
            y: Math.max(0, Math.floor(screen.height / 2))
          }
        };
        options.anchor = anchor;
      } catch (fallbackErr) {
        Logger.warn('Share', `anchor unavailable: ${(fallbackErr as BusinessError).message}`);
      }
    }
    try {
      await controller.show(context, options);
      Logger.info('Share', `song shared: ${song.id}`);
    } catch (err) {
      throw new Error(`share panel failed: ${(err as BusinessError).message}`);
    }
  }

  /** 沙箱文件名是歌曲 id，分享前复制成“标题 - 歌手”便于对端识别与再次导入。 */
  private static async prepareShareFile(context: common.UIAbilityContext, song: Song): Promise<string> {
    const dir: string = `${context.cacheDir}/${SHARE_DIR_NAME}`;
    const extension: string = await ShareService.shareExtension(song);
    const name: string = ShareService.safeFileName(
      `${I18n.displaySongTitle(song.title)} - ${I18n.displayArtist(song.artist)}`);
    const dest: string = `${dir}/${name}${extension}`;
    try {
      if (!fileIo.accessSync(dir)) {
        fileIo.mkdirSync(dir, true);
      }
      if (fileIo.accessSync(dest)) {
        fileIo.unlinkSync(dest);
      }
      fileIo.copyFileSync(song.filePath, dest);
      return dest;
    } catch (err) {
      throw new Error(`prepare share file failed: ${(err as BusinessError).message}`);
    }
  }

  private static async shareExtension(song: Song): Promise<string> {
    const candidates: string[] = [song.sourcePath, song.filePath, song.cloudPath];
    for (let i = 0; i < candidates.length; i++) {
      const extension: string = ShareService.extensionWithDot(candidates[i]);
      if (extension.length > 0) {
        return extension;
      }
    }
    try {
      const info = await SongInfoService.load(song.filePath);
      const mime: string = info.mimeType.split(';')[0].trim().toLowerCase();
      const extension: string = ShareService.extensionFromMime(mime);
      if (extension.length > 0) {
        return extension;
      }
    } catch (err) {
      Logger.warn('Share', `read mime failed: ${(err as BusinessError).message}`);
    }
    return '.mp3';
  }

  private static extensionWithDot(path: string): string {
    if (path.length === 0) {
      return '';
    }
    const extension: string = SongInfoService.extension(path);
    return extension.length > 0 ? `.${extension.toLowerCase()}` : '';
  }

  private static extensionFromMime(mime: string): string {
    if (mime === 'audio/mpeg' || mime === 'audio/mp3') {
      return '.mp3';
    }
    if (mime === 'audio/flac' || mime === 'audio/x-flac') {
      return '.flac';
    }
    if (mime === 'audio/mp4' || mime === 'audio/x-m4a' || mime === 'audio/m4a') {
      return '.m4a';
    }
    if (mime === 'audio/aac' || mime === 'audio/aacp' || mime === 'audio/mp4a-latm') {
      return '.aac';
    }
    if (mime === 'audio/ogg' || mime === 'application/ogg') {
      return '.ogg';
    }
    if (mime === 'audio/opus') {
      return '.opus';
    }
    if (mime === 'audio/wav' || mime === 'audio/x-wav' || mime === 'audio/wave') {
      return '.wav';
    }
    if (mime === 'audio/amr') {
      return '.amr';
    }
    if (mime === 'audio/x-ms-wma' || mime === 'audio/wma') {
      return '.wma';
    }
    return '';
  }

  private static safeFileName(name: string): string {
    let result: string = '';
    for (let i = 0; i < name.length && result.length < SHARE_NAME_MAX_LENGTH; i++) {
      const ch: string = name.charAt(i);
      result += INVALID_NAME_CHARS.indexOf(ch) >= 0 || ch.charCodeAt(0) < 32 ? '_' : ch;
    }
    const trimmed: string = result.trim();
    return trimmed.length > 0 ? trimmed : `nightsea_${Date.now()}`;
  }
}
