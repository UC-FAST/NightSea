import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { Song } from '../model/Song';
import { I18n } from '../common/I18n';
import { Logger } from '../common/Logger';

const SAVE_NAME_MAX_LENGTH: number = 80;
const INVALID_NAME_CHARS: string = '\\/:*?"<>|';
const LRC_EXTENSION: string = '.lrc';

/** 另存为结果：取消、音频 + 歌词均保存、仅保存音频。 */
export enum SongSaveStatus {
  CANCELED = 0,
  SAVED = 1,
  SAVED_AUDIO_ONLY = 2
}

/**
 * 歌曲文件另存为：通过系统保存面板，把沙箱音频与同名 .lrc 歌词一起保存到用户选择的位置。
 * 文件名统一为「歌名 - 歌手」，重名时由系统保存面板提示覆盖或重命名。
 */
export class SongSaveService {
  /** 当前设备是否支持系统保存面板。 */
  static isSupported(): boolean {
    try {
      return canIUse('SystemCapability.FileManagement.UserFileService');
    } catch (err) {
      return false;
    }
  }

  /**
   * 拉起系统保存面板，保存歌曲文件与歌词。
   * @throws { Error } 音频复制或目标文件打开失败时抛出。
   */
  static async saveAs(context: common.UIAbilityContext, song: Song, lyrics: string): Promise<SongSaveStatus> {
    const base: string = SongSaveService.safeFileName(
      `${I18n.displaySongTitle(song.title)} - ${I18n.displayArtist(song.artist)}`, song.id);
    const audioName: string = `${base}${SongSaveService.extensionOf(song.filePath)}`;
    const hasLyrics: boolean = lyrics.length > 0;
    const names: string[] = [audioName];
    if (hasLyrics) {
      names.push(`${base}${LRC_EXTENSION}`);
    }
    const options = new picker.DocumentSaveOptions();
    options.newFileNames = names;
    const viewPicker = new picker.DocumentViewPicker(context);
    const uris: string[] = await viewPicker.save(options);
    if (uris.length === 0) {
      return SongSaveStatus.CANCELED;
    }
    Logger.info('Save', `save picker returned ${uris.length} uri(s)`);
    try {
      await SongSaveService.copyAudio(song.filePath, uris[0]);
    } catch (err) {
      SongSaveService.removeQuietly(uris);
      throw new Error((err as BusinessError).message);
    }
    if (!hasLyrics) {
      return SongSaveStatus.SAVED_AUDIO_ONLY;
    }
    if (uris.length < 2) {
      Logger.warn('Save', `save picker returned ${uris.length} uri(s), lyrics skipped`);
      return SongSaveStatus.SAVED_AUDIO_ONLY;
    }
    if (!SongSaveService.writeLyrics(uris[1], lyrics)) {
      SongSaveService.removeQuietly([uris[1]]);
      return SongSaveStatus.SAVED_AUDIO_ONLY;
    }
    return SongSaveStatus.SAVED;
  }

  /** 复制沙箱音频到目标 URI；源与目标都以 fd 打开，兼容 document URI。 */
  private static async copyAudio(sourcePath: string, destUri: string): Promise<void> {
    let source: fileIo.File | undefined = undefined;
    let dest: fileIo.File | undefined = undefined;
    try {
      source = fileIo.openSync(sourcePath, fileIo.OpenMode.READ_ONLY);
      dest = fileIo.openSync(destUri,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      await fileIo.copyFile(source.fd, dest.fd);
    } catch (err) {
      throw new Error(`copy audio failed: ${(err as BusinessError).message}`);
    } finally {
      SongSaveService.closeQuietly(dest);
      SongSaveService.closeQuietly(source);
    }
  }

  /** 以 UTF-8 写入歌词文本；失败时记录日志并返回 false。 */
  private static writeLyrics(destUri: string, lyrics: string): boolean {
    let file: fileIo.File | undefined = undefined;
    try {
      file = fileIo.openSync(destUri,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(file.fd, lyrics);
      return true;
    } catch (err) {
      Logger.warn('Save', `write lyrics failed: ${(err as BusinessError).message}`);
      return false;
    } finally {
      SongSaveService.closeQuietly(file);
    }
  }

  /** 保存失败时尽力删除系统预创建的空文件。 */
  private static removeQuietly(uris: string[]): void {
    for (let i = 0; i < uris.length; i++) {
      try {
        fileIo.unlinkSync(uris[i]);
      } catch (err) { // silent-ok: 失败清理时尽力删除预创建文件，删不掉可忽略
      }
    }
  }

  private static closeQuietly(file: fileIo.File | undefined): void {
    if (file === undefined) {
      return;
    }
    try {
      fileIo.closeSync(file);
    } catch (err) { // silent-ok: 关闭文件句柄失败不覆盖原始保存结果
    }
  }

  private static extensionOf(path: string): string {
    const slash: number = path.lastIndexOf('/');
    const dot: number = path.lastIndexOf('.');
    return dot > slash ? path.substring(dot) : '';
  }

  private static safeFileName(name: string, songId: string): string {
    let result: string = '';
    for (let i = 0; i < name.length && result.length < SAVE_NAME_MAX_LENGTH; i++) {
      const ch: string = name.charAt(i);
      result += INVALID_NAME_CHARS.indexOf(ch) >= 0 || ch.charCodeAt(0) < 32 ? '_' : ch;
    }
    const trimmed: string = result.trim();
    return trimmed.length > 0 ? trimmed : `nightsea_${songId}`;
  }
}
