import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { withTimeout } from '../../common/AsyncTimeout';
import { Logger } from '../../common/Logger';
import { I18n } from '../../common/I18n';
import { TOAST_DEFAULT_MS, TOAST_LONG_MS } from '../../common/Timing';
import { IMPORT_HARD_TIMEOUT_MS, IMPORT_SETUP_TIMEOUT_MS } from '../../common/ImportConstants';
import { Song } from '../../model/Song';
import { CacheService } from '../../service/CacheService';
import { MusicFolderService } from '../../service/MusicFolderService';

/** 文件夹注册表需要宿主提供的观察状态与同步口。 */
export interface FolderRegistryHost {
  getContext: () => common.UIAbilityContext | undefined;
  showToast: (message: string, durationMs?: number) => void;
  isImporting: () => boolean;
  isFolderSyncing: () => boolean;
  getFolderUris: () => string[];
  setFolderUris: (uris: string[]) => void;
  getSongs: () => Song[];
  getLibraryVersion: () => number;
  removeSongs: (ids: string[]) => Promise<void>;
  syncMusicFolder: (uri: string, showToast: boolean) => Promise<void>;
}

/** 文件夹列表持久化/去重/父子重叠校验/权限/计数。 */
export class MusicFolderRegistry {
  private cache: CacheService;
  private host: FolderRegistryHost;
  private folderAdding: boolean = false;
  private folderAddingStartedAt: number = 0;
  private folderCounts: Map<string, number> = new Map<string, number>();
  private folderCountsKey: string = '';

  constructor(cache: CacheService, host: FolderRegistryHost) {
    this.cache = cache;
    this.host = host;
  }

  initialize(): void {
    this.host.setFolderUris(this.loadMusicFolderUris());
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
    if (this.folderAdding || this.host.isFolderSyncing() || this.host.isImporting()) {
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
      if (this.hasMusicFolderUri(this.host.getFolderUris(), uri)) {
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
      this.host.setFolderUris(this.host.getFolderUris().concat([uri]));
      this.saveMusicFolderList(this.host.getFolderUris());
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
    if (this.host.isFolderSyncing() || this.host.isImporting()) {
      return;
    }
    const key: string = MusicFolderService.dedupKey(uri);
    const next: string[] = [];
    let found: boolean = false;
    const folderUris: string[] = this.host.getFolderUris();
    for (let i = 0; i < folderUris.length; i++) {
      if (MusicFolderService.dedupKey(folderUris[i]) === key) {
        found = true;
      } else {
        next.push(folderUris[i]);
      }
    }
    if (!found) {
      return;
    }
    this.host.setFolderUris(next);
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
    await MusicFolderService.revokePermission(uri);
  }

  /** 某个文件夹当前导入的歌曲数。结果按曲库版本缓存，避免设置页逐行全库扫描。 */
  folderSongCount(uri: string): number {
    const libraryVersion: number = this.host.getLibraryVersion();
    if (this.folderCountsKey !== `${libraryVersion}`) {
      this.folderCounts.clear();
      const songs: Song[] = this.host.getSongs();
      for (let i = 0; i < songs.length; i++) {
        const key: string = MusicFolderService.dedupKey(songs[i].sourceFolder);
        const current: number | undefined = this.folderCounts.get(key);
        this.folderCounts.set(key, current !== undefined ? current + 1 : 1);
      }
      this.folderCountsKey = `${libraryVersion}`;
    }
    const key: string = MusicFolderService.dedupKey(uri);
    const count: number | undefined = this.folderCounts.get(key);
    return count !== undefined ? count : 0;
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

  private loadMusicFolderUris(): string[] {
    const raw: string = this.cache.getString('folderUris', '');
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
          return list;
        }
      } catch (err) {
        Logger.warn('ViewModel', `read folderUris failed: ${(err as BusinessError).message}`);
        return [];
      }
    }
    const legacy: string = this.cache.getString('folderUri', '');
    if (legacy.length > 0) {
      const list: string[] = [legacy];
      this.saveMusicFolderList(list);
      // 一次性迁移：清空旧 key，不再为旧版本/回滚保留。
      this.cache.putString('folderUri', '');
      return list;
    }
    return [];
  }

  private saveMusicFolderList(list: string[]): void {
    this.cache.putString('folderUris', JSON.stringify(list));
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
    const folderUris: string[] = this.host.getFolderUris();
    for (let i = 0; i < folderUris.length; i++) {
      const other: string = MusicFolderService.dedupKey(folderUris[i]);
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
