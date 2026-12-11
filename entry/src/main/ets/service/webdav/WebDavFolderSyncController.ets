import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { ensureDir } from '../../common/FileUtil';
import { delay } from '../../common/Delay';
import { Logger } from '../../common/Logger';
import { I18n } from '../../common/I18n';
import { TOAST_DEFAULT_MS, TOAST_LONG_MS } from '../../common/Timing';
import {
  FOLDER_SCAN_PROTECT_MIN_EXISTING,
  FOLDER_SCAN_PROTECT_RATIO
} from '../../common/ImportConstants';
import { shouldKeepEmptyScan, shouldKeepPartialScan } from '../../common/FolderSyncGuard';
import { fileStem } from '../../common/FolderPath';
import {
  guessAudioExtension,
  normalizeRemotePath,
  remoteFolderName,
  remoteKey
} from '../../common/WebDavPath';
import { Song } from '../../model/Song';
import { WebDavConnection, WebDavError } from '../../model/WebDavConnection';
import {
  isSourceUnderSyncRoot,
  isSyncFolderOverlap,
  normalizeWebDavSyncFolder,
  syncFolderKey,
  syncFolderRootKey,
  WebDavSyncFolder
} from '../../model/WebDavSyncFolder';
import { CacheService } from '../CacheService';
import { FolderSyncHost } from '../../viewmodel/controllers/MusicFolderSyncController';
import { backgroundTaskCoordinator } from '../BackgroundTaskCoordinator';
import { WebDavClient } from './WebDavClient';
import { WebDavConnectionStore } from './WebDavConnectionStore';
import { WebDavFolderScanItem, WebDavFolderScanResult, WebDavFolderScanner } from './WebDavFolderScanner';
import { WebDavSecretStore } from './WebDavSecretStore';
import { WebDavSyncFolderStore } from './WebDavSyncFolderStore';

export class WebDavSyncOutcome {
  ok: boolean = false;
  complete: boolean = true;
  keptEmpty: boolean = false;
  keptPartial: boolean = false;
  added: number = 0;
  updated: number = 0;
  removed: number = 0;
  failed: number = 0;
  error: string = '';
}

function errorMessage(err: Error): string {
  return err.message.length > 0 ? err.message : 'sync failed';
}

/** NAS 远端文件夹的下载镜像同步。 */
@ObservedV2
export class WebDavFolderSyncController {
  @Trace folders: WebDavSyncFolder[] = [];
  @Trace syncing: boolean = false;
  @Trace currentKey: string = '';
  @Trace currentName: string = '';
  @Trace scanned: number = 0;
  @Trace processed: number = 0;
  @Trace added: number = 0;
  @Trace updated: number = 0;
  @Trace removed: number = 0;
  @Trace failed: number = 0;
  @Trace lastError: string = '';

  private readonly cache: CacheService;
  private readonly host: FolderSyncHost;
  private readonly folderStore: WebDavSyncFolderStore = new WebDavSyncFolderStore();
  private readonly connectionStore: WebDavConnectionStore = new WebDavConnectionStore();
  private session: number = 0;
  private cancelled: boolean = false;
  private backgroundHeld: boolean = false;
  private tempFiles: string[] = [];

  constructor(cache: CacheService, host: FolderSyncHost) {
    this.cache = cache;
    this.host = host;
  }

  initialize(context: common.UIAbilityContext): void {
    this.folderStore.init(context);
    this.connectionStore.init(context);
    this.folders = this.folderStore.load();
  }

  folderSongCount(folder: WebDavSyncFolder): number {
    const rootKey: string = syncFolderRootKey(folder.connectionId, folder.remotePath);
    const songs: Song[] = this.host.getSongs();
    let count: number = 0;
    for (let i = 0; i < songs.length; i++) {
      if (isSourceUnderSyncRoot(songs[i].sourcePath, rootKey)) {
        count++;
      }
    }
    return count;
  }

  isFolderSyncing(key: string): boolean {
    return this.syncing && this.currentKey === key;
  }

  async addFolder(connectionId: string, remotePath: string): Promise<boolean> {
    if (!this.folderStore.available()) {
      this.host.showToast(I18n.t('webdav_sync_failed'), TOAST_DEFAULT_MS);
      return false;
    }
    const connection: WebDavConnection | undefined = this.findConnection(connectionId);
    if (connection === undefined) {
      this.host.showToast(I18n.t('webdav_sync_connection_missing'), TOAST_DEFAULT_MS);
      return false;
    }
    const folder: WebDavSyncFolder = new WebDavSyncFolder();
    folder.connectionId = connection.id;
    folder.remotePath = normalizeRemotePath(remotePath);
    folder.displayName = folder.remotePath === '/' ? connection.name
      : normalizeWebDavSyncFolder(folder).displayName;
    folder.autoSync = true;
    for (let i = 0; i < this.folders.length; i++) {
      const existing: WebDavSyncFolder = this.folders[i];
      if (isSyncFolderOverlap(existing, folder)) {
        if (syncFolderKey(existing.connectionId, existing.remotePath) ===
          syncFolderKey(folder.connectionId, folder.remotePath)) {
          await this.syncFolder(syncFolderKey(folder.connectionId, folder.remotePath), true);
          return true;
        }
        this.host.showToast(I18n.t('webdav_sync_overlap'), TOAST_DEFAULT_MS);
        return false;
      }
    }
    const next: WebDavSyncFolder[] = this.folders.slice();
    next.push(folder);
    this.folders = next;
    this.folderStore.save(next);
    this.host.showToast(I18n.t('webdav_sync_added'), TOAST_DEFAULT_MS);
    await this.syncFolder(syncFolderKey(folder.connectionId, folder.remotePath), true);
    return true;
  }

  async removeFolder(key: string, deleteSongs: boolean): Promise<void> {
    if (this.syncing) {
      return;
    }
    let target: WebDavSyncFolder | undefined = undefined;
    const next: WebDavSyncFolder[] = [];
    for (let i = 0; i < this.folders.length; i++) {
      const folder: WebDavSyncFolder = this.folders[i];
      if (syncFolderKey(folder.connectionId, folder.remotePath) === key) {
        target = folder;
      } else {
        next.push(folder);
      }
    }
    if (target === undefined) {
      return;
    }
    this.folders = next;
    this.folderStore.save(next);
    if (deleteSongs) {
      const rootKey: string = syncFolderRootKey(target.connectionId, target.remotePath);
      const songs: Song[] = this.host.getSongs();
      const ids: string[] = [];
      for (let i = 0; i < songs.length; i++) {
        if (isSourceUnderSyncRoot(songs[i].sourcePath, rootKey)) {
          ids.push(songs[i].id);
        }
      }
      if (ids.length > 0) {
        await this.host.removeSongsForFolderSync(ids);
      }
    }
  }

  setAutoSync(key: string, enabled: boolean): void {
    const next: WebDavSyncFolder[] = [];
    let changed: boolean = false;
    for (let i = 0; i < this.folders.length; i++) {
      const folder: WebDavSyncFolder = this.folders[i];
      if (syncFolderKey(folder.connectionId, folder.remotePath) === key) {
        folder.autoSync = enabled;
        changed = true;
      }
      next.push(folder);
    }
    if (changed) {
      this.folders = next;
      this.folderStore.save(next);
    }
  }

  async syncFolder(key: string, showToast: boolean): Promise<void> {
    for (let i = 0; i < this.folders.length; i++) {
      if (syncFolderKey(this.folders[i].connectionId, this.folders[i].remotePath) === key) {
        await this.runFolders([this.folders[i]], showToast);
        return;
      }
    }
    if (showToast) {
      this.host.showToast(I18n.t('webdav_sync_no_folders'), TOAST_DEFAULT_MS);
    }
  }

  async syncAll(showToast: boolean): Promise<void> {
    await this.runFolders(this.folders.slice(), showToast);
  }

  async syncAuto(): Promise<void> {
    const targets: WebDavSyncFolder[] = [];
    for (let i = 0; i < this.folders.length; i++) {
      if (this.folders[i].autoSync) {
        targets.push(this.folders[i]);
      }
    }
    if (targets.length > 0) {
      await this.runFolders(targets, false);
    }
  }

  cancel(): void {
    if (!this.syncing) {
      return;
    }
    this.cancelled = true;
    this.session++;
  }

  private async runFolders(folders: WebDavSyncFolder[], showToast: boolean): Promise<void> {
    if (this.syncing) {
      if (showToast) {
        this.host.showToast(I18n.t('import_in_progress'), TOAST_DEFAULT_MS);
      }
      return;
    }
    if (this.host.isImporting() || this.host.isFolderSyncing()) {
      if (showToast) {
        this.host.showToast(I18n.t('import_in_progress'), TOAST_DEFAULT_MS);
      }
      return;
    }
    if (folders.length === 0) {
      if (showToast) {
        this.host.showToast(I18n.t('webdav_sync_no_folders'), TOAST_DEFAULT_MS);
      }
      return;
    }

    this.syncing = true;
    this.cancelled = false;
    const session: number = ++this.session;
    this.added = 0;
    this.updated = 0;
    this.removed = 0;
    this.failed = 0;
    this.currentKey = '';
    this.currentName = '';
    this.lastError = '';
    this.host.setFolderSyncing(true);
    this.host.setFolderSyncStartedAt(Date.now());
    this.host.setFolderSyncProgressAt(this.host.getFolderSyncStartedAt());
    this.host.setFolderSyncIndex(1);
    this.host.setFolderSyncTotal(folders.length);
    await this.retainBackground();

    const outcome: WebDavSyncOutcome = new WebDavSyncOutcome();
    outcome.ok = true;
    outcome.complete = true;
    try {
      for (let i = 0; i < folders.length; i++) {
        if (this.cancelled || !this.isSessionActive(session)) {
          break;
        }
        const folder: WebDavSyncFolder = folders[i];
        const key: string = syncFolderKey(folder.connectionId, folder.remotePath);
        this.currentKey = key;
        this.host.setFolderSyncUri(key);
        this.host.setFolderSyncIndex(i + 1);
        this.host.setFolderSyncTotal(folders.length);
        const item: WebDavSyncOutcome = new WebDavSyncOutcome();
        try {
          const completed: WebDavSyncOutcome = await this.syncOne(folder, session);
          item.ok = completed.ok;
          item.complete = completed.complete;
          item.keptEmpty = completed.keptEmpty;
          item.keptPartial = completed.keptPartial;
          item.added = completed.added;
          item.updated = completed.updated;
          item.removed = completed.removed;
          item.failed = completed.failed;
          item.error = completed.error;
        } catch (err) {
          item.ok = false;
          item.failed = 1;
          item.error = errorMessage(err as Error);
          Logger.warn('WebDavSync', `folder sync failed: ${key} ${item.error}`);
        }
        outcome.ok = outcome.ok && item.ok;
        outcome.complete = outcome.complete && item.complete;
        outcome.keptEmpty = outcome.keptEmpty || item.keptEmpty;
        outcome.keptPartial = outcome.keptPartial || item.keptPartial;
        outcome.added += item.added;
        outcome.updated += item.updated;
        outcome.removed += item.removed;
        outcome.failed += item.failed;
        if (item.error.length > 0) {
          outcome.error = item.error;
        }
        this.added = outcome.added;
        this.updated = outcome.updated;
        this.removed = outcome.removed;
        this.failed = outcome.failed;
        if (item.ok) {
          folder.lastSyncAt = Date.now();
          this.folders = this.folders.slice();
          this.folderStore.save(this.folders);
        }
      }
    } finally {
      this.host.setFolderSyncing(false);
      this.host.setFolderSyncUri('');
      this.host.setFolderSyncIndex(0);
      this.host.setFolderSyncTotal(0);
      this.host.setFolderSyncScanned(0);
      this.host.setFolderSyncProcessed(0);
      this.syncing = false;
      this.currentKey = '';
      this.currentName = '';
      this.deleteTempFiles();
      await this.releaseBackground();
    }

    if (!showToast) {
      return;
    }
    if (this.cancelled) {
      this.host.showToast(I18n.t('webdav_sync_cancelled'), TOAST_DEFAULT_MS);
      return;
    }
    if (!outcome.ok) {
      this.host.showToast(I18n.t('webdav_sync_failed'), TOAST_LONG_MS);
      return;
    }
    if (outcome.keptEmpty || outcome.keptPartial) {
      this.host.showToast(I18n.t('webdav_sync_partial_kept'), TOAST_LONG_MS);
      return;
    }
    if (outcome.added === 0 && outcome.updated === 0 && outcome.removed === 0) {
      this.host.showToast(outcome.failed > 0
        ? I18n.t('webdav_sync_partial_failed', outcome.failed)
        : I18n.t('webdav_sync_no_changes'), TOAST_DEFAULT_MS);
      return;
    }
    if (outcome.failed > 0) {
      this.host.showToast(I18n.t('webdav_sync_partial_failed', outcome.failed), TOAST_LONG_MS);
      return;
    }
    this.host.showToast(I18n.t('webdav_sync_done', outcome.added + outcome.updated, outcome.removed),
      TOAST_DEFAULT_MS);
  }

  private async syncOne(folder: WebDavSyncFolder, session: number): Promise<WebDavSyncOutcome> {
    const result: WebDavSyncOutcome = new WebDavSyncOutcome();
    result.ok = true;
    const connection: WebDavConnection | undefined = this.findConnection(folder.connectionId);
    if (connection === undefined) {
      result.ok = false;
      result.error = 'connection missing';
      this.lastError = result.error;
      return result;
    }
    let password: string = '';
    try {
      password = await WebDavSecretStore.load(connection.id);
    } catch (err) {
      Logger.warn('WebDavSync', `load password failed: ${errorMessage(err as Error)}`);
    }
    const client: WebDavClient = new WebDavClient(connection, password);
    let scan: WebDavFolderScanResult = new WebDavFolderScanResult();
    try {
      await client.connect();
      scan = await WebDavFolderScanner.scan(client, folder.remotePath);
    } catch (err) {
      result.ok = false;
      result.complete = false;
      result.error = errorMessage(err as Error);
      this.lastError = result.error;
      Logger.warn('WebDavSync', `sync scan failed: ${result.error}`);
      return result;
    }
    if (!this.isSessionActive(session)) {
      result.ok = false;
      result.complete = false;
      return result;
    }
    result.complete = scan.complete;
    this.scanned = scan.items.length;
    this.processed = 0;
    this.host.setFolderSyncScanned(scan.items.length);
    this.host.setFolderSyncProcessed(0);
    this.host.setFolderSyncBaseCount(0);
    this.host.setFolderSyncAddedCount(0);

    const rootKey: string = syncFolderRootKey(folder.connectionId, folder.remotePath);
    const songsAtStart: Song[] = this.host.getSongs();
    const existingBySource: Map<string, Song> = new Map<string, Song>();
    let existingCount: number = 0;
    for (let i = 0; i < songsAtStart.length; i++) {
      const song: Song = songsAtStart[i];
      if (isSourceUnderSyncRoot(song.sourcePath, rootKey)) {
        existingCount++;
        existingBySource.set(song.sourcePath, song);
      }
    }
    this.host.setFolderSyncBaseCount(existingCount);
    if (shouldKeepEmptyScan(scan.items.length, existingCount)) {
      result.keptEmpty = true;
    }
    if (shouldKeepPartialScan(scan.items.length, existingCount,
      FOLDER_SCAN_PROTECT_MIN_EXISTING, FOLDER_SCAN_PROTECT_RATIO)) {
      result.keptPartial = true;
    }
    const canDelete: boolean = scan.complete && !result.keptEmpty && !result.keptPartial;

    const scannedKeys: Set<string> = new Set<string>();
    const updates: Map<string, Song> = new Map<string, Song>();
    const newSongs: Song[] = [];
    let cancelled: boolean = false;

    for (let i = 0; i < scan.items.length; i++) {
      if (!this.isSessionActive(session) || this.cancelled) {
        cancelled = true;
        break;
      }
      const item: WebDavFolderScanItem = scan.items[i];
      const sourcePath: string = remoteKey(connection.id, item.entry.path);
      scannedKeys.add(sourcePath);
      this.currentName = item.entry.name;
      this.processed = i + 1;
      this.host.setFolderSyncProcessed(this.processed);
      this.host.setFolderSyncProgressAt(Date.now());
      const existing: Song | undefined = existingBySource.get(sourcePath);
      try {
        if (existing !== undefined) {
          if (item.entry.size > 0 &&
            (existing.size !== item.entry.size || existing.modifiedAt !== item.entry.modifiedAt)) {
            const refreshed: Song | undefined = await this.downloadAndRefresh(client, connection, folder,
              item, existing);
            if (refreshed !== undefined) {
              updates.set(existing.id, refreshed);
              result.updated++;
              await this.importLrcIfNeeded(client, item, existing.id);
            } else {
              result.failed++;
            }
          }
        } else {
          const song: Song | undefined = await this.downloadAndImport(client, connection, folder, item);
          if (song !== undefined) {
            newSongs.push(song);
            result.added++;
            await this.importLrcIfNeeded(client, item, song.id);
          } else {
            result.failed++;
          }
        }
      } catch (err) {
        result.failed++;
        Logger.warn('WebDavSync', `file sync failed: ${item.entry.path} ${errorMessage(err as Error)}`);
      }
      await delay(0);
    }

    if (!cancelled && canDelete && this.isSessionActive(session)) {
      const removeIds: string[] = [];
      existingBySource.forEach((song: Song, source: string) => {
        if (!scannedKeys.has(source) && this.host.indexOfId(song.id) >= 0) {
          removeIds.push(song.id);
        }
      });
      if (removeIds.length > 0) {
        await this.host.removeSongsForFolderSync(removeIds);
        result.removed = removeIds.length;
      }
    }

    if (updates.size > 0 || newSongs.length > 0) {
      const next: Song[] = this.host.getSongs().slice();
      for (let i = 0; i < next.length; i++) {
        const changed: Song | undefined = updates.get(next[i].id);
        if (changed !== undefined) {
          next[i] = changed;
        }
      }
      for (let i = 0; i < newSongs.length; i++) {
        next.push(newSongs[i]);
      }
      this.host.setSongs(next);
      this.host.rebuildSongIndex();
      this.host.applySort(false);
      this.cache.saveSongs(this.host.getSongs());
      this.host.bumpLibraryVersion();
      this.host.bumpCoverVersion();
      this.host.applyBlockedStatesToNewSongs();
      this.host.autoUploadImportedSongs(newSongs);
    }
    if (newSongs.length > 0 || updates.size > 0) {
      this.host.bumpLyricsSourceVersion();
    }
    result.ok = result.ok && !cancelled;
    if (!result.complete) {
      result.keptPartial = true;
    }
    return result;
  }

  private async downloadAndImport(client: WebDavClient, connection: WebDavConnection,
    folder: WebDavSyncFolder, item: WebDavFolderScanItem): Promise<Song | undefined> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return undefined;
    }
    const dir: string = this.tempDir(context);
    ensureDir(dir);
    const extension: string = guessAudioExtension(item.entry.name, item.entry.mimeType);
    const tempPath: string = `${dir}/${util.generateRandomUUID()}.${extension}`;
    this.tempFiles.push(tempPath);
    await client.download(item.entry, tempPath,
      (): void => {
      }, (): boolean => !this.isSessionActive(this.session));
    const logicalSource: string = remoteKey(connection.id, item.entry.path);
    const sourceFolder: string = syncFolderRootKey(connection.id, folder.remotePath);
    const folderName: string = remoteFolderName(connection.basePath, item.entry.path);
    const title: string = fileStem(item.entry.name);
    return this.cache.importAudioFromFolder(tempPath, CacheService.newSongId(), folderName, sourceFolder,
      item.entry.size, item.entry.modifiedAt, true, logicalSource, title);
  }

  private async downloadAndRefresh(client: WebDavClient, connection: WebDavConnection,
    folder: WebDavSyncFolder, item: WebDavFolderScanItem, existing: Song): Promise<Song | undefined> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return undefined;
    }
    const dir: string = this.tempDir(context);
    ensureDir(dir);
    const extension: string = guessAudioExtension(item.entry.name, item.entry.mimeType);
    const tempPath: string = `${dir}/${util.generateRandomUUID()}.${extension}`;
    this.tempFiles.push(tempPath);
    await client.download(item.entry, tempPath,
      (): void => {
      }, (): boolean => !this.isSessionActive(this.session));
    const folderName: string = remoteFolderName(connection.basePath, item.entry.path);
    const sourceFolder: string = syncFolderRootKey(connection.id, folder.remotePath);
    const refreshed: Song | undefined = await this.cache.refreshAudioFromFolder(tempPath, existing,
      folderName, sourceFolder, item.entry.size, item.entry.modifiedAt, true);
    if (refreshed !== undefined) {
      // refreshAudioFromFolder 的 sourcePath 是临时文件；恢复为远端逻辑路径用于下次去重。
      refreshed.sourcePath = remoteKey(connection.id, item.entry.path);
      refreshed.sourceFolder = sourceFolder;
    }
    return refreshed;
  }

  private async importLrcIfNeeded(client: WebDavClient, item: WebDavFolderScanItem,
    songId: string): Promise<void> {
    const lrc = item.lrcEntry;
    if (lrc === undefined) {
      return;
    }
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return;
    }
    const dir: string = this.tempDir(context);
    ensureDir(dir);
    const tempPath: string = `${dir}/${util.generateRandomUUID()}.lrc`;
    this.tempFiles.push(tempPath);
    try {
      await client.download(lrc, tempPath, (): void => {
      }, (): boolean => !this.isSessionActive(this.session));
      if (this.cache.importLyricsFromUri(tempPath, songId)) {
        this.host.bumpLyricsSourceVersion();
      }
    } catch (err) {
      Logger.warn('WebDavSync', `lrc import failed: ${item.entry.path} ${errorMessage(err as Error)}`);
    }
  }

  private tempDir(context: common.UIAbilityContext): string {
    return `${context.cacheDir}/webdav-sync`;
  }

  private deleteTempFiles(): void {
    for (let i = 0; i < this.tempFiles.length; i++) {
      try {
        if (fileIo.accessSync(this.tempFiles[i])) {
          fileIo.unlinkSync(this.tempFiles[i]);
        }
      } catch (err) { // silent-ok: 清理临时文件失败不影响同步结果
      }
    }
    this.tempFiles = [];
  }

  private findConnection(id: string): WebDavConnection | undefined {
    if (!this.connectionStore.available()) {
      return undefined;
    }
    const connections: WebDavConnection[] = this.connectionStore.load();
    for (let i = 0; i < connections.length; i++) {
      if (connections[i].id === id) {
        return connections[i];
      }
    }
    return undefined;
  }

  private isSessionActive(session: number): boolean {
    return !this.cancelled && this.session === session;
  }

  private async retainBackground(): Promise<void> {
    try {
      await backgroundTaskCoordinator.retainOnDemandTransfer();
      this.backgroundHeld = true;
    } catch (err) {
      Logger.warn('WebDavSync', `background task skipped: ${errorMessage(err as Error)}`);
    }
  }

  private async releaseBackground(): Promise<void> {
    if (!this.backgroundHeld) {
      return;
    }
    this.backgroundHeld = false;
    try {
      await backgroundTaskCoordinator.releaseOnDemandTransfer();
    } catch (err) {
      Logger.warn('WebDavSync', `release background failed: ${errorMessage(err as Error)}`);
    }
  }
}
