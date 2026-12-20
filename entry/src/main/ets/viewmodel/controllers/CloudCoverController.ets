import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { noteFailure } from '../../common/BackgroundFailure';
import { SongKey } from '../../common/SongKey';
import { Song } from '../../model/Song';
import { CoverFileRow } from '../../model/CoverFileRow';
import { SongFileRow } from '../../model/SongFileRow';
import { CloudCoverFile } from '../../service/storage/CoverFileStore';
import { CoverSource } from '../../service/storage/CoverMetadataStore';
import { CoverCacheAccess } from '../../service/storage/CoverCacheAccess';
import { SongLibraryStore } from '../../service/storage/SongLibraryStore';
import { AudioService } from '../../service/AudioService';
import { cloudFileSyncService } from '../../service/CloudFileSyncService';
import { cloudTableSyncService } from '../../service/CloudTableSyncService';
import { CloudCoverRestoreItem, CloudCoverRestoreQueue } from '../../service/CloudCoverRestoreQueue';
import { TABLE_SONG_COVERS } from '../../service/cloud/CloudTableDefinitions';
import { SongCoverPathUpdate } from '../../service/storage/SongRepository';
import { CoverController } from './CoverController';

const CLOUD_COVER_PERSIST_DEBOUNCE_MS: number = 300;
const COVER_VERSION_BUMP_DEBOUNCE_MS: number = 200;
const COVER_PUBLISH_SYNC_WAIT_MS: number = 10000;
const PREPARED_COVER_CACHE_LIMIT: number = 4096;

class PreparedCoverEntry {
  songId: string = '';
  coverPath: string = '';
  fileSize: number = -1;
  mtime: number = -1;
  result: CloudCoverFile | undefined = undefined;
}

/** 云端封面控制器需要宿主提供的观察状态口。 */
export interface CloudCoverHost {
  getContext: () => common.UIAbilityContext | undefined;
  getSongs: () => Song[];
  songById: (id: string) => Song | undefined;
  getCurrentSong: () => Song | undefined;
  bumpCoverVersionNow: () => void;
  cloudAccountLoggedIn: () => boolean;
}

/** 云端封面队列/恢复/延迟写库。 */
export class CloudCoverController {
  private songs: SongLibraryStore;
  private cover: CoverCacheAccess;
  private audio: AudioService;
  private covers: CoverController;
  private host: CloudCoverHost;
  private cloudCoverRows: Map<string, CoverFileRow> = new Map<string, CoverFileRow>();
  private cloudCoverQueue: CloudCoverRestoreQueue | undefined = undefined;
  private coverVersionBumpTimer: number = -1;
  private coverVersionDeferred: boolean = false;
  private pendingSongCoverUpdates: SongCoverPathUpdate[] = [];
  private cloudCoverPersistTimer: number = -1;
  private cloudCoverFileSyncPending: boolean = false;
  private preparedCoverCache: Map<string, PreparedCoverEntry> = new Map<string, PreparedCoverEntry>();

  constructor(songs: SongLibraryStore, cover: CoverCacheAccess, audio: AudioService,
    covers: CoverController, host: CloudCoverHost) {
    this.songs = songs;
    this.cover = cover;
    this.audio = audio;
    this.covers = covers;
    this.host = host;
  }

  /** 初始化云端封面恢复队列；恢复是低频 IO，不能阻塞列表滚动与标签切换。 */
  initQueue(): void {
    if (this.cloudCoverQueue !== undefined) {
      return;
    }
    this.cloudCoverQueue = new CloudCoverRestoreQueue(
      (item: CloudCoverRestoreItem) => this.restoreCloudCoverItem(item),
      (item: CloudCoverRestoreItem, path: string) => this.applyRestoredCloudCover(item, path),
      () => this.bumpCoverVersion(),
      () => this.onCloudCoverQueueDrained(),
      (item: CloudCoverRestoreItem) => this.onCloudCoverRestoreFailed(item)
    );
  }

  setRows(rows: CoverFileRow[]): void {
    this.cloudCoverRows.clear();
    for (const coverRow of rows) {
      if (coverRow.cloudPath.length > 0) {
        this.cloudCoverRows.set(coverRow.songKey, coverRow);
      }
    }
  }

  cloudCoverForSong(song: Song): CoverFileRow | undefined {
    return this.cloudCoverRows.get(SongKey.of(song));
  }

  hasCoverForSongKey(songKey: string): boolean {
    return this.cloudCoverRows.has(songKey);
  }

  pushSongCovers(force: boolean = false): void {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn() || this.songs.didSongsLoadFail()) {
      return;
    }
    this.pushSongCoversAsync(context, force).catch((err: BusinessError) => {
      noteFailure('CloudCover', 'pushSongCovers', err);
    });
  }

  /** 把 cloudOnly 且缺封面的歌曲加入队列；已恢复或没有云端封面的跳过。 */
  enqueue(songs: Song[]): void {
    const queue: CloudCoverRestoreQueue | undefined = this.cloudCoverQueue;
    if (queue === undefined) {
      return;
    }
    const items: CloudCoverRestoreItem[] = [];
    for (let i = 0; i < songs.length; i++) {
      const song: Song = songs[i];
      if (!song.cloudOnly || song.coverPath.length > 0) {
        continue;
      }
      const key: string = SongKey.of(song);
      const cover: CoverFileRow | undefined = this.cloudCoverRows.get(key);
      if (cover === undefined || cover.cloudPath.length === 0) {
        continue;
      }
      const item: CloudCoverRestoreItem = new CloudCoverRestoreItem();
      item.songId = song.id;
      item.songKey = key;
      item.cloudPath = cover.cloudPath;
      items.push(item);
    }
    if (items.length > 0) {
      queue.enqueue(items);
    }
  }

  setQueuePaused(paused: boolean): void {
    const queue: CloudCoverRestoreQueue | undefined = this.cloudCoverQueue;
    if (queue !== undefined) {
      queue.setPaused(paused);
    }
  }

  onResumed(): void {
    if (this.coverVersionDeferred) {
      this.coverVersionDeferred = false;
      this.bumpCoverVersionNow();
    }
  }

  resetQueueAndPendingUpdates(): void {
    const queue: CloudCoverRestoreQueue | undefined = this.cloudCoverQueue;
    if (queue !== undefined) {
      queue.clear();
    }
    this.flushPendingCoverPaths();
    this.pendingSongCoverUpdates = [];
    this.preparedCoverCache.clear();
  }

  bumpCoverVersion(): void {
    if (this.covers.isPaused()) {
      this.coverVersionDeferred = true;
      return;
    }
    if (this.coverVersionBumpTimer >= 0) {
      return;
    }
    this.coverVersionBumpTimer = setTimeout(() => {
      this.coverVersionBumpTimer = -1;
      this.bumpCoverVersionNow();
    }, COVER_VERSION_BUMP_DEBOUNCE_MS);
  }

  bumpCoverVersionNow(): void {
    if (this.coverVersionBumpTimer >= 0) {
      clearTimeout(this.coverVersionBumpTimer);
      this.coverVersionBumpTimer = -1;
    }
    this.host.bumpCoverVersionNow();
  }

  /** 合并写回封面路径并通知可见行；不触发全量歌曲表重写。 */
  flushPendingCoverPaths(): void {
    if (this.pendingSongCoverUpdates.length === 0) {
      return;
    }
    const updates: SongCoverPathUpdate[] = this.pendingSongCoverUpdates;
    this.pendingSongCoverUpdates = [];
    if (!this.songs.updateSongCoverPaths(updates)) {
      this.covers.scheduleSaveSongs();
    }
    this.bumpCoverVersion();
  }

  dispose(): void {
    if (this.coverVersionBumpTimer >= 0) {
      clearTimeout(this.coverVersionBumpTimer);
      this.coverVersionBumpTimer = -1;
    }
    if (this.cloudCoverPersistTimer >= 0) {
      clearTimeout(this.cloudCoverPersistTimer);
      this.cloudCoverPersistTimer = -1;
    }
    const queue: CloudCoverRestoreQueue | undefined = this.cloudCoverQueue;
    if (queue !== undefined) {
      queue.clear();
    }
    this.preparedCoverCache.clear();
  }

  /** 构建待上传的封面行；发布后补封面要求音频已发布，发布前准备不要求。 */
  private async prepareCoverRowsAndFiles(context: common.UIAbilityContext, songs: Song[],
    requirePublishedAudio: boolean, force: boolean): Promise<CoverFileRow[]> {
    const existingRows: CoverFileRow[] = await cloudTableSyncService.tables.queryCoverFiles();
    const existingByKey: Map<string, CoverFileRow> = new Map<string, CoverFileRow>();
    for (let i = 0; i < existingRows.length; i++) {
      if (existingRows[i].songKey.length > 0) {
        existingByKey.set(existingRows[i].songKey, existingRows[i]);
      }
    }
    const audioKeys: Set<string> = new Set<string>();
    if (requirePublishedAudio) {
      const fileRows: SongFileRow[] = await cloudTableSyncService.tables.querySongFiles();
      for (let i = 0; i < fileRows.length; i++) {
        if (fileRows[i].songKey.length > 0) {
          audioKeys.add(fileRows[i].songKey);
        }
      }
    }
    const uploads: Map<string, CoverFileRow> = new Map<string, CoverFileRow>();
    for (let i = 0; i < songs.length; i++) {
      const song: Song = songs[i];
      if (song.cloudOnly || song.coverPath.length === 0) {
        continue;
      }
      const songKey: string = SongKey.of(song);
      // 云端音频是云端封面的存在前提；发布后补封面路径要求音频已发布。
      if (songKey.length === 0 || (requirePublishedAudio && !audioKeys.has(songKey))) {
        continue;
      }
      const source: CoverSource = this.cover.getCoverSource(song.id);
      if (source.type === 'cloud' && existingByKey.has(songKey)) {
        continue;
      }
      const sourcePath: string = this.cover.resolveCoverPath(song);
      if (sourcePath.length === 0) {
        continue;
      }
      const file: CloudCoverFile | undefined = await this.prepareCoverCached(context, song, sourcePath);
      if (file === undefined) {
        continue;
      }
      const existing: CoverFileRow | undefined = existingByKey.get(file.songKey);
      if (!force && existing !== undefined && existing.cloudPath === file.cloudPath &&
        existing.sizeBytes === file.sizeBytes) {
        continue;
      }
      const row: CoverFileRow = new CoverFileRow();
      row.songKey = file.songKey;
      row.cloudPath = file.cloudPath;
      row.sizeBytes = file.sizeBytes;
      row.updatedAt = file.updatedAt;
      uploads.set(file.songKey, row);
    }
    const rows: CoverFileRow[] = [];
    uploads.forEach((row: CoverFileRow) => {
      rows.push(row);
    });
    return rows;
  }

  /** 同一封面文件（size+mtime 不变）只准备/解码一次，避免重复推送时反复转码。 */
  private async prepareCoverCached(context: common.UIAbilityContext, song: Song,
    sourcePath: string): Promise<CloudCoverFile | undefined> {
    let fileSize: number = -1;
    let mtime: number = -1;
    let statOk: boolean = false;
    try {
      const stat: fileIo.Stat = fileIo.statSync(sourcePath);
      fileSize = stat.size;
      mtime = stat.mtime;
      statOk = true;
    } catch (err) {
      statOk = false;
    }
    if (statOk) {
      const cached: PreparedCoverEntry | undefined = this.preparedCoverCache.get(song.id);
      if (cached !== undefined && cached.coverPath === sourcePath && cached.fileSize === fileSize &&
        cached.mtime === mtime) {
        return cached.result;
      }
      const prepared: CloudCoverFile | undefined = await this.cover.prepareCloudCoverFile(context, song);
      if (prepared !== undefined) {
        if (this.preparedCoverCache.size >= PREPARED_COVER_CACHE_LIMIT) {
          this.preparedCoverCache.clear();
        }
        const entry: PreparedCoverEntry = new PreparedCoverEntry();
        entry.songId = song.id;
        entry.coverPath = sourcePath;
        entry.fileSize = fileSize;
        entry.mtime = mtime;
        entry.result = prepared;
        this.preparedCoverCache.set(song.id, entry);
      }
      return prepared;
    }
    return await this.cover.prepareCloudCoverFile(context, song);
  }

  private async pushSongCoversAsync(context: common.UIAbilityContext, force: boolean): Promise<void> {
    const songs: Song[] = this.host.getSongs();
    const rows: CoverFileRow[] = await this.prepareCoverRowsAndFiles(context, songs, true, force);
    let hasLocalCover: boolean = false;
    for (let i = 0; i < songs.length; i++) {
      if (!songs[i].cloudOnly && songs[i].coverPath.length > 0) {
        hasLocalCover = true;
        break;
      }
    }
    cloudTableSyncService.queueCoverFileUpload(context, rows);
    if (hasLocalCover) {
      cloudFileSyncService.start().catch((err: BusinessError) => {
        noteFailure('CloudCover', 'startCloudFileSync after cover upload', err);
      });
    }
  }

  /** 发布前准备封面：只准备文件与行，不要求 songfiles 已存在。 */
  async prepareCoversForPublish(songs: Song[]): Promise<CoverFileRow[]> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return [];
    }
    const rows: CoverFileRow[] = await this.prepareCoverRowsAndFiles(context, songs, false, false);
    Logger.info('CloudCover', `pre-publish cover rows prepared: ${rows.length}`);
    return rows;
  }

  /** 发布前提交封面：立即写 songcovers 行并等待 songcovers 表同步；失败不抛异常。 */
  async commitCoversForPublish(rows: CoverFileRow[]): Promise<boolean> {
    if (rows.length === 0) {
      return true;
    }
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return false;
    }
    const written: boolean = await cloudTableSyncService.tables.uploadCoverFilesNow(context, rows);
    if (!written) {
      Logger.warn('CloudCover', 'pre-publish cover rows write returned false');
    }
    const synced: boolean = await cloudTableSyncService.syncTablesNowAndWait(
      context, [TABLE_SONG_COVERS], COVER_PUBLISH_SYNC_WAIT_MS);
    if (!synced) {
      Logger.warn('CloudCover', 'pre-publish cover table sync timed out');
    } else {
      Logger.info('CloudCover', 'pre-publish cover sync done');
    }
    return synced;
  }

  private async restoreCloudCoverItem(item: CloudCoverRestoreItem): Promise<string> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn()) {
      return '';
    }
    const song: Song | undefined = this.host.songById(item.songId);
    if (song === undefined || !song.cloudOnly || song.coverPath.length > 0) {
      return '';
    }
    const cover: CoverFileRow | undefined = this.cloudCoverRows.get(item.songKey);
    if (cover === undefined) {
      return '';
    }
    const path: string = await this.cover.restoreCloudCoverFile(context, song.id, cover);
    if (path.length === 0) {
      this.requestCloudCoverFileSync();
    }
    return path;
  }

  private applyRestoredCloudCover(item: CloudCoverRestoreItem, path: string): void {
    const song: Song | undefined = this.host.songById(item.songId);
    if (song === undefined || path.length === 0) {
      return;
    }
    song.coverPath = path;
    let found: boolean = false;
    for (let i = 0; i < this.pendingSongCoverUpdates.length; i++) {
      if (this.pendingSongCoverUpdates[i].id === song.id) {
        this.pendingSongCoverUpdates[i].coverPath = path;
        found = true;
        break;
      }
    }
    if (!found) {
      const update: SongCoverPathUpdate = new SongCoverPathUpdate();
      update.id = song.id;
      update.coverPath = path;
      this.pendingSongCoverUpdates.push(update);
    }
    const current: Song | undefined = this.host.getCurrentSong();
    if (current !== undefined && current.id === song.id) {
      this.audio.refreshMetadata();
    }
    this.scheduleCloudCoverPersist();
  }

  private scheduleCloudCoverPersist(): void {
    if (this.cloudCoverPersistTimer >= 0) {
      return;
    }
    this.cloudCoverPersistTimer = setTimeout(() => {
      this.cloudCoverPersistTimer = -1;
      this.flushPendingCoverPaths();
    }, CLOUD_COVER_PERSIST_DEBOUNCE_MS);
  }

  private onCloudCoverQueueDrained(): void {
    this.flushPendingCoverPaths();
    this.cover.flushCoverSources();
  }

  private onCloudCoverRestoreFailed(item: CloudCoverRestoreItem): void {
    const song: Song | undefined = this.host.songById(item.songId);
    if (song === undefined || !song.cloudOnly || song.coverPath.length > 0) {
      return;
    }
    this.covers.fetchMissingCovers([song]).catch((err: BusinessError) => {
      noteFailure('CloudCover', 'refetchMissingCovers', err);
    });
  }

  private requestCloudCoverFileSync(): void {
    if (this.cloudCoverFileSyncPending) {
      return;
    }
    this.cloudCoverFileSyncPending = true;
    cloudFileSyncService.start().then(() => {
      this.cloudCoverFileSyncPending = false;
    }).catch((err: BusinessError) => {
      this.cloudCoverFileSyncPending = false;
      noteFailure('CloudCover', 'startCloudFileSync', err);
    });
  }
}
