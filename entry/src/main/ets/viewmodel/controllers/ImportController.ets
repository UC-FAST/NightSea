import { common } from '@kit.AbilityKit';
import { UIContext } from '@kit.ArkUI';
import { picker } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { isTimeoutError, withTimeout } from '../../common/AsyncTimeout';
import { addToSizeBucket as addSongToSizeBucket, findMissingByHash as findSongMissingByHash } from '../../common/ImportDedupe';
import { Logger } from '../../common/Logger';
import { noteFailure } from '../../common/BackgroundFailure';
import { I18n } from '../../common/I18n';
import { TOAST_DEFAULT_MS } from '../../common/UiTiming';
import {
  DIRECT_SOURCE_IMPORT_ENABLED,
  EXTERNAL_IMPORT_MAX_RETRIES,
  EXTERNAL_IMPORT_RETRY_INTERVAL_MS,
  IMPORT_FILE_TIMEOUT_MS,
  IMPORT_HARD_TIMEOUT_MS,
  IMPORT_MAX_FILES,
  IMPORT_SETUP_TIMEOUT_MS,
  IMPORT_STALL_TIMEOUT_MS,
  IMPORT_WATCHDOG_INTERVAL_MS
} from '../../common/ImportConstants';
import { ImportSource } from '../../model/ImportSource';
import { Song } from '../../model/Song';
import { generateSongId } from '../../common/IdUtil';
import { AudioImportAccess } from '../../service/storage/AudioImportAccess';
import { SongLibraryStore } from '../../service/storage/SongLibraryStore';
import { backgroundTaskCoordinator } from '../../service/BackgroundTaskCoordinator';
import { importSyncNotificationService } from '../../service/ImportSyncNotificationService';
import { ContentFingerprint } from '../../common/ContentFingerprint';
import { MusicFolderService, ScannedAudio } from '../../service/MusicFolderService';
import { SongSourceService } from '../../service/SongSourceService';
import { canonicalRemoteSourceValue } from '../../common/RemoteSourcePrefix';

function importNoNewReasonText(blockedDuplicate: boolean, hasExisting: boolean,
  failedCount: number): string {
  if (hasExisting) {
    return I18n.t('sync_no_new_existing');
  }
  if (blockedDuplicate) {
    return I18n.t('sync_no_new_blocked');
  }
  if (failedCount > 0) {
    return I18n.t('sync_no_new_failed');
  }
  return I18n.t('import_no_new_empty');
}
const FS_ERROR_USER_CANCEL: number = 13900042;

class ImportAttemptResult {
  song: Song | undefined = undefined;
  timedOut: boolean = false;

  constructor(song: Song | undefined, timedOut: boolean) {
    this.song = song;
    this.timedOut = timedOut;
  }
}

/** 导入控制器需要的系统/UI 能力。 */
export interface ImportUiHost {
  getContext: () => common.UIAbilityContext | undefined;
  getUiContext: () => UIContext | undefined;
  showToast: (message: string, durationMs?: number) => void;
  requestNotificationPermission: () => Promise<boolean>;
}

/** 导入进度与初始化状态。 */
export interface ImportProgressHost {
  isInitialized: () => boolean;
  isImporting: () => boolean;
  setImporting: (importing: boolean) => void;
}

/** 导入后与曲库/播放联动的宿主口。 */
export interface ImportLibraryHost {
  getSongs: () => Song[];
  setSongs: (songs: Song[]) => void;
  getCurrentIndex: () => number;
  setCurrentIndex: (index: number) => void;
  setDurationMs: (durationMs: number) => void;
  applySort: (persist: boolean) => void;
  bumpLibraryVersion: () => void;
  indexOfId: (id: string) => number;
  firstVisibleSongIndex: () => number;
  selectFirstVisibleSongIfNeeded: () => void;
  loadLyricsFromCache: (song: Song) => void;
  saveProgress: () => void;
  playIndex: (index: number) => void;
  isBlocklisted: (id: string) => boolean;
  uploadSongCoversAfterCoverFetch: (songs: Song[]) => Promise<void>;
  autoUploadImportedSongs: (songs: Song[]) => void;
  rebuildAndPersistPlaylistSongIds: () => void;
  applyBlocklistStatesToNewSongs: () => void;
  getMusicFolderUris: () => string[];
  recoverStaleFolderState: (now: number) => void;
}

/** 导入控制器需要宿主提供的观察状态与曲库联动口；按 UI/进度/曲库分组。 */
export interface ImportHost extends ImportUiHost, ImportProgressHost, ImportLibraryHost {
}

/** 文件选择/导入/去重/外部分享队列/看门狗。 */
export class ImportController {
  private songs: SongLibraryStore;
  private imports: AudioImportAccess;
  private host: ImportHost;
  private importSession: number = 0;
  private importStartedAt: number = 0;
  private importProgressAt: number = 0;
  private importWatchdogTimer: number = -1;
  private pendingExternalUris: string[] = [];
  private externalImportRunning: boolean = false;
  private externalImportRetryTimer: number = -1;
  private externalImportRetries: number = 0;
  private pendingExternalToast: string = '';

  constructor(songs: SongLibraryStore, imports: AudioImportAccess, host: ImportHost) {
    this.songs = songs;
    this.imports = imports;
    this.host = host;
  }

  async importSongs(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      this.host.showToast(I18n.t('import_failed'), TOAST_DEFAULT_MS);
      return;
    }
    if (this.host.isImporting()) {
      this.host.showToast(I18n.t('import_in_progress'), TOAST_DEFAULT_MS);
      return;
    }
    try {
      const documentPicker = new picker.DocumentViewPicker(context);
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = IMPORT_MAX_FILES;
      options.fileSuffixFilters = [`${I18n.t('audio_file_filter')}|.mp3,.flac,.wav,.m4a,.aac,.ogg,.opus`];
      const uris: string[] = await documentPicker.select(options);
      if (uris.length === 0) {
        return;
      }
      await this.importUris(uris, false);
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      Logger.warn('Import', `picker canceled/failed: code=${error.code}, message=${error.message}`);
      if (error.code !== FS_ERROR_USER_CANCEL) {
        this.host.showToast(I18n.t('picker_open_failed'), TOAST_DEFAULT_MS);
      }
    }
  }

  /** 文件管理器/系统分享入口：暂存 URI，串行导入后立即播放第一首。 */
  enqueueAndStartExternalImport(uris: string[]): void {
    for (let i = 0; i < uris.length; i++) {
      const uri: string = uris[i];
      if (uri.length > 0 && this.pendingExternalUris.indexOf(uri) < 0) {
        this.pendingExternalUris.push(uri);
      }
    }
    this.externalImportRetries = 0;
    this.consumeExternalImports();
  }

  /** UI/Ability 回到前台时主动排空外部分享队列。 */
  drainExternalImports(): void {
    this.externalImportRetries = 0;
    this.consumeExternalImports();
  }

  /** UI/Ability 回前台时修复陈旧导入状态，避免门闩永久占用。 */
  recoverStaleImportState(): void {
    const now: number = Date.now();
    if (this.host.isImporting()) {
      const stalled: boolean = this.importProgressAt > 0 && now - this.importProgressAt > IMPORT_STALL_TIMEOUT_MS;
      const hardTimeout: boolean = this.importStartedAt > 0 && now - this.importStartedAt > IMPORT_HARD_TIMEOUT_MS;
      if (stalled || hardTimeout) {
        Logger.warn('Import', `recover stale import: stalled=${stalled}, hard=${hardTimeout}`);
        this.forceResetImportState();
      }
    }
    this.host.recoverStaleFolderState(now);
  }

  flushPendingExternalToast(): void {
    if (this.pendingExternalToast.length > 0 && this.host.getUiContext() !== undefined) {
      const message: string = this.pendingExternalToast;
      this.pendingExternalToast = '';
      this.host.showToast(message, TOAST_DEFAULT_MS);
    }
  }

  /** 分享 Want 解析失败或没有可导入 URI 时，确保用户能看到失败提示。 */
  reportExternalImportFailure(): void {
    this.notifyImport(I18n.t('import_failed'));
  }

  dispose(): void {
    this.stopImportWatchdog();
    if (this.externalImportRetryTimer >= 0) {
      clearTimeout(this.externalImportRetryTimer);
      this.externalImportRetryTimer = -1;
    }
    this.externalImportRunning = false;
    this.pendingExternalUris = [];
  }

  /** 按文件大小分桶：同内容文件必然同大小，只需与同桶候选比较指纹。 */
  addToSizeBucket(song: Song, bySize: Map<number, Song[]>): void {
    addSongToSizeBucket(song, bySize);
  }

  /** 只为同大小且尚无指纹的存量歌曲补算指纹，返回是否有写入。 */
  async ensureContentHashes(size: number, bySize: Map<number, Song[]>,
    existingByHash: Map<string, Song>): Promise<boolean> {
    const candidates: Song[] | undefined = bySize.get(size);
    if (candidates === undefined) {
      return false;
    }
    let dirty: boolean = false;
    for (let i = 0; i < candidates.length; i++) {
      if (await this.ensureSongContentHash(candidates[i], existingByHash)) {
        dirty = true;
      }
    }
    return dirty;
  }

  /** 在本文件夹扫描不到的歌曲里按内容指纹找改名/移动候选。 */
  findMissingByHash(candidates: Song[], contentHash: string, claimed: Set<string>): Song | undefined {
    return findSongMissingByHash(candidates, contentHash, claimed,
      (id: string): boolean => this.host.indexOfId(id) >= 0);
  }

  /** 同路径内容刷新后更新指纹与索引，返回指纹是否发生变化。 */
  async refreshSongContentHash(existingSong: Song, refreshedSong: Song, sourceUri: string,
    existingByHash: Map<string, Song>): Promise<boolean> {
    const oldHash: string = existingSong.contentHash;
    const fingerprint: ContentFingerprint = await MusicFolderService.computeFingerprint(sourceUri);
    refreshedSong.contentHash = fingerprint.key;
    if (oldHash.length > 0 && oldHash !== fingerprint.key) {
      const stale: Song | undefined = existingByHash.get(oldHash);
      if (stale !== undefined && stale.id === existingSong.id) {
        existingByHash.delete(oldHash);
      }
    }
    if (fingerprint.key.length > 0) {
      existingByHash.set(fingerprint.key, refreshedSong);
    }
    return oldHash !== refreshedSong.contentHash;
  }

  /** 把歌曲原地迁移到扫描到的文件，并按新路径重解析元数据；返回封面是否变化。 */
  async moveSongToFolder(song: Song, item: ScannedAudio, folderUri: string): Promise<boolean> {
    const previousSource: string = song.sourcePath;
    const direct: boolean = !this.songs.isOwnedAudioPath(song.filePath);
    song.sourcePath = item.uri;
    song.sourceFolder = folderUri;
    song.folder = item.folderName;
    song.size = item.sourceSize;
    song.modifiedAt = item.sourceModifiedAt;
    if (direct) {
      const nextPath: string = SongSourceService.directPath(item.uri);
      song.filePath = nextPath.length > 0 ? nextPath : item.uri;
    }
    return this.imports.refreshMovedMetadata(item.uri, song, previousSource);
  }

  /** 判断匹配歌曲的原来源文件是否已不存在；权限不足等未知情况按"仍存在"处理。 */
  async isSourceFileMissing(song: Song, activatedFolders: Set<string>): Promise<boolean> {
    if (song.sourcePath.length === 0) {
      return false;
    }
    const folderKey: string = MusicFolderService.dedupKey(song.sourceFolder);
    if (folderKey.length > 0 && !activatedFolders.has(folderKey)) {
      activatedFolders.add(folderKey);
      await MusicFolderService.activatePermission(song.sourceFolder);
    }
    return MusicFolderService.probeSourceMissing(song.sourcePath);
  }

  /** 歌曲来源是否属于当前配置的同步文件夹（文件选择器导入/已移除文件夹返回 false）。 */
  isManagedSourceFolder(folder: string): boolean {
    const key: string = MusicFolderService.dedupKey(folder);
    if (key.length === 0) {
      return false;
    }
    const musicFolderUris: string[] = this.host.getMusicFolderUris();
    for (let i = 0; i < musicFolderUris.length; i++) {
      if (MusicFolderService.dedupKey(musicFolderUris[i]) === key) {
        return true;
      }
    }
    return false;
  }

  private consumeExternalImports(): void {
    if (this.externalImportRunning || !this.host.isInitialized() || this.pendingExternalUris.length === 0) {
      return;
    }
    if (this.host.isImporting()) {
      const now: number = Date.now();
      const stalled: boolean = this.importProgressAt > 0 && now - this.importProgressAt > IMPORT_STALL_TIMEOUT_MS;
      const hardTimeout: boolean = this.importStartedAt > 0 && now - this.importStartedAt > IMPORT_HARD_TIMEOUT_MS;
      if (stalled || hardTimeout) {
        this.forceResetImportState();
      } else {
        if (this.externalImportRetries >= EXTERNAL_IMPORT_MAX_RETRIES) {
          Logger.warn('Import', 'external import gave up: import busy');
          this.pendingExternalUris = [];
          this.externalImportRetries = 0;
          this.notifyImport(I18n.t('import_failed'));
          return;
        }
        this.externalImportRetries++;
        if (this.externalImportRetryTimer < 0) {
          this.externalImportRetryTimer = setTimeout(() => {
            this.externalImportRetryTimer = -1;
            this.consumeExternalImports();
          }, EXTERNAL_IMPORT_RETRY_INTERVAL_MS);
        }
        return;
      }
    }
    this.externalImportRetries = 0;
    this.externalImportRunning = true;
    const batch: string[] = this.pendingExternalUris.splice(0);
    this.importUris(batch, true).then((started: boolean) => {
      if (!started && batch.length > 0) {
        this.pendingExternalUris = batch.concat(this.pendingExternalUris);
      }
    }).catch((err: BusinessError) => {
      Logger.warn('Import', `external import failed: ${err.message}`);
      if (batch.length > 0) {
        this.pendingExternalUris = batch.concat(this.pendingExternalUris);
      }
    }).finally(() => {
      this.externalImportRunning = false;
      if (this.pendingExternalUris.length > 0) {
        this.consumeExternalImports();
      }
    });
  }

  private sourcesFromUris(uris: string[]): ImportSource[] {
    const sources: ImportSource[] = [];
    for (let i = 0; i < uris.length; i++) {
      const source: ImportSource = new ImportSource();
      source.uri = uris[i];
      source.identityKey = MusicFolderService.dedupKey(uris[i]);
      sources.push(source);
    }
    return sources;
  }

  /** 通用 URI 导入：选择器、文件管理器、系统分享共用；返回是否真正启动。 */
  private async importUris(uris: string[], playFirst: boolean): Promise<boolean> {
    return this.importSources(this.sourcesFromUris(uris), playFirst);
  }

  /** NAS（WebDAV/SMB/DLNA）等远端来源复用同一导入循环；返回是否真正启动。 */
  async importSources(sources: ImportSource[], playFirst: boolean): Promise<boolean> {
    if (this.host.isImporting()) {
      return false;
    }
    const session: number = ++this.importSession;
    this.host.setImporting(true);
    this.importStartedAt = Date.now();
    this.importProgressAt = this.importStartedAt;
    this.startImportWatchdog(session);
    const startedAt: number = this.importStartedAt;
    let addedCount: number = 0;
    let importNoNewReason: string = '';
    let importSucceeded: boolean = false;
    const added: Song[] = [];
    let publishedToLibrary: boolean = false;
    try {
      // 前置步骤只是尽力而为：失败或超时都不能阻塞导入、也不能把门闩卡住。
      try {
        await withTimeout(backgroundTaskCoordinator.setImportActive(true),
          IMPORT_SETUP_TIMEOUT_MS, 'background task setup');
      } catch (err) {
        Logger.warn('Import', `background task setup skipped: ${(err as Error).message}`);
      }
      void this.host.requestNotificationPermission();
      void importSyncNotificationService.start(sources.length);
      this.touchImportProgress();
      if (!this.isImportSessionActive(session)) {
        return false;
      }
      const songs: Song[] = this.host.getSongs();
      const existingByKey: Map<string, Song> = new Map<string, Song>();
      const existingByHash: Map<string, Song> = new Map<string, Song>();
      const bySize: Map<number, Song[]> = new Map<number, Song[]>();
      for (let i = 0; i < songs.length; i++) {
        const song: Song = songs[i];
        // 版本兼容：旧 webdav:// 与新 remote:// 来源统一规范化后再去重，后续版本可删除兼容分支。
        const key: string = MusicFolderService.dedupKey(canonicalRemoteSourceValue(song.sourcePath));
        if (key.length > 0 && !existingByKey.has(key)) {
          existingByKey.set(key, song);
        }
        this.addToSizeBucket(song, bySize);
        if (song.contentHash.length > 0 && !existingByHash.has(song.contentHash)) {
          existingByHash.set(song.contentHash, song);
        }
      }
      let hashesDirty: boolean = false;
      let existingFallback: Song | undefined = undefined;
      let blockedDuplicate: boolean = false;
      let failedCount: number = 0;
      for (let i = 0; i < sources.length; i++) {
        if (!this.isImportSessionActive(session)) {
          Logger.warn('Import', `session ${session} aborted before file ${i}`);
          return false;
        }
        this.touchImportProgress();
        importSyncNotificationService.update(i, sources.length);
        const source: ImportSource = sources[i];
        const uri: string = source.uri;
        if (uri.length === 0) {
          continue;
        }
        const sourceKey: string = source.identityKey;
        if (sourceKey.length > 0) {
          const existing: Song | undefined = existingByKey.get(sourceKey);
          if (existing !== undefined) {
            if (this.host.isBlocklisted(existing.id)) {
              blockedDuplicate = true;
            } else if (existingFallback === undefined) {
              existingFallback = existing;
            }
            continue;
          }
        }
        // 路径未命中时按内容指纹判重：同内容不同路径不再复制第二份。
        let fingerprint: ContentFingerprint = new ContentFingerprint();
        try {
          fingerprint = await withTimeout(MusicFolderService.computeFingerprint(uri),
            IMPORT_FILE_TIMEOUT_MS, `fingerprint ${i}`);
        } catch (err) {
          Logger.warn('Import', `fingerprint ${i} failed: ${(err as Error).message}`);
        }
        if (!this.isImportSessionActive(session)) {
          return false;
        }
        if (fingerprint.key.length > 0) {
          if (bySize.has(fingerprint.size) &&
            await this.ensureContentHashes(fingerprint.size, bySize, existingByHash)) {
            hashesDirty = true;
          }
          const duplicate: Song | undefined = existingByHash.get(fingerprint.key);
          if (duplicate !== undefined) {
            if (this.host.isBlocklisted(duplicate.id)) {
              blockedDuplicate = true;
            } else if (existingFallback === undefined) {
              existingFallback = duplicate;
            }
            continue;
          }
        }
        const songId: string = generateSongId();
        let song: Song | undefined = undefined;
        if (source.useFolderImport) {
          const attempt: ImportAttemptResult = await this.awaitImportAttempt(
            this.imports.importAudioFromFolder(uri, songId, source.folderName,
              source.sourceFolder, source.size, source.modifiedAt, true, source.logicalSourcePath,
              source.title), `import file ${i}`);
          song = attempt.song;
        } else {
          let copyToSandbox: boolean = true;
          if (DIRECT_SOURCE_IMPORT_ENABLED && uri.startsWith('file://')) {
            try {
              const persisted: boolean = await withTimeout(MusicFolderService.persistPermission(uri),
                IMPORT_SETUP_TIMEOUT_MS, `persist file ${i}`);
              copyToSandbox = !persisted;
            } catch (err) {
              Logger.warn('Import', `persist file ${i} failed: ${(err as Error).message}`);
              copyToSandbox = true;
            }
          }
          const attempt: ImportAttemptResult = await this.awaitImportAttempt(
            this.imports.importAudio(uri, songId, copyToSandbox), `import file ${i}`);
          song = attempt.song;
          if (song === undefined && !copyToSandbox && !attempt.timedOut) {
            await MusicFolderService.revokePermission(uri);
            const fallback: ImportAttemptResult = await this.awaitImportAttempt(
              this.imports.importAudio(uri, songId, true), `import file ${i} fallback`);
            song = fallback.song;
          }
        }
        if (!this.isImportSessionActive(session)) {
          if (song !== undefined) {
            this.discardUnpublishedSong(song);
          }
          return false;
        }
        if (song !== undefined) {
          song.contentHash = fingerprint.key;
          if (sourceKey.length > 0) {
            existingByKey.set(sourceKey, song);
          }
          this.addToSizeBucket(song, bySize);
          if (song.contentHash.length > 0) {
            existingByHash.set(song.contentHash, song);
          }
          added.push(song);
        } else {
          failedCount++;
        }
        Logger.info('Import', `file ${i + 1}/${sources.length} done, added=${added.length}, failed=${failedCount}`);
      }

      if (!this.isImportSessionActive(session)) {
        return false;
      }
      if (added.length === 0) {
        importNoNewReason = importNoNewReasonText(blockedDuplicate,
          existingFallback !== undefined, failedCount);
      }

      if (added.length > 0) {
        const currentIndex: number = this.host.getCurrentIndex();
        const currentId: string = currentIndex >= 0 && currentIndex < songs.length
          ? songs[currentIndex].id : '';
        const wasEmpty: boolean = songs.length === 0;
        this.host.setSongs(songs.concat(added));
        publishedToLibrary = true;
        this.host.applySort(false);
        this.host.bumpLibraryVersion();
        this.songs.saveSongs(this.host.getSongs());
        if (!playFirst) {
          if (currentId.length > 0) {
            const currentPos: number = this.host.indexOfId(currentId);
            if (currentPos >= 0) {
              this.host.setCurrentIndex(currentPos);
            }
          } else if (wasEmpty) {
            // 首次导入：选中当前高亮（列表首行）歌曲，保证背景/迷你播放器与列表首行一致。
            Logger.info('MiniPlayer',
              `first import added=${added.length} songs=${this.host.getSongs().length} ` +
                `currentIndex=${this.host.getCurrentIndex()}`);
            this.host.selectFirstVisibleSongIfNeeded();
            Logger.info('MiniPlayer',
              `after first import select currentIndex=${this.host.getCurrentIndex()}`);
          }
        }
        this.notifyImport(I18n.plural('imported_song_count', added.length));
        this.host.uploadSongCoversAfterCoverFetch(added).catch((err: BusinessError) => {
          noteFailure('Import', 'uploadSongCoversAfterCoverFetch', err);
        });
        this.host.autoUploadImportedSongs(added);
      } else {
        if (hashesDirty) {
          this.songs.saveSongs(this.host.getSongs());
        }
        if (existingFallback !== undefined && playFirst) {
          this.notifyImport(I18n.t('import_duplicate_played'));
        } else if (blockedDuplicate) {
          this.notifyImport(I18n.t('already_blocked'));
        } else {
          this.notifyImport(I18n.t('import_no_new'));
        }
      }

      if (playFirst) {
        const target: Song | undefined = added.length > 0 ? added[0] : existingFallback;
        if (target !== undefined && !this.host.isBlocklisted(target.id)) {
          const targetIndex: number = this.host.indexOfId(target.id);
          if (targetIndex >= 0) {
            this.host.playIndex(targetIndex);
          }
        }
      }
      Logger.info('Import', `batch done: session=${session}, added=${added.length}, ` +
        `elapsed=${Date.now() - startedAt}ms`);
      addedCount = added.length;
      importSucceeded = true;
    } finally {
      if (!publishedToLibrary) {
        this.discardUnpublishedSongs(added);
      }
      if (session === this.importSession) {
        // 先复位门闩，再处理通知/后台任务，清理异常也不影响后续导入。
        this.host.setImporting(false);
        this.importStartedAt = 0;
        this.importProgressAt = 0;
        this.stopImportWatchdog();
        if (importSucceeded) {
          void importSyncNotificationService.finish(addedCount, importNoNewReason);
        } else {
          void importSyncNotificationService.fail();
        }
        void backgroundTaskCoordinator.setImportActive(false);
        if (importSucceeded) {
          try {
            this.host.applyBlocklistStatesToNewSongs();
            this.host.rebuildAndPersistPlaylistSongIds();
          } catch (err) {
            Logger.warn('Import', `apply blocked states failed: ${(err as BusinessError).message}`);
          }
        }
      }
    }
    return true;
  }

  private touchImportProgress(): void {
    this.importProgressAt = Date.now();
  }

  private isImportSessionActive(session: number): boolean {
    return this.host.isImporting() && session === this.importSession;
  }

  /** 插入阶段等待期（未开始写曲库）允许看门狗强制复位。 */
  private startImportWatchdog(session: number): void {
    this.stopImportWatchdog();
    this.importWatchdogTimer = setTimeout(() => {
      this.importWatchdogTimer = -1;
      if (!this.host.isImporting() || session !== this.importSession) {
        return;
      }
      const now: number = Date.now();
      const stalled: boolean = this.importProgressAt > 0 && now - this.importProgressAt > IMPORT_STALL_TIMEOUT_MS;
      const hardTimeout: boolean = this.importStartedAt > 0 && now - this.importStartedAt > IMPORT_HARD_TIMEOUT_MS;
      if (stalled || hardTimeout) {
        Logger.warn('Import', `watchdog reset: stalled=${stalled}, hard=${hardTimeout}`);
        this.forceResetImportState();
        this.notifyImport(I18n.t('import_timeout'));
        return;
      }
      this.startImportWatchdog(session);
    }, IMPORT_WATCHDOG_INTERVAL_MS);
  }

  private stopImportWatchdog(): void {
    if (this.importWatchdogTimer >= 0) {
      clearTimeout(this.importWatchdogTimer);
      this.importWatchdogTimer = -1;
    }
  }

  /** 强制复位导入门闩：旧会话号失效，后续步骤不会再写曲库。 */
  private forceResetImportState(): void {
    this.importSession++;
    this.host.setImporting(false);
    this.importStartedAt = 0;
    this.importProgressAt = 0;
    this.stopImportWatchdog();
    this.externalImportRunning = false;
    if (this.externalImportRetryTimer >= 0) {
      clearTimeout(this.externalImportRetryTimer);
      this.externalImportRetryTimer = -1;
    }
    this.externalImportRetries = 0;
    void importSyncNotificationService.fail();
    void backgroundTaskCoordinator.setImportActive(false);
  }

  /** 等待单次导入任务；超时后保留原任务，并在其迟到完成时丢弃未发布结果。 */
  private async awaitImportAttempt(task: Promise<Song | undefined>,
    label: string): Promise<ImportAttemptResult> {
    try {
      const song: Song | undefined = await withTimeout(task, IMPORT_FILE_TIMEOUT_MS, label);
      return new ImportAttemptResult(song, false);
    } catch (err) {
      const error: Error = err as Error;
      Logger.warn('Import', `${label} failed: ${error.message}`);
      const timedOut: boolean = isTimeoutError(error);
      if (timedOut) {
        task.then((late: Song | undefined): void => {
          if (late !== undefined) {
            this.discardUnpublishedSong(late);
          }
        }).catch((lateErr: BusinessError) => {
          Logger.warn('Import', `${label} late failure: ${lateErr.message}`);
        });
      }
      return new ImportAttemptResult(undefined, timedOut);
    }
  }

  /** 丢弃尚未写入曲库的导入结果：删除沙箱音频副本、封面与歌词缓存。直接源文件不会被删除。 */
  private discardUnpublishedSong(song: Song): void {
    try {
      this.songs.deleteSong(song, this.host.getSongs());
      Logger.info('Import', `discarded unpublished import id=${song.id}`);
    } catch (err) {
      Logger.warn('Import', `discard unpublished import failed: ${(err as BusinessError).message}`);
    }
  }

  private discardUnpublishedSongs(songs: Song[]): void {
    for (let i = 0; i < songs.length; i++) {
      this.discardUnpublishedSong(songs[i]);
    }
  }

  /** 为单首歌曲补算内容指纹（优先沙箱副本），返回是否写入。 */
  private async ensureSongContentHash(song: Song, existingByHash: Map<string, Song>): Promise<boolean> {
    if (song.contentHash.length > 0) {
      if (!existingByHash.has(song.contentHash)) {
        existingByHash.set(song.contentHash, song);
      }
      return false;
    }
    const source: string = song.filePath.length > 0 ? song.filePath : song.sourcePath;
    if (source.length === 0) {
      return false;
    }
    let fingerprint: ContentFingerprint = new ContentFingerprint();
    try {
      fingerprint = await withTimeout(MusicFolderService.computeFingerprint(source),
        IMPORT_FILE_TIMEOUT_MS, 'fingerprint existing');
    } catch (err) {
      Logger.warn('Import', `existing fingerprint failed: ${(err as Error).message}`);
    }
    if (fingerprint.key.length === 0) {
      return false;
    }
    song.contentHash = fingerprint.key;
    if (!existingByHash.has(fingerprint.key)) {
      existingByHash.set(fingerprint.key, song);
    }
    return true;
  }

  private notifyImport(message: string): void {
    if (this.host.getUiContext() !== undefined) {
      this.host.showToast(message, TOAST_DEFAULT_MS);
    } else {
      this.pendingExternalToast = message;
    }
  }
}
