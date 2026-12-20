import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { CloudLyricAction, cloudLyricAction, shouldAdoptCloudContent } from '../common/CloudLyricMerge';
import { CloudLyricsRecordSource, cloudLyricsRecordSource } from '../common/CloudLyricsSourceRules';
import { Logger } from '../common/Logger';
import { SongKey } from '../common/SongKey';
import { Song } from '../model/Song';
import { SongLyricRow } from '../model/SongLyricRow';
import { AccountService } from './AccountService';
import { LyricsSource } from './storage/LyricsSource';
import { LyricsCacheAccess } from './storage/LyricsCacheAccess';
import { cloudTableSyncService } from './CloudTableSyncService';

/** 云端 TEXT 行保守上限；超出时只保留本地歌词。 */
const MAX_CLOUD_LYRIC_CHARS: number = 100000;

/**
 * 歌词云同步编排：保存/清除写行，同步后回填与合并，播放时按需拉取。
 * 本地 .lrc 始终是离线快路径；云端 songlyrics 是跨设备副本。
 */
export class CloudLyricsSyncService {
  private static readonly instance: CloudLyricsSyncService = new CloudLyricsSyncService();

  static getInstance(): CloudLyricsSyncService {
    return CloudLyricsSyncService.instance;
  }

  /** 本地保存成功后写入云端行；行先落本地，再由 CloudLyricStore 防抖同步。 */
  async save(context: common.UIAbilityContext, song: Song, content: string,
    sourceType: string, sourceDetail: string): Promise<void> {
    const songKey: string = SongKey.of(song);
    if (songKey.length === 0 || content.length === 0) {
      return;
    }
    if (content.length > MAX_CLOUD_LYRIC_CHARS) {
      Logger.warn('LyricsCloud',
        `skip cloud lyric save: ${song.title} chars=${content.length} limit=${MAX_CLOUD_LYRIC_CHARS}`);
      return;
    }
    const row: SongLyricRow = new SongLyricRow();
    row.songKey = songKey;
    row.content = content;
    row.sourceType = sourceType;
    row.sourceDetail = sourceDetail;
    row.cleared = false;
    row.updatedAt = Date.now();
    await cloudTableSyncService.tables.upsertSongLyric(context, row);
  }

  /** 用户清除歌词：写入 cleared=1 墓碑，其他设备不再自动回填。 */
  async markCleared(context: common.UIAbilityContext, song: Song): Promise<void> {
    const songKey: string = SongKey.of(song);
    if (songKey.length === 0) {
      return;
    }
    const row: SongLyricRow = new SongLyricRow();
    row.songKey = songKey;
    row.content = '';
    row.sourceType = '';
    row.sourceDetail = '';
    row.cleared = true;
    row.updatedAt = Date.now();
    await cloudTableSyncService.tables.upsertSongLyric(context, row);
  }

  /** 只读查询云端歌词记录的来源分类，供歌词来源菜单标注；不写本地歌词。 */
  async queryRecordSource(context: common.UIAbilityContext,
    song: Song): Promise<CloudLyricsRecordSource> {
    if (!AccountService.load().isLoggedIn() || !cloudTableSyncService.isEnabled()) {
      return CloudLyricsRecordSource.NONE;
    }
    const songKey: string = SongKey.of(song);
    if (songKey.length === 0) {
      return CloudLyricsRecordSource.NONE;
    }
    const ready: boolean = await cloudTableSyncService.init(context);
    if (!ready) {
      return CloudLyricsRecordSource.NONE;
    }
    const row: SongLyricRow | undefined = await cloudTableSyncService.tables.querySongLyric(songKey);
    return cloudLyricsRecordSource(row);
  }

  /**
   * 播放/另存为时按需拉取单曲歌词；返回是否由云端处理（正文或墓碑）。
   * force=true 用于手动“云同步”，忽略本地时间戳，直接以云端行为准。
   */
  async pull(context: common.UIAbilityContext, song: Song, cache: LyricsCacheAccess,
    force: boolean = false): Promise<boolean> {
    if (!AccountService.load().isLoggedIn() || !cloudTableSyncService.isEnabled()) {
      return false;
    }
    const songKey: string = SongKey.of(song);
    if (songKey.length === 0) {
      return false;
    }
    const ready: boolean = await cloudTableSyncService.init(context);
    if (!ready) {
      return false;
    }
    const row: SongLyricRow | undefined = await cloudTableSyncService.tables.querySongLyric(songKey);
    if (row === undefined) {
      return false;
    }
    if (force) {
      if (row.cleared) {
        cache.deleteLyrics(song.id);
        cache.markLyricsUserClearedAt(song.id, row.updatedAt);
        return true;
      }
      if (row.content.length === 0) {
        return false;
      }
      return cache.saveLyricsFromCloud(song.id, row.content, row.sourceType, row.sourceDetail,
        row.updatedAt);
    }
    const hasLocal: boolean = cache.hasLyrics(song.id);
    const action: CloudLyricAction = cloudLyricAction(row, hasLocal,
      cache.getLyricsUpdatedAt(song.id), cache.getLyricsClearedAt(song.id), true);
    if (action === CloudLyricAction.APPLY_CONTENT) {
      return cache.saveLyricsFromCloud(song.id, row.content, row.sourceType, row.sourceDetail,
        row.updatedAt);
    }
    if (action === CloudLyricAction.APPLY_CLEARED) {
      if (hasLocal) {
        cache.deleteLyrics(song.id);
      }
      cache.markLyricsUserClearedAt(song.id, row.updatedAt);
      return true;
    }
    return false;
  }

  /**
   * 云同步完成后：当前歌词来源为云同步时，若云端正文与本地不一致，
   * 直接采用云端正文（忽略 updatedAt 冲突判断）。返回是否写回本地。
   */
  async refreshIfCloudDiffers(context: common.UIAbilityContext, song: Song,
    cache: LyricsCacheAccess, isStillCloudApplied: () => boolean): Promise<boolean> {
    if (!AccountService.load().isLoggedIn() || !cloudTableSyncService.isEnabled()) {
      return false;
    }
    if (cache.isLyricsUserCleared(song.id)) {
      return false;
    }
    const songKey: string = SongKey.of(song);
    if (songKey.length === 0) {
      return false;
    }
    const ready: boolean = await cloudTableSyncService.init(context);
    if (!ready) {
      return false;
    }
    const row: SongLyricRow | undefined = await cloudTableSyncService.tables.querySongLyric(songKey);
    if (row === undefined || !isStillCloudApplied()) {
      return false;
    }
    const local: string = cache.loadLyrics(song.id);
    if (!shouldAdoptCloudContent(row, local)) {
      return false;
    }
    const saved: boolean = cache.saveLyricsFromCloud(song.id, row.content, row.sourceType,
      row.sourceDetail, row.updatedAt);
    if (saved) {
      Logger.info('LyricsCloud', `adopt synced cloud lyrics song=${song.id}`);
    }
    return saved;
  }

  /**
   * 同步完成后的本地回填：把云端歌词写入本地，本地无歌词的歌曲也会创建文件。
   * 返回发生变化的本地歌曲 id。
   */
  async materialize(songs: Song[], cache: LyricsCacheAccess): Promise<string[]> {
    const rows: SongLyricRow[] = await cloudTableSyncService.tables.querySongLyrics();
    if (rows.length === 0 || songs.length === 0) {
      return [];
    }
    const rowByKey: Map<string, SongLyricRow> = new Map<string, SongLyricRow>();
    for (const row of rows) {
      if (row.songKey.length > 0) {
        rowByKey.set(row.songKey, row);
      }
    }
    const changed: string[] = [];
    for (const song of songs) {
      const row: SongLyricRow | undefined = rowByKey.get(SongKey.of(song));
      if (row === undefined) {
        continue;
      }
      const hasLocal: boolean = cache.hasCachedLyrics(song.id);
      const action: CloudLyricAction = cloudLyricAction(row, hasLocal,
        cache.getLyricsUpdatedAt(song.id), cache.getLyricsClearedAt(song.id), true);
      if (action === CloudLyricAction.APPLY_CONTENT) {
        if (hasLocal) {
          const local: string = cache.loadLyrics(song.id);
          if (local === row.content) {
            cache.touchLyricsUpdatedAt(song.id, row.updatedAt);
            continue;
          }
        }
        if (cache.saveLyricsFromCloud(song.id, row.content, row.sourceType, row.sourceDetail,
          row.updatedAt)) {
          changed.push(song.id);
        }
      } else if (action === CloudLyricAction.APPLY_CLEARED) {
        const wasCleared: boolean = cache.isLyricsUserCleared(song.id);
        if (hasLocal) {
          cache.deleteLyrics(song.id);
        }
        cache.markLyricsUserClearedAt(song.id, row.updatedAt);
        if (hasLocal || !wasCleared) {
          changed.push(song.id);
        }
      } else if (action === CloudLyricAction.RELEASE_CLEARED) {
        if (cache.isLyricsUserCleared(song.id)) {
          cache.clearLyricsUserCleared(song.id);
          changed.push(song.id);
        }
      }
    }
    return changed;
  }

  /**
   * 首次歌词同步后的本地回填/冲突修正：
   * 旧本地歌词补成云行；本地更新时间较新时覆盖云端行；本地清除较新时补墓碑。
   * 返回写入的行数。
   */
  async reconcileLocal(context: common.UIAbilityContext, songs: Song[],
    cache: LyricsCacheAccess): Promise<number> {
    if (songs.length === 0) {
      return 0;
    }
    const rows: SongLyricRow[] = await cloudTableSyncService.tables.querySongLyrics();
    const rowByKey: Map<string, SongLyricRow> = new Map<string, SongLyricRow>();
    for (const row of rows) {
      if (row.songKey.length > 0) {
        rowByKey.set(row.songKey, row);
      }
    }
    const pending: SongLyricRow[] = [];
    for (const song of songs) {
      const songKey: string = SongKey.of(song);
      if (songKey.length === 0) {
        continue;
      }
      const row: SongLyricRow | undefined = rowByKey.get(songKey);
      const clearedAt: number = cache.getLyricsClearedAt(song.id);
      if (cache.isLyricsUserCleared(song.id)) {
        if (row === undefined || clearedAt > row.updatedAt) {
          const tombstone: SongLyricRow = new SongLyricRow();
          tombstone.songKey = songKey;
          tombstone.cleared = true;
          tombstone.updatedAt = clearedAt > 0 ? clearedAt : Date.now();
          pending.push(tombstone);
        }
        continue;
      }
      if (!cache.hasLyrics(song.id)) {
        continue;
      }
      const localUpdatedAt: number = cache.getLyricsUpdatedAt(song.id);
      if (row !== undefined && localUpdatedAt <= row.updatedAt) {
        continue;
      }
      const content: string = cache.loadLyrics(song.id);
      if (content.length === 0) {
        continue;
      }
      if (content.length > MAX_CLOUD_LYRIC_CHARS) {
        Logger.warn('LyricsCloud',
          `skip cloud lyric reconcile: ${song.title} chars=${content.length}`);
        continue;
      }
      const source: LyricsSource = cache.getLyricsSource(song.id);
      const lyricRow: SongLyricRow = new SongLyricRow();
      lyricRow.songKey = songKey;
      lyricRow.content = content;
      lyricRow.sourceType = source.type;
      lyricRow.sourceDetail = source.detail;
      lyricRow.cleared = false;
      lyricRow.updatedAt = localUpdatedAt > 0 ? localUpdatedAt : Date.now();
      pending.push(lyricRow);
    }
    if (pending.length === 0) {
      return 0;
    }
    const written: number = await cloudTableSyncService.tables.upsertSongLyrics(context, pending);
    Logger.info('LyricsCloud', `reconcile local lyrics rows=${written}/${pending.length}`);
    return written;
  }

  /** 本地保存路径统一入口；失败只记录日志，不影响本地歌词。 */
  saveDetached(context: common.UIAbilityContext | undefined, song: Song, content: string,
    sourceType: string, sourceDetail: string): void {
    if (context === undefined) {
      return;
    }
    this.save(context, song, content, sourceType, sourceDetail)
      .catch((err: BusinessError) => {
        Logger.warn('LyricsCloud', `save cloud lyrics failed: ${err.code} ${err.message}`);
      });
  }

  /** 用户清除歌词后写墓碑；失败只记录日志。 */
  clearDetached(context: common.UIAbilityContext | undefined, song: Song): void {
    if (context === undefined) {
      return;
    }
    this.markCleared(context, song)
      .catch((err: BusinessError) => {
        Logger.warn('LyricsCloud', `clear cloud lyrics failed: ${err.code} ${err.message}`);
      });
  }
}

export const cloudLyricsSyncService: CloudLyricsSyncService = CloudLyricsSyncService.getInstance();
