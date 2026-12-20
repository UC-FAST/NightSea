import { common } from '@kit.AbilityKit';
import { preferences, relationalStore } from '@kit.ArkData';
import { image } from '@kit.ImageKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { DefaultCoverService } from './DefaultCoverService';
import { nightSeaDatabase } from './NightSeaDatabase';
import { isCoverStillReferenced } from '../common/CoverReference';
import { ensureDir, removeFile } from '../common/FileUtil';
import { Song } from '../model/Song';
import { Playlist } from '../model/Playlist';
import { PlayStat } from '../model/PlayStat';
import { BlockedState } from '../model/BlockedState';
import { setCoverAccess } from '../common/CoverAccess';
import { setPreferenceAccess } from '../common/PreferenceAccess';
import { LibraryLoadStatus } from './storage/LibraryLoadStatus';
import { PreferencesStore } from './storage/PreferencesStore';
import { PlayStatsRepository } from './storage/PlayStatsRepository';
import { BlockedRepository } from './storage/BlockedRepository';
import { LyricsCacheStore } from './storage/LyricsCacheStore';
import { SongRepository } from './storage/SongRepository';
import { PlaylistRepository } from './storage/PlaylistRepository';
import { CloudAudioStore } from './storage/CloudAudioStore';
import { AudioImporter } from './storage/AudioImporter';
import { CoverCacheStore } from './storage/CoverCacheStore';
import { CoverMetadataStore } from './storage/CoverMetadataStore';
import { CoverFileStore } from './storage/CoverFileStore';
import { LyricsSource } from './storage/LyricsSource';
import { SettingsAccess } from '../common/SettingsAccess';
import { generateSongId, generateUuid, isUuidFormat } from '../common/IdUtil';
import { LibraryDataAccess, LibraryStorageLifecycle } from './storage/LibraryDataAccess';
import { LibraryStorageAccess } from './storage/LibraryStorageAccess';
import { LyricsCacheAccessImpl } from './storage/LyricsCacheAccessImpl';
import { CoverCacheAccessImpl } from './storage/CoverCacheAccessImpl';
import { AudioFileAccess } from './storage/AudioFileAccess';

/** 歌词来源类型已移至 storage/LyricsSource；此处重新导出以保持既有导入路径。 */
export { LyricsSource };

/**
 * 本地持久化与文件缓存。
 * - 播放列表 / 设置 / 上次曲目与进度：Preferences
 * - 歌词缓存：filesDir/lyrics/<id>.lrc + Preferences 中的索引（用于展示占用大小）
 * - 封面：filesDir/covers/<id>.png，并做内存级 PixelMap 缓存，避免列表滚动反复解码
 * - 音频：新导入优先直接引用源文件；历史歌曲保留 distributedFilesDir/music 副本
 */
export class LibraryStorageService implements SettingsAccess, LibraryStorageLifecycle {
  private static readonly instance: LibraryStorageService = new LibraryStorageService();
  static getInstance(): LibraryStorageService {
    return LibraryStorageService.instance;
  }

  private prefs: preferences.Preferences | undefined = undefined;
  private prefsStore: PreferencesStore = new PreferencesStore();
  private songRepo: SongRepository = new SongRepository(this.prefsStore);
  private playlistRepo: PlaylistRepository = new PlaylistRepository(this.prefsStore);
  private cloudAudioStore: CloudAudioStore = new CloudAudioStore();
  private audioImporter: AudioImporter = new AudioImporter(
    () => this.musicDir,
    (id: string, pixelMap: image.PixelMap) => this.coverFileStore.saveCover(id, pixelMap),
    (id: string, content: string, sourceType: string, sourceDetail: string) =>
      this.lyricsStore !== undefined
        ? this.lyricsStore.saveLyrics(id, content, sourceType, sourceDetail) : false);
  private statsRepo: PlayStatsRepository | undefined = undefined;
  private blockedRepo: BlockedRepository | undefined = undefined;
  private lyricsStore: LyricsCacheStore | undefined = undefined;
  private coverMetadataStore: CoverMetadataStore = new CoverMetadataStore(this.prefsStore);
  private context: common.UIAbilityContext | undefined = undefined;
  /** 音频统一存放到分布式文件目录。 */
  private musicDir: string = '';
  private cloudLibraryAudioDir: string = '';
  private legacyCloudAudioDir: string = '';
  private coverDir: string = '';
  private lyricsDir: string = '';
  private coverCacheStore: CoverCacheStore = new CoverCacheStore();
  private coverFileStore: CoverFileStore = new CoverFileStore(this.coverCacheStore, this.coverMetadataStore);
  /** 核心数据已迁移到 RDB 并可用；false 时回退到 Preferences。 */
  private rdbReady: boolean = false;
  /** 领域访问集合：控制器按窄接口从这里取用。 */
  readonly data: LibraryDataAccess;
  private libraryAccess: LibraryStorageAccess;
  private lyricsAccessImpl: LyricsCacheAccessImpl;
  private coverAccessImpl: CoverCacheAccessImpl;
  private audioFileAccess: AudioFileAccess;

  constructor() {
    this.lyricsAccessImpl = new LyricsCacheAccessImpl(() => this.lyricsStore);
    this.coverAccessImpl = new CoverCacheAccessImpl(this.coverCacheStore, this.coverFileStore,
      this.coverMetadataStore);
    this.audioFileAccess = new AudioFileAccess(this.cloudAudioStore, () => this.audioImporter);
    this.libraryAccess = new LibraryStorageAccess(
      () => this.songRepo,
      () => this.playlistRepo,
      () => this.statsRepo,
      () => this.blockedRepo,
      () => this.musicDir,
      () => this.cloudLibraryAudioDir,
      () => this.legacyCloudAudioDir,
      (path: string, exceptSongId: string, songsInUse: Song[]): void => {
        this.removeCoverIfUnused(path, exceptSongId, songsInUse);
      },
      (id: string): void => {
        this.lyricsAccessImpl.deleteLyrics(id);
      },
      (id: string): void => {
        this.coverAccessImpl.clearCoverMissed(id);
      },
      (id: string): void => {
        this.coverMetadataStore.removeSource(id);
      });
    this.data = new LibraryDataAccess(this.libraryAccess, this.libraryAccess, this.libraryAccess,
      this.libraryAccess, this.libraryAccess, this.lyricsAccessImpl, this.coverAccessImpl,
      this.audioFileAccess, this.audioFileAccess);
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
        Logger.warn('Storage', `preferences init failed: ${(err as BusinessError).message}`);
      }
    }
    this.musicDir = `${context.distributedFilesDir}/music`;
    this.cloudLibraryAudioDir = `${context.filesDir}/cloud_library`;
    this.legacyCloudAudioDir = `${context.cacheDir}/cloud_audio`;
    this.coverDir = `${context.filesDir}/covers`;
    this.coverFileStore.initDir(this.coverDir);
    this.lyricsDir = `${context.filesDir}/lyrics`;
    this.cloudAudioStore.initDirs(`${context.cacheDir}/cloud_audio`, `${context.filesDir}/cloud_library`);
    this.prefsStore.setPreferences(this.prefs);
    setCoverAccess(this.data.cover);
    setPreferenceAccess(this);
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
    ensureDir(this.musicDir);
    ensureDir(this.coverDir);
    ensureDir(this.lyricsDir);
    if (this.lyricsStore !== undefined) {
      this.lyricsStore.load();
    }
    this.coverMetadataStore.init();
    // 默认封面完全由代码生成；延后到启动流程之后，避免绘制/编码阻塞首屏。
    setTimeout(() => {
      DefaultCoverService.getInstance().ensurePngFile(context)
        .then((path: string) => {
          if (path.length === 0) {
            Logger.warn('Storage', 'default cover generation failed');
          }
        })
        .catch((err: BusinessError) => {
          Logger.warn('Storage', `default cover generation failed: ${err.message}`);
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
    const songs: Song[] = this.libraryAccess.loadSongsFromPrefs();
    const playlists: Playlist[] = this.libraryAccess.loadPlaylistsFromPrefs();
    const stats: PlayStat[] = this.libraryAccess.loadPlayStatsFromPrefs();
    const states: BlockedState[] = this.libraryAccess.loadBlockedStatesFromPrefs();
    const status: LibraryLoadStatus = this.libraryAccess.getLoadStatus();
    if (status.hasCoreFailure()) {
      Logger.warn('Storage', 'RDB migration aborted: legacy data parse failed');
      return false;
    }
    const blockedIds: string[] = [];
    const idsRaw: string = this.prefsGet('blockedIds', '') as string;
    if (idsRaw.length > 0) {
      try {
        const parsed: Object = JSON.parse(idsRaw);
        if (!Array.isArray(parsed)) {
          Logger.warn('Storage', 'RDB migration aborted: blockedIds invalid');
          return false;
        }
        const list: string[] = parsed as string[];
        for (let i = 0; i < list.length; i++) {
          if (typeof list[i] === 'string' && list[i].length > 0) {
            blockedIds.push(list[i]);
          }
        }
      } catch (err) {
        Logger.warn('Storage', 'RDB migration aborted: blockedIds parse failed');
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
            'loudnessPeak': song.loudnessPeak,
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
        Logger.warn('Storage', 'RDB migration rollback failed');
      }
      const err = error as BusinessError;
      Logger.warn('Storage', `RDB migration failed: ${err.code} ${err.message}`);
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
      Logger.warn('Storage', `cleanup legacy prefs failed: ${err.code} ${err.message}`);
    }
    Logger.info('Storage',
      `RDB migration done songs=${songs.length} playlists=${playlists.length} ` +
        `stats=${stats.length} blocked=${states.length} ids=${blockedIds.length}`);
    return true;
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
    if (this.lyricsStore !== undefined) {
      this.lyricsStore.flushIndex();
    }
    try {
      await prefs.flush();
    } catch (err) {
      Logger.warn('Storage', `preferences flush failed: ${(err as BusinessError).message}`);
    }
  }
  /** 封面文件只有不再被任何剩余歌曲引用时才删除，并同步清理内存缓存。 */
  private removeCoverIfUnused(path: string, exceptSongId: string, songsInUse: Song[]): void {
    if (path.length === 0 || isCoverStillReferenced(path, exceptSongId, songsInUse)) {
      return;
    }
    removeFile(path);
    this.coverCacheStore.deleteByPath(path);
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

  clearLyricsAndCoverCaches(): number {
    return this.data.lyrics.clearLyrics() + this.data.cover.clearCovers();
  }

  /** 生成新的 UUID 主键（歌曲、歌单、设备标识等）。 */
  static newUuid(): string {
    return generateUuid();
  }

  /** 判断 ID 是否为 UUID 格式；旧版歌曲 ID 为路径哈希，不含连字符。 */
  static isUuid(id: string): boolean {
    return isUuidFormat(id);
  }

  /** 生成新的歌曲主键：仅本机使用；跨设备匹配请使用 contentHash。 */
  static newSongId(): string {
    return generateSongId();
  }

  /** 同步刷新 Preferences，迁移等一次性写入后调用，降低中断丢写风险。 */
  flushSync(): void {
    const prefs: preferences.Preferences | undefined = this.prefs;
    if (prefs === undefined) {
      return;
    }
    if (this.lyricsStore !== undefined) {
      this.lyricsStore.flushIndex();
    }
    try {
      prefs.flushSync();
    } catch (err) {
      Logger.warn('Storage', `preferences flushSync failed: ${(err as BusinessError).message}`);
    }
  }

}
