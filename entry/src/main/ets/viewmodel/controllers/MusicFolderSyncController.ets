import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { noteFailure } from '../../common/BackgroundFailure';
import { withTimeout } from '../../common/AsyncTimeout';
import { delay } from '../../common/Delay';
import { Logger } from '../../common/Logger';
import { I18n } from '../../common/I18n';
import { TOAST_DEFAULT_MS, TOAST_ERROR_MS, TOAST_LONG_MS } from '../../common/UiTiming';
import {
  DIRECT_SOURCE_IMPORT_ENABLED,
  FOLDER_SCAN_PROTECT_MIN_EXISTING,
  FOLDER_SCAN_PROTECT_RATIO,
  IMPORT_SETUP_TIMEOUT_MS
} from '../../common/ImportConstants';
import { Song } from '../../model/Song';
import { SongFileRow } from '../../model/SongFileRow';
import { SongRemovalOptions, SongRemovalReason, songRemovalOptions } from '../../common/SongRemovalOptions';
import { MusicFolderSyncResult, MusicFolderSyncSnapshot } from '../../common/MusicFolderSyncResult';
import { shouldKeepEmptyScan, shouldKeepPartialScan } from '../../common/MusicFolderSyncGuard';
import { SettingsAccess } from '../../common/SettingsAccess';
import { generateSongId } from '../../common/IdUtil';
import { AudioImportAccess } from '../../service/storage/AudioImportAccess';
import { CloudAudioFileAccess } from '../../service/storage/CloudAudioFileAccess';
import { LyricsCacheAccess } from '../../service/storage/LyricsCacheAccess';
import { SongLibraryStore } from '../../service/storage/SongLibraryStore';
import { cleanupLocalRemovedSongs } from '../../service/SongCleanupService';
import { backgroundTaskCoordinator } from '../../service/BackgroundTaskCoordinator';
import { importSyncNotificationService } from '../../service/ImportSyncNotificationService';
import { ContentFingerprint } from '../../common/ContentFingerprint';
import { FolderScanResult, MusicFolderService, ScannedAudio } from '../../service/MusicFolderService';
import { SongFileInfoService } from '../../service/SongFileInfoService';
import { ImportController } from './ImportController';
import { MusicFolderSidecarLyricsHost, MusicFolderSidecarLyricsImporter } from './MusicFolderSidecarLyricsImporter';
import { MusicFolderSyncRun } from './MusicFolderSyncRun';
import {
  appendFolderAddedSongs,
  folderStatsKey,
  hasFolderLibraryChanges,
  hasFolderStats,
  isMissingFromFolderScan,
  shouldRefreshScannedFile,
  shouldRemoveAfterFolderScan
} from './MusicFolderSyncRules';

const FOLDER_SYNC_PROGRESS_INTERVAL_MS: number = 100;
const FOLDER_SYNC_STALL_TIMEOUT_MS: number = 300000;

/** 音乐文件夹同步需要宿主提供的观察状态与曲库联动口。 */
export interface MusicFolderSyncHost extends MusicFolderSidecarLyricsHost {
  getContext: () => common.UIAbilityContext | undefined;
  showToast: (message: string, durationMs?: number) => void;
  requestNotificationPermission: () => Promise<boolean>;
  isImporting: () => boolean;
  isMusicFolderSyncing: () => boolean;
  setMusicFolderSyncing: (syncing: boolean) => void;
  getMusicFolderUris: () => string[];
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
  selectFirstVisibleSongIfNeeded: () => void;
  loadLyricsFromCache: (song: Song) => void;
  saveProgress: () => void;
  audioStop: () => Promise<void>;
  isBlocklisted: (id: string) => boolean;
  applyBlocklistStatesToNewSongs: () => void;
  uploadSongCoversAfterCoverFetch: (songs: Song[]) => Promise<void>;
  autoUploadImportedSongs: (songs: Song[]) => void;
  recomputeLyricsSourceSignature: () => void;
  removeSongsForMusicFolderSync: (ids: string[]) => Promise<void>;
  publishImportedSong: (song: Song) => void;
  setMusicFolderSyncUri: (uri: string) => void;
  getMusicFolderSyncIndex: () => number;
  setMusicFolderSyncIndex: (index: number) => void;
  getMusicFolderSyncTotal: () => number;
  setMusicFolderSyncTotal: (total: number) => void;
  setMusicFolderSyncProcessed: (processed: number) => void;
  setMusicFolderSyncScanned: (scanned: number) => void;
  getMusicFolderSyncBaseCount: () => number;
  setMusicFolderSyncBaseCount: (count: number) => void;
  getMusicFolderSyncAddedCount: () => number;
  setMusicFolderSyncAddedCount: (count: number) => void;
  getMusicFolderSyncStartedAt: () => number;
  setMusicFolderSyncStartedAt: (value: number) => void;
  getMusicFolderSyncProgressAt: () => number;
  setMusicFolderSyncProgressAt: (value: number) => void;
  getMusicFolderSyncSession: () => number;
  setMusicFolderSyncSession: (session: number) => void;
}

/** 单/全文件夹扫描、导入发布、进度、空结果保护。 */
export class MusicFolderSyncController {
  private songs: SongLibraryStore;
  private imports: AudioImportAccess;
  private cloudFiles: CloudAudioFileAccess;
  private settings: SettingsAccess;
  private importer: ImportController;
  private host: MusicFolderSyncHost;
  private sidecarLyrics: MusicFolderSidecarLyricsImporter;
  private lastFolderSyncProgressAt: number = 0;

  constructor(songs: SongLibraryStore, imports: AudioImportAccess, lyrics: LyricsCacheAccess,
    cloudFiles: CloudAudioFileAccess, settings: SettingsAccess, importer: ImportController,
    host: MusicFolderSyncHost) {
    this.songs = songs;
    this.imports = imports;
    this.cloudFiles = cloudFiles;
    this.settings = settings;
    this.importer = importer;
    this.host = host;
    this.sidecarLyrics = new MusicFolderSidecarLyricsImporter(lyrics, imports, host);
  }

  /** 单文件夹同步：加锁、更新进度并在结束后提示结果。 */
  async syncMusicFolder(uri: string, showToast: boolean): Promise<void> {
    if (this.host.isMusicFolderSyncing() || this.host.isImporting()) {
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
    this.host.setMusicFolderSyncing(true);
    const session: number = this.host.getMusicFolderSyncSession() + 1;
    this.host.setMusicFolderSyncSession(session);
    this.host.setMusicFolderSyncStartedAt(Date.now());
    this.host.setMusicFolderSyncProgressAt(this.host.getMusicFolderSyncStartedAt());
    this.host.setMusicFolderSyncUri(uri);
    this.host.setMusicFolderSyncIndex(1);
    this.host.setMusicFolderSyncTotal(1);
    this.resetMusicFolderSyncProgress();
    let result: MusicFolderSyncResult = new MusicFolderSyncResult();
    let syncSucceeded: boolean = false;
    try {
      // 通知权限只影响进度展示，不阻塞同步。
      void this.host.requestNotificationPermission();
      void importSyncNotificationService.startFolderSync(1);
      try {
        await withTimeout(backgroundTaskCoordinator.setSyncActive(true),
          IMPORT_SETUP_TIMEOUT_MS, 'sync background task setup');
      } catch (err) {
        Logger.warn('Import', `sync background task skipped: ${(err as Error).message}`);
      }
      result = await this.syncOneMusicFolder(uri, false, undefined, session);
      syncSucceeded = result.ok;
    } finally {
      if (session === this.host.getMusicFolderSyncSession()) {
        this.resetMusicFolderSyncState();
        if (syncSucceeded) {
          void importSyncNotificationService.finishFolderSync(result.added, result.blocked,
            this.musicFolderSyncNoNewReason(result));
        } else {
          void importSyncNotificationService.failFolderSync();
        }
        void backgroundTaskCoordinator.setSyncActive(false);
        if (syncSucceeded) {
          try {
            this.host.applyBlocklistStatesToNewSongs();
          } catch (err) {
            Logger.warn('Import', `apply blocked states failed: ${(err as BusinessError).message}`);
          }
        }
      }
    }
    if (session !== this.host.getMusicFolderSyncSession() || !showToast) {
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
    await this.syncMusicFolders(this.host.getMusicFolderUris().slice(), showToast, true);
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
    if (this.host.isMusicFolderSyncing() || this.host.isImporting()) {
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
    this.host.setMusicFolderSyncing(true);
    const session: number = this.host.getMusicFolderSyncSession() + 1;
    this.host.setMusicFolderSyncSession(session);
    this.host.setMusicFolderSyncStartedAt(Date.now());
    this.host.setMusicFolderSyncProgressAt(this.host.getMusicFolderSyncStartedAt());
    const total: MusicFolderSyncResult = new MusicFolderSyncResult();
    const snapshots: MusicFolderSyncSnapshot[] = [];
    let failedFolders: number = 0;
    let keptFolders: number = 0;
    let allFailed: boolean = true;
    try {
      // 通知权限只影响进度展示，不阻塞同步。
      void this.host.requestNotificationPermission();
      void importSyncNotificationService.startFolderSync(uris.length);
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
        this.host.setMusicFolderSyncUri(uris[i]);
        this.host.setMusicFolderSyncIndex(i + 1);
        this.host.setMusicFolderSyncTotal(uris.length);
        this.resetMusicFolderSyncProgress();
        const snapshot: MusicFolderSyncSnapshot | undefined =
          deleteMissing ? new MusicFolderSyncSnapshot() : undefined;
        const one: MusicFolderSyncResult = await this.syncOneMusicFolder(uris[i], true, snapshot, session);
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
          const snapshot: MusicFolderSyncSnapshot = snapshots[i];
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
          await this.host.removeSongsForMusicFolderSync(removalIds);
          total.removed += removalIds.length;
        }
      }
    } finally {
      if (session === this.host.getMusicFolderSyncSession()) {
        this.resetMusicFolderSyncState();
        if (allFailed) {
          void importSyncNotificationService.failFolderSync();
        } else {
          void importSyncNotificationService.finishFolderSync(total.added, total.blocked,
            this.musicFolderSyncNoNewReason(total));
        }
        void backgroundTaskCoordinator.setSyncActive(false);
        if (!allFailed) {
          try {
            this.host.applyBlocklistStatesToNewSongs();
          } catch (err) {
            Logger.warn('Import', `apply blocked states failed: ${(err as BusinessError).message}`);
          }
        }
      }
    }
    if (session !== this.host.getMusicFolderSyncSession()) {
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
    if (this.host.isMusicFolderSyncing() &&
      ((this.host.getMusicFolderSyncProgressAt() > 0 &&
        now - this.host.getMusicFolderSyncProgressAt() > FOLDER_SYNC_STALL_TIMEOUT_MS) ||
        (now - this.host.getMusicFolderSyncStartedAt() > FOLDER_SYNC_STALL_TIMEOUT_MS))) {
      Logger.warn('Import', 'recover stale folder sync state');
      this.host.setMusicFolderSyncSession(this.host.getMusicFolderSyncSession() + 1);
      this.resetMusicFolderSyncState();
      void importSyncNotificationService.failFolderSync();
      void backgroundTaskCoordinator.setSyncActive(false);
    }
  }

  resetMusicFolderSyncState(): void {
    this.host.setMusicFolderSyncing(false);
    this.host.setMusicFolderSyncUri('');
    this.host.setMusicFolderSyncIndex(0);
    this.host.setMusicFolderSyncTotal(0);
    this.host.setMusicFolderSyncStartedAt(0);
    this.host.setMusicFolderSyncProgressAt(0);
    this.resetMusicFolderSyncProgress();
  }

  private isFolderSyncSessionActive(session: number): boolean {
    if (session <= 0) {
      return this.host.isMusicFolderSyncing();
    }
    return this.host.isMusicFolderSyncing() && session === this.host.getMusicFolderSyncSession();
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
    this.host.setMusicFolderSyncProgressAt(now);
    this.host.setMusicFolderSyncProcessed(processed);
    this.host.setMusicFolderSyncScanned(total);
    importSyncNotificationService.updateFolderSync(
      this.host.getMusicFolderSyncIndex(), this.host.getMusicFolderSyncTotal(), processed, total);
  }

  private resetMusicFolderSyncProgress(): void {
    this.host.setMusicFolderSyncProcessed(0);
    this.host.setMusicFolderSyncScanned(0);
    this.host.setMusicFolderSyncBaseCount(0);
    this.host.setMusicFolderSyncAddedCount(0);
    this.lastFolderSyncProgressAt = 0;
  }

  private musicFolderSyncNoNewReason(result: MusicFolderSyncResult): string {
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
  private showSyncChangesToast(result: MusicFolderSyncResult): void {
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

  private showSyncResultToast(result: MusicFolderSyncResult, failedFolders: number, keptFolders: number): void {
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
   * 所有异步等待点都留在本方法中；拆出的步骤方法均为同步。
   */
  private async syncOneMusicFolder(uri: string, deferDeletion: boolean = false,
    snapshot: MusicFolderSyncSnapshot | undefined = undefined,
    session: number = 0): Promise<MusicFolderSyncResult> {
    const result: MusicFolderSyncResult = new MusicFolderSyncResult();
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
      // ---- 阶段 1：扫描结果校验与索引 ----
      const run: MusicFolderSyncRun = new MusicFolderSyncRun(uri, deferDeletion, snapshot, session, result);
      if (!this.acceptFolderScan(run, scanResult)) {
        return result;
      }
      this.collectScannedKeys(run);
      this.indexExistingSongs(run);

      // ---- 阶段 2：逐个扫描项导入/更新/移动 ----
      for (let i = 0; i < run.scanned.length; i++) {
        if (!this.isFolderSyncSessionActive(session)) {
          this.discardFolderSyncAdditions(run.added);
          return result;
        }
        if (i > 0) {
          await delay(0);
        }
        this.updateFolderSyncProgress(i, run.scanned.length, false, session);
        const item: ScannedAudio = run.scanned[i];
        const sourceKey: string = MusicFolderService.dedupKey(item.uri);
        if (!this.claimScannedKey(run, sourceKey)) {
          continue;
        }
        const existing: Song | undefined = run.existingByKey.get(sourceKey);
        if (existing !== undefined) {
          // 扫描期间被用户删除的歌曲不要因同步复活。
          if (this.host.indexOfId(existing.id) < 0) {
            continue;
          }
          this.noteBlockedSeen(run, existing.id);
          if (shouldRefreshScannedFile(item.sourceSize, item.sourceModifiedAt, existing.size, existing.modifiedAt)) {
            const copyToSandbox: boolean = this.songs.isOwnedAudioPath(existing.filePath);
            const refreshed: Song | undefined = await this.imports.refreshAudioFromFolder(item.uri, existing, item.folderName, uri, item.sourceSize, item.sourceModifiedAt, copyToSandbox);
            if (refreshed !== undefined) {
              // 同路径内容已变化：旧的技术信息缓存不能再用。
              SongFileInfoService.invalidate(existing.filePath);
              if (await this.importer.refreshSongContentHash(existing, refreshed, item.uri, run.existingByHash)) {
                run.hashesDirty = true;
              }
              this.recordRefreshedSong(run, existing, refreshed, sourceKey);
            } else {
              run.failed++;
            }
          } else {
            run.skipped++;
          }
          if (this.sidecarLyrics.importIfPreferred(item.lrcUri, existing.id)) {
            run.lyricsImported++;
          }
          continue;
        }
        // 路径未命中：先用内容指纹识别同内容副本与改名/移动。
        const fingerprint: ContentFingerprint =
          item.sourceSize > 0 ? await MusicFolderService.computeFingerprint(item.uri) : new ContentFingerprint();
        if (!this.isFolderSyncSessionActive(session)) {
          this.discardFolderSyncAdditions(run.added);
          return result;
        }
        if (fingerprint.key.length > 0) {
          const hashChanged: boolean = await this.importer.ensureContentHashes(fingerprint.size, run.bySize, run.existingByHash);
          if (hashChanged) {
            run.hashesDirty = true;
          }
          // 优先匹配本文件夹中已消失的歌曲：改名/移动，保留原 id 与歌单引用。
          const localMoved: Song | undefined =
            this.importer.findMissingByHash(run.folderMissing, fingerprint.key, run.claimedMovedIds);
          if (localMoved !== undefined) {
            this.noteBlockedSeen(run, localMoved.id);
            localMoved.contentHash = fingerprint.key;
            const localMoveChanged: boolean = await this.importer.moveSongToFolder(localMoved, item, uri);
            this.recordMovedSong(run, localMoved, item, sourceKey, localMoveChanged);
            continue;
          }
          const contentMatch: Song | undefined = run.existingByHash.get(fingerprint.key);
          if (contentMatch !== undefined && this.host.isBlocklisted(contentMatch.id)) {
            run.blockedSeen.add(contentMatch.id);
          }
          let adoptMatch: boolean = false;
          if (contentMatch !== undefined && !run.claimedMovedIds.has(contentMatch.id) &&
            this.host.indexOfId(contentMatch.id) >= 0) {
            const managed: boolean = this.importer.isManagedSourceFolder(contentMatch.sourceFolder);
            const sourceMissing: boolean = managed
              ? await this.importer.isSourceFileMissing(contentMatch, run.activatedFolders) : false;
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
            this.recordMovedSong(run, contentMatch, item, sourceKey, contentMoveChanged);
            continue;
          }
          // 其余命中均为同内容副本：不复制、不改动已有歌曲与歌词。
          if (contentMatch !== undefined) {
            run.skipped++;
            continue;
          }
        }
        // 指纹不可用时退回 size/mtime 唯一命中的移动识别。
        if (fingerprint.key.length === 0 && item.sourceSize > 0) {
          const movedSong: Song | undefined = this.pickStatsMoveCandidate(run, item);
          if (movedSong !== undefined) {
            this.noteBlockedSeen(run, movedSong.id);
            const statsMoveChanged: boolean = await this.importer.moveSongToFolder(movedSong, item, uri);
            this.recordMovedSong(run, movedSong, item, sourceKey, statsMoveChanged);
            continue;
          }
        }
        if (!this.isFolderSyncSessionActive(session)) {
          return result;
        }
        const songId: string = generateSongId();
        const direct: boolean = DIRECT_SOURCE_IMPORT_ENABLED && activated;
        let song: Song | undefined = await this.imports.importAudioFromFolder(item.uri, songId, item.folderName, uri, item.sourceSize, item.sourceModifiedAt, !direct);
        if (song === undefined && direct) {
          song = await this.imports.importAudioFromFolder(item.uri, songId, item.folderName, uri, item.sourceSize, item.sourceModifiedAt, true);
        }
        if (!this.isFolderSyncSessionActive(session)) {
          if (song !== undefined) {
            this.songs.deleteSong(song, this.host.getSongs());
          }
          this.discardFolderSyncAdditions(run.added);
          return result;
        }
        if (song === undefined) {
          run.failed++;
          continue;
        }
        this.recordImportedSong(run, song, item, sourceKey, fingerprint);
      }

      // ---- 阶段 3：删除判定与曲库提交 ----
      if (!this.isFolderSyncSessionActive(session)) {
        this.discardFolderSyncAdditions(run.added);
        return result;
      }
      this.updateFolderSyncProgress(run.scanned.length, run.scanned.length, true, session);
      // 提交时基于当前 songs 重建，避免扫描期间删除的歌曲被旧快照复活。
      const nextSongs: Song[] = [];
      const songsNow: Song[] = this.host.getSongs();
      this.partitionFolderSongs(run, songsNow, nextSongs);
      if (hasFolderLibraryChanges(run.added.length, run.removed, run.updated, run.moved)) {
        const currentIndex: number = this.host.getCurrentIndex();
        const currentId: string = currentIndex >= 0 && currentIndex < songsNow.length
          ? songsNow[currentIndex].id : '';
        // 扫描期间新增歌曲不逐首发布到曲库，首次导入判断使用扫描前快照。
        const wasEmpty: boolean = run.songsAtStart.length === 0;
        await this.commitFolderSongs(run, nextSongs);
        if (currentId.length > 0 && this.host.indexOfId(currentId) < 0) {
          await this.host.audioStop();
          this.resetPlaybackAfterCurrentRemoved(this.host.getSongs());
        } else if (currentId.length > 0) {
          this.host.setCurrentIndex(this.host.indexOfId(currentId));
        } else if (wasEmpty && run.added.length > 0) {
          // 首次同步：选中当前高亮（列表首行）歌曲，保证背景/迷你播放器与列表首行一致。
          this.host.selectFirstVisibleSongIfNeeded();
        }
        this.uploadFolderAdditions(run.added);
      } else if (run.hashesDirty) {
        this.songs.saveSongs(this.host.getSongs());
      }

      // ---- 阶段 4：结果汇总 ----
      this.fillFolderSyncResult(run);
      return result;
    } catch (err) {
      Logger.warn('ViewModel', `sync folder failed: ${(err as BusinessError).message}`);
      result.ok = false;
      result.error = (err as BusinessError).message;
      return result;
    }
  }

  /** 阶段 1a：记录扫描日志并校验扫描结果；失败、空结果或部分结果保护时返回 false（结果已写入 run.result）。 */
  private acceptFolderScan(run: MusicFolderSyncRun, scanResult: FolderScanResult): boolean {
    Logger.info('ViewModel', `scan folder ok=${scanResult.ok}, count=${scanResult.items.length}, error=${scanResult.error}`);
    run.scanned = scanResult.items;
    if (!scanResult.ok) {
      run.result.ok = false;
      run.result.error = scanResult.error.length > 0 ? scanResult.error : I18n.t('folder_unreadable');
      return false;
    }

    run.folderKey = MusicFolderService.dedupKey(run.uri);
    let existingInFolder: number = 0;
    run.songsAtStart = this.host.getSongs();
    for (let i = 0; i < run.songsAtStart.length; i++) {
      if (MusicFolderService.dedupKey(run.songsAtStart[i].sourceFolder) === run.folderKey) {
        existingInFolder++;
      }
    }
    this.host.setMusicFolderSyncBaseCount(existingInFolder);
    // 空结果可能来自权限异常/部分挂载，不能作为删除依据。
    if (shouldKeepEmptyScan(run.scanned.length, existingInFolder)) {
      Logger.warn('ViewModel', 'empty folder scan ignored to protect existing songs');
      run.result.keptEmpty = true;
      return false;
    }
    // 曲库较大但只扫到不足一半文件，视为权限/挂载异常，不做删除。
    if (shouldKeepPartialScan(run.scanned.length, existingInFolder,
      FOLDER_SCAN_PROTECT_MIN_EXISTING, FOLDER_SCAN_PROTECT_RATIO)) {
      Logger.warn('ViewModel', 'partial folder scan ignored to protect existing songs');
      run.result.keptPartial = true;
      return false;
    }
    return true;
  }

  /** 阶段 1b：首帧进度、扫描路径键集合，并把同一个 Set 交给批量同步快照。 */
  private collectScannedKeys(run: MusicFolderSyncRun): void {
    this.updateFolderSyncProgress(0, run.scanned.length, true, run.session);
    for (let i = 0; i < run.scanned.length; i++) {
      const key: string = MusicFolderService.dedupKey(run.scanned[i].uri);
      if (key.length > 0) {
        run.scannedKeys.add(key);
      }
    }
    if (run.snapshot !== undefined) {
      run.snapshot.uri = run.uri;
      // 共享同一个 Set：处理过程中新增/移动写入的路径也会被后续删除阶段看到。
      run.snapshot.scannedKeys = run.scannedKeys;
    }
  }

  /** 阶段 1c：建立路径/内容哈希/大小索引，以及本文件夹缺失歌曲（移动候选）。 */
  private indexExistingSongs(run: MusicFolderSyncRun): void {
    run.activatedFolders.add(run.folderKey);
    for (let i = 0; i < run.songsAtStart.length; i++) {
      const song: Song = run.songsAtStart[i];
      const sourceKey: string = MusicFolderService.dedupKey(song.sourcePath);
      if (sourceKey.length > 0 && !run.existingByKey.has(sourceKey)) {
        run.existingByKey.set(sourceKey, song);
      }
      this.importer.addToSizeBucket(song, run.bySize);
      if (song.contentHash.length > 0 && !run.existingByHash.has(song.contentHash)) {
        run.existingByHash.set(song.contentHash, song);
      }
      if (isMissingFromFolderScan(MusicFolderService.dedupKey(song.sourceFolder), run.folderKey,
        sourceKey, run.scannedKeys)) {
        run.folderMissing.push(song);
      }
      if (isMissingFromFolderScan(MusicFolderService.dedupKey(song.sourceFolder), run.folderKey,
        sourceKey, run.scannedKeys) && hasFolderStats(song.size, song.modifiedAt)) {
        const statsKey: string = folderStatsKey(song.size, song.modifiedAt);
        const list: Song[] | undefined = run.missingByStats.get(statsKey);
        if (list === undefined) {
          run.missingByStats.set(statsKey, [song]);
        } else {
          list.push(song);
        }
      }
    }
  }

  /** 同一路径只处理一次；重复路径计为跳过并返回 false。 */
  private claimScannedKey(run: MusicFolderSyncRun, sourceKey: string): boolean {
    if (sourceKey.length > 0) {
      if (run.processedKeys.has(sourceKey)) {
        run.skipped++;
        return false;
      }
      run.processedKeys.add(sourceKey);
    }
    return true;
  }

  private noteBlockedSeen(run: MusicFolderSyncRun, songId: string): void {
    if (this.host.isBlocklisted(songId)) {
      run.blockedSeen.add(songId);
    }
  }

  /** 同路径刷新成功：替换提交用记录与路径/大小索引。 */
  private recordRefreshedSong(run: MusicFolderSyncRun, existing: Song, refreshed: Song, sourceKey: string): void {
    run.refreshedById.set(existing.id, refreshed);
    run.existingByKey.set(sourceKey, refreshed);
    this.importer.addToSizeBucket(refreshed, run.bySize);
    run.updated++;
  }

  /** 改名/移动认领完成：登记移动、占用新路径，并按来源优先级导入侧车歌词。 */
  private recordMovedSong(run: MusicFolderSyncRun, song: Song, item: ScannedAudio, sourceKey: string,
    moveChanged: boolean): void {
    if (moveChanged) {
      run.coversChanged = true;
    }
    run.movedById.set(song.id, song);
    run.claimedMovedIds.add(song.id);
    run.existingByKey.set(sourceKey, song);
    run.scannedKeys.add(sourceKey);
    run.moved++;
    if (this.sidecarLyrics.importIfPreferred(item.lrcUri, song.id)) {
      run.lyricsImported++;
    }
  }

  /** 指纹不可用时：size/mtime 唯一命中、未被认领且仍在曲库中的缺失歌曲。 */
  private pickStatsMoveCandidate(run: MusicFolderSyncRun, item: ScannedAudio): Song | undefined {
    const candidates: Song[] | undefined = run.missingByStats.get(folderStatsKey(item.sourceSize, item.sourceModifiedAt));
    if (candidates !== undefined && candidates.length === 1 &&
      !run.claimedMovedIds.has(candidates[0].id) && this.host.indexOfId(candidates[0].id) >= 0) {
      return candidates[0];
    }
    return undefined;
  }

  /** 新歌导入成功：侧车歌词、索引登记与增量发布。 */
  private recordImportedSong(run: MusicFolderSyncRun, song: Song, item: ScannedAudio, sourceKey: string,
    fingerprint: ContentFingerprint): void {
    song.contentHash = fingerprint.key;
    if (this.sidecarLyrics.importForNewSong(item.lrcUri, song.id)) {
      run.lyricsImported++;
    }
    if (sourceKey.length > 0) {
      run.existingByKey.set(sourceKey, song);
      run.scannedKeys.add(sourceKey);
    }
    this.importer.addToSizeBucket(song, run.bySize);
    if (song.contentHash.length > 0) {
      run.existingByHash.set(song.contentHash, song);
    }
    run.added.push(song);
    this.host.setMusicFolderSyncAddedCount(this.host.getMusicFolderSyncAddedCount() + 1);
  }

  /** 阶段 3a：按当前曲库生成提交列表（追加本轮新增），并收集本文件夹确认缺失的待删歌曲。 */
  private partitionFolderSongs(run: MusicFolderSyncRun, songsNow: Song[], nextSongs: Song[]): void {
    for (let i = 0; i < songsNow.length; i++) {
      const song: Song = songsNow[i];
      const refreshed: Song | undefined = run.refreshedById.get(song.id);
      if (refreshed !== undefined) {
        nextSongs.push(refreshed);
        continue;
      }
      const songFolderKey: string = MusicFolderService.dedupKey(song.sourceFolder);
      const songSourceKey: string = MusicFolderService.dedupKey(song.sourcePath);
      if (shouldRemoveAfterFolderScan(songFolderKey, run.folderKey, songSourceKey, run.scannedKeys,
        run.movedById.has(song.id), run.deferDeletion)) {
        run.removed++;
        run.removedIds.push(song.id);
        run.removedSongs.push(song);
        continue;
      }
      nextSongs.push(song);
    }
    appendFolderAddedSongs(nextSongs, run.added);
  }

  /** 阶段 3b：写入曲库、排序、bump 版本并保存；清理被删歌曲的队列/歌单引用与本地文件。 */
  private async commitFolderSongs(run: MusicFolderSyncRun, nextSongs: Song[]): Promise<void> {
    if (run.added.length > 0) {
      this.host.setMusicFolderSyncBaseCount(this.host.getMusicFolderSyncBaseCount() + run.added.length);
      this.host.setMusicFolderSyncAddedCount(0);
    }
    this.host.setSongs(nextSongs);
    this.host.applySort(false);
    this.host.bumpLibraryVersion();
    const committedSongs: Song[] = this.host.getSongs();
    const updatedSongs: Song[] = [];
    run.refreshedById.forEach((song: Song): void => {
      updatedSongs.push(song);
    });
    run.movedById.forEach((song: Song): void => {
      updatedSongs.push(song);
    });
    const saved: boolean = await this.songs.saveFolderDeltaAsync(run.added, updatedSongs, run.removedIds);
    if (!saved) {
      this.songs.saveSongs(committedSongs);
    }
    if (run.updated > 0 || run.coversChanged) {
      this.host.bumpCoverVersion();
    }
    if (run.removedIds.length > 0) {
      const options: SongRemovalOptions = songRemovalOptions(SongRemovalReason.FOLDER_SYNC);
      this.host.setPlayQueueIds(this.host.getPlayQueueIds().filter((id: string) => run.removedIds.indexOf(id) < 0));
      this.host.bumpQueueVersion();
      if (options.removePlaylistRefs) {
        this.host.removeIdsFromPlaylists(run.removedIds);
      }
      this.host.rebuildShuffleOrder();
      cleanupLocalRemovedSongs(this.songs, this.cloudFiles, this.host.getContext(), run.removedSongs,
        committedSongs, options, new Map<string, SongFileRow>());
    }
  }

  /** 阶段 3c（audioStop 之后）：当前歌曲已被移除时切到首曲或清空播放状态。 */
  private resetPlaybackAfterCurrentRemoved(nextSongs: Song[]): void {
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
      this.settings.putString('lastSongId', '');
      this.settings.putNumber('lastPosition', 0);
    }
  }

  /** 阶段 3d：新增歌曲的封面上传与自动云上传（fire-and-forget）。 */
  private uploadFolderAdditions(added: Song[]): void {
    if (added.length > 0) {
      this.host.uploadSongCoversAfterCoverFetch(added).catch((err: BusinessError) => {
        noteFailure('MusicFolderSync', 'uploadSongCoversAfterCoverFetch', err);
      });
      this.host.autoUploadImportedSongs(added);
    }
  }

  /** 阶段 4：歌词来源版本、批量快照可删标记与计数汇总。 */
  private fillFolderSyncResult(run: MusicFolderSyncRun): void {
    if (run.lyricsImported > 0) {
      this.host.recomputeLyricsSourceSignature();
    }
    if (run.snapshot !== undefined && this.isFolderSyncSessionActive(run.session)) {
      // 只有完整处理成功后才允许批量同步在第二轮删除该文件夹的缺失歌曲。
      run.snapshot.deletable = true;
    }
    run.result.added = run.added.length;
    run.result.removed = run.removed;
    run.result.updated = run.updated + run.moved;
    run.result.skipped = run.skipped;
    run.result.failed = run.failed;
    run.result.lyricsImported = run.lyricsImported;
    run.result.blocked = run.blockedSeen.size;
  }

  /** 导入取消/失败：本轮新增歌曲尚未发布到曲库，只清理其文件、封面与歌词缓存。 */
  private discardFolderSyncAdditions(songs: Song[]): void {
    if (songs.length === 0) {
      return;
    }
    const songsInUse: Song[] = this.host.getSongs();
    for (let i = 0; i < songs.length; i++) {
      this.songs.deleteSong(songs[i], songsInUse);
    }
    Logger.info('Import', `discarded unpublished folder additions count=${songs.length}`);
  }
}
