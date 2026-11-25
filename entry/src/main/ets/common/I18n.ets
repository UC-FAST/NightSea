import { common } from '@kit.AbilityKit';
import { i18n, resourceManager } from '@kit.LocalizationKit';
import { UNKNOWN_ALBUM, UNKNOWN_ARTIST, UNKNOWN_SONG, UNNAMED_PLAYLIST_NAME, ROOT_FOLDER_NAME } from './Constants';
import { FAVORITE_PLAYLIST_ID, Playlist } from '../model/Playlist';

/**
 * 跟随系统语言的运行时文案工具。
 * 静态界面优先使用 $r；需要在 TS 中拼接、传给弹窗/Toast 的文案走这里。
 */
const TEXT_CACHE_LIMIT: number = 1000;

export class I18n {
  private static res: resourceManager.ResourceManager | undefined = undefined;
  /** 资源查询缓存：列表行与无障碍属性会高频重复查询同一批文案。 */
  private static textCache: Map<string, string> = new Map<string, string>();

  static init(context: common.Context): void {
    I18n.res = context.resourceManager;
    I18n.clearCache();
  }

  /** 语言切换或 Ability 重建时清空缓存，避免返回旧语言文案。 */
  static clearCache(): void {
    I18n.textCache.clear();
  }

  private static putCache(key: string, value: string): void {
    if (I18n.textCache.size >= TEXT_CACHE_LIMIT) {
      I18n.textCache.clear();
    }
    I18n.textCache.set(key, value);
  }

  static t(name: string, arg1?: string | number, arg2?: string | number): string {
    const res: resourceManager.ResourceManager | undefined = I18n.res;
    if (res === undefined) {
      return name;
    }
    const first: string = arg1 !== undefined ? String(arg1) : '';
    const second: string = arg2 !== undefined ? String(arg2) : '';
    const cacheKey: string = `t\u001F${name}\u001F${first}\u001F${second}`;
    const cached: string | undefined = I18n.textCache.get(cacheKey);
    if (cached !== undefined) {
      return cached;
    }
    let value: string = name;
    try {
      if (arg2 !== undefined) {
        value = res.getStringByNameSync(name, arg1 !== undefined ? arg1 : '', arg2);
      } else if (arg1 !== undefined) {
        value = res.getStringByNameSync(name, arg1);
      } else {
        value = res.getStringByNameSync(name);
      }
    } catch (err) {
      value = name;
    }
    I18n.putCache(cacheKey, value);
    return value;
  }

  static plural(name: string, count: number): string {
    const res: resourceManager.ResourceManager | undefined = I18n.res;
    if (res === undefined) {
      return name;
    }
    const cacheKey: string = `plural\u001F${name}\u001F${count}`;
    const cached: string | undefined = I18n.textCache.get(cacheKey);
    if (cached !== undefined) {
      return cached;
    }
    let value: string = name;
    try {
      // num 用于选择单复数，额外参数用于替换模板中的 %d
      value = res.getIntPluralStringByNameSync(name, count, count);
    } catch (err) {
      value = name;
    }
    I18n.putCache(cacheKey, value);
    return value;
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
