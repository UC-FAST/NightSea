import { common } from '@kit.AbilityKit';
import { i18n, resourceManager } from '@kit.LocalizationKit';
import { UNKNOWN_ALBUM, UNKNOWN_ARTIST, UNKNOWN_SONG, UNNAMED_PLAYLIST_NAME, ROOT_FOLDER_NAME } from './Constants';
import { FAVORITE_PLAYLIST_ID, Playlist } from '../model/Playlist';

/**
 * 跟随系统语言的运行时文案工具。
 * 静态界面优先使用 $r；需要在 TS 中拼接、传给弹窗/Toast 的文案走这里。
 */
export class I18n {
  private static res: resourceManager.ResourceManager | undefined = undefined;

  static init(context: common.Context): void {
    I18n.res = context.resourceManager;
  }

  static t(name: string, arg1?: string | number, arg2?: string | number): string {
    const res: resourceManager.ResourceManager | undefined = I18n.res;
    if (res === undefined) {
      return name;
    }
    try {
      if (arg2 !== undefined) {
        return res.getStringByNameSync(name, arg1 !== undefined ? arg1 : '', arg2);
      }
      if (arg1 !== undefined) {
        return res.getStringByNameSync(name, arg1);
      }
      return res.getStringByNameSync(name);
    } catch (err) {
      return name;
    }
  }

  static plural(name: string, count: number): string {
    const res: resourceManager.ResourceManager | undefined = I18n.res;
    if (res === undefined) {
      return name;
    }
    try {
      // num 用于选择单复数，额外参数用于替换模板中的 %d
      return res.getIntPluralStringByNameSync(name, count, count);
    } catch (err) {
      return name;
    }
  }

  static languageTag(): string {
    try {
      return i18n.System.getSystemLanguage();
    } catch (err) {
      return 'zh';
    }
  }

  /** 仅用于英文需要更宽标签/按钮列的布局判断。 */
  static isEnglish(): boolean {
    return I18n.languageTag().toLowerCase().startsWith('en');
  }

  static displayArtist(name: string): string {
    if (name.length === 0 || name === UNKNOWN_ARTIST) {
      return I18n.t('unknown_artist');
    }
    return name;
  }

  static displayAlbum(name: string): string {
    if (name.length === 0 || name === UNKNOWN_ALBUM) {
      return I18n.t('unknown_album');
    }
    return name;
  }

  static displaySongTitle(name: string): string {
    if (name.length === 0 || name === UNKNOWN_SONG) {
      return I18n.t('unknown_song');
    }
    return name;
  }

  static displayFolderName(name: string): string {
    if (name.length === 0 || name === ROOT_FOLDER_NAME) {
      return I18n.t('folder_music');
    }
    return name;
  }

  static displayPlaylistName(playlist: Playlist): string {
    if (playlist.id === FAVORITE_PLAYLIST_ID) {
      return I18n.t('favorites');
    }
    if (playlist.name.length === 0 || playlist.name === UNNAMED_PLAYLIST_NAME) {
      return I18n.t('untitled_playlist');
    }
    return playlist.name;
  }
}
