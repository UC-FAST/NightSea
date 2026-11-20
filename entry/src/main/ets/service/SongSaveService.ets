import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { Song } from '../model/Song';
import { I18n } from '../common/I18n';

const SAVE_NAME_MAX_LENGTH: number = 80;
const SAVE_NAME_MAX_TRIES: number = 20;
const INVALID_NAME_CHARS: string = '\\/:*?"<>|';
const LRC_EXTENSION: string = '.lrc';

/** 另存为结果：取消、音频 + 歌词均保存、仅保存音频。 */
export enum SongSaveStatus {
  CANCELED = 0,
  SAVED = 1,
  SAVED_AUDIO_ONLY = 2
}

/**
 * 歌曲文件另存为：选择本地文件夹后，把沙箱音频与同名 .lrc 歌词一起写入。
 * 文件名统一为「歌名 - 歌手」，重名时追加 (2)(3)…，避免覆盖已有文件。
 */
export class SongSaveService {
  /** 当前设备是否支持选择文件夹。 */
  static isSupported(): boolean {
    try {
      return canIUse('SystemCapability.FileManagement.UserFileService.FolderSelection');
    } catch (err) {
      return false;
    }
  }

  /**
   * 选择目标文件夹并保存歌曲文件与歌词。
   * @throws { Error } 目标文件夹不可写、音频复制或歌词写入失败时抛出。
   */
  static async saveAs(context: common.UIAbilityContext, song: Song, lyrics: string): Promise<SongSaveStatus> {
    const options = new picker.DocumentSelectOptions();
    options.selectMode = picker.DocumentSelectMode.FOLDER;
    const viewPicker = new picker.DocumentViewPicker(context);
    const uris: string[] = await viewPicker.select(options);
    if (uris.length === 0) {
      return SongSaveStatus.CANCELED;
    }
    const folder: string = SongSaveService.trimTrailingSlash(uris[0]);
    if (folder.length === 0) {
      throw new Error('empty folder uri');
    }
    const base: string = SongSaveService.safeFileName(
      `${I18n.displaySongTitle(song.title)} - ${I18n.displayArtist(song.artist)}`, song.id);
    const extension: string = SongSaveService.extensionOf(song.filePath);
    const name: string = SongSaveService.uniqueName(folder, base, extension);
    await SongSaveService.copyAudio(song.filePath, SongSaveService.joinUri(folder, name));
    if (lyrics.length === 0) {
      return SongSaveStatus.SAVED_AUDIO_ONLY;
    }
    SongSaveService.writeLyrics(
      SongSaveService.joinUri(folder, `${SongSaveService.stripExtension(name)}${LRC_EXTENSION}`), lyrics);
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

  /** 以 UTF-8 写入歌词文本。 */
  private static writeLyrics(destUri: string, lyrics: string): void {
    try {
      const file: fileIo.File = fileIo.openSync(destUri,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      try {
        fileIo.writeSync(file.fd, lyrics);
      } finally {
        SongSaveService.closeQuietly(file);
      }
    } catch (err) {
      throw new Error(`write lyrics failed: ${(err as BusinessError).message}`);
    }
  }

  private static closeQuietly(file: fileIo.File | undefined): void {
    if (file === undefined) {
      return;
    }
    try {
      fileIo.closeSync(file);
    } catch (err) {
    }
  }

  /** 从基名开始探测同名文件，存在时依次追加 (2)(3)…，达到上限后退回基名覆盖。 */
  private static uniqueName(folder: string, base: string, extension: string): string {
    for (let i = 1; i <= SAVE_NAME_MAX_TRIES; i++) {
      const name: string = i === 1 ? `${base}${extension}` : `${base} (${i})${extension}`;
      if (!SongSaveService.exists(SongSaveService.joinUri(folder, name))) {
        return name;
      }
    }
    return `${base}${extension}`;
  }

  /** 通过只读打开判断目标是否已存在；无法读取时按不存在处理。 */
  private static exists(uri: string): boolean {
    let file: fileIo.File | undefined = undefined;
    try {
      file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      return true;
    } catch (err) {
      return false;
    } finally {
      SongSaveService.closeQuietly(file);
    }
  }

  private static joinUri(base: string, name: string): string {
    return base.endsWith('/') ? `${base}${name}` : `${base}/${name}`;
  }

  private static trimTrailingSlash(uri: string): string {
    let result: string = uri;
    while (result.length > 1 && result.endsWith('/')) {
      result = result.substring(0, result.length - 1);
    }
    return result;
  }

  private static extensionOf(path: string): string {
    const slash: number = path.lastIndexOf('/');
    const dot: number = path.lastIndexOf('.');
    return dot > slash ? path.substring(dot) : '';
  }

  private static stripExtension(name: string): string {
    const dot: number = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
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
