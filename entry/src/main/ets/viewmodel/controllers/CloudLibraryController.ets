import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { I18n } from '../../common/I18n';
import { SongKey } from '../../common/SongKey';
import { TOAST_DEFAULT_MS } from '../../common/Timing';
import { Song } from '../../model/Song';
import { Playlist, FAVORITE_PLAYLIST_ID } from '../../model/Playlist';
import { PlaylistMemberRow } from '../../model/PlaylistMemberRow';
import { SongMetaRow } from '../../model/SongMetaRow';
import { SongFileRow } from '../../model/SongFileRow';
import { CoverFileRow } from '../../model/CoverFileRow';
import { CloudSyncBadgeState } from '../../model/CloudSyncBadgeState';
import { CloudSyncPhase } from '../../model/CloudSyncState';
import { PlayStat } from '../../model/PlayStat';
import { AccountService } from '../../service/AccountService';
import { CacheService } from '../../service/CacheService';
import { cloudSyncService } from '../../service/CloudSyncService';
import { PlayStatsController } from './PlayStatsController';
import { PlaylistController } from './PlaylistController';
import { CloudAudioController } from './CloudAudioController';
import { CloudCoverController } from './CloudCoverController';
import { BlocklistController } from './BlocklistController';
import { CoverController } from './CoverController';
import { LyricsController } from './LyricsController';
import { LibraryMutationController } from './LibraryMutationController';

const SONG_META_PUSH_DEBOUNCE_MS: number = 5000;
const CLOUD_SYNC_RELOAD_DEBOUNCE_MS: number = 250;
/** 接续查找云端歌曲时最多等待一次云端同步的时间。 */
const CONTINUATION_CLOUD_SYNC_TIMEOUT_MS: number = 8000;

/** 云同步编排/状态控制器需要宿主提供的观察状态与曲库联动口。 */
export interface CloudLibraryHost {
  getContext: () => common.UIAbilityContext | undefined;
  cloudAccountLoggedIn: () => boolean;
  getSongs: () => Song[];
  setSongs: (songs: Song[]) => void;
  getPlaylists: () => Playlist[];
  setPlaylists: (playlists: Playlist[]) => void;
  getCurrentIndex: () => number;
  setCurrentIndex: (index: number) => void;
  setPlaying: (playing: boolean) => void;
  setSeeking: (seeking: boolean) => void;
  setPositionMs: (positionMs: number) => void;
  setDurationMs: (durationMs: number) => void;
  getPlayQueueIds: () => string[];
  setPlayQueueIds: (ids: string[]) => void;
  bumpQueueVersion: () => void;
  getCloudSourceFilterAvailable: () => boolean;
  setCloudSourceFilterAvailable: (available: boolean) => void;
  getCloudSyncStatusVersion: () => number;
  setCloudSyncStatusVersion: (version: number) => void;
  getCloudAudioCount: () => number;
  setCloudAudioCount: (count: number) => void;
  getCloudAudioBytes: () => number;
  setCloudAudioBytes: (bytes: number) => void;
  bumpLibraryVersion: () => void;
  bumpPlaylistVersion: () => void;
  songById: (id: string) => Song | undefined;
  currentSong: () => Song | undefined;
  indexOfId: (id: string) => number;
  isFavorite: (id: string) => boolean;
  saveProgress: () => void;
  rebuildSongIndex: () => void;
  playIndex: (index: number) => void;
  mergeCloudPlayCounts: (metas: SongMetaRow[]) => boolean;
  removeCloudOnlyEntries: (ids: string[]) => Promise<void>;
  invalidateAccountCache: () => void;
  showToast: (message: string, durationMs?: number) => void;
}

/** 云同步编排：账号事件、同步通知、云曲库重载、歌单拉取合并、删除对齐。 */
export class CloudLibraryController {
  private cache: CacheService;
  private host: CloudLibraryHost;
  private playStats: PlayStatsController;
  private playlists: PlaylistController;
  private cloudAudio: CloudAudioController;
  private cloudCovers: CloudCoverController;
  private blocklist: BlocklistController;
  private covers: CoverController;
  private lyrics: LyricsController;
  private libraryOps: LibraryMutationController;
  private cloudFileKeys: Set<string> = new Set<string>();
  private cloudUploadingKeys: Set<string> = new Set<string>();
  private cloudFileStatusReady: boolean = false;
  private cloudPlaylistKeys: Set<string> = new Set<string>();
  private pendingPlaylistKeys: Set<string> = new Set<string>();
  private cloudPlaylistStatusReady: boolean = false;
  private songMetaPushToken: number = 0;
  private songMetaPushTimer: number = -1;
  private cloudSyncReloadTimer: number = -1;
  private restoringCloudLibrary: boolean = false;
  private reconcilingDeletedSongs: boolean = false;
  private pullingCloudAudio: boolean = false;

  constructor(cache: CacheService, host: CloudLibraryHost, playStats: PlayStatsController,
    playlists: PlaylistController, cloudAudio: CloudAudioController, cloudCovers: CloudCoverController,
    blocklist: BlocklistController, covers: CoverController, lyrics: LyricsController,
    libraryOps: LibraryMutationController) {
    this.cache = cache;
    this.host = host;
    this.playStats = playStats;
    this.playlists = playlists;
    this.cloudAudio = cloudAudio;
    this.cloudCovers = cloudCovers;
    this.blocklist = blocklist;
    this.covers = covers;
    this.lyrics = lyrics;
    this.libraryOps = libraryOps;
  }

  refreshSourceFilterAvailable(): void {
    // 登录、退出或开关云同步后登录态/开关可能刚变化：先让 PlayerViewModel 的账号缓存失效，
    // 否则会继续使用登录前的 false，导致来源切换、歌单/曲库/云端音频刷新全部被拦截。
    this.host.invalidateAccountCache();
    const available: boolean = this.host.cloudAccountLoggedIn();
    if (available === this.host.getCloudSourceFilterAvailable()) {
      return;
    }
    this.host.setCloudSourceFilterAvailable(available);
    // 云端可用性变化会同时影响歌曲/歌单云角标；推进状态版本让列表行立即重算。
    this.bumpStatus();
  }

  /** 封面右下角云端角标状态；未开启音频同步或未登录时隐藏。 */
  cloudSyncBadgeState(song: Song): number {
    if (this.host.getCloudSyncStatusVersion() < 0) {
      return CloudSyncBadgeState.HIDDEN;
    }
    if (!this.host.cloudAccountLoggedIn()) {
      return CloudSyncBadgeState.HIDDEN;
    }
    if (this.cloudAudio.isDownloading(song.id)) {
      return CloudSyncBadgeState.DOWNLOADING;
    }
    const key: string = SongKey.of(song);
    if (key.length > 0 && this.cloudUploadingKeys.has(key)) {
      return CloudSyncBadgeState.UPLOADING;
    }
    if (!this.cloudFileStatusReady) {
      return CloudSyncBadgeState.LOADING;
    }
    if (key.length === 0) {
      return CloudSyncBadgeState.NOT_UPLOADED;
    }
    if (song.cloudOnly) {
      return CloudSyncBadgeState.UPLOADED;
    }
    if (this.cloudFileKeys.has(key)) {
      return CloudSyncBadgeState.CLOUD_AND_LOCAL;
    }
    return CloudSyncBadgeState.NOT_UPLOADED;
  }

  /** 歌单封面右下角云同步状态；未登录与收藏歌单隐藏。 */
  playlistCloudState(playlist: Playlist): number {
    if (this.host.getCloudSyncStatusVersion() < 0) {
      return CloudSyncBadgeState.HIDDEN;
    }
    if (playlist.id === FAVORITE_PLAYLIST_ID || !this.host.cloudAccountLoggedIn()) {
      return CloudSyncBadgeState.HIDDEN;
    }
    if (this.pendingPlaylistKeys.has(playlist.id)) {
      return CloudSyncBadgeState.UPLOADING;
    }
    if (cloudSyncService.phase === CloudSyncPhase.SYNCING) {
      return CloudSyncBadgeState.LOADING;
    }
    if (!this.cloudPlaylistStatusReady) {
      return CloudSyncBadgeState.LOADING;
    }
    if (this.cloudPlaylistKeys.has(playlist.id)) {
      return CloudSyncBadgeState.UPLOADED;
    }
    return CloudSyncBadgeState.NOT_UPLOADED;
  }

  isCloudSongDownloading(songId: string): boolean {
    return this.cloudAudio.isDownloading(songId);
  }

  bumpCloudSyncStatus(): void {
    this.bumpStatus();
  }

  isRestoringLibrary(): boolean {
    return this.restoringCloudLibrary;
  }

  markCloudUploading(rows: SongFileRow[]): void {
    let changed: boolean = false;
    for (const row of rows) {
      if (row.songKey.length > 0 && !this.cloudFileKeys.has(row.songKey) &&
        !this.cloudUploadingKeys.has(row.songKey)) {
        this.cloudUploadingKeys.add(row.songKey);
        changed = true;
      }
    }
    if (changed) {
      this.bumpStatus();
    }
  }

  clearCloudStatusForKeys(keys: string[]): void {
    let changed: boolean = false;
    for (const key of keys) {
      if (this.cloudFileKeys.delete(key)) {
        changed = true;
      }
      if (this.cloudUploadingKeys.delete(key)) {
        changed = true;
      }
    }
    if (changed) {
      this.bumpStatus();
    }
  }

  clearCloudUploadingForSongs(songs: Song[]): void {
    let changed: boolean = false;
    for (const song of songs) {
      const key: string = SongKey.of(song);
      if (key.length > 0 && this.cloudUploadingKeys.delete(key)) {
        changed = true;
      }
    }
    if (changed) {
      this.bumpStatus();
    }
  }

  async refreshCloudFileStatusFromDb(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined) {
      return;
    }
    const ready: boolean = await cloudSyncService.init(context);
    if (!ready) {
      return;
    }
    const rows: SongFileRow[] = await cloudSyncService.querySongFiles();
    this.refreshCloudFileKeys(rows);
  }

  async refreshCloudAudioUsage(): Promise<void> {
    await this.refreshCloudFileStatusFromDb();
  }

  /** 主动拉取 songfiles；不依赖 autoSync 通知，避免其他设备手动上传后本机不刷新。 */
  async pullCloudAudioFromCloud(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn() ||
      this.cloudAudio.isBusy() || this.pullingCloudAudio) {
      return;
    }
    this.pullingCloudAudio = true;
    try {
      const ok: boolean = await cloudSyncService.syncSongFilesNow(context,
        relationalStore.SyncMode.SYNC_MODE_CLOUD_FIRST);
      if (!ok) {
        return;
      }
      await this.reconcileCloudAudioEntriesFromCloud();
      await this.reloadCloudLibrary();
      await this.refreshCloudAudioUsage();
    } finally {
      this.pullingCloudAudio = false;
    }
  }

  async pushPlaylistToCloud(playlist: Playlist): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || playlist.id.length === 0 ||
      playlist.id === FAVORITE_PLAYLIST_ID || !this.host.cloudAccountLoggedIn()) {
      return;
    }
    this.pendingPlaylistKeys.add(playlist.id);
    this.bumpStatus();
    try {
      const ok: boolean = await cloudSyncService.upsertPlaylists(context, [playlist]);
      if (ok) {
        this.cloudPlaylistKeys.add(playlist.id);
      }
    } finally {
      this.pendingPlaylistKeys.delete(playlist.id);
      this.bumpStatus();
    }
  }

  async removePlaylistFromCloud(id: string): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || id === FAVORITE_PLAYLIST_ID || !this.host.cloudAccountLoggedIn()) {
      return;
    }
    const removed: boolean = await cloudSyncService.deletePlaylistRow(context, id);
    await cloudSyncService.deletePlaylistMembers(context, id);
    if (removed) {
      this.cloudPlaylistKeys.delete(id);
      this.pendingPlaylistKeys.delete(id);
      this.bumpStatus();
    }
  }

  async onAccountLoggedIn(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context !== undefined) {
      await cloudSyncService.restoreAfterLogin(context);
    }
    this.refreshSourceFilterAvailable();
    this.cloudFileStatusReady = false;
    this.cloudPlaylistStatusReady = false;
    this.cloudPlaylistKeys.clear();
    this.pendingPlaylistKeys.clear();
    this.bumpStatus();
    this.pushSongMeta(true);
    this.cloudCovers.pushSongCovers(true);
    if (context !== undefined) {
      this.prepareLocalPlaylistsForSync().then(() => {
        return cloudSyncService.syncNow(context);
      }).then(() => {
        this.scheduleCloudSyncChanged();
        return this.refreshCloudFileStatusFromDb();
      }).catch(() => {
        this.refreshCloudFileStatusFromDb().catch(() => {
        });
      });
    }
  }

  onAccountLoggedOut(): void {
    this.cloudCovers.clear();
    this.cloudFileKeys.clear();
    this.cloudUploadingKeys.clear();
    this.cloudPlaylistKeys.clear();
    this.pendingPlaylistKeys.clear();
    this.cloudFileStatusReady = false;
    this.cloudPlaylistStatusReady = false;
    if (this.cloudSyncReloadTimer >= 0) {
      clearTimeout(this.cloudSyncReloadTimer);
      this.cloudSyncReloadTimer = -1;
    }
    this.cache.flushCoverSources();
    this.refreshSourceFilterAvailable();
    this.bumpStatus();
  }

  async purgeCloudOnlySongsForLogout(): Promise<void> {
    const ids: string[] = [];
    const songs: Song[] = this.host.getSongs();
    for (const song of songs) {
      if (song.cloudOnly) {
        ids.push(song.id);
      }
    }
    if (ids.length === 0) {
      return;
    }
    await this.host.removeCloudOnlyEntries(ids);
  }

  onCloudSyncDisabled(): void {
    this.host.invalidateAccountCache();
    this.cloudCovers.clear();
    if (this.cloudSyncReloadTimer >= 0) {
      clearTimeout(this.cloudSyncReloadTimer);
      this.cloudSyncReloadTimer = -1;
    }
    this.cache.flushCoverSources();
  }

  /** 组装本机全部歌曲元数据并交给云同步服务防抖上传。 */
  pushSongMeta(fullUpload: boolean = false): void {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn() || this.cache.didSongsLoadFail()) {
      return;
    }
    const token: number = ++this.songMetaPushToken;
    if (fullUpload) {
      if (this.songMetaPushTimer >= 0) {
        clearTimeout(this.songMetaPushTimer);
        this.songMetaPushTimer = -1;
      }
      this.pushSongMetaAsync(context, token, true).catch(() => {
      });
      return;
    }
    if (this.songMetaPushTimer >= 0) {
      return;
    }
    this.songMetaPushTimer = setTimeout(() => {
      this.songMetaPushTimer = -1;
      const flushToken: number = ++this.songMetaPushToken;
      this.pushSongMetaAsync(context, flushToken, false).catch(() => {
      });
    }, SONG_META_PUSH_DEBOUNCE_MS);
  }

  buildSongMetaRows(): SongMetaRow[] {
    const rows: SongMetaRow[] = [];
    const songs: Song[] = this.host.getSongs();
    for (let i = 0; i < songs.length; i++) {
      const song: Song = songs[i];
      const songKey: string = SongKey.of(song);
      if (songKey.length === 0) {
        continue;
      }
      const stat: PlayStat | undefined = this.playStats.statForKey(songKey);
      const row: SongMetaRow = new SongMetaRow();
      row.songKey = songKey;
      row.title = song.title;
      row.artist = song.artist;
      row.album = song.album;
      row.durationSec = Math.round(song.durationMs / 1000);
      row.sizeBytes = Math.max(0, Math.round(song.size));
      row.playCount = stat !== undefined ? stat.count : 0;
      row.contentHash = song.contentHash;
      row.folder = song.folder;
      row.updatedAt = Math.max(song.addedAt, song.modifiedAt,
        stat !== undefined ? stat.lastPlayedAt : 0);
      rows.push(row);
    }
    return rows;
  }

  /** 合并首轮同步的多条通知，避免连续重载曲库与封面扫描。 */
  scheduleCloudSyncChanged(): void {
    if (this.cloudSyncReloadTimer >= 0) {
      clearTimeout(this.cloudSyncReloadTimer);
    }
    this.cloudSyncReloadTimer = setTimeout(() => {
      this.cloudSyncReloadTimer = -1;
      this.handleCloudSyncChanged().catch(() => {
      });
    }, CLOUD_SYNC_RELOAD_DEBOUNCE_MS);
  }

  async reloadCloudLibrary(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn() || this.restoringCloudLibrary) {
      return;
    }
    this.restoringCloudLibrary = true;
    try {
      const metas: SongMetaRow[] = await cloudSyncService.querySongMeta();
      this.host.mergeCloudPlayCounts(metas);
      const files: SongFileRow[] = await cloudSyncService.querySongFiles();
      this.refreshCloudFileKeys(files);
      const coverRows: CoverFileRow[] = await cloudSyncService.queryCoverFiles();
      Logger.info('CloudSync',
        `reload cloud library metas=${metas.length} files=${files.length} covers=${coverRows.length}`);
      this.cloudCovers.setRows(coverRows);
      const metaByKey: Map<string, SongMetaRow> = new Map<string, SongMetaRow>();
      for (const meta of metas) {
        metaByKey.set(meta.songKey, meta);
      }
      const existingKeys: Set<string> = new Set<string>();
      const songs: Song[] = this.host.getSongs();
      for (const song of songs) {
        existingKeys.add(SongKey.of(song));
      }
      const added: Song[] = [];
      const addedWithoutCloudCover: Song[] = [];
      for (const row of files) {
        if (existingKeys.has(row.songKey)) {
          continue;
        }
        const meta: SongMetaRow | undefined = metaByKey.get(row.songKey);
        if (meta === undefined) {
          continue;
        }
        const song: Song = this.buildCloudOnlySong(meta, row);
        song.id = CacheService.newSongId();
        if (!this.cloudCovers.hasCoverForSongKey(row.songKey)) {
          addedWithoutCloudCover.push(song);
        }
        existingKeys.add(row.songKey);
        added.push(song);
      }
      if (added.length === 0) {
        this.cloudCovers.enqueue(songs);
        return;
      }
      this.host.setSongs(songs.concat(added));
      this.host.bumpLibraryVersion();
      this.cache.saveSongs(this.host.getSongs());
      this.playlists.rebuildPlaylistSongIds();
      Logger.info('CloudSync', `added ${added.length} cloud-only song(s)`);
      this.cloudCovers.enqueue(this.host.getSongs());
      if (addedWithoutCloudCover.length > 0) {
        this.covers.fetchMissingCovers(addedWithoutCloudCover).catch(() => {
        });
      }
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `restore cloud library failed: ${err.code} ${err.message}`);
    } finally {
      this.restoringCloudLibrary = false;
    }
  }

  /** 从云端 meta + file 行构建仅云端歌曲；调用方决定是否分配 id。 */
  private buildCloudOnlySong(meta: SongMetaRow, row: SongFileRow): Song {
    const cloudUpdatedAt: number = meta.updatedAt > 0 ? meta.updatedAt
      : (row.updatedAt > 0 ? row.updatedAt : Date.now());
    const song: Song = new Song();
    song.title = meta.title;
    song.artist = meta.artist;
    song.album = meta.album;
    song.durationMs = meta.durationSec * 1000;
    song.filePath = `cloud://${row.cloudPath}`;
    song.coverPath = '';
    song.addedAt = cloudUpdatedAt;
    song.folder = meta.folder.length > 0 ? meta.folder : 'Music';
    song.size = row.sizeBytes;
    song.modifiedAt = cloudUpdatedAt;
    song.contentHash = row.songKey.startsWith('v1:') ? row.songKey : meta.contentHash;
    song.cloudOnly = true;
    song.cloudPath = row.cloudPath;
    return song;
  }

  /** 接续回退：账号已登录时读取云端候选；云同步开启才先刷新云端表。 */
  async loadContinuationCandidates(): Promise<Song[]> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !AccountService.load().isLoggedIn()) {
      return [];
    }
    try {
      const ready: boolean = await cloudSyncService.init(context);
      if (!ready) {
        return [];
      }
      if (cloudSyncService.isEnabled()) {
        try {
          await cloudSyncService.syncNowAndWait(context, CONTINUATION_CLOUD_SYNC_TIMEOUT_MS);
        } catch (error) {
          const err = error as BusinessError;
          Logger.warn('Continue', `cloud sync before continuation failed: ${err.code} ${err.message}`);
        }
      }
      const metas: SongMetaRow[] = await cloudSyncService.querySongMeta();
      const files: SongFileRow[] = await cloudSyncService.querySongFiles();
      const metaByKey: Map<string, SongMetaRow> = new Map<string, SongMetaRow>();
      for (const meta of metas) {
        metaByKey.set(meta.songKey, meta);
      }
      const candidates: Song[] = [];
      for (const row of files) {
        if (row.songKey.length === 0 || row.cloudPath.length === 0) {
          continue;
        }
        const meta: SongMetaRow | undefined = metaByKey.get(row.songKey);
        if (meta === undefined) {
          continue;
        }
        candidates.push(this.buildCloudOnlySong(meta, row));
      }
      Logger.info('Continue', `cloud continuation candidates=${candidates.length}`);
      return candidates;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Continue', `load cloud candidates failed: ${err.code} ${err.message}`);
      return [];
    }
  }

  /** 把接续匹配到的云端候选落为本地 cloudOnly 条目，按 SongKey 去重。 */
  ensureContinuationSongEntry(candidate: Song): Song {
    const candidateKey: string = SongKey.of(candidate);
    const songs: Song[] = this.host.getSongs();
    for (let i = 0; i < songs.length; i++) {
      const song: Song = songs[i];
      if (SongKey.of(song) !== candidateKey) {
        continue;
      }
      if (song.cloudOnly && song.cloudPath.length === 0 && candidate.cloudPath.length > 0) {
        song.cloudPath = candidate.cloudPath;
        this.cache.saveSongs(songs);
        this.host.rebuildSongIndex();
        this.host.bumpLibraryVersion();
      }
      return song;
    }
    candidate.id = CacheService.newSongId();
    this.host.setSongs(songs.concat([candidate]));
    this.cache.saveSongs(this.host.getSongs());
    this.host.bumpLibraryVersion();
    this.host.rebuildSongIndex();
    Logger.info('Continue', `cloud candidate inserted: ${candidate.id} ${candidate.title}`);
    return candidate;
  }

  /** 可写入云端 playlists 表的本地歌单；收藏固定歌单只保存在本机。 */
  localCloudPlaylists(): Playlist[] {
    const locals: Playlist[] = [];
    const playlists: Playlist[] = this.host.getPlaylists();
    for (const playlist of playlists) {
      if (playlist.id.length > 0 && playlist.id !== FAVORITE_PLAYLIST_ID) {
        locals.push(playlist);
      }
    }
    return locals;
  }

  async pushLocalPlaylistsBeforeSync(): Promise<boolean> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !AccountService.load().isLoggedIn()) {
      return false;
    }
    const previousSyncAt: number = cloudSyncService.lastPlaylistSyncAt;
    const candidates: Playlist[] = [];
    const locals: Playlist[] = this.localCloudPlaylists();
    for (const playlist of locals) {
      if (previousSyncAt <= 0 || playlist.updatedAt >= previousSyncAt) {
        candidates.push(playlist);
      }
    }
    if (candidates.length === 0) {
      return true;
    }
    const ok: boolean = await cloudSyncService.upsertPlaylists(context, candidates, false);
    Logger.info('CloudSync', `local playlists queued before sync: ${candidates.length} ok=${ok}`);
    return ok;
  }

  async prepareLocalPlaylistsForSync(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !AccountService.load().isLoggedIn()) {
      return;
    }
    await cloudSyncService.flushPendingPlaylistDeletes(context);
    await this.pushLocalPlaylistsBeforeSync();
  }

  async pullPlaylistsFromCloud(): Promise<void> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !this.host.cloudAccountLoggedIn()) {
      return;
    }
    await this.prepareLocalPlaylistsForSync();
    const firstSync: boolean = !this.cache.getBoolean('playlistCloudMigratedV2', false);
    if (firstSync) {
      const locals: Playlist[] = this.localCloudPlaylists();
      if (locals.length > 0) {
        const pushed: boolean = await cloudSyncService.upsertPlaylists(context, locals);
        if (!pushed) {
          return;
        }
      }
      await this.playlists.pushAllPlaylistMemberships();
    }
    const previousSyncAt: number = cloudSyncService.lastPlaylistSyncAt;
    let rows: Playlist[] | undefined = await cloudSyncService.syncAndQueryPlaylists(context);
    if (rows === undefined) {
      return;
    }
    if (firstSync) {
      this.cache.putBoolean('playlistCloudMigratedV2', true);
    }
    if (rows.length === 0 && !firstSync) {
      const locals: Playlist[] = this.localCloudPlaylists();
      if (locals.length > 0) {
        const pushed: boolean = await cloudSyncService.upsertPlaylists(context, locals);
        if (!pushed) {
          return;
        }
        await this.playlists.pushAllPlaylistMemberships();
        const recovered: Playlist[] = await cloudSyncService.queryPlaylists();
        if (recovered.length === 0) {
          return;
        }
        rows = recovered;
        Logger.info('CloudSync', `restored empty cloud playlists: ${locals.length}`);
      }
    }
    this.mergeCloudPlaylists(rows, previousSyncAt);
    const memberships: PlaylistMemberRow[] = await cloudSyncService.queryPlaylistMemberships();
    await this.playlists.mergePlaylistMemberships(memberships);
  }

  async reloadPlaylistsFromCloud(): Promise<void> {
    if (!this.host.cloudAccountLoggedIn() || cloudSyncService.phase !== CloudSyncPhase.SUCCESS ||
      cloudSyncService.lastPlaylistSyncAt < cloudSyncService.lastSyncAt) {
      return;
    }
    const rows: Playlist[] = await cloudSyncService.queryPlaylists();
    this.mergeCloudPlaylists(rows, cloudSyncService.previousPlaylistSyncAt);
    const memberships: PlaylistMemberRow[] = await cloudSyncService.queryPlaylistMemberships();
    await this.playlists.mergePlaylistMemberships(memberships);
  }

  dispose(): void {
    if (this.songMetaPushTimer >= 0) {
      clearTimeout(this.songMetaPushTimer);
      this.songMetaPushTimer = -1;
    }
    if (this.cloudSyncReloadTimer >= 0) {
      clearTimeout(this.cloudSyncReloadTimer);
      this.cloudSyncReloadTimer = -1;
    }
  }

  private bumpStatus(): void {
    this.host.setCloudSyncStatusVersion(this.host.getCloudSyncStatusVersion() + 1);
    this.host.bumpLibraryVersion();
  }

  private refreshCloudFileKeys(rows: SongFileRow[]): void {
    const next: Set<string> = new Set<string>();
    let count: number = 0;
    let bytes: number = 0;
    for (const row of rows) {
      if (row.songKey.length > 0) {
        next.add(row.songKey);
        count++;
        bytes += Math.max(0, row.sizeBytes);
      }
    }
    this.cloudFileKeys = next;
    this.host.setCloudAudioCount(count);
    this.host.setCloudAudioBytes(bytes);
    const uploaded: string[] = [];
    this.cloudUploadingKeys.forEach((key: string) => {
      if (next.has(key)) {
        uploaded.push(key);
      }
    });
    for (const key of uploaded) {
      this.cloudUploadingKeys.delete(key);
    }
    this.cloudFileStatusReady = true;
    this.bumpStatus();
  }

  private async pushSongMetaAsync(context: common.UIAbilityContext, token: number,
    fullUpload: boolean): Promise<void> {
    const cloudMetas: SongMetaRow[] = await cloudSyncService.querySongMeta();
    if (token !== this.songMetaPushToken) {
      return;
    }
    this.host.mergeCloudPlayCounts(cloudMetas);
    const rows: SongMetaRow[] = this.buildSongMetaRows();
    if (token !== this.songMetaPushToken) {
      return;
    }
    cloudSyncService.queueSongMetaUpload(context, rows, fullUpload);
  }

  private async handleCloudSyncChanged(): Promise<void> {
    await this.reloadPlaylistsFromCloud().catch(() => {
    });
    await this.blocklist.reloadBlockedStatesFromCloud().catch(() => {
    });
    await this.reconcileDeletedSongsFromCloud().catch(() => {
    });
    await this.reconcileCloudAudioEntriesFromCloud().catch(() => {
    });
    await this.reloadCloudLibrary().catch(() => {
    });
  }

  private async reconcileDeletedSongsFromCloud(): Promise<void> {
    if (this.reconcilingDeletedSongs) {
      return;
    }
    if (!this.host.cloudAccountLoggedIn() || !cloudSyncService.hasTables()) {
      return;
    }
    if (cloudSyncService.phase !== CloudSyncPhase.SUCCESS || cloudSyncService.lastSyncAt <= 0) {
      return;
    }
    this.reconcilingDeletedSongs = true;
    try {
      const metas: SongMetaRow[] = await cloudSyncService.querySongMeta();
      const cloudKeys: Set<string> = new Set<string>();
      for (const meta of metas) {
        if (meta.songKey.length > 0) {
          cloudKeys.add(meta.songKey);
        }
      }
      const staleIds: string[] = [];
      const songs: Song[] = this.host.getSongs();
      for (const song of songs) {
        if (song.cloudPath.length === 0) {
          continue;
        }
        const key: string = SongKey.of(song);
        if (key.length > 0 && !cloudKeys.has(key)) {
          staleIds.push(song.id);
        }
      }
      if (staleIds.length > 0) {
        Logger.info('CloudSync', `reconcile deleted songs: ${staleIds.length}`);
        await this.libraryOps.removeSongs(staleIds);
      }
    } finally {
      this.reconcilingDeletedSongs = false;
    }
  }

  /** 其他设备清理云端音频后，移除本机没有本地文件的 cloud-only 条目。 */
  private async reconcileCloudAudioEntriesFromCloud(): Promise<void> {
    if (this.cloudAudio.isBusy() || !this.host.cloudAccountLoggedIn() || !cloudSyncService.hasTables()) {
      return;
    }
    if (cloudSyncService.phase !== CloudSyncPhase.SUCCESS || cloudSyncService.lastSyncAt <= 0) {
      return;
    }
    const files: SongFileRow[] = await cloudSyncService.querySongFiles();
    const cloudKeys: Set<string> = new Set<string>();
    for (const row of files) {
      if (row.songKey.length > 0) {
        cloudKeys.add(row.songKey);
      }
    }
    const removeIds: string[] = [];
    let changed: boolean = false;
    const songs: Song[] = this.host.getSongs();
    for (const song of songs) {
      const key: string = SongKey.of(song);
      if (key.length === 0 || cloudKeys.has(key)) {
        continue;
      }
      if (song.cloudOnly) {
        removeIds.push(song.id);
      } else if (song.cloudPath.length > 0) {
        song.cloudPath = '';
        changed = true;
      }
    }
    if (removeIds.length > 0) {
      Logger.info('CloudSync', `reconcile cloud audio entries: ${removeIds.length}`);
      await this.host.removeCloudOnlyEntries(removeIds);
    }
    if (changed) {
      this.cache.saveSongs(songs);
      this.host.rebuildSongIndex();
      this.host.bumpLibraryVersion();
    }
  }

  private mergeCloudPlaylists(rows: Playlist[], previousSyncAt: number): void {
    const cloudById: Map<string, Playlist> = new Map<string, Playlist>();
    for (let i = 0; i < rows.length; i++) {
      if (rows[i].id !== FAVORITE_PLAYLIST_ID) {
        cloudById.set(rows[i].id, rows[i]);
      }
    }
    const merged: Playlist[] = [];
    let favorite: Playlist | undefined = undefined;
    const playlists: Playlist[] = this.host.getPlaylists();
    for (let i = 0; i < playlists.length; i++) {
      if (playlists[i].id === FAVORITE_PLAYLIST_ID) {
        favorite = playlists[i];
        break;
      }
    }
    if (favorite !== undefined) {
      merged.push(favorite);
    }
    for (let i = 0; i < playlists.length; i++) {
      const local: Playlist = playlists[i];
      if (local.id === FAVORITE_PLAYLIST_ID) {
        continue;
      }
      const cloud: Playlist | undefined = cloudById.get(local.id);
      if (cloud !== undefined) {
        if (cloud.updatedAt > local.updatedAt) {
          local.name = cloud.name;
          local.updatedAt = cloud.updatedAt;
          if (local.createdAt <= 0) {
            local.createdAt = cloud.createdAt;
          }
        }
        merged.push(local);
        cloudById.delete(local.id);
      } else if (previousSyncAt <= 0 || local.updatedAt >= previousSyncAt) {
        merged.push(local);
      }
    }
    for (let i = 0; i < rows.length; i++) {
      const row: Playlist = rows[i];
      if (row.id !== FAVORITE_PLAYLIST_ID && cloudById.has(row.id)) {
        const created: Playlist = new Playlist();
        created.id = row.id;
        created.name = row.name;
        created.createdAt = row.createdAt;
        created.updatedAt = row.updatedAt;
        merged.push(created);
        cloudById.delete(row.id);
      }
    }
    const cloudKeys: Set<string> = new Set<string>();
    for (const row of rows) {
      if (row.id.length > 0 && row.id !== FAVORITE_PLAYLIST_ID) {
        cloudKeys.add(row.id);
      }
    }
    this.cloudPlaylistKeys = cloudKeys;
    this.cloudPlaylistStatusReady = true;
    this.host.setPlaylists(merged);
    this.host.bumpPlaylistVersion();
    this.cache.savePlaylists(merged);
    this.bumpStatus();
  }
}
