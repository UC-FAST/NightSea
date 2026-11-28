import { common } from '@kit.AbilityKit';
import { preferences, relationalStore } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { fileIo } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { media } from '@kit.MediaKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { DefaultCoverService } from './DefaultCoverService';
import { nightSeaDatabase } from './NightSeaDatabase';
import { SongKey } from '../common/SongKey';
import { Song } from '../model/Song';
import { SongFileRow } from '../model/SongFileRow';
import { CoverFileRow } from '../model/CoverFileRow';
import { Playlist } from '../model/Playlist';
import { PlaylistMemberRow } from '../model/PlaylistMemberRow';
import { PlayStat } from '../model/PlayStat';
import { BlockedState } from '../model/BlockedState';
import { PreferencesStore } from './cache/PreferencesStore';
import { PlayStatsRepository } from './cache/PlayStatsRepository';
import { BlockedRepository } from './cache/BlockedRepository';
import { LyricsCacheStore, LyricsSourceEntry } from './cache/LyricsCacheStore';
import { SongRepository, SongCoverPathUpdate } from './cache/SongRepository';
import { PlaylistRepository } from './cache/PlaylistRepository';
import { CloudAudioFile, CloudAudioRestoreResult, CloudAudioStore } from './cache/CloudAudioStore';
import { AudioImportStore } from './cache/AudioImportStore';
import { CoverCacheStore } from './cache/CoverCacheStore';
import { CoverMetadataStore, CoverSource } from './cache/CoverMetadataStore';
import { CoverFileStore, CloudCoverFile } from './cache/CoverFileStore';

/** 歌词来源：local = 本地同名 .lrc；api = 在线歌词源。 */
export class LyricsSource {
  type: string = '';
  /** 本地歌词为原始路径，在线歌词为源标识（netease/lrclib/qq）。 */
  detail: string = '';

  constructor(type: string = '', detail: string = '') {
    this.type = type;
    this.detail = detail;
  }
}

/**
 * 本地持久化与文件缓存。
 * - 播放列表 / 设置 / 上次曲目与进度：Preferences
 * - 歌词缓存：filesDir/lyrics/<id>.lrc + Preferences 中的索引（用于展示占用大小）
 * - 封面：filesDir/covers/<id>.png，并做内存级 PixelMap 缓存，避免列表滚动反复解码
 * - 音频：导入时复制到 distributedFilesDir/music，避免 picker 临时授权失效导致重启后无法播放
 */
export class CacheService {
  private static readonly instance: CacheService = new CacheService();
  /** 本地歌词文本上限：正常 .lrc 远小于该值，避免异常文件占用内存。 */
  private static readonly MAX_LOCAL_TEXT_BYTES: number = 4 * 1024 * 1024;
  static getInstance(): CacheService {
    return CacheService.instance;
  }

  private prefs: preferences.Preferences | undefined = undefined;
  private prefsStore: PreferencesStore = new PreferencesStore();
  private songRepo: SongRepository = new SongRepository(this.prefsStore);
  private playlistRepo: PlaylistRepository = new PlaylistRepository(this.prefsStore);
  private cloudAudioStore: CloudAudioStore = new CloudAudioStore();
  private audioImportStore: AudioImportStore = new AudioImportStore(
    () => this.musicDir,
    (id: string, pixelMap: image.PixelMap) => this.saveCover(id, pixelMap),
    (id: string, content: string, sourceType: string, sourceDetail: string) =>
      this.saveLyrics(id, content, sourceType, sourceDetail));
  private statsRepo: PlayStatsRepository | undefined = undefined;
  private blockedRepo: BlockedRepository | undefined = undefined;
  private lyricsStore: LyricsCacheStore | undefined = undefined;
  private coverMetadataStore: CoverMetadataStore = new CoverMetadataStore(this.prefsStore);
  private context: common.UIAbilityContext | undefined = undefined;
  /** 音频统一存放到分布式文件目录。 */
  private musicDir: string = '';
  private coverDir: string = '';
  private lyricsDir: string = '';
  private coverCacheStore: CoverCacheStore = new CoverCacheStore();
  private coverFileStore: CoverFileStore = new CoverFileStore(this.coverCacheStore, this.coverMetadataStore);
  /** 核心数据已迁移到 RDB 并可用；false 时回退到 Preferences。 */
  private rdbReady: boolean = false;

  /** 注册歌曲库保存回调（用于触发云端元数据上传）。 */
  setSongsChangedListener(listener: (() => void) | undefined): void {
    this.songRepo.setSongsChangedListener(listener);
  }

  didSongsLoadFail(): boolean {
    return this.songRepo.didLoadFail();
  }

  didPlaylistsLoadFail(): boolean {
    return this.playlistRepo.didLoadFail();
  }

  didPlayStatsLoadFail(): boolean {
    return this.statsRepo !== undefined ? this.statsRepo.didLoadFail() : true;
  }

  init(context: common.UIAbilityContext): void {
    if (this.context !== undefined && this.prefs !== undefined) {
      return;
    }
    this.context = context;
    if (this.prefs === undefined) {
      const options: preferences.Options = { name: 'music_player' };
      try {
        this.prefs = preferences.getPreferencesSync(context, options);
      } catch (err) {
        Logger.warn('Cache', `preferences init failed: ${(err as BusinessError).message}`);
      }
    }
    this.musicDir = `${context.distributedFilesDir}/music`;
    this.coverDir = `${context.filesDir}/covers`;
    this.coverFileStore.initDir(this.coverDir);
    this.lyricsDir = `${context.filesDir}/lyrics`;
    this.cloudAudioStore.initDirs(`${context.cacheDir}/cloud_audio`, `${context.filesDir}/cloud_library`);
    this.prefsStore.setPreferences(this.prefs);
    this.songRepo.setRdbReady(false);
    this.playlistRepo.setRdbReady(false);
    this.statsRepo = new PlayStatsRepository(this.prefsStore, false);
    this.blockedRepo = new BlockedRepository(this.prefsStore, false);
    this.lyricsStore = new LyricsCacheStore(this.prefsStore, this.lyricsDir);
    this.initRdbAndMigrate(context);
    this.songRepo.setRdbReady(this.rdbReady);
    this.playlistRepo.setRdbReady(this.rdbReady);
    if (this.statsRepo !== undefined) {
      this.statsRepo.setRdbReady(this.rdbReady);
    }
    if (this.blockedRepo !== undefined) {
      this.blockedRepo.setRdbReady(this.rdbReady);
    }
    this.ensureDir(this.musicDir);
    this.ensureDir(this.coverDir);
    this.ensureDir(this.lyricsDir);
    if (this.lyricsStore !== undefined) {
      this.lyricsStore.load();
    }
    this.coverMetadataStore.init();
    // 默认封面完全由代码生成；延后到启动流程之后，避免绘制/编码阻塞首屏。
    setTimeout(() => {
      DefaultCoverService.getInstance().ensurePngFile(context)
        .then((path: string) => {
          if (path.length === 0) {
            Logger.warn('Cache', 'default cover generation failed');
          }
        })
        .catch((err: BusinessError) => {
          Logger.warn('Cache', `default cover generation failed: ${err.message}`);
        });
    }, 0);
  }

  private initRdbAndMigrate(context: common.UIAbilityContext): void {
    const opened: boolean = nightSeaDatabase.init(context);
    if (!opened || this.prefs === undefined) {
      this.rdbReady = false;
      return;
    }
    const migrated: number = this.prefsGet('libraryRdbMigrated', 0) as number;
    if (migrated === 1) {
      this.rdbReady = true;
      return;
    }
    this.rdbReady = this.migrateLegacyData();
  }

  /**
   * 一次性把核心数据从 Preferences 迁移到 nightsea.db。
   * 任一步失败都回滚并保留旧键，本次启动继续使用 Preferences。
   */
  private migrateLegacyData(): boolean {
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    const prefs: preferences.Preferences | undefined = this.prefs;
    if (store === undefined || prefs === undefined) {
      return false;
    }
    const songs: Song[] = this.loadSongsFromPrefs();
    const playlists: Playlist[] = this.loadPlaylistsFromPrefs();
    const stats: PlayStat[] = this.loadPlayStatsFromPrefs();
    const states: BlockedState[] = this.loadBlockedStatesFromPrefs();
    if (this.didSongsLoadFail() || this.didPlaylistsLoadFail() || this.didPlayStatsLoadFail()) {
      Logger.warn('Cache', 'RDB migration aborted: legacy data parse failed');
      return false;
    }
    const blockedIds: string[] = [];
    const idsRaw: string = this.prefsGet('blockedIds', '') as string;
    if (idsRaw.length > 0) {
      try {
        const parsed: Object = JSON.parse(idsRaw);
        if (!Array.isArray(parsed)) {
          Logger.warn('Cache', 'RDB migration aborted: blockedIds invalid');
          return false;
        }
        const list: string[] = parsed as string[];
        for (let i = 0; i < list.length; i++) {
          if (typeof list[i] === 'string' && list[i].length > 0) {
            blockedIds.push(list[i]);
          }
        }
      } catch (err) {
        Logger.warn('Cache', 'RDB migration aborted: blockedIds parse failed');
        return false;
      }
    }
    try {
      store.beginTransaction();
      store.executeSync('DELETE FROM songs');
      store.executeSync('DELETE FROM library_playlists');
      store.executeSync('DELETE FROM play_stats');
      store.executeSync('DELETE FROM blocked_states');
      store.executeSync('DELETE FROM blocked_ids');
      if (songs.length > 0) {
        const rows: relationalStore.ValuesBucket[] = [];
        for (const song of songs) {
          const values: relationalStore.ValuesBucket = {
            'id': song.id,
            'title': song.title,
            'artist': song.artist,
            'album': song.album,
            'durationMs': song.durationMs,
            'filePath': song.filePath,
            'coverPath': song.coverPath,
            'addedAt': song.addedAt,
            'sourceFolder': song.sourceFolder,
            'sourcePath': song.sourcePath,
            'folder': song.folder,
            'size': song.size,
            'modifiedAt': song.modifiedAt,
            'contentHash': song.contentHash,
            'loudnessGainDb': song.loudnessGainDb,
            'loudnessReady': song.loudnessReady ? 1 : 0,
            'loudnessSource': song.loudnessSource,
            'cloudOnly': song.cloudOnly ? 1 : 0,
            'cloudPath': song.cloudPath
          };
          rows.push(values);
        }
        const inserted: number = store.batchInsertSync('songs', rows);
        if (inserted !== songs.length) {
          throw new Error(`songs insert mismatch ${inserted}/${songs.length}`);
        }
      }
      if (playlists.length > 0) {
        const rows: relationalStore.ValuesBucket[] = [];
        for (const playlist of playlists) {
          const values: relationalStore.ValuesBucket = {
            'id': playlist.id,
            'name': playlist.name,
            'songIdsJson': JSON.stringify(playlist.songIds),
            'createdAt': playlist.createdAt,
            'updatedAt': playlist.updatedAt
          };
          rows.push(values);
        }
        const inserted: number = store.batchInsertSync('library_playlists', rows);
        if (inserted !== playlists.length) {
          throw new Error(`playlists insert mismatch ${inserted}/${playlists.length}`);
        }
      }
      if (stats.length > 0) {
        const rows: relationalStore.ValuesBucket[] = [];
        for (const stat of stats) {
          const values: relationalStore.ValuesBucket = {
            'id': stat.id,
            'lastPlayedAt': stat.lastPlayedAt,
            'count': stat.count
          };
          rows.push(values);
        }
        const inserted: number = store.batchInsertSync('play_stats', rows);
        if (inserted !== stats.length) {
          throw new Error(`playStats insert mismatch ${inserted}/${stats.length}`);
        }
      }
      if (states.length > 0) {
        const rows: relationalStore.ValuesBucket[] = [];
        for (const state of states) {
          const values: relationalStore.ValuesBucket = {
            'songKey': state.songKey,
            'title': state.title,
            'artist': state.artist,
            'album': state.album,
            'durationSec': state.durationSec,
            'blocked': state.blocked ? 1 : 0,
            'updatedAt': state.updatedAt
          };
          rows.push(values);
        }
        const inserted: number = store.batchInsertSync('blocked_states', rows);
        if (inserted !== states.length) {
          throw new Error(`blockedStates insert mismatch ${inserted}/${states.length}`);
        }
      }
      if (blockedIds.length > 0) {
        const rows: relationalStore.ValuesBucket[] = [];
        for (const id of blockedIds) {
          const values: relationalStore.ValuesBucket = { 'songKey': id };
          rows.push(values);
        }
        const inserted: number = store.batchInsertSync('blocked_ids', rows);
        if (inserted !== blockedIds.length) {
          throw new Error(`blockedIds insert mismatch ${inserted}/${blockedIds.length}`);
        }
      }
      store.commit();
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('Cache', 'RDB migration rollback failed');
      }
      const err = error as BusinessError;
      Logger.warn('Cache', `RDB migration failed: ${err.code} ${err.message}`);
      return false;
    }
    try {
      prefs.putSync('libraryRdbMigrated', 1);
      prefs.flushSync();
      prefs.deleteSync('songs');
      prefs.deleteSync('playlists');
      prefs.deleteSync('playStats');
      prefs.deleteSync('blockedStates');
      prefs.deleteSync('blockedIds');
      prefs.flushSync();
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cache', `cleanup legacy prefs failed: ${err.code} ${err.message}`);
    }
    Logger.info('Cache',
      `RDB migration done songs=${songs.length} playlists=${playlists.length} ` +
        `stats=${stats.length} blocked=${states.length} ids=${blockedIds.length}`);
    return true;
  }

  /** 损坏数据只备份一次，避免后续启动把原始内容覆盖掉。 */
  private backupCorruptValue(key: string, raw: string): void {
    this.prefsStore.backupCorruptValue(key, raw);
  }

  private prefsGet(key: string, defValue: preferences.ValueType): preferences.ValueType {
    return this.prefsStore.get(key, defValue);
  }

  private prefsPut(key: string, value: preferences.ValueType): void {
    this.prefsStore.put(key, value);
  }

  /** 退出前尽力刷新，避免最后一次写入仍在异步队列中。 */
  async flush(): Promise<void> {
    const prefs: preferences.Preferences | undefined = this.prefs;
    if (prefs === undefined) {
      return;
    }
    this.coverMetadataStore.flush();
    try {
      await prefs.flush();
    } catch (err) {
      Logger.warn('Cache', `preferences flush failed: ${(err as BusinessError).message}`);
    }
  }
  private ensureDir(path: string): void {
    try {
      if (!fileIo.accessSync(path)) {
        fileIo.mkdirSync(path, true);
      }
    } catch (err) {
      Logger.error('Cache', `mkdir failed: ${(err as BusinessError).message}`);
    }
  }

  // ---------------- 歌曲库 ----------------

  loadSongsFromPrefs(): Song[] {
    return this.songRepo.loadFromPrefs();
  }

  saveSongsToPrefs(songs: Song[]): void {
    this.songRepo.saveToPrefs(songs);
  }

  loadSongs(): Song[] {
    return this.songRepo.load();
  }

  saveSongs(songs: Song[]): void {
    this.songRepo.save(songs);
  }

  updateSongCoverPaths(updates: SongCoverPathUpdate[]): boolean {
    return this.songRepo.updateCoverPaths(updates);
  }

  updateSongLoudness(id: string, gainDb: number, ready: boolean, source: string): boolean {
    return this.songRepo.updateLoudness(id, gainDb, ready, source);
  }

  // ---------------- 自建歌单 ----------------

  loadPlaylists(): Playlist[] {
    return this.playlistRepo.load();
  }

  savePlaylists(playlists: Playlist[]): void {
    this.playlistRepo.save(playlists);
  }

  loadPlaylistMemberships(): PlaylistMemberRow[] {
    return this.playlistRepo.loadMemberships();
  }

  upsertPlaylistMemberships(rows: PlaylistMemberRow[]): void {
    this.playlistRepo.upsertMemberships(rows);
  }

  deletePlaylistMemberships(playlistId: string): void {
    this.playlistRepo.deleteMemberships(playlistId);
  }

  // ---------------- 播放统计 ----------------

  loadPlayStats(): PlayStat[] {
    return this.statsRepo !== undefined ? this.statsRepo.load() : [];
  }

  savePlayStats(stats: PlayStat[]): void {
    if (this.statsRepo !== undefined) {
      this.statsRepo.save(stats);
    }
  }

  /** 单行写入播放统计；RDB 不可用时返回 false，由调用方回退到整表保存。 */
  savePlayStat(stat: PlayStat): boolean {
    return this.statsRepo !== undefined ? this.statsRepo.saveOne(stat) : false;
  }

  loadBlockedStates(): BlockedState[] {
    return this.blockedRepo !== undefined ? this.blockedRepo.loadStates() : [];
  }

  saveBlockedStates(states: BlockedState[]): void {
    if (this.blockedRepo !== undefined) {
      this.blockedRepo.saveStates(states);
    }
  }

  loadBlockedIds(): string[] {
    return this.blockedRepo !== undefined ? this.blockedRepo.loadIds() : [];
  }

  saveBlockedIds(ids: string[]): void {
    if (this.blockedRepo !== undefined) {
      this.blockedRepo.saveIds(ids);
    }
  }

  private loadBlockedIdsFromPrefs(): string[] {
    return this.blockedRepo !== undefined ? this.blockedRepo.loadIdsFromPrefs() : [];
  }

  private saveBlockedIdsToPrefs(ids: string[]): void {
    if (this.blockedRepo !== undefined) {
      this.blockedRepo.saveIdsToPrefs(ids);
    }
  }

  private closeResultSet(resultSet: relationalStore.ResultSet | undefined): void {
    if (resultSet === undefined) {
      return;
    }
    try {
      resultSet.close();
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cache', `close result set failed: ${err.code} ${err.message}`);
    }
  }

  private safeRollback(store: relationalStore.RdbStore): void {
    try {
      store.rollBack();
    } catch (error) {
      Logger.warn('Cache', 'RDB rollback failed');
    }
  }

  /** 沙箱文件是否仍存在，用于启动时检测被外部删除的音频。 */
  hasFile(path: string): boolean {
    return this.fileExists(path);
  }

  // ---------------- 播放统计（迁移兼容入口） ----------------

  loadPlayStatsFromPrefs(): PlayStat[] {
    return this.statsRepo !== undefined ? this.statsRepo.loadFromPrefs() : [];
  }

  savePlayStatsToPrefs(stats: PlayStat[]): void {
    if (this.statsRepo !== undefined) {
      this.statsRepo.saveToPrefs(stats);
    }
  }

  // ---------------- 屏蔽名单（迁移兼容入口） ----------------

  loadBlockedStatesFromPrefs(): BlockedState[] {
    return this.blockedRepo !== undefined ? this.blockedRepo.loadStatesFromPrefs() : [];
  }

  saveBlockedStatesToPrefs(states: BlockedState[]): void {
    if (this.blockedRepo !== undefined) {
      this.blockedRepo.saveStatesToPrefs(states);
    }
  }

  // ---------------- 自建歌单（迁移兼容入口） ----------------

  loadPlaylistsFromPrefs(): Playlist[] {
    return this.playlistRepo.loadFromPrefs();
  }

  savePlaylistsToPrefs(playlists: Playlist[]): void {
    this.playlistRepo.saveToPrefs(playlists);
  }

  /** 删除歌曲对应的沙箱音频、封面、歌词与歌词索引。共享封面仅在无其他歌曲引用时删除。 */
  deleteSong(song: Song, songsInUse: Song[] = []): void {
    this.removeFile(song.filePath);
    this.removeCoverIfUnused(song.coverPath, song.id, songsInUse);
    this.deleteLyrics(song.id);
    this.clearCoverMissed(song.id);
    this.coverMetadataStore.removeSource(song.id);
  }

  /** 封面文件只有不再被任何剩余歌曲引用时才删除，并同步清理内存缓存。 */
  private removeCoverIfUnused(path: string, exceptSongId: string, songsInUse: Song[]): void {
    if (path.length === 0) {
      return;
    }
    for (let i = 0; i < songsInUse.length; i++) {
      if (songsInUse[i].id !== exceptSongId && songsInUse[i].coverPath === path) {
        return;
      }
    }
    this.removeFile(path);
    this.coverCacheStore.deleteByPath(path);
  }

  private removeFile(path: string): void {
    if (path.length === 0) {
      return;
    }
    try {
      if (fileIo.accessSync(path)) {
        fileIo.unlinkSync(path);
      }
    } catch (err) {
      Logger.warn('Cache', `remove file failed: ${(err as BusinessError).message}`);
    }
  }

  private removeLyricsIndex(id: string): void {
    if (this.lyricsStore !== undefined) {
      this.lyricsStore.removeIndex(id);
    }
  }

  // ---------------- 设置 ----------------

  getString(key: string, defValue: string): string {
    if (this.prefs === undefined) {
      return defValue;
    }
    return this.prefsGet(key, defValue) as string;
  }

  getNumber(key: string, defValue: number): number {
    if (this.prefs === undefined) {
      return defValue;
    }
    return this.prefsGet(key, defValue) as number;
  }

  getBoolean(key: string, defValue: boolean): boolean {
    if (this.prefs === undefined) {
      return defValue;
    }
    return this.prefsGet(key, defValue) as boolean;
  }

  putString(key: string, value: string): void {
    if (this.prefs === undefined) {
      return;
    }
    this.prefsPut(key, value);
  }

  putNumber(key: string, value: number): void {
    if (this.prefs === undefined) {
      return;
    }
    this.prefsPut(key, value);
  }

  putBoolean(key: string, value: boolean): void {
    if (this.prefs === undefined) {
      return;
    }
    this.prefsPut(key, value);
  }

  // ---------------- 歌词缓存 ----------------

  loadLyrics(id: string): string {
    return this.lyricsStore !== undefined ? this.lyricsStore.loadLyrics(id) : '';
  }

  saveLyrics(id: string, content: string, sourceType: string = '', sourceDetail: string = ''): boolean {
    return this.lyricsStore !== undefined
      ? this.lyricsStore.saveLyrics(id, content, sourceType, sourceDetail) : false;
  }

  /** 删除单曲歌词文件、索引记录与「暂无歌词」标记。 */
  deleteLyrics(id: string): void {
    if (this.lyricsStore !== undefined) {
      this.lyricsStore.deleteForSong(id);
    }
  }

  /** 歌曲是否已有缓存歌词（不区分来源）。 */
  hasLyrics(id: string): boolean {
    return this.lyricsStore !== undefined ? this.lyricsStore.hasLyrics(id) : false;
  }

  /** 是否已有缓存歌词（走内存索引，不读文件）。 */
  hasCachedLyrics(id: string): boolean {
    return this.lyricsStore !== undefined ? this.lyricsStore.hasCached(id) : false;
  }

  /** 记录一次歌词搜索已完成但没有结果。 */
  markLyricsMissed(id: string): void {
    if (this.lyricsStore !== undefined) {
      this.lyricsStore.markMissed(id);
    }
  }

  /** 歌词已写入缓存（API/本地），清除「暂无歌词」标记。 */
  clearLyricsMissed(id: string): void {
    if (this.lyricsStore !== undefined) {
      this.lyricsStore.clearMissed(id);
    }
  }

  isLyricsMissed(id: string): boolean {
    return this.lyricsStore !== undefined ? this.lyricsStore.isMissed(id) : false;
  }

  clearLyricsMisses(): void {
    if (this.lyricsStore !== undefined) {
      this.lyricsStore.clearMisses();
    }
  }


  markCoverMissed(id: string): void {
    this.coverMetadataStore.markMissed(id);
  }

  clearCoverMissed(id: string): void {
    this.coverMetadataStore.clearMissed(id);
  }

  isCoverMissed(id: string): boolean {
    return this.coverMetadataStore.isMissed(id);
  }

  clearCoverMisses(): void {
    this.coverMetadataStore.clearMisses();
  }

  /** 读取歌词来源。 */
  getLyricsSource(id: string): LyricsSource {
    const entry: LyricsSourceEntry | undefined = this.lyricsStore !== undefined
      ? this.lyricsStore.getSource(id) : undefined;
    return entry !== undefined ? new LyricsSource(entry.type, entry.detail) : new LyricsSource();
  }

  /** 读取单曲在线歌词来源偏好；未设置返回空串。 */
  getLyricsSourcePreference(songKey: string): string {
    return this.lyricsStore !== undefined ? this.lyricsStore.getSourcePreference(songKey) : '';
  }

  /** 手动选择在线歌词源：记录偏好，下次播放该曲时优先使用。 */
  setLyricsSourcePreference(songKey: string, source: string): boolean {
    return this.lyricsStore !== undefined ? this.lyricsStore.setSourcePreference(songKey, source) : false;
  }

  getLyricsCacheSize(): number {
    return this.lyricsStore !== undefined ? this.lyricsStore.getCacheSize() : 0;
  }

  clearLyrics(): number {
    return this.lyricsStore !== undefined ? this.lyricsStore.clearAll() : 0;
  }

  // ---------------- 封面 ----------------

  getCachedCover(path: string, preferredSize: number = 0): image.PixelMap | undefined {
    return this.coverCacheStore.getCachedCover(path, preferredSize);
  }

  async loadCover(path: string, size: number = 0): Promise<image.PixelMap | undefined> {
    return this.coverCacheStore.loadCover(path, size);
  }

  async loadDefaultArtwork(): Promise<image.PixelMap | undefined> {
    return this.coverCacheStore.loadDefaultArtwork();
  }

  private async saveCover(id: string, pixelMap: image.PixelMap): Promise<string> {
    return this.coverFileStore.saveCover(id, pixelMap);
  }

  // ---------------- 云音频文件 ----------------

  removeCloudAudioCopy(song: Song): void {
    this.cloudAudioStore.removeCloudAudioCopy(song);
  }

  removeLocalAudioFile(song: Song): void {
    this.cloudAudioStore.removeLocalAudioFile(song);
  }

  removeCloudLibraryAudioCopy(context: common.UIAbilityContext, songId: string,
    fileName: string): boolean {
    return this.cloudAudioStore.removeCloudLibraryAudioCopy(context, songId, fileName);
  }

  removeLegacyCloudAudioCopy(context: common.UIAbilityContext, song: Song): boolean {
    return this.cloudAudioStore.removeLegacyCloudAudioCopy(context, song);
  }

  removeCloudFile(context: common.UIAbilityContext, cloudPath: string): void {
    this.cloudAudioStore.removeCloudFile(context, cloudPath);
  }

  async prepareCloudAudioFile(context: common.UIAbilityContext,
    song: Song): Promise<CloudAudioFile | undefined> {
    return this.cloudAudioStore.prepareCloudAudioFile(context, song);
  }

  async restoreCloudAudio(context: common.UIAbilityContext, songId: string,
    row: SongFileRow): Promise<CloudAudioRestoreResult> {
    return this.cloudAudioStore.restoreCloudAudio(context, songId, row);
  }

  async saveCoverFromData(id: string, data: ArrayBuffer, sourceType: string = '',
    sourceDetail: string = ''): Promise<string> {
    return this.coverFileStore.saveCoverFromData(id, data, sourceType, sourceDetail);
  }

  resolveCoverPath(song: Song): string {
    return this.coverFileStore.resolveCoverPath(song);
  }

  async prepareCloudCoverFile(context: common.UIAbilityContext,
    song: Song): Promise<CloudCoverFile | undefined> {
    return this.coverFileStore.prepareCloudCoverFile(context, song);
  }

  async restoreCloudCoverFile(context: common.UIAbilityContext, songId: string,
    row: CoverFileRow): Promise<string> {
    return this.coverFileStore.restoreCloudCoverFile(context, songId, row);
  }

  removeCoverFile(path: string): void {
    this.coverFileStore.removeCoverFile(path);
  }

  async extractEmbeddedCover(filePath: string, id: string): Promise<string> {
    return this.coverFileStore.extractEmbeddedCover(filePath, id);
  }

  getCoverCacheSize(): number {
    return this.coverFileStore.getCoverCacheSize();
  }

  clearCovers(): number {
    return this.coverFileStore.clearCovers();
  }

  clearAll(): number {
    return this.clearLyrics() + this.clearCovers();
  }

  getCoverSource(id: string): CoverSource {
    return this.coverMetadataStore.getSource(id);
  }

  setCoverSource(id: string, sourceType: string, sourceDetail: string): void {
    this.coverMetadataStore.setSource(id, sourceType, sourceDetail);
  }

  flushCoverSources(): void {
    this.coverMetadataStore.flushSources();
  }

  // ---------------- 导入 ----------------

  async importAudio(uri: string, id: string): Promise<Song | undefined> {
    return this.audioImportStore.importAudio(uri, id);
  }

  async importAudioFromFolder(uri: string, id: string, folderName: string,
    sourceFolder: string, sourceSize: number = 0, sourceModifiedAt: number = 0): Promise<Song | undefined> {
    return this.audioImportStore.importAudioFromFolder(uri, id, folderName,
      sourceFolder, sourceSize, sourceModifiedAt);
  }

  async refreshAudioFromFolder(uri: string, existing: Song, folderName: string,
    sourceFolder: string, sourceSize: number, sourceModifiedAt: number): Promise<Song | undefined> {
    return this.audioImportStore.refreshAudioFromFolder(uri, existing, folderName,
      sourceFolder, sourceSize, sourceModifiedAt);
  }

  async refreshMovedMetadata(uri: string, song: Song, previousSourcePath: string): Promise<boolean> {
    return this.audioImportStore.refreshMovedMetadata(uri, song, previousSourcePath);
  }

  importLyricsFromUri(uri: string, id: string): boolean {
    return this.audioImportStore.importLyricsFromUri(uri, id);
  }

  private fileExists(path: string): boolean {
    if (path.length === 0) {
      return false;
    }
    try {
      return fileIo.accessSync(path);
    } catch (err) {
      return false;
    }
  }


  /** FNV-1a 字节 hash，用于相同封面内容去重；带长度进一步降低碰撞概率。 */
  static hashBytes(data: ArrayBuffer): string {
    const bytes: Uint8Array = new Uint8Array(data);
    let value: number = 0x811c9dc5;
    for (let i = 0; i < bytes.length; i++) {
      value = value ^ bytes[i];
      value = Math.imul(value, 0x01000193) >>> 0;
    }
    return `${value.toString(16)}_${bytes.length.toString(16)}`;
  }

  /** FNV-1a，用于需要稳定短键的旧逻辑；歌曲主键已改用 UUID。 */
  static hash(text: string): string {
    let value: number = 0x811c9dc5;
    for (let i = 0; i < text.length; i++) {
      value = value ^ text.charCodeAt(i);
      value = Math.imul(value, 0x01000193) >>> 0;
    }
    return `${value.toString(16)}_${text.length.toString(16)}`;
  }

  /** 生成新的 UUID 主键（歌曲、歌单、设备标识等）。 */
  static newUuid(): string {
    return util.generateRandomUUID();
  }

  /** 判断 ID 是否为 UUID 格式；旧版歌曲 ID 为路径哈希，不含连字符。 */
  static isUuid(id: string): boolean {
    return id.length === 36 && id.charAt(8) === '-' && id.charAt(13) === '-' &&
      id.charAt(18) === '-' && id.charAt(23) === '-';
  }

  /** 生成新的歌曲主键：仅本机使用；跨设备匹配请使用 contentHash。 */
  static newSongId(): string {
    return CacheService.newUuid();
  }

  /** 同步刷新 Preferences，迁移等一次性写入后调用，降低中断丢写风险。 */
  flushSync(): void {
    const prefs: preferences.Preferences | undefined = this.prefs;
    if (prefs === undefined) {
      return;
    }
    try {
      prefs.flushSync();
    } catch (err) {
      Logger.warn('Cache', `preferences flushSync failed: ${(err as BusinessError).message}`);
    }
  }

}
