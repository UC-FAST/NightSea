import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { withTimeout } from '../../common/AsyncTimeout';
import { Logger } from '../../common/Logger';
import { I18n } from '../../common/I18n';
import { TOAST_DEFAULT_MS, TOAST_LONG_MS } from '../../common/UiTiming';
import { IMPORT_HARD_TIMEOUT_MS, IMPORT_SETUP_TIMEOUT_MS } from '../../common/ImportConstants';
import { Song } from '../../model/Song';
import { SettingsAccess } from '../../common/SettingsAccess';
import {
  LEGACY_FOLDER_URI_KEY,
  LEGACY_FOLDER_URIS_KEY,
  MUSIC_FOLDER_URIS_KEY,
  pickPrefsRawValue
} from '../../common/LocalStorageNamingRules';
import { MusicFolderService } from '../../service/MusicFolderService';

/** 文件夹注册表需要宿主提供的观察状态与同步口。 */
export interface MusicFolderListControllerHost {
  getContext: () => common.UIAbilityContext | undefined;
  showToast: (message: string, durationMs?: number) => void;
  isImporting: () => boolean;
  isMusicFolderSyncing: () => boolean;
  getMusicFolderUris: () => string[];
  setMusicFolderUris: (uris: string[]) => void;
  getSongs: () => Song[];
  removeSongs: (ids: string[]) => Promise<void>;
  syncMusicFolder: (uri: string, showToast: boolean) => Promise<void>;
}

/** 文件夹列表持久化/去重/父子重叠校验/权限/计数。 */
export class MusicFolderListController {
  private settings: SettingsAccess;
  private host: MusicFolderListControllerHost;
  private folderAdding: boolean = false;
  private folderAddingStartedAt: number = 0;

  constructor(settings: SettingsAccess, host: MusicFolderListControllerHost) {
    this.settings = settings;
    this.host = host;
  }

  initialize(): void {
    this.host.setMusicFolderUris(this.loadAndMigrateMusicFolderUris());
  }

  /** 当前设备是否支持系统文件夹选择（API 26 起手机支持）。 */
  canPickMusicFolder(): boolean {
    return MusicFolderService.canPickFolder();
  }

  /** 添加音乐文件夹并立即同步，授权会持久化。 */
  async addMusicFolder(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      this.host.showToast(I18n.t('folder_select_failed'), TOAST_DEFAULT_MS);
      return;
    }
    if (this.folderAdding || this.host.isMusicFolderSyncing() || this.host.isImporting()) {
      this.host.showToast(I18n.t('import_in_progress'), TOAST_DEFAULT_MS);
      return;
    }
    if (!MusicFolderService.canPickFolder()) {
      this.host.showToast(I18n.t('folder_unsupported'), TOAST_LONG_MS);
      return;
    }
    this.folderAdding = true;
    this.folderAddingStartedAt = Date.now();
    try {
      const uri: string = await MusicFolderService.pickFolder(context);
      if (uri.length === 0) {
        return;
      }
      Logger.info('Import', `picked folder: ${uri}`);
      if (this.hasMusicFolderUri(this.host.getMusicFolderUris(), uri)) {
        await this.host.syncMusicFolder(uri, true);
        return;
      }
      if (this.hasMusicFolderOverlap(uri)) {
        this.host.showToast(I18n.t('folder_overlap'), TOAST_DEFAULT_MS);
        return;
      }
      let persisted: boolean = false;
      try {
        persisted = await withTimeout(MusicFolderService.persistPermission(uri),
          IMPORT_SETUP_TIMEOUT_MS, 'persist folder permission');
      } catch (err) {
        Logger.warn('Import', `persist permission failed: ${(err as Error).message}`);
      }
      if (!persisted) {
        Logger.warn('Import', 'folder permission not persisted, rescan requires picking again');
      }
      this.host.setMusicFolderUris(this.host.getMusicFolderUris().concat([uri]));
      this.saveMusicFolderList(this.host.getMusicFolderUris());
      await this.host.syncMusicFolder(uri, true);
    } catch (err) {
      Logger.warn('Import', `add folder failed: ${(err as BusinessError).message}`);
      this.host.showToast(I18n.t('folder_select_failed'), TOAST_DEFAULT_MS);
    } finally {
      this.folderAdding = false;
      this.folderAddingStartedAt = 0;
    }
  }

  /** 从同步列表移除文件夹；deleteSongs 为 true 时同时删除该文件夹导入的歌曲。 */
  async removeMusicFolder(uri: string, deleteSongs: boolean): Promise<void> {
    if (this.host.isMusicFolderSyncing() || this.host.isImporting()) {
      return;
    }
    const key: string = MusicFolderService.dedupKey(uri);
    const next: string[] = [];
    let found: boolean = false;
    const musicFolderUris: string[] = this.host.getMusicFolderUris();
    for (let i = 0; i < musicFolderUris.length; i++) {
      if (MusicFolderService.dedupKey(musicFolderUris[i]) === key) {
        found = true;
      } else {
        next.push(musicFolderUris[i]);
      }
    }
    if (!found) {
      return;
    }
    this.host.setMusicFolderUris(next);
    this.saveMusicFolderList(next);
    if (deleteSongs) {
      const ids: string[] = [];
      const songs: Song[] = this.host.getSongs();
      for (let i = 0; i < songs.length; i++) {
        if (MusicFolderService.dedupKey(songs[i].sourceFolder) === key) {
          ids.push(songs[i].id);
        }
      }
      if (ids.length > 0) {
        await this.host.removeSongs(ids);
      }
    }
    // 直连歌曲仍依赖文件夹授权；只有该文件夹已无剩余歌曲时才撤销。
    if (this.folderSongCount(uri) === 0) {
      await MusicFolderService.revokePermission(uri);
    }
  }

  /** 某个文件夹当前导入的歌曲数；按当前曲库即时统计。 */
  folderSongCount(uri: string): number {
    const key: string = MusicFolderService.dedupKey(uri);
    const songs: Song[] = this.host.getSongs();
    let count: number = 0;
    for (let i = 0; i < songs.length; i++) {
      if (MusicFolderService.dedupKey(songs[i].sourceFolder) === key) {
        count++;
      }
    }
    return count;
  }

  /** 回前台时修复卡死的文件夹选择状态。 */
  recoverStalePicker(now: number): void {
    if (this.folderAdding && this.folderAddingStartedAt > 0 &&
      now - this.folderAddingStartedAt > IMPORT_HARD_TIMEOUT_MS) {
      Logger.warn('Import', 'recover stale folder picker state');
      this.folderAdding = false;
      this.folderAddingStartedAt = 0;
    }
  }

  private loadAndMigrateMusicFolderUris(): string[] {
    const newRaw: string = this.settings.getString(MUSIC_FOLDER_URIS_KEY, '');
    // 版本兼容保留（后续删除）：旧键 folderUris 只读回退，读到有效值后前向写入新键。
    const legacyRaw: string = this.settings.getString(LEGACY_FOLDER_URIS_KEY, '');
    const raw: string = pickPrefsRawValue(newRaw, legacyRaw);
    if (raw.length > 0) {
      try {
        const parsed: string[] = JSON.parse(raw) as string[];
        if (Array.isArray(parsed)) {
          const list: string[] = [];
          for (let i = 0; i < parsed.length; i++) {
            const uri: string = parsed[i];
            if (uri.length > 0 && !this.hasMusicFolderUri(list, uri)) {
              list.push(uri);
            }
          }
          if (newRaw.length === 0 && legacyRaw.length > 0) {
            this.saveMusicFolderList(list);
          }
          return list;
        }
      } catch (err) {
        Logger.warn('ViewModel', `read ${MUSIC_FOLDER_URIS_KEY} failed: ${(err as BusinessError).message}`);
        return [];
      }
    }
    // 版本兼容保留（后续删除）：更早的单值 folderUri 一次性迁移分支。
    const legacy: string = this.settings.getString(LEGACY_FOLDER_URI_KEY, '');
    if (legacy.length > 0) {
      const list: string[] = [legacy];
      this.saveMusicFolderList(list);
      // 一次性迁移：清空旧 key，不再为旧版本/回滚保留。
      this.settings.putString(LEGACY_FOLDER_URI_KEY, '');
      return list;
    }
    return [];
  }

  private saveMusicFolderList(list: string[]): void {
    this.settings.putString(MUSIC_FOLDER_URIS_KEY, JSON.stringify(list));
  }

  private hasMusicFolderUri(list: string[], uri: string): boolean {
    const key: string = MusicFolderService.dedupKey(uri);
    for (let i = 0; i < list.length; i++) {
      if (MusicFolderService.dedupKey(list[i]) === key) {
        return true;
      }
    }
    return false;
  }

  /** 阻止父子目录同时存在，避免同一文件被两个同步项重复导入。 */
  private hasMusicFolderOverlap(uri: string): boolean {
    const key: string = MusicFolderService.dedupKey(uri);
    const musicFolderUris: string[] = this.host.getMusicFolderUris();
    for (let i = 0; i < musicFolderUris.length; i++) {
      const other: string = MusicFolderService.dedupKey(musicFolderUris[i]);
      if (other === key) {
        continue;
      }
      if (key.startsWith(`${other}/`) || other.startsWith(`${key}/`)) {
        return true;
      }
    }
    return false;
  }
}
