import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { noteFailure } from '../../common/SafeTask';
import { Playlist } from '../../model/Playlist';
import { PlaylistMemberRow } from '../../model/PlaylistMemberRow';
import { SongMetaRow } from '../../model/SongMetaRow';
import { SongFileRow } from '../../model/SongFileRow';
import { SongLyricRow } from '../../model/SongLyricRow';
import { CoverFileRow } from '../../model/CoverFileRow';
import { BlockedState } from '../../model/BlockedState';
import { CloudPlaylistDeleteQueue } from './CloudPlaylistDeleteQueue';
import { CloudQueryStore } from './CloudQueryStore';
import { CloudDeleteStore } from './CloudDeleteStore';
import { CloudUploadStore } from './CloudUploadStore';
import { CloudSongFileStore } from './CloudSongFileStore';
import { CloudSongMetaStore, SongMetaDiffResult } from './CloudSongMetaStore';
import { CloudMemberCoverStore } from './CloudMemberCoverStore';
import { CloudLyricStore } from './CloudLyricStore';
import { TABLE_BLOCKED_STATES } from './CloudTableDefinitions';

/**
 * CloudSyncService 向逐表 API 暴露的窄接口：同步库句柄、懒初始化、表注册与调度触发。
 * 状态仍由 CloudSyncService 持有，这里只读/转调，不复制。
 */
export interface CloudTableApiHost {
  init: (context: common.UIAbilityContext) => Promise<boolean>;
  getStore: () => relationalStore.RdbStore | undefined;
  setContext: (context: common.UIAbilityContext) => void;
  scheduleSync: (context: common.UIAbilityContext, table: string) => void;
  syncNow: (context: common.UIAbilityContext, mode: relationalStore.SyncMode, tables: string[]) => Promise<void>;
  hasPlaylistMemberTable: () => boolean;
  hasCoverTable: () => boolean;
  hasBlockedStateTable: () => boolean;
  ensurePlaylistMemberTable: (context: common.UIAbilityContext) => Promise<boolean>;
  ensureCoverTable: (context: common.UIAbilityContext) => Promise<boolean>;
  ensureBlockedStateTable: (context: common.UIAbilityContext) => Promise<boolean>;
  ensureLyricTable: (context: common.UIAbilityContext) => Promise<boolean>;
  loadOwnedSongKeys: (context: common.UIAbilityContext) => Set<string>;
  saveOwnedSongKeys: (context: common.UIAbilityContext, keys: Set<string>) => void;
  savePendingPlaylistDeletes: (context: common.UIAbilityContext, ids: string[]) => void;
}

/**
 * 逐表读写 / 强制上传 / 查询门面：按表族（歌单、歌曲元数据与音频、封面、歌词、屏蔽名单、查询）
 * 归并各 store 的入口。调度、重试、看门狗与表注册仍在 CloudSyncService。
 */
export class CloudTableApi {
  private host: CloudTableApiHost;
  /** 同步关闭/未登录期间删除、待下次同步前上报删除的歌单 id。 */
  private playlistDeleteQueue: CloudPlaylistDeleteQueue;
  private deleteStore: CloudDeleteStore;
  private uploadStore: CloudUploadStore;
  private songFileStore: CloudSongFileStore;
  private songMetaStore: CloudSongMetaStore;
  private memberCoverStore: CloudMemberCoverStore;
  private lyricStore: CloudLyricStore;

  constructor(host: CloudTableApiHost) {
    this.host = host;
    this.playlistDeleteQueue = new CloudPlaylistDeleteQueue({
      init: (context: common.UIAbilityContext): Promise<boolean> => host.init(context),
      getStore: () => host.getStore(),
      save: (context: common.UIAbilityContext, ids: string[]): void => {
        host.savePendingPlaylistDeletes(context, ids);
      }
    });
    this.deleteStore = new CloudDeleteStore(
      (context: common.UIAbilityContext) => host.init(context),
      () => host.getStore(),
      () => host.hasCoverTable(),
      () => host.hasPlaylistMemberTable(),
      (context: common.UIAbilityContext, table: string) => {
        host.syncNow(context, relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST, [table])
          .catch((err: BusinessError) => {
            noteFailure('CloudSync', 'syncNow from delete store', err);
          });
      },
      (context: common.UIAbilityContext, table: string) => host.scheduleSync(context, table));
    this.uploadStore = new CloudUploadStore(
      (context: common.UIAbilityContext) => host.init(context),
      () => host.getStore(),
      (context: common.UIAbilityContext, table: string) => host.scheduleSync(context, table));
    this.songFileStore = new CloudSongFileStore(
      (context: common.UIAbilityContext) => host.init(context),
      () => host.getStore());
    this.songMetaStore = new CloudSongMetaStore(
      (context: common.UIAbilityContext) => host.init(context),
      () => host.getStore(),
      (context: common.UIAbilityContext) => host.loadOwnedSongKeys(context),
      (context: common.UIAbilityContext, keys: Set<string>) => host.saveOwnedSongKeys(context, keys));
    this.memberCoverStore = new CloudMemberCoverStore(
      (context: common.UIAbilityContext) => host.init(context),
      () => host.getStore(),
      () => host.hasPlaylistMemberTable(),
      (context: common.UIAbilityContext) => host.ensurePlaylistMemberTable(context),
      () => host.hasCoverTable(),
      (context: common.UIAbilityContext) => host.ensureCoverTable(context));
    this.lyricStore = new CloudLyricStore({
      init: (context: common.UIAbilityContext): Promise<boolean> => host.init(context),
      getStore: () => host.getStore(),
      ensureTable: (context: common.UIAbilityContext): Promise<boolean> => host.ensureLyricTable(context),
      schedule: (context: common.UIAbilityContext, table: string): void => host.scheduleSync(context, table),
      syncNow: (context: common.UIAbilityContext, table: string): void => {
        host.syncNow(context, relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST, [table])
          .catch((err: BusinessError) => {
            noteFailure('CloudSync', 'syncNow from lyric store', err);
          });
      }
    });
  }

  // ---- 歌单 / 歌单成员 ----

  upsertPlaylists(context: common.UIAbilityContext, playlists: Playlist[],
    schedule: boolean = true): Promise<boolean> {
    return this.uploadStore.upsertPlaylists(context, playlists, schedule);
  }

  forceUploadPlaylists(context: common.UIAbilityContext, playlists: Playlist[]): Promise<boolean> {
    return this.uploadStore.forceUploadPlaylists(context, playlists);
  }

  forceUploadPlaylistMembers(context: common.UIAbilityContext, rows: PlaylistMemberRow[]): Promise<boolean> {
    return this.uploadStore.forceUploadPlaylistMembers(context, rows);
  }

  deletePlaylistRow(context: common.UIAbilityContext, id: string): Promise<boolean> {
    return this.deleteStore.deletePlaylistRow(context, id);
  }

  deletePlaylistMembers(context: common.UIAbilityContext, playlistId: string): Promise<void> {
    return this.deleteStore.deletePlaylistMembers(context, playlistId);
  }

  uploadPlaylistMembersNow(context: common.UIAbilityContext, rows: PlaylistMemberRow[]): Promise<boolean> {
    return this.memberCoverStore.uploadPlaylistMembersNow(context, rows);
  }

  /** 防抖上传队列落盘入口（CloudUploadQueue.applyPlaylistMembers）。 */
  applyPlaylistMembers(context: common.UIAbilityContext, rows: PlaylistMemberRow[]): Promise<boolean> {
    return this.memberCoverStore.applyPlaylistMembers(context, rows);
  }

  /** 载入/重置待上报歌单删除（缓存状态加载、账号切换时调用）。 */
  loadPendingPlaylistDeletes(ids: string[]): void {
    this.playlistDeleteQueue.load(ids);
  }

  /** 记录一条待上报的歌单删除（同步关闭或未登录时调用）。 */
  queuePlaylistDelete(context: common.UIAbilityContext, id: string): void {
    this.host.setContext(context);
    this.playlistDeleteQueue.enqueue(context, id);
  }

  /**
   * 把待上报的歌单删除写入同步表（playlists + playlistmembers 行），
   * 靠 RDB 变更日志在下次同步时传播到云端。
   */
  flushPendingPlaylistDeletes(context: common.UIAbilityContext): Promise<boolean> {
    return this.playlistDeleteQueue.flush(context);
  }

  // ---- 歌曲元数据 / 音频文件 ----

  forceUploadSongMeta(context: common.UIAbilityContext, rows: SongMetaRow[]): Promise<boolean> {
    return this.uploadStore.forceUploadSongMeta(context, rows);
  }

  uploadSongMetaNow(context: common.UIAbilityContext, rows: SongMetaRow[],
    fullUpload: boolean = false): Promise<boolean> {
    return this.songMetaStore.uploadSongMetaNow(context, rows, fullUpload);
  }

  /** 防抖上传队列落盘入口（CloudUploadQueue.applySongMeta）。 */
  applySongMeta(context: common.UIAbilityContext, rows: SongMetaRow[],
    fullUpload: boolean, partial: boolean = false): Promise<SongMetaDiffResult> {
    return this.songMetaStore.applySongMeta(context, rows, fullUpload, partial);
  }

  deleteSongFiles(context: common.UIAbilityContext, songKeys: string[]): Promise<void> {
    return this.deleteStore.deleteSongFiles(context, songKeys);
  }

  deleteSongMetaRows(context: common.UIAbilityContext, songKeys: string[]): Promise<void> {
    return this.deleteStore.deleteSongMetaRows(context, songKeys);
  }

  tombstoneSongMetaRows(context: common.UIAbilityContext, songKeys: string[]): Promise<void> {
    return this.deleteStore.tombstoneSongMetaRows(context, songKeys);
  }

  uploadSongFilesNow(context: common.UIAbilityContext, rows: SongFileRow[],
    force: boolean = false): Promise<boolean> {
    return this.songFileStore.uploadSongFilesNow(context, rows, force);
  }

  // ---- 封面 ----

  /** 立即写入 songcovers 行；同时是防抖上传队列的封面落盘入口。 */
  uploadCoverFilesNow(context: common.UIAbilityContext, rows: CoverFileRow[]): Promise<boolean> {
    return this.memberCoverStore.applyCoverUploads(context, rows);
  }

  deleteCoverFiles(context: common.UIAbilityContext, songKeys: string[]): Promise<void> {
    return this.deleteStore.deleteCoverFiles(context, songKeys);
  }

  // ---- 歌词 ----

  upsertSongLyric(context: common.UIAbilityContext, row: SongLyricRow): Promise<boolean> {
    return this.lyricStore.upsert(context, row);
  }

  upsertSongLyrics(context: common.UIAbilityContext, rows: SongLyricRow[]): Promise<number> {
    return this.lyricStore.upsertMany(context, rows);
  }

  deleteSongLyricRows(context: common.UIAbilityContext, songKeys: string[]): Promise<void> {
    return this.lyricStore.deleteRows(context, songKeys);
  }

  // ---- 屏蔽名单 ----

  async upsertBlockedStates(context: common.UIAbilityContext, states: BlockedState[]): Promise<void> {
    if (states.length === 0) {
      return;
    }
    const ok: boolean = await this.host.init(context);
    const store: relationalStore.RdbStore | undefined = this.host.getStore();
    if (!ok || store === undefined) {
      return;
    }
    if (!this.host.hasBlockedStateTable() && !(await this.host.ensureBlockedStateTable(context))) {
      return;
    }
    try {
      store.beginTransaction();
      for (const state of states) {
        if (state.songKey.length === 0) {
          continue;
        }
        const values: relationalStore.ValuesBucket = {
          'songKey': state.songKey,
          'title': state.title,
          'artist': state.artist,
          'album': state.album,
          'durationSec': state.durationSec,
          'blocked': state.blocked ? 1 : 0,
          'updatedAt': state.updatedAt
        };
        store.insertSync(TABLE_BLOCKED_STATES, values,
          relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      }
      store.commit();
      Logger.info('CloudSync', `blockedstates upserted: ${states.length}`);
      await this.host.syncNow(context, relationalStore.SyncMode.SYNC_MODE_NATIVE_FIRST, [TABLE_BLOCKED_STATES]);
    } catch (error) {
      try {
        store.rollBack();
      } catch (rollbackError) {
        Logger.warn('CloudSync', 'blockedstates rollback failed');
      }
      const err = error as BusinessError;
      Logger.warn('CloudSync', `upsert blockedstates failed: ${err.code} ${err.message}`);
    }
  }

  // ---- 查询（读取本地同步表；云端同步完成后即为最新合并结果） ----

  queryPlaylistMemberships(): Promise<PlaylistMemberRow[]> {
    return CloudQueryStore.queryPlaylistMemberships(this.host.getStore());
  }

  queryPlaylists(): Promise<Playlist[]> {
    return CloudQueryStore.queryPlaylists(this.host.getStore());
  }

  querySongFiles(): Promise<SongFileRow[]> {
    return CloudQueryStore.querySongFiles(this.host.getStore());
  }

  querySongLyrics(): Promise<SongLyricRow[]> {
    return CloudQueryStore.querySongLyrics(this.host.getStore());
  }

  async querySongLyric(songKey: string): Promise<SongLyricRow | undefined> {
    if (songKey.length === 0) {
      return undefined;
    }
    return CloudQueryStore.querySongLyric(this.host.getStore(), songKey);
  }

  queryBlockedStates(): Promise<BlockedState[]> {
    return CloudQueryStore.queryBlockedStates(this.host.getStore());
  }

  queryCoverFiles(): Promise<CoverFileRow[]> {
    return CloudQueryStore.queryCoverFiles(this.host.getStore());
  }

  querySongMeta(): Promise<SongMetaRow[]> {
    return CloudQueryStore.querySongMeta(this.host.getStore());
  }

  /** 本地云端媒体表轻量修订号；供同步完成后的曲库兜底重载判断。 */
  queryMediaRevision(): Promise<string> {
    return CloudQueryStore.queryMediaRevision(this.host.getStore());
  }
}
