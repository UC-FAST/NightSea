import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { withTimeout } from '../../common/AsyncTimeout';
import { delay } from '../../common/Delay';
import { Logger } from '../../common/Logger';
import { isCompletePngFile } from '../../common/CoverPng';
import { isUnknownAlbum } from '../../common/LyricsQuery';
import { GENERIC_FOLDER_ALIASES, ROOT_FOLDER_NAME } from '../../common/Constants';
import { Song } from '../../model/Song';
import { CoverFileRow } from '../../model/CoverFileRow';
import { AudioService } from '../../service/AudioService';
import { SettingsAccess } from '../../common/SettingsAccess';
import { CoverCacheAccess } from '../../service/storage/CoverCacheAccess';
import { SongLibraryStore } from '../../service/storage/SongLibraryStore';
import { OnlineCoverResult, OnlineCoverService } from '../../service/OnlineCoverService';
import { cloudFileSyncService } from '../../service/CloudFileSyncService';
import { SongSourceService } from '../../service/SongSourceService';

const COVER_RATE_LIMIT_PAUSE_MS: number = 5000;
const COVER_REQUEST_INTERVAL_MS: number = 250;
const COVER_BATCH_PAUSE_MS: number = 1500;
const IMPORT_COVER_META_WAIT_MS: number = 20000;
const SAVE_SONGS_DEBOUNCE_MS: number = 800;
/** 封面完整性扫描版本：升级后只跑一次，清理历史截断文件。 */
const COVER_INTEGRITY_VERSION: number = 1;
const COVER_INTEGRITY_KEY: string = 'coverIntegrityVersion';
const COVER_INTEGRITY_YIELD_INTERVAL: number = 25;
const CLOUD_COVER_SYNC_WAIT_MS: number = 10000;

/** 本地封面控制器需要宿主提供的观察状态与云端封面口。 */
export interface CoverHost {
  getSongs: () => Song[];
  getCurrentSong: () => Song | undefined;
  getContext: () => common.UIAbilityContext | undefined;
  isInitialized: () => boolean;
  bumpCoverVersion: () => void;
  getCloudCoverForSong: (song: Song) => CoverFileRow | undefined;
  pushSongCovers: () => void;
  pauseCloudCoverQueue: (paused: boolean) => void;
  onCoverRestoreResumed: () => void;
}

/** 本地封面补齐/限流/批量任务；云端封面队列仍由云端控制器负责。 */
export class CoverController {
  private songs: SongLibraryStore;
  private cover: CoverCacheAccess;
  private settings: SettingsAccess;
  private audio: AudioService;
  private host: CoverHost;
  private coverFetching: Set<string> = new Set<string>();
  private embeddedChecked: Set<string> = new Set<string>();
  private coverBatchRunning: boolean = false;
  private coverGeneration: number = 0;
  private pendingCoverSongs: Map<string, Song> = new Map<string, Song>();
  private pendingReleasePaths: Set<string> = new Set<string>();
  private saveSongsTimer: number = -1;
  private coverWorkPaused: boolean = false;

  constructor(songs: SongLibraryStore, cover: CoverCacheAccess, settings: SettingsAccess,
    audio: AudioService, host: CoverHost) {
    this.songs = songs;
    this.cover = cover;
    this.settings = settings;
    this.audio = audio;
    this.host = host;
  }

  refreshMissingCovers(includeMissed: boolean = true, trustExistingPaths: boolean = false): number {
    const songs: Song[] = this.host.getSongs();
    const missing: Song[] = [];
    for (let i = 0; i < songs.length; i++) {
      const song: Song = songs[i];
      if (trustExistingPaths ? song.coverPath.length > 0 : this.cover.resolveCoverPath(song).length > 0) {
        continue;
      }
      if (!includeMissed && this.cover.isCoverMissed(song.id)) {
        continue;
      }
      missing.push(song);
    }
    if (missing.length > 0) {
      this.fetchMissingCovers(missing);
    }
    return missing.length;
  }

  /** 单曲手动重试封面（歌曲信息面板“暂无封面”右侧的刷新按钮）。 */
  async refreshCover(songId: string): Promise<boolean> {
    const song: Song | undefined = this.songById(songId);
    if (song === undefined || !this.host.isInitialized()) {
      return false;
    }
    return await this.ensureCover(song);
  }

  /**
   * 批量补齐缺失封面：串行请求，每首间隔 250ms，每 20 首暂停 1.5s。
   * 被歌词源限流时暂停 5s；连续 3 次限流则提前结束本次任务，剩余封面下次启动继续补。
   */
  async fetchMissingCovers(list: Song[]): Promise<void> {
    if (list.length === 0) {
      return;
    }
    if (this.coverBatchRunning) {
      for (let i = 0; i < list.length; i++) {
        if (!this.pendingCoverSongs.has(list[i].id)) {
          this.pendingCoverSongs.set(list[i].id, list[i]);
        }
      }
      return;
    }
    this.coverBatchRunning = true;
    const generation: number = this.coverGeneration;
    let consecutiveRateLimits: number = 0;
    let stoppedByRateLimit: boolean = false;
    Logger.info('Cover', `batch start, ${list.length} song(s)`);
    try {
      for (let i = 0; i < list.length; i++) {
        if (!this.host.isInitialized() || generation !== this.coverGeneration) {
          return;
        }
        while (this.coverWorkPaused) {
          if (!this.host.isInitialized() || generation !== this.coverGeneration) {
            return;
          }
          await delay(100);
        }
        const itemStartedAt: number = Date.now();
        await this.ensureCover(list[i]);
        const itemElapsed: number = Date.now() - itemStartedAt;
        const onlineCoverService: OnlineCoverService = OnlineCoverService.getInstance();
        if (this.cover.resolveCoverPath(list[i]).length === 0 && onlineCoverService.wasRateLimited()) {
          consecutiveRateLimits++;
          Logger.warn('Cover', `rate limited, pause 5s (${consecutiveRateLimits})`);
          await delay(COVER_RATE_LIMIT_PAUSE_MS);
          if (consecutiveRateLimits >= 3) {
            stoppedByRateLimit = true;
            Logger.warn('Cover', `batch stopped at ${i + 1}/${list.length}, retry on next refresh/trigger`);
            return;
          }
        } else {
          consecutiveRateLimits = 0;
        }
        if (i < list.length - 1 && itemElapsed >= COVER_REQUEST_INTERVAL_MS) {
          await delay(COVER_REQUEST_INTERVAL_MS);
        }
        if ((i + 1) % 20 === 0 && i < list.length - 1) {
          Logger.info('Cover', `batch progress ${i + 1}/${list.length}`);
          await delay(COVER_BATCH_PAUSE_MS);
        }
      }
      Logger.info('Cover', `batch done, ${list.length} song(s)`);
    } finally {
      this.coverBatchRunning = false;
      this.flushPendingCoverReleases();
      const pending: Song[] = [];
      this.pendingCoverSongs.forEach((song: Song) => {
        pending.push(song);
      });
      this.pendingCoverSongs.clear();
      if (!stoppedByRateLimit && pending.length > 0 && this.host.isInitialized() &&
        generation === this.coverGeneration) {
        await this.fetchMissingCovers(pending);
      }
    }
  }

  async uploadSongCoversAfterCoverFetch(songs: Song[]): Promise<void> {
    const startedAt: number = Date.now();
    try {
      await withTimeout(this.fetchMissingCovers(songs),
        IMPORT_COVER_META_WAIT_MS, 'import cover fetch');
      while (this.coverBatchRunning && Date.now() - startedAt < IMPORT_COVER_META_WAIT_MS) {
        await delay(200);
      }
    } catch (err) {
      Logger.warn('Cover', `import cover wait ended: ${(err as Error).message}`);
    } finally {
      this.host.pushSongCovers();
    }
  }

  /** 清缓存/切歌等场景取消全部在途封面任务。 */
  cancelBatch(): void {
    this.flushPendingCoverReleases();
    this.coverGeneration++;
    this.coverBatchRunning = false;
    this.pendingCoverSongs.clear();
    this.coverFetching.clear();
    OnlineCoverService.getInstance().clearMemoryCaches();
  }

  /** 清缓存专用：取消在途任务并忘记内嵌封面探测记录，确保重新提取。 */
  resetForCacheClear(): void {
    this.cancelBatch();
    this.embeddedChecked.clear();
  }

  setCoverRestorePaused(paused: boolean): void {
    this.coverWorkPaused = paused;
    this.host.pauseCloudCoverQueue(paused);
    if (!paused) {
      this.host.onCoverRestoreResumed();
    }
  }

  isPaused(): boolean {
    return this.coverWorkPaused;
  }

  /** 释放 timer 与在途任务。 */
  dispose(): void {
    if (this.saveSongsTimer >= 0) {
      clearTimeout(this.saveSongsTimer);
      this.saveSongsTimer = -1;
    }
    this.cancelBatch();
  }

  /** 退出前把合并写盘任务立即落盘。 */
  flushPendingSave(): void {
    if (this.saveSongsTimer >= 0) {
      clearTimeout(this.saveSongsTimer);
      this.saveSongsTimer = -1;
      this.songs.saveSongs(this.host.getSongs());
    }
  }

  /** 校正封面路径：只保留仍存在的共享封面路径，失效路径清空。 */
  normalizeCoverPaths(): void {
    const songs: Song[] = this.host.getSongs();
    for (let i = 0; i < songs.length; i++) {
      songs[i].coverPath = this.cover.resolveCoverPath(songs[i]);
    }
  }

  /**
   * 一次性清理历史截断封面：PNG 缺少 IEND 尾块时删除文件并清空路径，
   * 随后按现有优先级重新补齐（内嵌/云端/联网）。
   */
  async repairCorruptCovers(): Promise<void> {
    if (this.settings.getNumber(COVER_INTEGRITY_KEY, 0) >= COVER_INTEGRITY_VERSION) {
      return;
    }
    const songs: Song[] = this.host.getSongs();
    let changed: boolean = false;
    for (let i = 0; i < songs.length; i++) {
      const song: Song = songs[i];
      const path: string = song.coverPath;
      if (path.length === 0 || !path.toLowerCase().endsWith('.png')) {
        continue;
      }
      if (isCompletePngFile(path)) {
        continue;
      }
      Logger.warn('Cover', `repair: incomplete cover removed: ${path}`);
      this.cover.removeCoverFile(path);
      song.coverPath = '';
      changed = true;
      if ((i + 1) % COVER_INTEGRITY_YIELD_INTERVAL === 0) {
        await delay(0);
      }
    }
    this.settings.putNumber(COVER_INTEGRITY_KEY, COVER_INTEGRITY_VERSION);
    if (changed) {
      this.songs.saveSongs(songs);
      this.host.bumpCoverVersion();
      this.refreshMissingCovers(false);
    }
  }

  private songById(songId: string): Song | undefined {
    const songs: Song[] = this.host.getSongs();
    for (let i = 0; i < songs.length; i++) {
      if (songs[i].id === songId) {
        return songs[i];
      }
    }
    return undefined;
  }

  private async restoreCloudCoverWithSync(context: common.UIAbilityContext, song: Song,
    coverRow: CoverFileRow): Promise<string> {
    const restored: string = await this.cover.restoreCloudCoverFile(context, song.id, coverRow);
    if (restored.length > 0) {
      return restored;
    }
    await cloudFileSyncService.startAndWait(CLOUD_COVER_SYNC_WAIT_MS);
    return await this.cover.restoreCloudCoverFile(context, song.id, coverRow);
  }

  private applyCoverPath(song: Song, path: string): void {
    if (path.length > 0) {
      this.cover.clearCoverMissed(song.id);
    }
    if (song.coverPath === path) {
      return;
    }
    const previous: string = song.coverPath;
    song.coverPath = path;
    this.scheduleSaveSongs();
    this.host.bumpCoverVersion();
    const current: Song | undefined = this.host.getCurrentSong();
    if (current !== undefined && current.id === song.id) {
      this.audio.refreshMetadata();
    }
    if (previous.length > 0 && previous !== path) {
      this.pendingReleasePaths.add(previous);
    }
  }

  /** 批量结束或单曲完成后一次性检查旧封面是否仍被引用，避免逐次全表扫描。 */
  private flushPendingCoverReleases(): void {
    if (this.pendingReleasePaths.size === 0) {
      return;
    }
    const inUse: Set<string> = new Set<string>();
    const songs: Song[] = this.host.getSongs();
    for (let i = 0; i < songs.length; i++) {
      if (songs[i].coverPath.length > 0) {
        inUse.add(songs[i].coverPath);
      }
    }
    this.pendingReleasePaths.forEach((path: string) => {
      if (!inUse.has(path)) {
        this.cover.removeCoverFile(path);
      }
    });
    this.pendingReleasePaths.clear();
  }

  /** 封面补全时合并写盘，避免每首封面都序列化整个歌曲列表。 */
  scheduleSaveSongs(): void {
    if (this.saveSongsTimer >= 0) {
      return;
    }
    this.saveSongsTimer = setTimeout(() => {
      this.saveSongsTimer = -1;
      this.songs.saveSongs(this.host.getSongs());
    }, SAVE_SONGS_DEBOUNCE_MS);
  }

  private coverCollectionName(song: Song): string {
    const album: string = song.album.trim();
    if (!isUnknownAlbum(album) && !this.isGenericCollection(album)) {
      return album;
    }
    const folder: string = song.folder.trim();
    if (folder.length === 0 || this.isGenericCollection(folder)) {
      return '';
    }
    return folder;
  }

  private isGenericCollection(name: string): boolean {
    const key: string = name.trim().toLowerCase();
    return key === 'music' || key === ROOT_FOLDER_NAME || GENERIC_FOLDER_ALIASES.indexOf(key) >= 0;
  }

  async ensureCover(song: Song, respectMissed: boolean = false): Promise<boolean> {
    if (this.coverFetching.has(song.id)) {
      return song.coverPath.length > 0 && this.songs.hasFile(song.coverPath);
    }
    if (song.coverPath.length > 0 && this.songs.hasFile(song.coverPath)) {
      this.cover.clearCoverMissed(song.id);
      return true;
    }
    // NAS 在线歌曲只使用音频流内嵌封面，不进行联网封面搜索。
    if (song.remoteOnly) {
      return false;
    }
    const coverMissed: boolean = this.cover.isCoverMissed(song.id);
    const generation: number = this.coverGeneration;
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    this.coverFetching.add(song.id);
    try {
      const coverRow: CoverFileRow | undefined = this.host.getCloudCoverForSong(song);
      // 云来源歌曲优先使用云端封面，避免下载音频后又被内嵌封面替换。
      if (context !== undefined && song.cloudPath.length > 0 && coverRow !== undefined) {
        const restored: string = await this.restoreCloudCoverWithSync(context, song, coverRow);
        if (!this.host.isInitialized() || generation !== this.coverGeneration) {
          return false;
        }
        if (restored.length > 0) {
          this.cover.setCoverSource(song.id, 'cloud', coverRow.cloudPath);
          this.applyCoverPath(song, restored);
          return true;
        }
      }
      // 本地音频文件内嵌封面优先；每个会话对同一首歌只尝试提取一次
      if (!song.cloudOnly && song.filePath.length > 0 && !this.embeddedChecked.has(song.id)) {
        this.embeddedChecked.add(song.id);
        if (!this.songs.isOwnedAudioPath(song.filePath)) {
          await SongSourceService.ensureAccess(song);
        }
        const embedded: string = await this.cover.extractEmbeddedCover(song.filePath, song.id);
        if (!this.host.isInitialized() || generation !== this.coverGeneration) {
          return false;
        }
        if (embedded.length > 0) {
          this.applyCoverPath(song, embedded);
          return true;
        }
      }
      // 本地歌曲无内嵌时，优先用云端同步封面，最后才联网检索。
      if (context !== undefined && coverRow !== undefined && song.cloudPath.length === 0) {
        const restored: string = await this.restoreCloudCoverWithSync(context, song, coverRow);
        if (!this.host.isInitialized() || generation !== this.coverGeneration) {
          return false;
        }
        if (restored.length > 0) {
          this.cover.setCoverSource(song.id, 'cloud', coverRow.cloudPath);
          this.applyCoverPath(song, restored);
          return true;
        }
      }
      // 启动/接续等自动路径：已确认无封面的歌曲不再重复联网，内嵌检查仍然保留。
      if (respectMissed && coverMissed) {
        Logger.info('Cover', `skip online cover (missed): ${song.title}`);
        return false;
      }
      const fetched: OnlineCoverResult | undefined = await OnlineCoverService.getInstance()
        .fetchCover(song.title, song.artist, song.durationMs, this.coverCollectionName(song));
      if (!this.host.isInitialized() || generation !== this.coverGeneration) {
        return false;
      }
      if (fetched === undefined) {
        if (song.title.trim().length > 0) {
          this.cover.markCoverMissed(song.id);
          this.host.bumpCoverVersion();
        }
        return false;
      }
      const savedPath: string = await this.cover.saveCoverFromData(song.id, fetched.data, 'api', fetched.source);
      if (generation !== this.coverGeneration) {
        return false;
      }
      this.applyCoverPath(song, savedPath);
      Logger.info('Cover', `cached cover for ${song.title}`);
      return savedPath.length > 0;
    } catch (err) {
      Logger.warn('Cover', `fetch failed: ${(err as BusinessError).message}`);
    } finally {
      this.coverFetching.delete(song.id);
      if (!this.coverBatchRunning) {
        this.flushPendingCoverReleases();
      }
    }
    return false;
  }
}
