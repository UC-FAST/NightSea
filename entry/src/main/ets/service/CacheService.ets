import { common } from '@kit.AbilityKit';
import { preferences, relationalStore } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { LoudnessTagInfo, LoudnessTagService } from './LoudnessTagService';
import { fileIo, fileUri } from '@kit.CoreFileKit';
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
import { LyricsSourcePreference } from '../model/LyricsSourcePreference';
import {
  UNKNOWN_ARTIST,
  UNKNOWN_SONG,
  ROOT_FOLDER_NAME,
  MS_PER_SECOND
} from '../common/Constants';

/** 待上传的本地音频副本。 */
export class CloudAudioFile {
  localPath: string = '';
  fileName: string = '';
  sizeBytes: number = 0;
  updatedAt: number = 0;
}

/** 待上传的本地封面副本（统一 PNG，每首歌独立云路径）。 */
export class CloudCoverFile {
  songKey: string = '';
  cloudPath: string = '';
  sizeBytes: number = 0;
  updatedAt: number = 0;
}

/** 兼容旧 Preferences 中的毫秒字段。 */
class LegacyBlockedState {
  songKey: string = '';
  title: string = '';
  artist: string = '';
  album: string = '';
  durationMs: number = 0;
  durationSec: number = 0;
  blocked: boolean = false;
  updatedAt: number = 0;
}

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

class LyricsCacheEntry {
  id: string = '';
  size: number = 0;
  sourceType: string = '';
  sourceDetail: string = '';
}

/** 封面来源：local = 音频内嵌封面；api = 在线封面源；cloud = 云同步封面。 */
export class CoverSource {
  type: string = '';
  /** 在线封面为源标识（netease/qq/itunes）；本地封面为 embedded。 */
  detail: string = '';

  constructor(type: string = '', detail: string = '') {
    this.type = type;
    this.detail = detail;
  }
}

class CoverSourceEntry {
  id: string = '';
  sourceType: string = '';
  sourceDetail: string = '';
}

/** 封面解码队列项：限制并发，避免切标签时同时解码过多封面。 */
class CoverDecodeRequest {
  key: string = '';
  path: string = '';
  size: number = 0;
  resolve: (value: image.PixelMap | undefined) => void = () => {
  };
}

/** 云端封面恢复后按行更新歌曲封面路径，避免全量重写 songs 表。 */
export class SongCoverPathUpdate {
  id: string = '';
  coverPath: string = '';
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
  private context: common.UIAbilityContext | undefined = undefined;
  /** 音频统一存放到分布式文件目录。 */
  private musicDir: string = '';
  private coverDir: string = '';
  private lyricsDir: string = '';
  /** 云同步音频上传缓存目录。 */
  private cloudAudioDir: string = '';
  /** 从云端还原到本地的歌曲目录。 */
  private cloudLibraryDir: string = '';
  private coverCache: Map<string, image.PixelMap> = new Map<string, image.PixelMap>();
  /** 同一 path@size 的进行中解码任务；并发调用共享同一个 Promise。 */
  private coverLoads: Map<string, Promise<image.PixelMap | undefined>> =
    new Map<string, Promise<image.PixelMap | undefined>>();
  /** 封面解码并发上限，避免切标签时一次性解码过多封面。 */
  private static readonly MAX_CONCURRENT_COVER_DECODES: number = 4;
  private coverDecodeQueue: CoverDecodeRequest[] = [];
  private coverDecodeActive: number = 0;
  /** 封面来源索引内存缓存，避免逐张恢复时反复 JSON 解析/序列化。 */
  private static readonly COVER_SOURCE_FLUSH_DELAY_MS: number = 500;
  private coverSourceIndex: CoverSourceEntry[] | undefined = undefined;
  private coverSourceDirty: boolean = false;
  private coverSourceFlushTimer: number = -1;
  /** 无封面歌曲的默认图：代码只生成一次，供封面/背景复用。 */
  private defaultArtwork: image.PixelMap | undefined = undefined;
  /** 已尝试联网搜索但未找到歌词的歌曲；用于区分「未加载」与「暂无歌词」。 */
  private lyricsMisses: Set<string> = new Set<string>();
  /** 单曲在线歌词来源偏好；键为本机歌曲稳定键。 */
  private lyricsSourcePrefs: Map<string, LyricsSourcePreference> | undefined = undefined;
  /** 已有缓存歌词的歌曲 id；避免批量补齐时逐首同步读文件。 */
  private lyricsIds: Set<string> = new Set<string>();
  /** 已尝试获取但未找到封面的歌曲；用于区分「未加载」与「暂无封面」。 */
  private coverMisses: Set<string> = new Set<string>();
  /** 偏好解析失败标记：加载失败时上层不能按空数据裁剪并回写。 */
  private songsLoadFailed: boolean = false;
  private playlistsLoadFailed: boolean = false;
  private playStatsLoadFailed: boolean = false;
  /** 核心数据已迁移到 RDB 并可用；false 时回退到 Preferences。 */
  private rdbReady: boolean = false;
  private songsChangedListener: (() => void) | undefined = undefined;

  /** 注册歌曲库保存回调（用于触发云端元数据上传）。 */
  setSongsChangedListener(listener: (() => void) | undefined): void {
    this.songsChangedListener = listener;
  }

  private notifySongsChanged(): void {
    const listener: (() => void) | undefined = this.songsChangedListener;
    if (listener === undefined) {
      return;
    }
    try {
      listener();
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cache', `songs changed listener failed: ${err.code} ${err.message}`);
    }
  }

  didSongsLoadFail(): boolean {
    return this.songsLoadFailed;
  }

  didPlaylistsLoadFail(): boolean {
    return this.playlistsLoadFailed;
  }

  didPlayStatsLoadFail(): boolean {
    return this.playStatsLoadFailed;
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
    this.lyricsDir = `${context.filesDir}/lyrics`;
    this.cloudAudioDir = `${context.cacheDir}/cloud_audio`;
    this.cloudLibraryDir = `${context.filesDir}/cloud_library`;
    this.initRdbAndMigrate(context);
    this.ensureDir(this.musicDir);
    this.ensureDir(this.coverDir);
    this.ensureDir(this.lyricsDir);
    this.ensureDir(this.cloudAudioDir);
    this.ensureDir(this.cloudLibraryDir);
    this.loadLyricsMisses();
    this.loadLyricsIds();
    this.loadCoverMisses();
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
    if (this.songsLoadFailed || this.playlistsLoadFailed || this.playStatsLoadFailed) {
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
    if (raw.length === 0) {
      return;
    }
    if (this.prefsGet(`${key}Backup`, '') !== '') {
      return;
    }
    this.prefsPut(`${key}Backup`, raw);
    Logger.warn('Cache', `backed up corrupt ${key}`);
  }

  private prefsGet(key: string, defValue: preferences.ValueType): preferences.ValueType {
    const prefs: preferences.Preferences | undefined = this.prefs;
    if (prefs === undefined) {
      return defValue;
    }
    try {
      return prefs.getSync(key, defValue);
    } catch (err) {
      Logger.warn('Cache', `preferences read failed: ${(err as BusinessError).message}`);
      return defValue;
    }
  }

  private prefsPut(key: string, value: preferences.ValueType): void {
    const prefs: preferences.Preferences | undefined = this.prefs;
    if (prefs === undefined) {
      return;
    }
    try {
      prefs.putSync(key, value);
      prefs.flush().catch((err: BusinessError) => {
        Logger.warn('Cache', `preferences flush failed: ${err.message}`);
      });
    } catch (err) {
      Logger.warn('Cache', `preferences write failed: ${(err as BusinessError).message}`);
    }
  }

  /** 退出前尽力刷新，避免最后一次写入仍在异步队列中。 */
  async flush(): Promise<void> {
    const prefs: preferences.Preferences | undefined = this.prefs;
    if (prefs === undefined) {
      return;
    }
    this.flushCoverSources();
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

  // ---------------- 播放列表 ----------------

  loadSongsFromPrefs(): Song[] {
    this.songsLoadFailed = false;
    if (this.prefs === undefined) {
      this.songsLoadFailed = true;
      return [];
    }
    const raw: string = this.prefsGet('songs', '') as string;
    if (raw.length === 0) {
      return [];
    }
    try {
      const parsed: Object = JSON.parse(raw);
      if (!Array.isArray(parsed)) {
        this.songsLoadFailed = true;
        this.backupCorruptValue('songs', raw);
        return [];
      }
      const list: Song[] = parsed as Song[];
      const result: Song[] = [];
      for (let i = 0; i < list.length; i++) {
        const item: Song | undefined = list[i];
        if (item === undefined || item === null || typeof item.id !== 'string' || item.id.length === 0) {
          continue;
        }
        if (typeof item.filePath !== 'string' || item.filePath.length === 0) {
          continue;
        }
        if (typeof item.title !== 'string') {
          item.title = '';
        }
        if (typeof item.artist !== 'string') {
          item.artist = '';
        }
        if (typeof item.album !== 'string') {
          item.album = '';
        }
        if (typeof item.coverPath !== 'string') {
          item.coverPath = '';
        }
        if (typeof item.sourcePath !== 'string') {
          item.sourcePath = '';
        }
        if (typeof item.sourceFolder !== 'string') {
          item.sourceFolder = '';
        }
        if (typeof item.folder !== 'string') {
          item.folder = '';
        }
        if (typeof item.contentHash !== 'string') {
          item.contentHash = '';
        }
        if (typeof item.loudnessGainDb !== 'number' || Number.isNaN(item.loudnessGainDb)) {
          item.loudnessGainDb = 0;
        }
        if (typeof item.loudnessReady !== 'boolean') {
          item.loudnessReady = false;
        }
        if (typeof item.loudnessSource !== 'string') {
          item.loudnessSource = '';
        }
        if (typeof item.cloudOnly !== 'boolean') {
          item.cloudOnly = false;
        }
        if (typeof item.cloudPath !== 'string') {
          item.cloudPath = '';
        }
        item.durationMs = typeof item.durationMs === 'number' && !Number.isNaN(item.durationMs)
          ? item.durationMs : 0;
        item.addedAt = typeof item.addedAt === 'number' && !Number.isNaN(item.addedAt)
          ? item.addedAt : 0;
        item.size = typeof item.size === 'number' && !Number.isNaN(item.size) ? item.size : 0;
        item.modifiedAt = typeof item.modifiedAt === 'number' && !Number.isNaN(item.modifiedAt)
          ? item.modifiedAt : 0;
        result.push(item);
      }
      return result;
    } catch (err) {
      this.songsLoadFailed = true;
      this.backupCorruptValue('songs', raw);
      Logger.warn('Cache', 'loadSongs failed');
      return [];
    }
  }

  saveSongsToPrefs(songs: Song[]): void {
    if (this.prefs === undefined) {
      return;
    }
    this.prefsPut('songs', JSON.stringify(songs));
    this.notifySongsChanged();
  }

  // ---------------- RDB 核心数据读写 ----------------

  loadSongs(): Song[] {
    if (!this.rdbReady) {
      return this.loadSongsFromPrefs();
    }
    this.songsLoadFailed = false;
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      this.songsLoadFailed = true;
      return [];
    }
    const result: Song[] = [];
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync(
        'SELECT id,title,artist,album,durationMs,filePath,coverPath,addedAt,sourceFolder,' +
          'sourcePath,folder,size,modifiedAt,contentHash,loudnessGainDb,loudnessReady,loudnessSource,' +
          'cloudOnly,cloudPath ' +
          'FROM songs ORDER BY rowid');
      const idIndex: number = resultSet.getColumnIndex('id');
      const titleIndex: number = resultSet.getColumnIndex('title');
      const artistIndex: number = resultSet.getColumnIndex('artist');
      const albumIndex: number = resultSet.getColumnIndex('album');
      const durationIndex: number = resultSet.getColumnIndex('durationMs');
      const fileIndex: number = resultSet.getColumnIndex('filePath');
      const coverIndex: number = resultSet.getColumnIndex('coverPath');
      const addedIndex: number = resultSet.getColumnIndex('addedAt');
      const sourceFolderIndex: number = resultSet.getColumnIndex('sourceFolder');
      const sourcePathIndex: number = resultSet.getColumnIndex('sourcePath');
      const folderIndex: number = resultSet.getColumnIndex('folder');
      const sizeIndex: number = resultSet.getColumnIndex('size');
      const modifiedIndex: number = resultSet.getColumnIndex('modifiedAt');
      const hashIndex: number = resultSet.getColumnIndex('contentHash');
      const gainIndex: number = resultSet.getColumnIndex('loudnessGainDb');
      const readyIndex: number = resultSet.getColumnIndex('loudnessReady');
      const sourceIndex: number = resultSet.getColumnIndex('loudnessSource');
      const cloudOnlyIndex: number = resultSet.getColumnIndex('cloudOnly');
      const cloudPathIndex: number = resultSet.getColumnIndex('cloudPath');
      while (resultSet.goToNextRow()) {
        const id: string = resultSet.getString(idIndex);
        const filePath: string = resultSet.getString(fileIndex);
        if (id.length === 0 || filePath.length === 0) {
          continue;
        }
        const song: Song = new Song();
        song.id = id;
        song.filePath = filePath;
        song.title = resultSet.getString(titleIndex);
        song.artist = resultSet.getString(artistIndex);
        song.album = resultSet.getString(albumIndex);
        song.durationMs = resultSet.getLong(durationIndex);
        song.coverPath = resultSet.getString(coverIndex);
        song.addedAt = resultSet.getLong(addedIndex);
        song.sourceFolder = resultSet.getString(sourceFolderIndex);
        song.sourcePath = resultSet.getString(sourcePathIndex);
        song.folder = resultSet.getString(folderIndex);
        song.size = resultSet.getLong(sizeIndex);
        song.modifiedAt = resultSet.getLong(modifiedIndex);
        song.contentHash = resultSet.getString(hashIndex);
        song.loudnessGainDb = resultSet.getDouble(gainIndex);
        song.loudnessReady = resultSet.getLong(readyIndex) === 1;
        song.loudnessSource = resultSet.getString(sourceIndex);
        song.cloudOnly = resultSet.getLong(cloudOnlyIndex) === 1;
        song.cloudPath = resultSet.getString(cloudPathIndex);
        result.push(song);
      }
      return result;
    } catch (error) {
      const err = error as BusinessError;
      this.songsLoadFailed = true;
      Logger.warn('Cache', `RDB loadSongs failed: ${err.code} ${err.message}`);
      return this.loadSongsFromPrefs();
    } finally {
      this.closeResultSet(resultSet);
    }
  }

  saveSongs(songs: Song[]): void {
    if (!this.rdbReady) {
      this.saveSongsToPrefs(songs);
      return;
    }
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      this.saveSongsToPrefs(songs);
      return;
    }
    const startedAt: number = Date.now();
    try {
      store.beginTransaction();
      store.executeSync('DELETE FROM songs');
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
        store.batchInsertSync('songs', rows);
      }
      store.commit();
      Logger.info('Cache', `RDB saveSongs: ${songs.length} rows in ${Date.now() - startedAt}ms`);
      this.notifySongsChanged();
    } catch (error) {
      this.safeRollback(store);
      const err = error as BusinessError;
      Logger.warn('Cache', `RDB saveSongs failed: ${err.code} ${err.message}`);
      this.saveSongsToPrefs(songs);
    }
  }

  /**
   * 只更新歌曲封面路径，避免云端封面恢复时全量重写 songs 表。
   * RDB 不可用时返回 false，由调用方回退到全量保存。
   */
  updateSongCoverPaths(updates: SongCoverPathUpdate[]): boolean {
    if (updates.length === 0) {
      return true;
    }
    if (!this.rdbReady) {
      return false;
    }
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      return false;
    }
    try {
      store.beginTransaction();
      for (let i = 0; i < updates.length; i++) {
        const values: relationalStore.ValuesBucket = {
          'coverPath': updates[i].coverPath
        };
        const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('songs');
        predicates.equalTo('id', updates[i].id);
        store.updateSync(values, predicates);
      }
      store.commit();
      return true;
    } catch (error) {
      this.safeRollback(store);
      Logger.warn('Cache', `update song cover paths failed: ${(error as BusinessError).message}`);
      return false;
    }
  }

  loadPlaylists(): Playlist[] {
    if (!this.rdbReady) {
      return this.loadPlaylistsFromPrefs();
    }
    this.playlistsLoadFailed = false;
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      this.playlistsLoadFailed = true;
      return [];
    }
    const result: Playlist[] = [];
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync(
        'SELECT id,name,songIdsJson,createdAt,updatedAt FROM library_playlists ORDER BY rowid');
      const idIndex: number = resultSet.getColumnIndex('id');
      const nameIndex: number = resultSet.getColumnIndex('name');
      const songIdsIndex: number = resultSet.getColumnIndex('songIdsJson');
      const createdIndex: number = resultSet.getColumnIndex('createdAt');
      const updatedIndex: number = resultSet.getColumnIndex('updatedAt');
      while (resultSet.goToNextRow()) {
        const id: string = resultSet.getString(idIndex);
        if (id.length === 0) {
          continue;
        }
        const playlist: Playlist = new Playlist();
        playlist.id = id;
        playlist.name = resultSet.getString(nameIndex);
        playlist.songIds = this.parseSongIds(resultSet.getString(songIdsIndex));
        playlist.createdAt = resultSet.getLong(createdIndex);
        playlist.updatedAt = resultSet.getLong(updatedIndex);
        result.push(playlist);
      }
      return result;
    } catch (error) {
      const err = error as BusinessError;
      this.playlistsLoadFailed = true;
      Logger.warn('Cache', `RDB loadPlaylists failed: ${err.code} ${err.message}`);
      return [];
    } finally {
      this.closeResultSet(resultSet);
    }
  }

  savePlaylists(playlists: Playlist[]): void {
    if (!this.rdbReady) {
      this.savePlaylistsToPrefs(playlists);
      return;
    }
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      this.savePlaylistsToPrefs(playlists);
      return;
    }
    try {
      store.beginTransaction();
      store.executeSync('DELETE FROM library_playlists');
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
        store.batchInsertSync('library_playlists', rows);
      }
      store.commit();
    } catch (error) {
      this.safeRollback(store);
      const err = error as BusinessError;
      Logger.warn('Cache', `RDB savePlaylists failed: ${err.code} ${err.message}`);
      this.savePlaylistsToPrefs(playlists);
    }
  }

  loadPlaylistMemberships(): PlaylistMemberRow[] {
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      return [];
    }
    const result: PlaylistMemberRow[] = [];
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync(
        'SELECT id,playlistId,songKey,member,updatedAt FROM playlistmembers');
      const idIndex: number = resultSet.getColumnIndex('id');
      const playlistIndex: number = resultSet.getColumnIndex('playlistId');
      const songKeyIndex: number = resultSet.getColumnIndex('songKey');
      const memberIndex: number = resultSet.getColumnIndex('member');
      const updatedIndex: number = resultSet.getColumnIndex('updatedAt');
      while (resultSet.goToNextRow()) {
        const row: PlaylistMemberRow = new PlaylistMemberRow();
        row.id = resultSet.getString(idIndex);
        if (row.id.length === 0) {
          continue;
        }
        row.playlistId = resultSet.getString(playlistIndex);
        row.songKey = resultSet.getString(songKeyIndex);
        row.member = resultSet.getLong(memberIndex);
        row.updatedAt = resultSet.getLong(updatedIndex);
        result.push(row);
      }
      return result;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cache', `load playlistmembers failed: ${err.code} ${err.message}`);
      return [];
    } finally {
      this.closeResultSet(resultSet);
    }
  }

  upsertPlaylistMemberships(rows: PlaylistMemberRow[]): void {
    if (rows.length === 0) {
      return;
    }
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      return;
    }
    try {
      store.beginTransaction();
      for (const row of rows) {
        const values: relationalStore.ValuesBucket = {
          'id': row.id,
          'playlistId': row.playlistId,
          'songKey': row.songKey,
          'member': row.member,
          'updatedAt': row.updatedAt
        };
        store.insertSync('playlistmembers', values,
          relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      }
      store.commit();
    } catch (error) {
      this.safeRollback(store);
      const err = error as BusinessError;
      Logger.warn('Cache', `save playlistmembers failed: ${err.code} ${err.message}`);
    }
  }

  deletePlaylistMemberships(playlistId: string): void {
    if (playlistId.length === 0) {
      return;
    }
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      return;
    }
    try {
      const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('playlistmembers');
      predicates.equalTo('playlistId', playlistId);
      store.deleteSync(predicates);
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cache', `delete playlistmembers failed: ${err.code} ${err.message}`);
    }
  }

  loadPlayStats(): PlayStat[] {
    if (!this.rdbReady) {
      return this.loadPlayStatsFromPrefs();
    }
    this.playStatsLoadFailed = false;
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      this.playStatsLoadFailed = true;
      return [];
    }
    const result: PlayStat[] = [];
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync('SELECT id,lastPlayedAt,count FROM play_stats ORDER BY rowid');
      const idIndex: number = resultSet.getColumnIndex('id');
      const lastIndex: number = resultSet.getColumnIndex('lastPlayedAt');
      const countIndex: number = resultSet.getColumnIndex('count');
      while (resultSet.goToNextRow()) {
        const id: string = resultSet.getString(idIndex);
        if (id.length === 0) {
          continue;
        }
        const stat: PlayStat = new PlayStat();
        stat.id = id;
        stat.lastPlayedAt = resultSet.getLong(lastIndex);
        stat.count = resultSet.getLong(countIndex);
        result.push(stat);
      }
      return result;
    } catch (error) {
      const err = error as BusinessError;
      this.playStatsLoadFailed = true;
      Logger.warn('Cache', `RDB loadPlayStats failed: ${err.code} ${err.message}`);
      return [];
    } finally {
      this.closeResultSet(resultSet);
    }
  }

  savePlayStats(stats: PlayStat[]): void {
    if (!this.rdbReady) {
      this.savePlayStatsToPrefs(stats);
      return;
    }
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      this.savePlayStatsToPrefs(stats);
      return;
    }
    try {
      store.beginTransaction();
      store.executeSync('DELETE FROM play_stats');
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
        store.batchInsertSync('play_stats', rows);
      }
      store.commit();
    } catch (error) {
      this.safeRollback(store);
      const err = error as BusinessError;
      Logger.warn('Cache', `RDB savePlayStats failed: ${err.code} ${err.message}`);
      this.savePlayStatsToPrefs(stats);
    }
  }

  /** 单行写入播放统计；RDB 不可用时返回 false，由调用方回退到整表保存。 */
  savePlayStat(stat: PlayStat): boolean {
    if (!this.rdbReady) {
      return false;
    }
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      return false;
    }
    try {
      const values: relationalStore.ValuesBucket = {
        'id': stat.id,
        'lastPlayedAt': stat.lastPlayedAt,
        'count': stat.count
      };
      store.insertSync('play_stats', values,
        relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      return true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cache', `RDB save play stat failed: ${err.code} ${err.message}`);
      return false;
    }
  }

  loadBlockedStates(): BlockedState[] {
    if (!this.rdbReady) {
      return this.loadBlockedStatesFromPrefs();
    }
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      return [];
    }
    const result: BlockedState[] = [];
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync(
        'SELECT songKey,title,artist,album,durationSec,blocked,updatedAt ' +
          'FROM blocked_states ORDER BY rowid');
      const keyIndex: number = resultSet.getColumnIndex('songKey');
      const titleIndex: number = resultSet.getColumnIndex('title');
      const artistIndex: number = resultSet.getColumnIndex('artist');
      const albumIndex: number = resultSet.getColumnIndex('album');
      const durationIndex: number = resultSet.getColumnIndex('durationSec');
      const blockedIndex: number = resultSet.getColumnIndex('blocked');
      const updatedIndex: number = resultSet.getColumnIndex('updatedAt');
      while (resultSet.goToNextRow()) {
        const key: string = resultSet.getString(keyIndex);
        if (key.length === 0) {
          continue;
        }
        const state: BlockedState = new BlockedState();
        state.songKey = key;
        state.title = resultSet.getString(titleIndex);
        state.artist = resultSet.getString(artistIndex);
        state.album = resultSet.getString(albumIndex);
        state.durationSec = resultSet.getLong(durationIndex);
        state.blocked = resultSet.getLong(blockedIndex) === 1;
        state.updatedAt = resultSet.getLong(updatedIndex);
        result.push(state);
      }
      return result;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cache', `RDB loadBlockedStates failed: ${err.code} ${err.message}`);
      return [];
    } finally {
      this.closeResultSet(resultSet);
    }
  }

  saveBlockedStates(states: BlockedState[]): void {
    if (!this.rdbReady) {
      this.saveBlockedStatesToPrefs(states);
      return;
    }
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      this.saveBlockedStatesToPrefs(states);
      return;
    }
    try {
      store.beginTransaction();
      store.executeSync('DELETE FROM blocked_states');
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
        store.batchInsertSync('blocked_states', rows);
      }
      store.commit();
    } catch (error) {
      this.safeRollback(store);
      const err = error as BusinessError;
      Logger.warn('Cache', `RDB saveBlockedStates failed: ${err.code} ${err.message}`);
      this.saveBlockedStatesToPrefs(states);
    }
  }

  loadBlockedIds(): string[] {
    if (!this.rdbReady) {
      return this.loadBlockedIdsFromPrefs();
    }
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      return [];
    }
    const result: string[] = [];
    let resultSet: relationalStore.ResultSet | undefined = undefined;
    try {
      resultSet = store.querySqlSync('SELECT songKey FROM blocked_ids ORDER BY rowid');
      const keyIndex: number = resultSet.getColumnIndex('songKey');
      while (resultSet.goToNextRow()) {
        const key: string = resultSet.getString(keyIndex);
        if (key.length > 0) {
          result.push(key);
        }
      }
      return result;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cache', `RDB loadBlockedIds failed: ${err.code} ${err.message}`);
      return [];
    } finally {
      this.closeResultSet(resultSet);
    }
  }

  saveBlockedIds(ids: string[]): void {
    if (!this.rdbReady) {
      this.saveBlockedIdsToPrefs(ids);
      return;
    }
    const store: relationalStore.RdbStore | undefined = nightSeaDatabase.getStore();
    if (store === undefined) {
      this.saveBlockedIdsToPrefs(ids);
      return;
    }
    try {
      store.beginTransaction();
      store.executeSync('DELETE FROM blocked_ids');
      if (ids.length > 0) {
        const rows: relationalStore.ValuesBucket[] = [];
        for (const id of ids) {
          const values: relationalStore.ValuesBucket = { 'songKey': id };
          rows.push(values);
        }
        store.batchInsertSync('blocked_ids', rows);
      }
      store.commit();
    } catch (error) {
      this.safeRollback(store);
      const err = error as BusinessError;
      Logger.warn('Cache', `RDB saveBlockedIds failed: ${err.code} ${err.message}`);
      this.saveBlockedIdsToPrefs(ids);
    }
  }

  private loadBlockedIdsFromPrefs(): string[] {
    const raw: string = this.prefsGet('blockedIds', '') as string;
    if (raw.length === 0) {
      return [];
    }
    try {
      const parsed: Object = JSON.parse(raw);
      if (!Array.isArray(parsed)) {
        return [];
      }
      const list: string[] = parsed as string[];
      const result: string[] = [];
      for (let i = 0; i < list.length; i++) {
        if (typeof list[i] === 'string' && list[i].length > 0) {
          result.push(list[i]);
        }
      }
      return result;
    } catch (error) {
      return [];
    }
  }

  private saveBlockedIdsToPrefs(ids: string[]): void {
    this.prefsPut('blockedIds', JSON.stringify(ids));
  }

  private parseSongIds(raw: string): string[] {
    if (raw.length === 0) {
      return [];
    }
    try {
      const parsed: Object = JSON.parse(raw);
      if (!Array.isArray(parsed)) {
        return [];
      }
      const list: string[] = parsed as string[];
      const result: string[] = [];
      for (let i = 0; i < list.length; i++) {
        if (typeof list[i] === 'string' && list[i].length > 0) {
          result.push(list[i]);
        }
      }
      return result;
    } catch (error) {
      return [];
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

  // ---------------- 播放统计 ----------------

  loadPlayStatsFromPrefs(): PlayStat[] {
    this.playStatsLoadFailed = false;
    if (this.prefs === undefined) {
      this.playStatsLoadFailed = true;
      return [];
    }
    const raw: string = this.prefsGet('playStats', '') as string;
    if (raw.length === 0) {
      return [];
    }
    try {
      const parsed: Object = JSON.parse(raw);
      if (!Array.isArray(parsed)) {
        this.playStatsLoadFailed = true;
        this.backupCorruptValue('playStats', raw);
        return [];
      }
      const list: PlayStat[] = parsed as PlayStat[];
      const result: PlayStat[] = [];
      for (let i = 0; i < list.length; i++) {
        const item: PlayStat | undefined = list[i];
        if (item === undefined || item === null || typeof item.id !== 'string' || item.id.length === 0) {
          continue;
        }
        item.count = typeof item.count === 'number' && !Number.isNaN(item.count) ? item.count : 0;
        item.lastPlayedAt = typeof item.lastPlayedAt === 'number' && !Number.isNaN(item.lastPlayedAt)
          ? item.lastPlayedAt : 0;
        result.push(item);
      }
      return result;
    } catch (err) {
      this.playStatsLoadFailed = true;
      this.backupCorruptValue('playStats', raw);
      return [];
    }
  }

  savePlayStatsToPrefs(stats: PlayStat[]): void {
    if (this.prefs === undefined) {
      return;
    }
    this.prefsPut('playStats', JSON.stringify(stats));
  }

  // ---------------- 屏蔽名单 ----------------

  loadBlockedStatesFromPrefs(): BlockedState[] {
    if (this.prefs === undefined) {
      return [];
    }
    const raw: string = this.prefsGet('blockedStates', '') as string;
    if (raw.length === 0) {
      return [];
    }
    try {
      const parsed: Object = JSON.parse(raw);
      if (!Array.isArray(parsed)) {
        this.backupCorruptValue('blockedStates', raw);
        return [];
      }
      const list: LegacyBlockedState[] = parsed as LegacyBlockedState[];
      const result: BlockedState[] = [];
      for (let i = 0; i < list.length; i++) {
        const item: LegacyBlockedState | undefined = list[i];
        if (item === undefined || item === null || typeof item.songKey !== 'string' || item.songKey.length === 0) {
          continue;
        }
        const state: BlockedState = new BlockedState();
        state.songKey = item.songKey;
        state.title = typeof item.title === 'string' ? item.title : '';
        state.artist = typeof item.artist === 'string' ? item.artist : '';
        state.album = typeof item.album === 'string' ? item.album : '';
        state.durationSec = typeof item.durationSec === 'number' && !Number.isNaN(item.durationSec)
          ? item.durationSec
          : (typeof item.durationMs === 'number' && !Number.isNaN(item.durationMs)
            ? Math.round(item.durationMs / 1000) : 0);
        state.blocked = item.blocked === true;
        state.updatedAt = typeof item.updatedAt === 'number' && !Number.isNaN(item.updatedAt) ? item.updatedAt : 0;
        result.push(state);
      }
      return result;
    } catch (err) {
      this.backupCorruptValue('blockedStates', raw);
      return [];
    }
  }

  saveBlockedStatesToPrefs(states: BlockedState[]): void {
    if (this.prefs === undefined) {
      return;
    }
    this.prefsPut('blockedStates', JSON.stringify(states));
  }

  // ---------------- 自建歌单 ----------------

  loadPlaylistsFromPrefs(): Playlist[] {
    this.playlistsLoadFailed = false;
    if (this.prefs === undefined) {
      this.playlistsLoadFailed = true;
      return [];
    }
    const raw: string = this.prefsGet('playlists', '') as string;
    if (raw.length === 0) {
      return [];
    }
    try {
      const parsed: Object = JSON.parse(raw);
      if (!Array.isArray(parsed)) {
        this.playlistsLoadFailed = true;
        this.backupCorruptValue('playlists', raw);
        return [];
      }
      const list: Playlist[] = parsed as Playlist[];
      const result: Playlist[] = [];
      for (let i = 0; i < list.length; i++) {
        const item: Playlist | undefined = list[i];
        if (item === undefined || item === null || typeof item.id !== 'string' || item.id.length === 0) {
          continue;
        }
        if (typeof item.name !== 'string') {
          item.name = '';
        }
        if (!Array.isArray(item.songIds)) {
          item.songIds = [];
        } else {
          const ids: string[] = [];
          for (let j = 0; j < item.songIds.length; j++) {
            if (typeof item.songIds[j] === 'string' && item.songIds[j].length > 0) {
              ids.push(item.songIds[j]);
            }
          }
          item.songIds = ids;
        }
        item.createdAt = typeof item.createdAt === 'number' && !Number.isNaN(item.createdAt)
          ? item.createdAt : 0;
        item.updatedAt = typeof item.updatedAt === 'number' && !Number.isNaN(item.updatedAt)
          ? item.updatedAt : 0;
        result.push(item);
      }
      return result;
    } catch (err) {
      this.playlistsLoadFailed = true;
      this.backupCorruptValue('playlists', raw);
      Logger.warn('Cache', 'loadPlaylists failed');
      return [];
    }
  }

  savePlaylistsToPrefs(playlists: Playlist[]): void {
    if (this.prefs === undefined) {
      return;
    }
    this.prefsPut('playlists', JSON.stringify(playlists));
  }

  /** 删除歌曲对应的沙箱音频、封面、歌词与歌词索引。共享封面仅在无其他歌曲引用时删除。 */
  deleteSong(song: Song, songsInUse: Song[] = []): void {
    this.removeFile(song.filePath);
    this.removeCoverIfUnused(song.coverPath, song.id, songsInUse);
    this.removeFile(`${this.lyricsDir}/${song.id}.lrc`);
    this.removeLyricsIndex(song.id);
    this.clearLyricsMissed(song.id);
    this.clearCoverMissed(song.id);
    this.removeCoverSource(song.id);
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
    this.deleteCoverCacheByPath(path);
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
    this.lyricsIds.delete(id);
    if (this.prefs === undefined) {
      return;
    }
    const index: LyricsCacheEntry[] = this.readLyricsIndex();
    const next: LyricsCacheEntry[] = [];
    for (let i = 0; i < index.length; i++) {
      if (index[i].id !== id) {
        next.push(index[i]);
      }
    }
    if (next.length !== index.length) {
      this.prefsPut('lyricsIndex', JSON.stringify(next));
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

  private lyricsPath(id: string): string {
    return `${this.lyricsDir}/${id}.lrc`;
  }

  loadLyrics(id: string): string {
    const path: string = this.lyricsPath(id);
    try {
      if (!fileIo.accessSync(path)) {
        return '';
      }
      return fileIo.readTextSync(path);
    } catch (err) {
      Logger.warn('Cache', `read lyrics failed: ${(err as BusinessError).message}`);
      return '';
    }
  }

  saveLyrics(id: string, content: string, sourceType: string = '', sourceDetail: string = ''): boolean {
    const path: string = this.lyricsPath(id);
    try {
      const file = fileIo.openSync(path,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      try {
        fileIo.writeSync(file.fd, content);
      } finally {
        fileIo.closeSync(file);
      }
      this.updateLyricsIndex(id, content.length, sourceType, sourceDetail);
      this.lyricsIds.add(id);
      this.clearLyricsMissed(id);
      return true;
    } catch (err) {
      Logger.warn('Cache', `write lyrics failed: ${(err as BusinessError).message}`);
      return false;
    }
  }

  /** 删除单曲歌词文件、索引记录与「暂无歌词」标记。 */
  deleteLyrics(id: string): void {
    if (id.length === 0) {
      return;
    }
    try {
      fileIo.unlinkSync(this.lyricsPath(id));
    } catch (err) {
      Logger.warn('Cache', `unlink lyrics failed: ${(err as BusinessError).message}`);
    }
    this.removeLyricsIndex(id);
    this.clearLyricsMissed(id);
  }

  /** 歌曲是否已有缓存歌词（不区分来源）。 */
  hasLyrics(id: string): boolean {
    try {
      return fileIo.accessSync(this.lyricsPath(id));
    } catch (err) {
      return false;
    }
  }

  private loadLyricsIds(): void {
    this.lyricsIds.clear();
    const index: LyricsCacheEntry[] = this.readLyricsIndex();
    for (let i = 0; i < index.length; i++) {
      if (index[i].id.length > 0) {
        this.lyricsIds.add(index[i].id);
      }
    }
  }

  /** 是否已有缓存歌词（走内存索引，不读文件）。 */
  hasCachedLyrics(id: string): boolean {
    return this.lyricsIds.has(id);
  }

  private loadLyricsMisses(): void {
    this.lyricsMisses.clear();
    const raw: string = this.prefsGet('lyricsMisses', '') as string;
    if (raw.length === 0) {
      return;
    }
    try {
      const ids: string[] = JSON.parse(raw) as string[];
      for (let i = 0; i < ids.length; i++) {
        this.lyricsMisses.add(ids[i]);
      }
    } catch (err) {
      Logger.warn('Cache', `read lyrics misses failed: ${(err as BusinessError).message}`);
    }
  }

  private persistLyricsMisses(): void {
    const ids: string[] = [];
    this.lyricsMisses.forEach((id: string) => {
      ids.push(id);
    });
    this.prefsPut('lyricsMisses', JSON.stringify(ids));
  }

  /** 记录一次歌词搜索已完成但没有结果。 */
  markLyricsMissed(id: string): void {
    if (this.lyricsMisses.has(id)) {
      return;
    }
    this.lyricsMisses.add(id);
    this.persistLyricsMisses();
  }

  /** 歌词已写入缓存（API/本地），清除「暂无歌词」标记。 */
  clearLyricsMissed(id: string): void {
    if (!this.lyricsMisses.has(id)) {
      return;
    }
    this.lyricsMisses.delete(id);
    this.persistLyricsMisses();
  }

  isLyricsMissed(id: string): boolean {
    return this.lyricsMisses.has(id);
  }

  clearLyricsMisses(): void {
    this.lyricsMisses.clear();
    this.prefsPut('lyricsMisses', '');
  }

  private loadCoverMisses(): void {
    this.coverMisses.clear();
    const raw: string = this.prefsGet('coverMisses', '') as string;
    if (raw.length === 0) {
      return;
    }
    try {
      const ids: string[] = JSON.parse(raw) as string[];
      for (let i = 0; i < ids.length; i++) {
        this.coverMisses.add(ids[i]);
      }
    } catch (err) {
      Logger.warn('Cache', `read cover misses failed: ${(err as BusinessError).message}`);
    }
  }

  private persistCoverMisses(): void {
    const ids: string[] = [];
    this.coverMisses.forEach((id: string) => {
      ids.push(id);
    });
    this.prefsPut('coverMisses', JSON.stringify(ids));
  }

  /** 记录一次封面获取已完成但没有结果。 */
  markCoverMissed(id: string): void {
    if (this.coverMisses.has(id)) {
      return;
    }
    this.coverMisses.add(id);
    this.persistCoverMisses();
  }

  /** 封面已保存或已存在时，清除「暂无封面」标记。 */
  clearCoverMissed(id: string): void {
    if (!this.coverMisses.has(id)) {
      return;
    }
    this.coverMisses.delete(id);
    this.persistCoverMisses();
  }

  isCoverMissed(id: string): boolean {
    return this.coverMisses.has(id);
  }

  clearCoverMisses(): void {
    this.coverMisses.clear();
    this.prefsPut('coverMisses', '');
  }

  /** 读取歌词来源。 */
  getLyricsSource(id: string): LyricsSource {
    const index: LyricsCacheEntry[] = this.readLyricsIndex();
    for (let i = 0; i < index.length; i++) {
      if (index[i].id === id) {
        return new LyricsSource(index[i].sourceType, index[i].sourceDetail);
      }
    }
    return new LyricsSource();
  }

  /** 读取单曲在线歌词来源偏好；未设置返回空串。 */
  getLyricsSourcePreference(songKey: string): string {
    if (songKey.length === 0) {
      return '';
    }
    const pref: LyricsSourcePreference | undefined = this.readLyricsSourcePrefs().get(songKey);
    return pref !== undefined ? pref.source : '';
  }

  /** 手动选择在线歌词源：记录偏好，下次播放该曲时优先使用。 */
  setLyricsSourcePreference(songKey: string, source: string): boolean {
    if (songKey.length === 0 || source.length === 0) {
      return false;
    }
    const map: Map<string, LyricsSourcePreference> = this.readLyricsSourcePrefs();
    const existing: LyricsSourcePreference | undefined = map.get(songKey);
    if (existing !== undefined && existing.source === source) {
      return false;
    }
    const pref: LyricsSourcePreference = existing !== undefined ? existing : new LyricsSourcePreference();
    pref.songKey = songKey;
    pref.source = source;
    pref.updatedAt = Date.now();
    map.set(songKey, pref);
    this.saveLyricsSourcePrefs();
    return true;
  }

  private readLyricsSourcePrefs(): Map<string, LyricsSourcePreference> {
    const cached: Map<string, LyricsSourcePreference> | undefined = this.lyricsSourcePrefs;
    if (cached !== undefined) {
      return cached;
    }
    const map: Map<string, LyricsSourcePreference> = new Map<string, LyricsSourcePreference>();
    if (this.prefs === undefined) {
      return map;
    }
    const raw: string = this.prefsGet('lyricsSourcePrefs', '') as string;
    if (raw.length > 0) {
      try {
        const parsed: LyricsSourcePreference[] = JSON.parse(raw) as LyricsSourcePreference[];
        for (let i = 0; i < parsed.length; i++) {
          const item: LyricsSourcePreference = parsed[i];
          if (typeof item.songKey !== 'string' || item.songKey.length === 0 ||
            typeof item.source !== 'string' || item.source.length === 0) {
            continue;
          }
          const pref: LyricsSourcePreference = new LyricsSourcePreference();
          pref.songKey = item.songKey;
          pref.source = item.source;
          pref.updatedAt = typeof item.updatedAt === 'number' && !Number.isNaN(item.updatedAt)
            ? item.updatedAt : 0;
          map.set(pref.songKey, pref);
        }
      } catch (err) {
        this.backupCorruptValue('lyricsSourcePrefs', raw);
      }
    }
    this.lyricsSourcePrefs = map;
    return map;
  }

  private saveLyricsSourcePrefs(): void {
    const map: Map<string, LyricsSourcePreference> | undefined = this.lyricsSourcePrefs;
    if (map === undefined || this.prefs === undefined) {
      return;
    }
    const list: LyricsSourcePreference[] = [];
    map.forEach((pref: LyricsSourcePreference) => {
      list.push(pref);
    });
    this.prefsPut('lyricsSourcePrefs', JSON.stringify(list));
  }

  private readLyricsIndex(): LyricsCacheEntry[] {
    if (this.prefs === undefined) {
      return [];
    }
    const raw: string = this.prefsGet('lyricsIndex', '') as string;
    if (raw.length === 0) {
      return [];
    }
    try {
      return JSON.parse(raw) as LyricsCacheEntry[];
    } catch (err) {
      return [];
    }
  }

  private updateLyricsIndex(id: string, size: number, sourceType: string, sourceDetail: string): void {
    if (this.prefs === undefined) {
      return;
    }
    const index: LyricsCacheEntry[] = this.readLyricsIndex();
    let found: boolean = false;
    for (let i = 0; i < index.length; i++) {
      if (index[i].id === id) {
        index[i].size = size;
        index[i].sourceType = sourceType;
        index[i].sourceDetail = sourceDetail;
        found = true;
        break;
      }
    }
    if (!found) {
      const entry = new LyricsCacheEntry();
      entry.id = id;
      entry.size = size;
      entry.sourceType = sourceType;
      entry.sourceDetail = sourceDetail;
      index.push(entry);
    }
    this.prefsPut('lyricsIndex', JSON.stringify(index));
  }

  getLyricsCacheSize(): number {
    const index: LyricsCacheEntry[] = this.readLyricsIndex();
    let total: number = 0;
    for (let i = 0; i < index.length; i++) {
      total += index[i].size;
    }
    return total;
  }

  clearLyrics(): number {
    let freed: number = 0;
    try {
      const names: string[] = fileIo.listFileSync(this.lyricsDir);
      for (let i = 0; i < names.length; i++) {
        const path: string = `${this.lyricsDir}/${names[i]}`;
        try {
          freed += fileIo.statSync(path).size;
          fileIo.unlinkSync(path);
        } catch (err) {
          Logger.warn('Cache', `unlink failed: ${(err as BusinessError).message}`);
        }
      }
    } catch (err) {
      Logger.warn('Cache', `list lyrics failed: ${(err as BusinessError).message}`);
    }
    if (this.prefs !== undefined) {
      this.prefsPut('lyricsIndex', '');
    }
    this.lyricsIds.clear();
    this.clearLyricsMisses();
    return freed;
  }

  // ---------------- 封面 ----------------

  private static readonly COVER_CACHE_MAX: number = 256;
  /** 原图解码上限，避免播控中心/背景把超大封面整张留在内存。 */
  private static readonly FULL_COVER_DECODE_SIZE: number = 1024;
  /** 内存封面总预算（估算像素字节）。 */
  private static readonly COVER_CACHE_BYTE_LIMIT: number = 256 * 1024 * 1024;
  private coverCacheSizes: Map<string, number> = new Map<string, number>();
  private coverCacheBytes: number = 0;
  /** 内容去重后的封面文件名前缀。 */
  private static readonly COVER_FILE_PREFIX: string = 'cv_';

  private coverCacheKey(path: string, size: number): string {
    return size > 0 ? `${path}@${size}` : path;
  }

  private deleteCoverCacheByPath(path: string): void {
    const keys: string[] = [];
    this.coverCache.forEach((value: image.PixelMap, key: string) => {
      if (key === path || key.startsWith(`${path}@`)) {
        keys.push(key);
      }
    });
    for (let i = 0; i < keys.length; i++) {
      this.dropCoverCacheEntry(keys[i]);
    }
  }

  private dropCoverCacheEntry(key: string): void {
    const bytes: number | undefined = this.coverCacheSizes.get(key);
    if (bytes !== undefined) {
      this.coverCacheBytes = Math.max(0, this.coverCacheBytes - bytes);
      this.coverCacheSizes.delete(key);
    }
    this.coverCache.delete(key);
  }

  private trimCoverCache(): void {
    while (this.coverCache.size > CacheService.COVER_CACHE_MAX ||
      this.coverCacheBytes > CacheService.COVER_CACHE_BYTE_LIMIT) {
      let oldestKey: string = '';
      this.coverCache.forEach((value: image.PixelMap, key: string) => {
        if (oldestKey.length === 0) {
          oldestKey = key;
        }
      });
      if (oldestKey.length === 0) {
        return;
      }
      this.dropCoverCacheEntry(oldestKey);
    }
  }

  /**
   * 同步读取封面内存缓存，供布局切换时首帧直接显示。
   * 优先目标尺寸；目标尺寸未命中时，复用同路径已缓存的任意尺寸，避免先闪默认封面。
   */
  getCachedCover(path: string, preferredSize: number = 0): image.PixelMap | undefined {
    if (path.length === 0) {
      return undefined;
    }
    const targetSize: number = preferredSize > 0 ? preferredSize : CacheService.FULL_COVER_DECODE_SIZE;
    const exactKey: string = this.coverCacheKey(path, targetSize);
    let foundKey: string = '';
    let found: image.PixelMap | undefined = this.coverCache.get(exactKey);
    if (found !== undefined) {
      foundKey = exactKey;
    }
    if (found === undefined) {
      let bestSize: number = -1;
      this.coverCache.forEach((value: image.PixelMap, key: string) => {
        if (key === path) {
          if (bestSize < 0) {
            bestSize = 0;
            foundKey = key;
            found = value;
          }
          return;
        }
        const prefix: string = `${path}@`;
        if (key.startsWith(prefix)) {
          const size: number = Number(key.substring(prefix.length));
          if (!Number.isNaN(size) && size > bestSize) {
            bestSize = size;
            foundKey = key;
            found = value;
          }
        }
      });
    }
    if (found === undefined || foundKey.length === 0) {
      return undefined;
    }
    // 命中后移动到队尾，保持与 loadCover 相同的近似 LRU 语义
    this.coverCache.delete(foundKey);
    this.coverCache.set(foundKey, found);
    return found;
  }

  /**
   * 读取封面。size > 0 时按缩略图解码（列表用小尺寸，播放页/背景用大尺寸或 0=原图）。
   * 内存缓存按「路径@尺寸」区分，并限制条目数，避免大曲库把 PixelMap 全留在内存。
   * 同一 path@size 的并发请求共享一次解码，避免切歌时背景与播控中心重复解码。
   */
  async loadCover(path: string, size: number = 0): Promise<image.PixelMap | undefined> {
    if (path.length === 0) {
      return undefined;
    }
    const decodeSize: number = size > 0 ? size : CacheService.FULL_COVER_DECODE_SIZE;
    const key: string = this.coverCacheKey(path, decodeSize);
    const cached: image.PixelMap | undefined = this.coverCache.get(key);
    if (cached !== undefined) {
      // 命中后移动到队尾，近似 LRU
      this.coverCache.delete(key);
      this.coverCache.set(key, cached);
      return cached;
    }
    const pending: Promise<image.PixelMap | undefined> | undefined = this.coverLoads.get(key);
    if (pending !== undefined) {
      return pending;
    }
    const task: Promise<image.PixelMap | undefined> =
      new Promise<image.PixelMap | undefined>((resolve: (value: image.PixelMap | undefined) => void) => {
        this.coverDecodeQueue.push({
          key: key,
          path: path,
          size: decodeSize,
          resolve: resolve
        });
        this.pumpCoverDecodeQueue();
      });
    this.coverLoads.set(key, task);
    return task;
  }

  /** 按并发上限依次消费解码队列，避免切标签/滚动时同时解码过多封面。 */
  private pumpCoverDecodeQueue(): void {
    while (this.coverDecodeActive < CacheService.MAX_CONCURRENT_COVER_DECODES &&
      this.coverDecodeQueue.length > 0) {
      const request: CoverDecodeRequest | undefined = this.coverDecodeQueue.shift();
      if (request === undefined) {
        return;
      }
      this.coverDecodeActive++;
      this.decodeCover(request.path, request.key, request.size)
        .then((pixelMap: image.PixelMap | undefined) => {
          request.resolve(pixelMap);
        })
        .finally(() => {
          this.coverDecodeActive = Math.max(0, this.coverDecodeActive - 1);
          this.pumpCoverDecodeQueue();
        });
    }
  }

  private async decodeCover(path: string, key: string,
    decodeSize: number): Promise<image.PixelMap | undefined> {
    let source: image.ImageSource | undefined = undefined;
    try {
      source = image.createImageSource(path);
      const options: image.DecodingOptions = {
        desiredSize: { width: decodeSize, height: decodeSize }
      };
      const pixelMap: image.PixelMap = await source.createPixelMap(options);
      this.coverCache.set(key, pixelMap);
      this.coverCacheSizes.set(key, pixelMap.getPixelBytesNumber());
      this.coverCacheBytes += pixelMap.getPixelBytesNumber();
      this.trimCoverCache();
      return pixelMap;
    } catch (err) {
      Logger.warn('Cache', `load cover failed: ${(err as BusinessError).message}`);
      // 坏文件/无法解码：删除后让 ensureCover 重新下载。
      this.removeFile(path);
      return undefined;
    } finally {
      // 先放开去重，再释放 source，避免等待期间新的调用继续排队。
      this.coverLoads.delete(key);
      if (source !== undefined) {
        try {
          await source.release();
        } catch (err) {
          // 释放失败时忽略，避免影响封面展示
        }
      }
    }
  }

  /**
   * 读取代码生成的默认封面（无封面歌曲/歌单的兜底图）。
   * 同一进程只绘制一次，App 封面、播放背景和播控中心共享同一个 PixelMap。
   */
  async loadDefaultArtwork(): Promise<image.PixelMap | undefined> {
    if (this.defaultArtwork !== undefined) {
      return this.defaultArtwork;
    }
    this.defaultArtwork = await DefaultCoverService.getInstance().loadPixelMap();
    return this.defaultArtwork;
  }

  private async encodePixelMapPng(pixelMap: image.PixelMap): Promise<ArrayBuffer | undefined> {
    let packer: image.ImagePacker | undefined = undefined;
    try {
      packer = await image.createImagePacker();
      const option: image.PackingOption = { format: 'image/png', quality: 100 };
      const buffer: ArrayBuffer = await packer.packToData(pixelMap, option);
      return buffer.byteLength > 0 ? buffer : undefined;
    } catch (err) {
      Logger.warn('Cover', `encode png failed: ${(err as BusinessError).message}`);
      return undefined;
    } finally {
      if (packer !== undefined) {
        try {
          await packer.release();
        } catch (err) {
          Logger.warn('Cover', `release packer failed: ${(err as BusinessError).message}`);
        }
      }
    }
  }

  private async decodeImageDataPng(data: ArrayBuffer): Promise<ArrayBuffer | undefined> {
    if (data.byteLength === 0) {
      return undefined;
    }
    let source: image.ImageSource | undefined = undefined;
    let pixelMap: image.PixelMap | undefined = undefined;
    try {
      source = image.createImageSource(data);
      pixelMap = await source.createPixelMap();
      return await this.encodePixelMapPng(pixelMap);
    } catch (err) {
      Logger.warn('Cover', `decode cover failed: ${(err as BusinessError).message}`);
      return undefined;
    } finally {
      if (pixelMap !== undefined) {
        try {
          pixelMap.release();
        } catch (err) {
          Logger.warn('Cover', `release pixel map failed: ${(err as BusinessError).message}`);
        }
      }
      if (source !== undefined) {
        try {
          source.release();
        } catch (err) {
          Logger.warn('Cover', `release image source failed: ${(err as BusinessError).message}`);
        }
      }
    }
  }

  private async saveCoverBuffer(id: string, buffer: ArrayBuffer | undefined,
    sourceType: string, sourceDetail: string): Promise<string> {
    if (buffer === undefined || buffer.byteLength === 0) {
      Logger.warn('Cache', 'empty cover data');
      return '';
    }
    const hash: string = CacheService.hashBytes(buffer);
    const path: string = `${this.coverDir}/${CacheService.COVER_FILE_PREFIX}${hash}.png`;
    if (this.fileExists(path)) {
      this.updateCoverSource(id, sourceType, sourceDetail);
      this.clearCoverMissed(id);
      return path;
    }
    const temp: string = `${path}.${id}.tmp`;
    try {
      const file = fileIo.openSync(temp,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      let written: number = 0;
      try {
        written = fileIo.writeSync(file.fd, buffer);
      } finally {
        fileIo.closeSync(file);
      }
      if (written <= 0) {
        this.removeFile(temp);
        return '';
      }
      if (this.fileExists(path)) {
        this.removeFile(temp);
      } else {
        try {
          fileIo.renameSync(temp, path);
        } catch (renameErr) {
          if (this.fileExists(path)) {
            this.removeFile(temp);
          } else {
            throw new Error((renameErr as BusinessError).message);
          }
        }
      }
    } catch (err) {
      Logger.warn('Cache', `save cover failed: ${(err as BusinessError).message}`);
      return '';
    }
    this.deleteCoverCacheByPath(path);
    this.updateCoverSource(id, sourceType, sourceDetail);
    this.clearCoverMissed(id);
    return path;
  }

  private async saveCover(id: string, pixelMap: image.PixelMap): Promise<string> {
    const buffer: ArrayBuffer | undefined = await this.encodePixelMapPng(pixelMap);
    return await this.saveCoverBuffer(id, buffer, 'local', 'embedded');
  }

  /** 网络/云端图片统一解码后转 PNG，再按内容 hash 去重。 */
  async saveCoverFromData(id: string, data: ArrayBuffer, sourceType: string = '',
    sourceDetail: string = ''): Promise<string> {
    const png: ArrayBuffer | undefined = await this.decodeImageDataPng(data);
    return await this.saveCoverBuffer(id, png, sourceType, sourceDetail);
  }

  /**
   * 已归一化为 PNG 的封面字节直接落盘，跳过解码/重编码。
   * 用于云端封面恢复：云端文件本来就是 prepareCloudCoverFile 生成的 PNG。
   */
  private async saveCoverBytesAsync(id: string, buffer: ArrayBuffer,
    sourceType: string, sourceDetail: string): Promise<string> {
    if (buffer.byteLength === 0) {
      Logger.warn('Cache', 'empty cover data');
      return '';
    }
    const hash: string = CacheService.hashBytes(buffer);
    const path: string = `${this.coverDir}/${CacheService.COVER_FILE_PREFIX}${hash}.png`;
    if (await this.fileExistsAsync(path)) {
      this.updateCoverSource(id, sourceType, sourceDetail);
      this.clearCoverMissed(id);
      return path;
    }
    const temp: string = `${path}.${id}.tmp`;
    try {
      if (await this.fileExistsAsync(temp)) {
        this.removeFile(temp);
      }
      if (!(await this.writeFileBytesAsync(temp, buffer))) {
        this.removeFile(temp);
        return '';
      }
      if (await this.fileExistsAsync(path)) {
        this.removeFile(temp);
      } else {
        try {
          await fileIo.rename(temp, path);
        } catch (renameErr) {
          if (await this.fileExistsAsync(path)) {
            this.removeFile(temp);
          } else {
            this.removeFile(temp);
            return '';
          }
        }
      }
    } catch (err) {
      Logger.warn('Cache', `save cover bytes failed: ${(err as BusinessError).message}`);
      this.removeFile(temp);
      return '';
    }
    this.deleteCoverCacheByPath(path);
    this.updateCoverSource(id, sourceType, sourceDetail);
    this.clearCoverMissed(id);
    return path;
  }

  /** 判断字节是否为 PNG（签名 89 50 4E 47 0D 0A 1A 0A）。 */
  private static isPng(data: ArrayBuffer): boolean {
    if (data.byteLength < 8) {
      return false;
    }
    const bytes: Uint8Array = new Uint8Array(data, 0, 8);
    return bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4E && bytes[3] === 0x47 &&
      bytes[4] === 0x0D && bytes[5] === 0x0A && bytes[6] === 0x1A && bytes[7] === 0x0A;
  }

  /** 封面有效性：只认歌曲记录的内容 hash 路径。 */
  resolveCoverPath(song: Song): string {
    if (song.coverPath.length > 0 && this.fileExists(song.coverPath)) {
      return song.coverPath;
    }
    return '';
  }

  /** 把本地封面统一转 PNG 后复制到云文件目录；每首歌独立路径。 */
  async prepareCloudCoverFile(context: common.UIAbilityContext,
    song: Song): Promise<CloudCoverFile | undefined> {
    const source: string = this.resolveCoverPath(song);
    const songKey: string = SongKey.of(song);
    if (source.length === 0 || songKey.length === 0 || context.cloudFileDir.length === 0) {
      return undefined;
    }
    try {
      const data: ArrayBuffer | undefined = this.readFileBytes(source);
      if (data === undefined) {
        return undefined;
      }
      const png: ArrayBuffer | undefined = await this.decodeImageDataPng(data);
      if (png === undefined || png.byteLength === 0) {
        return undefined;
      }
      const fileName: string = `${CacheService.hash(songKey)}.png`;
      const cloudPath: string = `covers/${fileName}`;
      const dir: string = `${context.cloudFileDir}/covers`;
      this.ensureDir(dir);
      const target: string = `${dir}/${fileName}`;
      if (!this.fileExists(target)) {
        if (!this.writeFileBytes(target, png)) {
          return undefined;
        }
      }
      const targetStat: fileIo.Stat = fileIo.statSync(target);
      const result: CloudCoverFile = new CloudCoverFile();
      result.songKey = songKey;
      result.cloudPath = cloudPath;
      result.sizeBytes = targetStat.size;
      result.updatedAt = Math.max(song.modifiedAt, song.addedAt);
      return result;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Cover', `prepare cloud cover failed: ${err.code} ${err.message}`);
      return undefined;
    }
  }

  /** 从云文件目录恢复封面；PNG 直接落盘，异常格式才回退解码转码。 */
  async restoreCloudCoverFile(context: common.UIAbilityContext, songId: string,
    row: CoverFileRow): Promise<string> {
    if (row.cloudPath.length === 0 || songId.length === 0 || context.cloudFileDir.length === 0) {
      return '';
    }
    const source: string = `${context.cloudFileDir}/${row.cloudPath}`;
    if (!(await this.fileExistsAsync(source))) {
      Logger.info('Cover', `cloud cover file not ready: ${source}`);
      return '';
    }
    const data: ArrayBuffer | undefined = await this.readFileBytesAsync(source);
    if (data === undefined) {
      return '';
    }
    if (CacheService.isPng(data)) {
      return await this.saveCoverBytesAsync(songId, data, 'cloud', row.cloudPath);
    }
    return await this.saveCoverFromData(songId, data, 'cloud', row.cloudPath);
  }

  /** 记录封面来源；在线封面标记来源站点，本地封面标记 embedded。 */
  setCoverSource(id: string, sourceType: string, sourceDetail: string): void {
    this.updateCoverSource(id, sourceType, sourceDetail);
  }

  /** 删除歌曲后清理其云音频上传副本；云端行由 CloudSyncService 独立处理。 */
  removeCloudAudioCopy(song: Song): void {
    const key: string = SongKey.of(song);
    if (key.length === 0) {
      return;
    }
    this.removeFile(`${this.cloudAudioDir}/${CacheService.hash(key)}.${this.extensionOf(song.filePath)}`);
  }

  /** 删除本机音频副本，保留封面、歌词与统计。 */
  removeLocalAudioFile(song: Song): void {
    if (song.filePath.length === 0 || song.filePath.startsWith('cloud://')) {
      return;
    }
    this.removeFile(song.filePath);
  }

  /** 删除 files/cloud_library 下按歌曲 id 保存的下载副本。 */
  removeCloudLibraryAudioCopy(context: common.UIAbilityContext, songId: string,
    fileName: string): boolean {
    const extension: string = this.extensionOf(fileName);
    if (songId.length === 0 || extension.length === 0) {
      return false;
    }
    const target: string = `${context.filesDir}/cloud_library/${songId}.${extension}`;
    if (!this.fileExists(target)) {
      return false;
    }
    this.removeFile(target);
    return !this.fileExists(target);
  }

  /** 清理旧 cacheDir/cloud_audio 临时副本；系统云目录文件由 removeCloudFile 负责。 */
  removeLegacyCloudAudioCopy(context: common.UIAbilityContext, song: Song): boolean {
    const key: string = SongKey.of(song);
    if (key.length === 0 || context.cloudFileDir.length > 0) {
      return false;
    }
    const extension: string = this.extensionOf(song.filePath.length > 0
      ? song.filePath : song.cloudPath);
    if (extension.length === 0) {
      return false;
    }
    const target: string = `${context.cacheDir}/cloud_audio/${CacheService.hash(key)}.${extension}`;
    if (!this.fileExists(target)) {
      return false;
    }
    this.removeFile(target);
    return !this.fileExists(target);
  }

  /** 删除 cloudFileDir 下指定相对路径的云文件。 */
  removeCloudFile(context: common.UIAbilityContext, cloudPath: string): void {
    if (cloudPath.length === 0 || context.cloudFileDir.length === 0) {
      return;
    }
    this.removeFile(`${context.cloudFileDir}/${cloudPath}`);
  }

  // ---------------- 云音频文件 ----------------

  /** 把歌曲音频复制到应用云文件目录，由系统云空间自动同步；失败返回 undefined。 */
  async prepareCloudAudioFile(context: common.UIAbilityContext,
    song: Song): Promise<CloudAudioFile | undefined> {
    const source: string = song.filePath;
    if (source.length === 0 || !this.fileExists(source)) {
      return undefined;
    }
    Logger.info('CloudAudio', `cloudFileDir=${context.cloudFileDir}`);
    const cloudDir: string = context.cloudFileDir.length > 0
      ? `${context.cloudFileDir}/audio` : `${context.filesDir}/cloud_audio`;
    this.cloudAudioDir = cloudDir;
    this.ensureDir(this.cloudAudioDir);
    try {
      const sourceStat: fileIo.Stat = fileIo.statSync(source);
      const sourceMtime: number = Math.floor(sourceStat.mtime * MS_PER_SECOND);
      const extension: string = this.extensionOf(source);
      const songKey: string = SongKey.of(song);
      if (songKey.length === 0) {
        return undefined;
      }
      const fileName: string = `${CacheService.hash(songKey)}.${extension}`;
      const target: string = `${this.cloudAudioDir}/${fileName}`;
      let copyNeeded: boolean = true;
      if (this.fileExists(target)) {
        const targetStat: fileIo.Stat = fileIo.statSync(target);
        copyNeeded = targetStat.size !== sourceStat.size ||
          Math.floor(targetStat.mtime * MS_PER_SECOND) !== sourceMtime;
      }
      if (copyNeeded) {
        this.removeFile(target);
        await fileIo.copyFile(source, target);
      }
      const result: CloudAudioFile = new CloudAudioFile();
      result.localPath = target;
      result.fileName = fileName;
      result.sizeBytes = sourceStat.size;
      result.updatedAt = Math.max(song.modifiedAt, song.addedAt);
      return result;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudAudio', `prepare audio failed: ${err.code} ${err.message}`);
      return undefined;
    }
  }

  /** 从应用云文件目录读取音频并复制到本地曲库；文件尚未下发时返回空串。 */
  async restoreCloudAudio(context: common.UIAbilityContext, songId: string,
    row: SongFileRow): Promise<string> {
    if (row.cloudPath.length === 0 || songId.length === 0 || context.cloudFileDir.length === 0) {
      return '';
    }
    if (this.cloudLibraryDir.length === 0) {
      this.cloudLibraryDir = `${context.filesDir}/cloud_library`;
      this.ensureDir(this.cloudLibraryDir);
    }
    const extension: string = this.extensionOf(row.fileName);
    const target: string = `${this.cloudLibraryDir}/${songId}.${extension}`;
    if (this.fileExists(target)) {
      const existing: fileIo.Stat = fileIo.statSync(target);
      if (row.sizeBytes <= 0 || existing.size === row.sizeBytes) {
        return target;
      }
      this.removeFile(target);
    }
    const source: string = `${context.cloudFileDir}/${row.cloudPath}`;
    if (!this.fileExists(source)) {
      Logger.info('CloudAudio', `cloud file not ready: ${source}`);
      return '';
    }
    try {
      await fileIo.copyFile(source, target);
      const copied: fileIo.Stat = fileIo.statSync(target);
      if (row.sizeBytes > 0 && copied.size !== row.sizeBytes) {
        Logger.info('CloudAudio',
          `cloud file size mismatch: ${source} source=${copied.size} expected=${row.sizeBytes}`);
        this.removeFile(target);
        return '';
      }
      return target;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudAudio', `copy cloud file failed: ${err.code} ${err.message}`);
      return '';
    }
  }

  /** 把云端封面复制到普通封面目录，供还原歌曲直接使用；失败返回空串。 */
  removeCoverFile(path: string): void {
    if (path.length === 0 || !path.startsWith(`${this.coverDir}/`)) {
      return;
    }
    this.removeFile(path);
    this.deleteCoverCacheByPath(path);
  }

  /** 从本地音频文件提取内嵌封面并缓存为 <id>.png；没有内嵌封面时返回空串。 */
  async extractEmbeddedCover(filePath: string, id: string): Promise<string> {
    if (filePath.length === 0 || !this.fileExists(filePath)) {
      return '';
    }
    let extractor: media.AVMetadataExtractor | undefined = undefined;
    try {
      extractor = await media.createAVMetadataExtractor();
      const file = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY);
      try {
        const stat: fileIo.Stat = fileIo.statSync(filePath);
        extractor.fdSrc = { fd: file.fd, offset: 0, length: stat.size };
        const pixelMap: image.PixelMap = await extractor.fetchAlbumCover();
        try {
          return await this.saveCover(id, pixelMap);
        } finally {
          try {
            await pixelMap.release();
          } catch (err) {
            // 释放失败时忽略
          }
        }
      } finally {
        fileIo.closeSync(file);
      }
    } catch (err) {
      return '';
    } finally {
      if (extractor !== undefined) {
        try {
          await extractor.release();
        } catch (err) {
          Logger.warn('Cache', `release extractor failed: ${(err as BusinessError).message}`);
        }
      }
    }
  }

  getCoverCacheSize(): number {
    let total: number = 0;
    try {
      const names: string[] = fileIo.listFileSync(this.coverDir);
      for (let i = 0; i < names.length; i++) {
        try {
          total += fileIo.statSync(`${this.coverDir}/${names[i]}`).size;
        } catch (err) {
          Logger.warn('Cache', `stat cover failed: ${(err as BusinessError).message}`);
        }
      }
    } catch (err) {
      Logger.warn('Cache', `list covers failed: ${(err as BusinessError).message}`);
    }
    return total;
  }

  clearCovers(): number {
    let freed: number = 0;
    try {
      const names: string[] = fileIo.listFileSync(this.coverDir);
      for (let i = 0; i < names.length; i++) {
        const path: string = `${this.coverDir}/${names[i]}`;
        try {
          freed += fileIo.statSync(path).size;
        } catch (err) {
          Logger.warn('Cache', `stat cover failed: ${(err as BusinessError).message}`);
        }
        this.removeFile(path);
      }
    } catch (err) {
      Logger.warn('Cache', `list covers failed: ${(err as BusinessError).message}`);
    }
    this.coverCache.clear();
    this.coverCacheSizes.clear();
    this.coverCacheBytes = 0;
    this.clearCoverMisses();
    return freed;
  }

  clearAll(): number {
    return this.clearLyrics() + this.clearCovers();
  }

  /** 读取封面来源。 */
  getCoverSource(id: string): CoverSource {
    const index: CoverSourceEntry[] = this.readCoverIndex();
    for (let i = 0; i < index.length; i++) {
      if (index[i].id === id) {
        return new CoverSource(index[i].sourceType, index[i].sourceDetail);
      }
    }
    return new CoverSource();
  }

  private readCoverIndex(): CoverSourceEntry[] {
    if (this.coverSourceIndex !== undefined) {
      return this.coverSourceIndex;
    }
    let index: CoverSourceEntry[] = [];
    if (this.prefs !== undefined) {
      const raw: string = this.prefsGet('coverIndex', '') as string;
      if (raw.length > 0) {
        try {
          index = JSON.parse(raw) as CoverSourceEntry[];
        } catch (err) {
          index = [];
        }
      }
    }
    this.coverSourceIndex = index;
    return index;
  }

  private updateCoverSource(id: string, sourceType: string, sourceDetail: string): void {
    if (this.prefs === undefined || sourceType.length === 0) {
      return;
    }
    const index: CoverSourceEntry[] = this.readCoverIndex();
    let found: boolean = false;
    for (let i = 0; i < index.length; i++) {
      if (index[i].id === id) {
        index[i].sourceType = sourceType;
        index[i].sourceDetail = sourceDetail;
        found = true;
        break;
      }
    }
    if (!found) {
      const entry = new CoverSourceEntry();
      entry.id = id;
      entry.sourceType = sourceType;
      entry.sourceDetail = sourceDetail;
      index.push(entry);
    }
    this.markCoverSourceDirty();
  }

  private removeCoverSource(id: string): void {
    if (this.prefs === undefined) {
      return;
    }
    const index: CoverSourceEntry[] = this.readCoverIndex();
    const next: CoverSourceEntry[] = [];
    for (let i = 0; i < index.length; i++) {
      if (index[i].id !== id) {
        next.push(index[i]);
      }
    }
    if (next.length !== index.length) {
      this.coverSourceIndex = next;
      this.markCoverSourceDirty();
    }
  }

  /** 封面来源索引合并写盘，避免恢复 N 张封面时做 N 次全量 JSON 写。 */
  private markCoverSourceDirty(): void {
    this.coverSourceDirty = true;
    if (this.coverSourceFlushTimer >= 0) {
      return;
    }
    this.coverSourceFlushTimer = setTimeout(() => {
      this.coverSourceFlushTimer = -1;
      this.flushCoverSourcesNow();
    }, CacheService.COVER_SOURCE_FLUSH_DELAY_MS);
  }

  /** 立即把封面来源索引写入 Preferences；没有变化时直接返回。 */
  flushCoverSources(): void {
    if (this.coverSourceFlushTimer >= 0) {
      clearTimeout(this.coverSourceFlushTimer);
      this.coverSourceFlushTimer = -1;
    }
    this.flushCoverSourcesNow();
  }

  private flushCoverSourcesNow(): void {
    if (!this.coverSourceDirty || this.prefs === undefined) {
      return;
    }
    const index: CoverSourceEntry[] | undefined = this.coverSourceIndex;
    if (index === undefined) {
      return;
    }
    this.coverSourceDirty = false;
    this.prefsPut('coverIndex', JSON.stringify(index));
  }

  // ---------------- 导入 ----------------

  async importAudio(uri: string, id: string): Promise<Song | undefined> {
    return this.buildSongFromPath(uri, id, ROOT_FOLDER_NAME, this.musicDir, true, false, Date.now(), undefined);
  }

  /** 从用户选择的音乐文件夹导入，保留来源文件夹与相对分类名。 */
  async importAudioFromFolder(uri: string, id: string, folderName: string,
    sourceFolder: string, sourceSize: number = 0, sourceModifiedAt: number = 0): Promise<Song | undefined> {
    const song: Song | undefined =
      await this.buildSongFromPath(uri, id, folderName, sourceFolder, true, false, Date.now(), undefined);
    if (song !== undefined) {
      song.size = sourceSize > 0 ? sourceSize : song.size;
      song.modifiedAt = sourceModifiedAt > 0 ? sourceModifiedAt : song.modifiedAt;
    }
    return song;
  }

  /** 同路径文件内容变化时，用原 id 重新复制并解析元数据。 */
  async refreshAudioFromFolder(uri: string, existing: Song, folderName: string,
    sourceFolder: string, sourceSize: number, sourceModifiedAt: number): Promise<Song | undefined> {
    const previous: Song = existing;
    const song: Song | undefined = await this.buildSongFromPath(uri, previous.id, folderName, sourceFolder,
      true, true, previous.addedAt, previous);
    if (song === undefined || song === previous) {
      return undefined;
    }
    song.size = sourceSize > 0 ? sourceSize : song.size;
    song.modifiedAt = sourceModifiedAt > 0 ? sourceModifiedAt : song.modifiedAt;
    return song;
  }

  /**
   * 改名/移动后按新路径重解析元数据并写回歌曲。
   * 内嵌标题优先；无内嵌标题且原标题来自旧文件名时改用新文件名。
   * 返回封面是否变化，供调用方刷新 coverVersion。
   */
  async refreshMovedMetadata(uri: string, song: Song, previousSourcePath: string): Promise<boolean> {
    const filenameTitle: string = CacheService.titleFromUri(uri);
    const wasFilenameTitle: boolean = song.title.length === 0 ||
      song.title === CacheService.titleFromUri(previousSourcePath);
    let title: string = song.title;
    let artist: string = song.artist;
    let album: string = song.album;
    let duration: number = song.durationMs;
    let coverPath: string = song.coverPath;
    let coverChanged: boolean = false;
    let extracted: boolean = false;
    let file: fileIo.File | undefined = undefined;
    let extractor: media.AVMetadataExtractor | undefined = undefined;
    try {
      const candidates: string[] = [];
      if (song.filePath.length > 0) {
        candidates.push(song.filePath);
      }
      if (uri.length > 0 && uri !== song.filePath) {
        candidates.push(uri);
      }
      for (let i = 0; i < candidates.length && file === undefined; i++) {
        try {
          file = this.openSourceFile(candidates[i]);
        } catch (openErr) {
          file = undefined;
        }
      }
      if (file !== undefined) {
        const stat: fileIo.Stat = fileIo.statSync(file.fd);
        extractor = await media.createAVMetadataExtractor();
        extractor.fdSrc = { fd: file.fd, offset: 0, length: stat.size };
        const meta: media.AVMetadata = await extractor.fetchMetadata();
        if (meta.title !== undefined && meta.title.length > 0) {
          title = meta.title;
        }
        else if (wasFilenameTitle) {
          title = filenameTitle;
        }
        if (meta.artist !== undefined && meta.artist.length > 0) {
          artist = meta.artist;
        }
        if (meta.album !== undefined) {
          album = meta.album;
        }
        if (meta.duration !== undefined) {
          const parsed: number = Number(meta.duration);
          if (!Number.isNaN(parsed)) {
            duration = parsed;
          }
        }
        try {
          const pixelMap: image.PixelMap = await extractor.fetchAlbumCover();
          try {
            const saved: string = await this.saveCover(song.id, pixelMap);
            if (saved.length > 0 && saved !== coverPath) {
              coverPath = saved;
              coverChanged = true;
            }
          } finally {
            try {
              await pixelMap.release();
            } catch (releaseErr) {
            }
          }
        } catch (coverErr) {
          Logger.info('Cache', 'no embedded cover on move');
        }
        extracted = true;
      }
    } catch (err) {
      Logger.warn('Cache', `reparse moved metadata failed: ${(err as BusinessError).message}`);
    } finally {
      if (extractor !== undefined) {
        try {
          await extractor.release();
        } catch (releaseErr) {
        }
      }
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (closeErr) {
        }
      }
    }
    if (!extracted && wasFilenameTitle) {
      title = filenameTitle;
    }
    song.title = title;
    song.artist = artist;
    song.album = album;
    song.durationMs = duration;
    song.coverPath = coverPath;
    return coverChanged;
  }

  /** 导入同名 .lrc 歌词到缓存目录，覆盖已有内容，并记录来源路径。 */
  importLyricsFromUri(uri: string, id: string): boolean {
    try {
      const content: string = this.readTextFromSource(uri);
      if (content.length === 0) {
        return false;
      }
      const sourcePath: string = this.localLyricsPath(uri);
      const saved: boolean = this.saveLyrics(id, content, 'local', sourcePath);
      if (saved) {
        Logger.info('Lyrics', `local lrc imported: ${sourcePath}`);
      }
      return saved;
    } catch (err) {
      Logger.warn('Cache', `import lyrics failed: ${(err as BusinessError).message}`);
      return false;
    }
  }

  /** 兼容 URI 与沙箱路径两种入参。 */
  private pathFromUri(uri: string): string {
    if (!uri.startsWith('file://')) {
      return '';
    }
    try {
      const parsed: fileUri.FileUri = new fileUri.FileUri(uri);
      return parsed.path;
    } catch (err) {
      return '';
    }
  }

  /** 用于展示的本地歌词路径：优先把 file:// URI 转成真实路径。 */
  private localLyricsPath(source: string): string {
    if (!source.startsWith('file://')) {
      return source;
    }
    const path: string = this.pathFromUri(source);
    return path.length > 0 ? path : source;
  }

  private readTextFromSource(source: string): string {
    let file: fileIo.File | undefined = undefined;
    try {
      // readTextSync 只接受沙箱路径；picker 返回的 file:// URI 必须用 openSync 打开后按 fd 读取。
      file = fileIo.openSync(source, fileIo.OpenMode.READ_ONLY);
      const stat: fileIo.Stat = fileIo.statSync(file.fd);
      const size: number = Math.min(stat.size, CacheService.MAX_LOCAL_TEXT_BYTES);
      if (size <= 0) {
        return '';
      }
      const buffer: ArrayBuffer = new ArrayBuffer(size);
      const readLen: number = fileIo.readSync(file.fd, buffer);
      if (readLen <= 0) {
        return '';
      }
      return this.decodeLyricsText(new Uint8Array(buffer, 0, readLen));
    } catch (err) {
      const path: string = this.pathFromUri(source);
      if (path.length > 0 && path !== source) {
        try {
          return fileIo.readTextSync(path);
        } catch (fallbackErr) {
          throw new Error((fallbackErr as BusinessError).message);
        }
      }
      throw new Error((err as BusinessError).message);
    } finally {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (closeErr) {
          Logger.warn('Cache', `close lyrics failed: ${(closeErr as BusinessError).message}`);
        }
      }
    }
  }

  /** 按 BOM 选择 UTF-8/UTF-16；无 BOM 时 UTF-8 优先，中文 GBK/GB18030 兜底。 */
  private decodeLyricsText(bytes: Uint8Array): string {
    if (bytes.length >= 2 && bytes[0] === 0xFF && bytes[1] === 0xFE) {
      try {
        return util.TextDecoder.create('utf-16le', { ignoreBOM: true }).decodeToString(bytes);
      } catch (err) {
        Logger.warn('Cache', `decode utf-16le failed: ${(err as BusinessError).message}`);
      }
    }
    if (bytes.length >= 2 && bytes[0] === 0xFE && bytes[1] === 0xFF) {
      try {
        return util.TextDecoder.create('utf-16be', { ignoreBOM: true }).decodeToString(bytes);
      } catch (err) {
        Logger.warn('Cache', `decode utf-16be failed: ${(err as BusinessError).message}`);
      }
    }
    try {
      return util.TextDecoder.create('utf-8', { fatal: true, ignoreBOM: true }).decodeToString(bytes);
    } catch (utf8Err) {
      try {
        return util.TextDecoder.create('gb18030', { ignoreBOM: true }).decodeToString(bytes);
      } catch (gbErr) {
        Logger.warn('Cache', `decode lyrics failed: ${(gbErr as BusinessError).message}`);
        return '';
      }
    }
  }

  private openSourceFile(source: string): fileIo.File {
    try {
      return fileIo.openSync(source, fileIo.OpenMode.READ_ONLY);
    } catch (err) {
      const path: string = this.pathFromUri(source);
      if (path.length > 0 && path !== source) {
        try {
          return fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
        } catch (err2) {
          throw new Error((err2 as BusinessError).message);
        }
      }
      throw new Error((err as BusinessError).message);
    }
  }

  private async buildSongFromPath(sourcePath: string, id: string, folderName: string,
    sourceFolder: string, copyToSandbox: boolean, overwrite: boolean,
    addedAt: number, previous: Song | undefined): Promise<Song | undefined> {
    try {
      let dest: string = sourcePath;
      if (copyToSandbox) {
        const ext: string = this.extensionOf(sourcePath);
        dest = `${this.musicDir}/${id}.${ext}`;
        if (overwrite || !this.fileExists(dest)) {
          const temp: string = `${dest}.tmp`;
          if (this.fileExists(temp)) {
            fileIo.unlinkSync(temp);
          }
          const src = this.openSourceFile(sourcePath);
          try {
            await fileIo.copyFile(src.fd, temp);
          } finally {
            fileIo.closeSync(src);
          }
          if (this.fileExists(dest)) {
            fileIo.unlinkSync(dest);
          }
          await fileIo.rename(temp, dest);
        }
      }

      const stat: fileIo.Stat = fileIo.statSync(dest);
      let sourceStat: fileIo.Stat = stat;
      try {
        sourceStat = fileIo.statSync(sourcePath);
      } catch (err) {
        sourceStat = stat;
      }
      let title: string = previous !== undefined && previous.title.length > 0
        ? previous.title : CacheService.titleFromUri(sourcePath);
      let artist: string = previous !== undefined && previous.artist.length > 0
        ? previous.artist : UNKNOWN_ARTIST;
      let album: string = previous !== undefined ? previous.album : '';
      let duration: number = previous !== undefined ? previous.durationMs : 0;
      let coverPath: string = previous !== undefined ? previous.coverPath : '';
      let tagCustomInfo: Record<string, string> | undefined = undefined;

      try {
        const extractor: media.AVMetadataExtractor = await media.createAVMetadataExtractor();
        try {
        const file = fileIo.openSync(dest, fileIo.OpenMode.READ_ONLY);
        try {
          extractor.fdSrc = { fd: file.fd, offset: 0, length: stat.size };
          const meta: media.AVMetadata = await extractor.fetchMetadata();
          tagCustomInfo = meta.customInfo;
          if (meta.title !== undefined && meta.title.length > 0) {
            title = meta.title;
          }
          if (meta.artist !== undefined && meta.artist.length > 0) {
            artist = meta.artist;
          }
          if (meta.album !== undefined) {
            album = meta.album;
          }
          if (meta.duration !== undefined) {
            const parsed: number = Number(meta.duration);
            if (!Number.isNaN(parsed)) {
              duration = parsed;
            }
          }
          try {
            const pixelMap: image.PixelMap = await extractor.fetchAlbumCover();
            try {
              coverPath = await this.saveCover(id, pixelMap);
            } finally {
              try {
                await pixelMap.release();
              } catch (err) {
                // 释放失败时忽略
              }
            }
          } catch (err) {
            Logger.info('Cache', 'no embedded cover');
          }
        } finally {
          fileIo.closeSync(file);
        }
        } finally {
          await extractor.release();
        }
      } catch (err) {
        Logger.warn('Cache', `metadata extraction skipped: ${(err as BusinessError).message}`);
      }

      // 响度标签：有标签即可直接平衡；无标签的歌曲留给播放时自适应测量。
      const loudnessTag: LoudnessTagInfo | undefined =
        await LoudnessTagService.readTrackGain(dest, tagCustomInfo);
      if (loudnessTag !== undefined) {
        Logger.info('Loudness', `tag gain ${loudnessTag.gainDb}dB (${loudnessTag.source}) for ${title}`);
      }

      const song = new Song();
      song.id = id;
      song.title = title;
      song.artist = artist;
      song.album = album;
      song.durationMs = duration;
      song.filePath = dest;
      song.coverPath = coverPath;
      song.addedAt = addedAt;
      song.sourceFolder = sourceFolder;
      song.sourcePath = sourcePath;
      song.folder = folderName;
      song.size = sourceStat.size;
      song.modifiedAt = sourceStat.mtime * MS_PER_SECOND;
      song.contentHash = previous !== undefined ? previous.contentHash : '';
      song.loudnessGainDb = loudnessTag !== undefined ? loudnessTag.gainDb : 0;
      song.loudnessReady = loudnessTag !== undefined;
      song.loudnessSource = loudnessTag !== undefined ? loudnessTag.source : '';
      return song;
    } catch (err) {
      Logger.error('Cache', `build song failed: ${(err as BusinessError).message}`);
      return previous;
    }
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

  private readFileBytes(path: string): ArrayBuffer | undefined {
    let file: fileIo.File | undefined = undefined;
    try {
      const stat: fileIo.Stat = fileIo.statSync(path);
      if (stat.size <= 0) {
        return undefined;
      }
      const buffer: ArrayBuffer = new ArrayBuffer(stat.size);
      file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
      const readLen: number = fileIo.readSync(file.fd, buffer);
      if (readLen !== stat.size) {
        return undefined;
      }
      return buffer;
    } catch (err) {
      Logger.warn('Cache', `read file bytes failed: ${(err as BusinessError).message}`);
      return undefined;
    } finally {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (err) {
          Logger.warn('Cache', `close file failed: ${(err as BusinessError).message}`);
        }
      }
    }
  }

  private writeFileBytes(path: string, data: ArrayBuffer): boolean {
    let file: fileIo.File | undefined = undefined;
    try {
      file = fileIo.openSync(path,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      return fileIo.writeSync(file.fd, data) > 0;
    } catch (err) {
      Logger.warn('Cache', `write file bytes failed: ${(err as BusinessError).message}`);
      this.removeFile(path);
      return false;
    } finally {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (err) {
          Logger.warn('Cache', `close file failed: ${(err as BusinessError).message}`);
        }
      }
    }
  }

  /** 异步判断文件是否存在；封面恢复等 UI 热路径禁止用同步 IO。 */
  private async fileExistsAsync(path: string): Promise<boolean> {
    if (path.length === 0) {
      return false;
    }
    try {
      return await fileIo.access(path);
    } catch (err) {
      return false;
    }
  }

  /** 异步读取整个文件；失败返回 undefined。 */
  private async readFileBytesAsync(path: string): Promise<ArrayBuffer | undefined> {
    let file: fileIo.File | undefined = undefined;
    try {
      file = await fileIo.open(path, fileIo.OpenMode.READ_ONLY);
      const stat: fileIo.Stat = await fileIo.stat(file.fd);
      if (stat.size <= 0) {
        return undefined;
      }
      const buffer: ArrayBuffer = new ArrayBuffer(stat.size);
      const readLen: number = await fileIo.read(file.fd, buffer);
      if (readLen !== stat.size) {
        return undefined;
      }
      return buffer;
    } catch (err) {
      Logger.warn('Cache', `read file bytes async failed: ${(err as BusinessError).message}`);
      return undefined;
    } finally {
      if (file !== undefined) {
        try {
          await fileIo.close(file);
        } catch (err) {
          Logger.warn('Cache', `close file failed: ${(err as BusinessError).message}`);
        }
      }
    }
  }

  /** 异步写入整个文件；失败时清理残留。 */
  private async writeFileBytesAsync(path: string, data: ArrayBuffer): Promise<boolean> {
    let file: fileIo.File | undefined = undefined;
    try {
      file = await fileIo.open(path,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      return await fileIo.write(file.fd, data) > 0;
    } catch (err) {
      Logger.warn('Cache', `write file bytes async failed: ${(err as BusinessError).message}`);
      this.removeFile(path);
      return false;
    } finally {
      if (file !== undefined) {
        try {
          await fileIo.close(file);
        } catch (err) {
          Logger.warn('Cache', `close file failed: ${(err as BusinessError).message}`);
        }
      }
    }
  }

  private extensionOf(uri: string): string {
    const clean: string = uri.split('?')[0];
    const dot: number = clean.lastIndexOf('.');
    if (dot < 0) {
      return 'mp3';
    }
    const ext: string = clean.substring(dot + 1).toLowerCase();
    if (ext.length === 0 || ext.length > 5) {
      return 'mp3';
    }
    for (let i = 0; i < ext.length; i++) {
      const code: number = ext.charCodeAt(i);
      const isDigit: boolean = code >= 48 && code <= 57;
      const isLower: boolean = code >= 97 && code <= 122;
      if (!isDigit && !isLower) {
        return 'mp3';
      }
    }
    return ext;
  }

  /** 从路径/URI 取去扩展名的文件名，作为无内嵌标题时的歌曲标题。 */
  static titleFromUri(uri: string): string {
    const clean: string = uri.split('?')[0];
    const name: string = clean.substring(clean.lastIndexOf('/') + 1);
    let decoded: string = name;
    try {
      decoded = decodeURIComponent(name);
    } catch (err) {
      decoded = name;
    }
    const dot: number = decoded.lastIndexOf('.');
    const title: string = dot > 0 ? decoded.substring(0, dot) : decoded;
    return title.length > 0 ? title : UNKNOWN_SONG;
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
