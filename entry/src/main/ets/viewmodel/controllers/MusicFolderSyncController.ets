import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { noteFailure } from '../../common/SafeTask';
import { withTimeout } from '../../common/AsyncTimeout';
import { delay } from '../../common/Delay';
import { Logger } from '../../common/Logger';
import { I18n } from '../../common/I18n';
import { TOAST_DEFAULT_MS, TOAST_ERROR_MS, TOAST_LONG_MS } from '../../common/Timing';
import {
  DIRECT_SOURCE_IMPORT_ENABLED,
  FOLDER_SCAN_PROTECT_MIN_EXISTING,
  FOLDER_SCAN_PROTECT_RATIO,
  IMPORT_SETUP_TIMEOUT_MS
} from '../../common/ImportConstants';
import { Song } from '../../model/Song';
import { readLrcOffset } from '../../model/Lyrics';
import { SongFileRow } from '../../model/SongFileRow';
import { SongRemovalOptions, SongRemovalReason, songRemovalOptions } from '../../common/SongRemovalOptions';
import { FolderSyncResult, FolderSyncSnapshot } from '../../common/FolderSyncResult';
import { shouldKeepEmptyScan, shouldKeepPartialScan, shouldReplaceLyrics } from '../../common/FolderSyncGuard';
import { CacheService } from '../../service/CacheService';
import { cleanupLocalRemovedSongs } from '../../service/SongCleanupService';
import { backgroundTaskCoordinator } from '../../service/BackgroundTaskCoordinator';
import { importNotificationService } from '../../service/ImportNotificationService';
import { AudioFingerprint, FolderScanResult, MusicFolderService, ScannedAudio } from '../../service/MusicFolderService';
import { SongInfoService } from '../../service/SongInfoService';
import { LyricsSource } from '../../service/CacheService';
import { lyricsCloudSyncService } from '../../service/LyricsCloudSyncService';
import { ImportController } from './ImportController';

const FOLDER_SYNC_PROGRESS_INTERVAL_MS: number = 100;
const FOLDER_SYNC_STALL_TIMEOUT_MS: number = 300000;

/** 音乐文件夹同步需要宿主提供的观察状态与曲库联动口。 */
export interface FolderSyncHost {
  getContext: () => common.UIAbilityContext | undefined;
  showToast: (message: string, durationMs?: number) => void;
  ensureNotificationPermission: () => Promise<boolean>;
  isImporting: () => boolean;
  isFolderSyncing: () => boolean;
  setFolderSyncing: (syncing: boolean) => void;
  getFolderUris: () => string[];
  getSongs: () => Song[];
  setSongs: (songs: Song[]) => void;
  rebuildSongIndex: () => void;
  getCurrentIndex: () => number;
  setCurrentIndex: (index: number) => void;
  setPlaying: (playing: boolean) => void;
  setPositionMs: (positionMs: number) => void;
  setDurationMs: (durationMs: number) => void;
  getPlayQueueIds: () => string[];
  setPlayQueueIds: (ids: string[]) => void;
  bumpQueueVersion: () => void;
  removeIdsFromPlaylists: (ids: string[]) => void;
  rebuildShuffleOrder: () => void;
  applySort: (persist: boolean) => void;
  bumpLibraryVersion: () => void;
  bumpCoverVersion: () => void;
  indexOfId: (id: string) => number;
  firstVisibleSongIndex: () => number;
  selectHighlightedSongIfNeeded: () => void;
  loadLyricsFromCache: (song: Song) => void;
  saveProgress: () => void;
  audioStop: () => Promise<void>;
  isBlocked: (id: string) => boolean;
  applyBlockedStatesToNewSongs: () => void;
  uploadSongCoversAfterCoverFetch: (songs: Song[]) => Promise<void>;
  autoUploadImportedSongs: (songs: Song[]) => void;
  bumpLyricsSourceVersion: () => void;
  removeSongsForFolderSync: (ids: string[]) => Promise<void>;
  publishImportedSong: (song: Song) => void;
  getFolderSyncUri: () => string;
  setFolderSyncUri: (uri: string) => void;
  getFolderSyncIndex: () => number;
  setFolderSyncIndex: (index: number) => void;
  getFolderSyncTotal: () => number;
  setFolderSyncTotal: (total: number) => void;
  getFolderSyncProcessed: () => number;
  setFolderSyncProcessed: (processed: number) => void;
  getFolderSyncScanned: () => number;
  setFolderSyncScanned: (scanned: number) => void;
  getFolderSyncBaseCount: () => number;
  setFolderSyncBaseCount: (count: number) => void;
  getFolderSyncAddedCount: () => number;
  setFolderSyncAddedCount: (count: number) => void;
  getFolderSyncStartedAt: () => number;
  setFolderSyncStartedAt: (value: number) => void;
  getFolderSyncProgressAt: () => number;
  setFolderSyncProgressAt: (value: number) => void;
  getFolderSyncSession: () => number;
  setFolderSyncSession: (session: number) => void;
}

/** 单/全文件夹扫描、导入发布、进度、空结果保护。 */
export class MusicFolderSyncController {
  private cache: CacheService;
  private importer: ImportController;
  private host: FolderSyncHost;
  private lastFolderSyncProgressAt: number = 0;

  constructor(cache: CacheService, importer: ImportController, host: FolderSyncHost) {
    this.cache = cache;
    this.importer = importer;
    this.host = host;
  }

  /** 单文件夹同步：加锁、更新进度并在结束后提示结果。 */
  async syncMusicFolder(uri: string, showToast: boolean): Promise<void> {
    if (this.host.isFolderSyncing() || this.host.isImporting()) {
      if (showToast) {
        this.host.showToast(I18n.t('import_in_progress'), TOAST_DEFAULT_MS);
      }
      return;
    }
    if (uri.length === 0) {
      if (showToast) {
        this.host.showToast(I18n.t('choose_folder_first'), TOAST_DEFAULT_MS);
      }
      return;
    }
    this.host.setFolderSyncing(true);
    const session: number = this.host.getFolderSyncSession() + 1;
    this.host.setFolderSyncSession(session);
    this.host.setFolderSyncStartedAt(Date.now());
    this.host.setFolderSyncProgressAt(this.host.getFolderSyncStartedAt());
    this.host.setFolderSyncUri(uri);
    this.host.setFolderSyncIndex(1);
    this.host.setFolderSyncTotal(1);
    this.resetFolderSyncProgress();
    let result: FolderSyncResult = new FolderSyncResult();
    let syncSucceeded: boolean = false;
    try {
      // 通知权限只影响进度展示，不阻塞同步。
      void this.host.ensureNotificationPermission();
      void importNotificationService.startFolderSync(1);
      try {
        await withTimeout(backgroundTaskCoordinator.setSyncActive(true),
          IMPORT_SETUP_TIMEOUT_MS, 'sync background task setup');
      } catch (err) {
        Logger.warn('Import', `sync background task skipped: ${(err as Error).message}`);
      }
      result = await this.syncOneMusicFolder(uri, false, undefined, session);
      syncSucceeded = result.ok;
    } finally {
      if (session === this.host.getFolderSyncSession()) {
        this.resetFolderSyncState();
        if (syncSucceeded) {
          void importNotificationService.finishFolderSync(result.added, result.blocked,
            this.folderSyncNoNewReason(result));
        } else {
          void importNotificationService.failFolderSync();
        }
        void backgroundTaskCoordinator.setSyncActive(false);
        if (syncSucceeded) {
          try {
            this.host.applyBlockedStatesToNewSongs();
          } catch (err) {
            Logger.warn('Import', `apply blocked states failed: ${(err as BusinessError).message}`);
          }
        }
      }
    }
    if (session !== this.host.getFolderSyncSession() || !showToast) {
      return;
    }
    if (!result.ok) {
      this.host.showToast(I18n.t('scan_failed', result.error), TOAST_ERROR_MS);
      return;
    }
    if (result.keptEmpty) {
      this.host.showToast(I18n.t('folder_sync_kept'), TOAST_LONG_MS);
      return;
    }
    if (result.keptPartial) {
      this.host.showToast(I18n.t('folder_sync_partial_kept'), TOAST_LONG_MS);
      return;
    }
    this.showSyncResultToast(result, 0, 0);
  }

  /** 同步全部文件夹：第一轮只处理新增/更新/移动，第二轮统一删除确认缺失的歌曲。 */
  async syncAllMusicFolders(showToast: boolean): Promise<void> {
    await this.syncMusicFolders(this.host.getFolderUris().slice(), showToast, true);
  }

  /**
   * 同步指定文件夹集合。
   * deleteMissing=true 时与“同步全部”一致：第一轮延迟删除，第二轮统一清理缺失歌曲；
   * deleteMissing=false 时只新增/更新/移动，不删除任何记录。
   */
  async syncMusicFolders(uris: string[], showToast: boolean, deleteMissing: boolean): Promise<void> {
    await this.runMusicFolders(uris, showToast, deleteMissing, false);
  }

  /** 自动同步：仅在曲库有增删改时用 Toast 提示改动，无变化或失败保持静默。 */
  async syncMusicFoldersAuto(uris: string[]): Promise<void> {
    await this.runMusicFolders(uris, false, true, true);
  }

  private async runMusicFolders(uris: string[], showToast: boolean, deleteMissing: boolean,
    notifyChangesOnly: boolean): Promise<void> {
    if (this.host.isFolderSyncing() || this.host.isImporting()) {
      if (showToast) {
        this.host.showToast(I18n.t('import_in_progress'), TOAST_DEFAULT_MS);
      }
      return;
    }
    if (uris.length === 0) {
      if (showToast) {
        this.host.showToast(I18n.t('no_music_folders'), TOAST_DEFAULT_MS);
      }
      return;
    }
    this.host.setFolderSyncing(true);
    const session: number = this.host.getFolderSyncSession() + 1;
    this.host.setFolderSyncSession(session);
    this.host.setFolderSyncStartedAt(Date.now());
    this.host.setFolderSyncProgressAt(this.host.getFolderSyncStartedAt());
    const total: FolderSyncResult = new FolderSyncResult();
    const snapshots: FolderSyncSnapshot[] = [];
    let failedFolders: number = 0;
    let keptFolders: number = 0;
    let allFailed: boolean = true;
    try {
      // 通知权限只影响进度展示，不阻塞同步。
      void this.host.ensureNotificationPermission();
      void importNotificationService.startFolderSync(uris.length);
      try {
        await withTimeout(backgroundTaskCoordinator.setSyncActive(true),
          IMPORT_SETUP_TIMEOUT_MS, 'sync background task setup');
      } catch (err) {
        Logger.warn('Import', `sync background task skipped: ${(err as Error).message}`);
      }
      // 先激活全部授权：跨文件夹移动判断才能区分"文件已不存在"和"权限不足"。
      for (let i = 0; i < uris.length; i++) {
        await MusicFolderService.activatePermission(uris[i]);
      }
      for (let i = 0; i < uris.length; i++) {
        if (!this.isFolderSyncSessionActive(session)) {
          return;
        }
        this.host.setFolderSyncUri(uris[i]);
        this.host.setFolderSyncIndex(i + 1);
        this.host.setFolderSyncTotal(uris.length);
        this.resetFolderSyncProgress();
        const snapshot: FolderSyncSnapshot | undefined =
          deleteMissing ? new FolderSyncSnapshot() : undefined;
        const one: FolderSyncResult = await this.syncOneMusicFolder(uris[i], true, snapshot, session);
        if (!this.isFolderSyncSessionActive(session)) {
          return;
        }
        total.merge(one);
        if (snapshot !== undefined && snapshot.deletable) {
          snapshots.push(snapshot);
        }
        if (!one.ok) {
          failedFolders++;
        } else {
          allFailed = false;
        }
        if (one.keptEmpty || one.keptPartial) {
          keptFolders++;
        }
      }
      // 第二轮：所有文件夹处理完再删除缺失歌曲，避免跨文件夹移动先被旧位置删除。
      if (deleteMissing) {
        if (!this.isFolderSyncSessionActive(session)) {
          return;
        }
        const removalIds: string[] = [];
        for (let i = 0; i < snapshots.length; i++) {
          const snapshot: FolderSyncSnapshot = snapshots[i];
          const snapshotFolderKey: string = MusicFolderService.dedupKey(snapshot.uri);
          const songs: Song[] = this.host.getSongs();
          for (let j = 0; j < songs.length; j++) {
            const song: Song = songs[j];
            if (MusicFolderService.dedupKey(song.sourceFolder) !== snapshotFolderKey) {
              continue;
            }
            const songSourceKey: string = MusicFolderService.dedupKey(song.sourcePath);
            if (!snapshot.scannedKeys.has(songSourceKey)) {
              removalIds.push(song.id);
            }
          }
        }
        if (removalIds.length > 0) {
          await this.host.removeSongsForFolderSync(removalIds);
          total.removed += removalIds.length;
        }
      }
    } finally {
      if (session === this.host.getFolderSyncSession()) {
        this.resetFolderSyncState();
        if (allFailed) {
          void importNotificationService.failFolderSync();
        } else {
          void importNotificationService.finishFolderSync(total.added, total.blocked,
            this.folderSyncNoNewReason(total));
        }
        void backgroundTaskCoordinator.setSyncActive(false);
        if (!allFailed) {
          try {
            this.host.applyBlockedStatesToNewSongs();
          } catch (err) {
            Logger.warn('Import', `apply blocked states failed: ${(err as BusinessError).message}`);
          }
        }
      }
    }
    if (session !== this.host.getFolderSyncSession()) {
      return;
    }
    if (!showToast) {
      if (notifyChangesOnly && total.hasLibraryChanges()) {
        this.showSyncChangesToast(total);
      }
      return;
    }
    if (allFailed) {
      this.host.showToast(I18n.t('sync_failed'), TOAST_ERROR_MS);
      return;
    }
    this.showSyncResultToast(total, failedFolders, keptFolders);
  }

  /** 回前台时修复卡死的文件夹同步门闩。 */
  recoverStaleSync(now: number): void {
    if (this.host.isFolderSyncing() &&
      ((this.host.getFolderSyncProgressAt() > 0 &&
        now - this.host.getFolderSyncProgressAt() > FOLDER_SYNC_STALL_TIMEOUT_MS) ||
        (now - this.host.getFolderSyncStartedAt() > FOLDER_SYNC_STALL_TIMEOUT_MS))) {
      Logger.warn('Import', 'recover stale folder sync state');
      this.host.setFolderSyncSession(this.host.getFolderSyncSession() + 1);
      this.resetFolderSyncState();
      void importNotificationService.failFolderSync();
      void backgroundTaskCoordinator.setSyncActive(false);
    }
  }

  resetFolderSyncState(): void {
    this.host.setFolderSyncing(false);
    this.host.setFolderSyncUri('');
    this.host.setFolderSyncIndex(0);
    this.host.setFolderSyncTotal(0);
    this.host.setFolderSyncStartedAt(0);
    this.host.setFolderSyncProgressAt(0);
    this.resetFolderSyncProgress();
  }

  private isFolderSyncSessionActive(session: number): boolean {
    if (session <= 0) {
      return this.host.isFolderSyncing();
    }
    return this.host.isFolderSyncing() && session === this.host.getFolderSyncSession();
  }

  /** 节流刷新当前文件夹同步进度。 */
  private updateFolderSyncProgress(processed: number, total: number, force: boolean = false,
    session: number = 0): void {
    if (session > 0 && !this.isFolderSyncSessionActive(session)) {
      return;
    }
    const now: number = Date.now();
    if (!force && processed < total && now - this.lastFolderSyncProgressAt < FOLDER_SYNC_PROGRESS_INTERVAL_MS) {
      return;
    }
    this.lastFolderSyncProgressAt = now;
    this.host.setFolderSyncProgressAt(now);
    this.host.setFolderSyncProcessed(processed);
    this.host.setFolderSyncScanned(total);
    importNotificationService.updateFolderSync(
      this.host.getFolderSyncIndex(), this.host.getFolderSyncTotal(), processed, total);
  }

  private resetFolderSyncProgress(): void {
    this.host.setFolderSyncProcessed(0);
    this.host.setFolderSyncScanned(0);
    this.host.setFolderSyncBaseCount(0);
    this.host.setFolderSyncAddedCount(0);
    this.lastFolderSyncProgressAt = 0;
  }

  private folderSyncNoNewReason(result: FolderSyncResult): string {
    if (result.added > 0) {
      return '';
    }
    if (result.keptEmpty) {
      return I18n.t('folder_sync_kept');
    }
    if (result.keptPartial) {
      return I18n.t('folder_sync_partial_kept');
    }
    if (result.failed > 0) {
      return I18n.t('sync_no_new_failed');
    }
    if (result.blocked > 0) {
      return I18n.t('sync_no_new_blocked');
    }
    if (result.updated > 0) {
      return I18n.t('sync_no_new_updated');
    }
    if (result.removed > 0) {
      return I18n.t('sync_no_new_removed');
    }
    if (result.skipped > 0) {
      return I18n.t('sync_no_new_existing');
    }
    return I18n.t('sync_no_changes');
  }

  /** 自动同步只提示曲库实际增删改，不展示“已存在/跳过/歌词”等噪音。 */
  private showSyncChangesToast(result: FolderSyncResult): void {
    const parts: string[] = [];
    if (result.added > 0) {
      parts.push(I18n.t('sync_added', result.added));
    }
    if (result.removed > 0) {
      parts.push(I18n.t('sync_removed', result.removed));
    }
    if (result.updated > 0) {
      parts.push(I18n.t('sync_updated', result.updated));
    }
    this.host.showToast(parts.join(I18n.t('clause_separator')), TOAST_LONG_MS);
  }

  private showSyncResultToast(result: FolderSyncResult, failedFolders: number, keptFolders: number): void {
    const parts: string[] = [];
    if (result.added > 0) {
      parts.push(I18n.t('sync_added', result.added));
    }
    if (result.removed > 0) {
      parts.push(I18n.t('sync_removed', result.removed));
    }
    if (result.updated > 0) {
      parts.push(I18n.t('sync_updated', result.updated));
    }
    if (result.skipped > 0) {
      parts.push(I18n.t('sync_skipped', result.skipped));
    }
    if (result.blocked > 0) {
      parts.push(I18n.t('sync_blocked', result.blocked));
    }
    if (result.failed > 0) {
      parts.push(I18n.t('sync_failed_count', result.failed));
    }
    if (result.lyricsImported > 0) {
      parts.push(I18n.t('sync_lyrics', result.lyricsImported));
    }
    if (keptFolders > 0) {
      parts.push(I18n.t('sync_kept_folders', keptFolders));
    }
    if (failedFolders > 0) {
      parts.push(I18n.t('sync_failed_folders', failedFolders));
    }
    if (parts.length === 0) {
      this.host.showToast(I18n.t('sync_no_changes'), TOAST_DEFAULT_MS);
      return;
    }
    this.host.showToast(I18n.t('sync_summary', parts.join(I18n.t('clause_separator'))), TOAST_LONG_MS);
  }

  /**
   * 扫描单个音乐文件夹：新增歌曲、导入同名 .lrc、刷新同路径已变化文件、
   * 识别改名/移动文件，并移除文件夹中已不存在的歌曲。
   * 扫描失败或结果为空时不会移除任何已有歌曲，避免权限失效导致误删。
   */
  private async syncOneMusicFolder(uri: string, deferDeletion: boolean = false,
    snapshot: FolderSyncSnapshot | undefined = undefined,
    session: number = 0): Promise<FolderSyncResult> {
    const result: FolderSyncResult = new FolderSyncResult();
    try {
      if (!this.isFolderSyncSessionActive(session)) {
        return result;
      }
      const activated: boolean = await MusicFolderService.activatePermission(uri);
      if (!activated) {
        Logger.warn('ViewModel', 'folder permission activation failed, scan will be validated before deletion');
      }
      const scanResult: FolderScanResult = await MusicFolderService.scan(uri);
      if (!this.isFolderSyncSessionActive(session)) {
        return result;
      }
      Logger.info('ViewModel', `scan folder ok=${scanResult.ok}, count=${scanResult.items.length}, error=${scanResult.error}`);
      const scanned: ScannedAudio[] = scanResult.items;
      if (!scanResult.ok) {
        result.ok = false;
        result.error = scanResult.error.length > 0 ? scanResult.error : I18n.t('folder_unreadable');
        return result;
      }

      const folderKey: string = MusicFolderService.dedupKey(uri);
      let existingInFolder: number = 0;
      const songsAtStart: Song[] = this.host.getSongs();
      for (let i = 0; i < songsAtStart.length; i++) {
        if (MusicFolderService.dedupKey(songsAtStart[i].sourceFolder) === folderKey) {
          existingInFolder++;
        }
      }
      this.host.setFolderSyncBaseCount(existingInFolder);
      // 空结果可能来自权限异常/部分挂载，不能作为删除依据。
      if (shouldKeepEmptyScan(scanned.length, existingInFolder)) {
        Logger.warn('ViewModel', 'empty folder scan ignored to protect existing songs');
        result.keptEmpty = true;
        return result;
      }
      // 曲库较大但只扫到不足一半文件，视为权限/挂载异常，不做删除。
      if (shouldKeepPartialScan(scanned.length, existingInFolder,
        FOLDER_SCAN_PROTECT_MIN_EXISTING, FOLDER_SCAN_PROTECT_RATIO)) {
        Logger.warn('ViewModel', 'partial folder scan ignored to protect existing songs');
        result.keptPartial = true;
        return result;
      }
      this.updateFolderSyncProgress(0, scanned.length, true, session);
      const scannedKeys: Set<string> = new Set<string>();
      for (let i = 0; i < scanned.length; i++) {
        const key: string = MusicFolderService.dedupKey(scanned[i].uri);
        if (key.length > 0) {
          scannedKeys.add(key);
        }
      }
      if (snapshot !== undefined) {
        snapshot.uri = uri;
        // 共享同一个 Set：处理过程中新增/移动写入的路径也会被后续删除阶段看到。
        snapshot.scannedKeys = scannedKeys;
      }
      const added: Song[] = [];
      const removedIds: string[] = [];
      const removedSongs: Song[] = [];
      const refreshedById: Map<string, Song> = new Map<string, Song>();
      const movedById: Map<string, Song> = new Map<string, Song>();
      const claimedMovedIds: Set<string> = new Set<string>();
      const processedKeys: Set<string> = new Set<string>();
      const blockedSeen: Set<string> = new Set<string>();
      let skipped: number = 0;
      let updated: number = 0;
      let moved: number = 0;
      let failed: number = 0;
      let lyricsImported: number = 0;
      let removed: number = 0;
      let hashesDirty: boolean = false;
      let coversChanged: boolean = false;
      /** 已激活过的来源文件夹，避免跨文件夹存在性判断反复申请权限。 */
      const activatedFolders: Set<string> = new Set<string>();
      activatedFolders.add(folderKey);

      // 建立稳定的文件身份索引，用于匹配扫描结果
      const existingByKey: Map<string, Song> = new Map<string, Song>();
      const existingByHash: Map<string, Song> = new Map<string, Song>();
      const bySize: Map<number, Song[]> = new Map<number, Song[]>();
      const missingByStats: Map<string, Song[]> = new Map<string, Song[]>();
      /** 本文件夹中扫描不到的歌曲：内容命中时优先按改名/移动处理，保留其 id。 */
      const folderMissing: Song[] = [];
      for (let i = 0; i < songsAtStart.length; i++) {
        const song: Song = songsAtStart[i];
        const sourceKey: string = MusicFolderService.dedupKey(song.sourcePath);
        if (sourceKey.length > 0 && !existingByKey.has(sourceKey)) {
          existingByKey.set(sourceKey, song);
        }
        this.importer.addToSizeBucket(song, bySize);
        if (song.contentHash.length > 0 && !existingByHash.has(song.contentHash)) {
          existingByHash.set(song.contentHash, song);
        }
        if (MusicFolderService.dedupKey(song.sourceFolder) === folderKey &&
          sourceKey.length > 0 && !scannedKeys.has(sourceKey)) {
          folderMissing.push(song);
        }
        if (MusicFolderService.dedupKey(song.sourceFolder) === folderKey &&
          sourceKey.length > 0 && !scannedKeys.has(sourceKey) &&
          (song.size > 0 || song.modifiedAt > 0)) {
          const statsKey: string = this.folderStatsKey(song.size, song.modifiedAt);
          const list: Song[] | undefined = missingByStats.get(statsKey);
          if (list === undefined) {
            missingByStats.set(statsKey, [song]);
          } else {
            list.push(song);
          }
        }
      }

      for (let i = 0; i < scanned.length; i++) {
        if (!this.isFolderSyncSessionActive(session)) {
          this.discardFolderSyncAdditions(added);
          return result;
        }
        if (i > 0) {
          await delay(0);
        }
        this.updateFolderSyncProgress(i, scanned.length, false, session);
        const item: ScannedAudio = scanned[i];
        const sourceKey: string = MusicFolderService.dedupKey(item.uri);
        if (sourceKey.length > 0) {
          if (processedKeys.has(sourceKey)) {
            skipped++;
            continue;
          }
          processedKeys.add(sourceKey);
        }
        const existing: Song | undefined = existingByKey.get(sourceKey);
        if (existing !== undefined) {
          // 扫描期间被用户删除的歌曲不要因同步复活。
          if (this.host.indexOfId(existing.id) < 0) {
            continue;
          }
          if (this.host.isBlocked(existing.id)) {
            blockedSeen.add(existing.id);
          }
          if (item.sourceSize > 0 &&
            (existing.size !== item.sourceSize || existing.modifiedAt !== item.sourceModifiedAt)) {
            const copyToSandbox: boolean = this.cache.isOwnedAudioPath(existing.filePath);
            const refreshed: Song | undefined = await this.cache.refreshAudioFromFolder(item.uri, existing, item.folderName, uri, item.sourceSize, item.sourceModifiedAt, copyToSandbox);
            if (refreshed !== undefined) {
              // 同路径内容已变化：旧的技术信息缓存不能再用。
              SongInfoService.invalidate(existing.filePath);
              if (await this.importer.updateSongContentHash(existing, refreshed, item.uri, existingByHash)) {
                hashesDirty = true;
              }
              refreshedById.set(existing.id, refreshed);
              existingByKey.set(sourceKey, refreshed);
              this.importer.addToSizeBucket(refreshed, bySize);
              updated++;
            } else {
              failed++;
            }
          } else {
            skipped++;
          }
          if (item.lrcUri.length > 0 && this.shouldImportSidecarLyrics(existing.id, item.lrcUri) &&
            this.importSidecarLyrics(item.lrcUri, existing.id)) {
            lyricsImported++;
          }
          continue;
        }
        // 路径未命中：先用内容指纹识别同内容副本与改名/移动。
        const fingerprint: AudioFingerprint =
          item.sourceSize > 0 ? await MusicFolderService.fingerprint(item.uri) : new AudioFingerprint();
        if (!this.isFolderSyncSessionActive(session)) {
          this.discardFolderSyncAdditions(added);
          return result;
        }
        if (fingerprint.key.length > 0) {
          const hashChanged: boolean = await this.importer.ensureContentHashes(fingerprint.size, bySize, existingByHash);
          if (hashChanged) {
            hashesDirty = true;
          }
          // 优先匹配本文件夹中已消失的歌曲：改名/移动，保留原 id 与歌单引用。
          const localMoved: Song | undefined =
            this.importer.findMissingByHash(folderMissing, fingerprint.key, claimedMovedIds);
          if (localMoved !== undefined) {
            if (this.host.isBlocked(localMoved.id)) {
              blockedSeen.add(localMoved.id);
            }
            localMoved.contentHash = fingerprint.key;
            const localMoveChanged: boolean = await this.importer.moveSongToFolder(localMoved, item, uri);
            if (localMoveChanged) {
              coversChanged = true;
            }
            movedById.set(localMoved.id, localMoved);
            claimedMovedIds.add(localMoved.id);
            existingByKey.set(sourceKey, localMoved);
            scannedKeys.add(sourceKey);
            moved++;
            if (item.lrcUri.length > 0 && this.shouldImportSidecarLyrics(localMoved.id, item.lrcUri) &&
              this.importSidecarLyrics(item.lrcUri, localMoved.id)) {
              lyricsImported++;
            }
            continue;
          }
          const contentMatch: Song | undefined = existingByHash.get(fingerprint.key);
          if (contentMatch !== undefined && this.host.isBlocked(contentMatch.id)) {
            blockedSeen.add(contentMatch.id);
          }
          let adoptMatch: boolean = false;
          if (contentMatch !== undefined && !claimedMovedIds.has(contentMatch.id) &&
            this.host.indexOfId(contentMatch.id) >= 0) {
            const managed: boolean = this.importer.isManagedSourceFolder(contentMatch.sourceFolder);
            const sourceMissing: boolean = managed
              ? await this.importer.isSourceFileMissing(contentMatch, activatedFolders) : false;
            // 非受管来源（文件选择器导入/文件夹已移除）直接认领新路径，
            // 避免旧 URI 授权失效时被当成"同内容副本"跳过。
            adoptMatch = !managed || sourceMissing;
            Logger.info('ViewModel', `content match id=${contentMatch.id} managed=${managed} ` +
              `missing=${sourceMissing} adopt=${adoptMatch}`);
          }
          if (contentMatch !== undefined && adoptMatch) {
            // 原路径已消失或来源不受管：把新路径认领到原记录，保留 id 与歌单引用。
            contentMatch.contentHash = fingerprint.key;
            const contentMoveChanged: boolean = await this.importer.moveSongToFolder(contentMatch, item, uri);
            if (contentMoveChanged) {
              coversChanged = true;
            }
            movedById.set(contentMatch.id, contentMatch);
            claimedMovedIds.add(contentMatch.id);
            existingByKey.set(sourceKey, contentMatch);
            scannedKeys.add(sourceKey);
            moved++;
            if (item.lrcUri.length > 0 && this.shouldImportSidecarLyrics(contentMatch.id, item.lrcUri) &&
              this.importSidecarLyrics(item.lrcUri, contentMatch.id)) {
              lyricsImported++;
            }
            continue;
          }
          // 其余命中均为同内容副本：不复制、不改动已有歌曲与歌词。
          if (contentMatch !== undefined) {
            skipped++;
            continue;
          }
        }
        // 指纹不可用时退回 size/mtime 唯一命中的移动识别。
        if (fingerprint.key.length === 0 && item.sourceSize > 0) {
          const candidates: Song[] | undefined = missingByStats.get(this.folderStatsKey(item.sourceSize, item.sourceModifiedAt));
          if (candidates !== undefined && candidates.length === 1 &&
            !claimedMovedIds.has(candidates[0].id) && this.host.indexOfId(candidates[0].id) >= 0) {
            const movedSong: Song = candidates[0];
            if (this.host.isBlocked(movedSong.id)) {
              blockedSeen.add(movedSong.id);
            }
            const statsMoveChanged: boolean = await this.importer.moveSongToFolder(movedSong, item, uri);
            if (statsMoveChanged) {
              coversChanged = true;
            }
            movedById.set(movedSong.id, movedSong);
            claimedMovedIds.add(movedSong.id);
            existingByKey.set(sourceKey, movedSong);
            scannedKeys.add(sourceKey);
            moved++;
            if (item.lrcUri.length > 0 && this.shouldImportSidecarLyrics(movedSong.id, item.lrcUri) &&
              this.importSidecarLyrics(item.lrcUri, movedSong.id)) {
              lyricsImported++;
            }
            continue;
          }
        }
        if (!this.isFolderSyncSessionActive(session)) {
          return result;
        }
        const songId: string = CacheService.newSongId();
        const direct: boolean = DIRECT_SOURCE_IMPORT_ENABLED && activated;
        let song: Song | undefined = await this.cache.importAudioFromFolder(item.uri, songId, item.folderName, uri, item.sourceSize, item.sourceModifiedAt, !direct);
        if (song === undefined && direct) {
          song = await this.cache.importAudioFromFolder(item.uri, songId, item.folderName, uri, item.sourceSize, item.sourceModifiedAt, true);
        }
        if (!this.isFolderSyncSessionActive(session)) {
          if (song !== undefined) {
            this.cache.deleteSong(song, this.host.getSongs());
          }
          this.discardFolderSyncAdditions(added);
          return result;
        }
        if (song === undefined) {
          failed++;
          continue;
        }
        song.contentHash = fingerprint.key;
        if (item.lrcUri.length > 0 && this.importSidecarLyrics(item.lrcUri, song.id)) {
          lyricsImported++;
        }
        if (sourceKey.length > 0) {
          existingByKey.set(sourceKey, song);
          scannedKeys.add(sourceKey);
        }
        this.importer.addToSizeBucket(song, bySize);
        if (song.contentHash.length > 0) {
          existingByHash.set(song.contentHash, song);
        }
        added.push(song);
        this.host.setFolderSyncAddedCount(this.host.getFolderSyncAddedCount() + 1);
        this.host.publishImportedSong(song);
      }
      if (!this.isFolderSyncSessionActive(session)) {
        this.discardFolderSyncAdditions(added);
        return result;
      }
      this.updateFolderSyncProgress(scanned.length, scanned.length, true, session);
      // 提交时基于当前 songs 重建，避免扫描期间删除的歌曲被旧快照复活。
      const nextSongs: Song[] = [];
      const songsNow: Song[] = this.host.getSongs();
      for (let i = 0; i < songsNow.length; i++) {
        const song: Song = songsNow[i];
        const refreshed: Song | undefined = refreshedById.get(song.id);
        if (refreshed !== undefined) {
          nextSongs.push(refreshed);
          continue;
        }
        const songFolderKey: string = MusicFolderService.dedupKey(song.sourceFolder);
        const songSourceKey: string = MusicFolderService.dedupKey(song.sourcePath);
        if (songFolderKey === folderKey && !scannedKeys.has(songSourceKey) &&
          !movedById.has(song.id) && !deferDeletion) {
          removed++;
          removedIds.push(song.id);
          removedSongs.push(song);
          continue;
        }
        nextSongs.push(song);
      }
      if (added.length > 0 || removed > 0 || updated > 0 || moved > 0) {
        const currentIndex: number = this.host.getCurrentIndex();
        const currentId: string = currentIndex >= 0 && currentIndex < songsNow.length
          ? songsNow[currentIndex].id : '';
        // songsNow 已包含扫描中 publishImportedSong 增量写入的新歌，首次导入判断必须用扫描前快照。
        const wasEmpty: boolean = songsAtStart.length === 0;
        if (added.length > 0) {
          this.host.setFolderSyncBaseCount(this.host.getFolderSyncBaseCount() + added.length);
          this.host.setFolderSyncAddedCount(0);
        }
        this.host.setSongs(nextSongs);
        this.host.applySort(false);
        this.host.bumpLibraryVersion();
        this.cache.saveSongs(nextSongs);
        if (updated > 0 || coversChanged) {
          this.host.bumpCoverVersion();
        }
        if (removedIds.length > 0) {
          const options: SongRemovalOptions = songRemovalOptions(SongRemovalReason.FOLDER_SYNC);
          this.host.setPlayQueueIds(this.host.getPlayQueueIds().filter((id: string) => removedIds.indexOf(id) < 0));
          this.host.bumpQueueVersion();
          if (options.removePlaylistRefs) {
            this.host.removeIdsFromPlaylists(removedIds);
          }
          this.host.rebuildShuffleOrder();
          cleanupLocalRemovedSongs(this.cache, this.host.getContext(), removedSongs, nextSongs, options,
            new Map<string, SongFileRow>());
        }
        if (currentId.length > 0 && this.host.indexOfId(currentId) < 0) {
          await this.host.audioStop();
          this.host.setPlaying(false);
          this.host.setPositionMs(0);
          const nextIndex: number = nextSongs.length > 0 ? 0 : -1;
          this.host.setCurrentIndex(nextIndex);
          if (nextIndex >= 0) {
            this.host.setDurationMs(nextSongs[0].durationMs);
            this.host.loadLyricsFromCache(nextSongs[0]);
            this.host.saveProgress();
          } else {
            this.host.setDurationMs(0);
            this.cache.putString('lastSongId', '');
            this.cache.putNumber('lastPosition', 0);
          }
        } else if (currentId.length > 0) {
          this.host.setCurrentIndex(this.host.indexOfId(currentId));
        } else if (wasEmpty && added.length > 0) {
          // 首次同步：选中当前高亮（列表首行）歌曲，保证背景/迷你播放器与列表首行一致。
          this.host.selectHighlightedSongIfNeeded();
        }
        if (added.length > 0) {
          this.host.uploadSongCoversAfterCoverFetch(added).catch((err: BusinessError) => {
            noteFailure('MusicFolderSync', 'uploadSongCoversAfterCoverFetch', err);
          });
          this.host.autoUploadImportedSongs(added);
        }
      } else if (hashesDirty) {
        this.cache.saveSongs(this.host.getSongs());
      }

      if (lyricsImported > 0) {
        this.host.bumpLyricsSourceVersion();
      }
      if (snapshot !== undefined && this.isFolderSyncSessionActive(session)) {
        // 只有完整处理成功后才允许批量同步在第二轮删除该文件夹的缺失歌曲。
        snapshot.deletable = true;
      }
      result.added = added.length;
      result.removed = removed;
      result.updated = updated + moved;
      result.skipped = skipped;
      result.failed = failed;
      result.lyricsImported = lyricsImported;
      result.blocked = blockedSeen.size;
      return result;
    } catch (err) {
      Logger.warn('ViewModel', `sync folder failed: ${(err as BusinessError).message}`);
      result.ok = false;
      result.error = (err as BusinessError).message;
      return result;
    }
  }

  private discardFolderSyncAdditions(songs: Song[]): void {
    if (songs.length === 0) {
      return;
    }
    const ids: Set<string> = new Set<string>();
    for (const song of songs) {
      if (song.id.length > 0) {
        ids.add(song.id);
      }
    }
    const songsNow: Song[] = this.host.getSongs();
    const before: number = songsNow.length;
    const remaining: Song[] = songsNow.filter((song: Song) => !ids.has(song.id));
    this.host.setSongs(remaining);
    if (remaining.length !== before) {
      this.host.rebuildSongIndex();
      this.host.setCurrentIndex(Math.min(this.host.getCurrentIndex(), remaining.length - 1));
      this.host.bumpLibraryVersion();
    }
    const options: SongRemovalOptions = songRemovalOptions(SongRemovalReason.DISCARD_ADDITIONS);
    cleanupLocalRemovedSongs(this.cache, this.host.getContext(), songs, remaining, options,
      new Map<string, SongFileRow>());
  }

  private folderStatsKey(size: number, modifiedAt: number): string {
    return `${size}|${modifiedAt}`;
  }

  /** 重导侧车歌词时保留应用内偏移；新歌沿用文件自带 offset。 */
  private importSidecarLyrics(lrcUri: string, songId: string): boolean {
    const preserveOffsetMs: number = this.cache.hasLyrics(songId)
      ? readLrcOffset(this.cache.loadLyrics(songId)) : -1;
    const saved: boolean = this.cache.importLyricsFromUri(lrcUri, songId, preserveOffsetMs);
    if (saved) {
      this.pushLyricsToCloud(songId);
    }
    return saved;
  }

  /** 文件夹同步导入歌词后异步补写云端行；失败不影响本地导入。 */
  private pushLyricsToCloud(songId: string): void {
    const context = this.host.getContext();
    const index: number = this.host.indexOfId(songId);
    if (context === undefined || index < 0) {
      return;
    }
    const content: string = this.cache.loadLyrics(songId);
    if (content.length === 0) {
      return;
    }
    const source: LyricsSource = this.cache.getLyricsSource(songId);
    lyricsCloudSyncService.queueSave(context, this.host.getSongs()[index], content,
      source.type, source.detail);
  }

  /** 手动歌词/在线歌词优先；只有没有歌词或来源就是同一个 .lrc 时才允许侧车歌词覆盖。 */
  private shouldImportSidecarLyrics(songId: string, lrcUri: string): boolean {
    const hasLyrics: boolean = this.cache.hasLyrics(songId);
    if (!hasLyrics) {
      return true;
    }
    const source: LyricsSource = this.cache.getLyricsSource(songId);
    const oldKey: string = MusicFolderService.dedupKey(source.detail).toLowerCase();
    const newKey: string = MusicFolderService.dedupKey(lrcUri).toLowerCase();
    return shouldReplaceLyrics(hasLyrics, source.type, oldKey, newKey);
  }
}
