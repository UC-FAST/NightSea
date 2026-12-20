import { common } from '@kit.AbilityKit';
import { Logger } from '../../common/Logger';
import { Song } from '../../model/Song';
import { SongMetaRow } from '../../model/SongMetaRow';
import { SongFileRow } from '../../model/SongFileRow';
import { CloudSyncPhase } from '../../model/CloudSyncState';
import { SongLibraryStore } from '../../service/storage/SongLibraryStore';
import { cloudTableSyncService } from '../../service/CloudTableSyncService';
import { TABLE_SONG_FILES, TABLE_SONG_META } from '../../service/cloud/CloudTableDefinitions';
import { CloudAudioController } from './CloudAudioController';
import { LibraryMutationController } from './LibraryMutationController';
import { CloudLibraryHost } from './CloudLibraryHost';
import {
  CloudAudioReconcilePlan, CloudMetaKeySets, collectCloudFileCleanupKeys, collectSongFileKeys,
  DeletedSongsPlan, partitionSongMetaKeys, planCloudAudioReconcile, planDeletedSongsReconcile,
  selectMetaOnlyCloudPathClears
} from './CloudLibraryRules';

/** 云端删除对齐与云端音频对齐：决策在 CloudLibraryRules，本类只负责查询、落库与版本号。 */
export class CloudLibraryReconciler {
  private songStore: SongLibraryStore;
  private host: CloudLibraryHost;
  private cloudAudio: CloudAudioController;
  private libraryMutation: LibraryMutationController;
  private reconcilingDeletedSongs: boolean = false;

  constructor(songStore: SongLibraryStore, host: CloudLibraryHost, cloudAudio: CloudAudioController,
    libraryMutation: LibraryMutationController) {
    this.songStore = songStore;
    this.host = host;
    this.cloudAudio = cloudAudio;
    this.libraryMutation = libraryMutation;
  }

  async reconcileDeletedSongsFromCloud(): Promise<void> {
    if (this.reconcilingDeletedSongs) {
      return;
    }
    if (!this.host.cloudAccountLoggedIn() || !cloudTableSyncService.hasTables()) {
      return;
    }
    if (cloudTableSyncService.phase !== CloudSyncPhase.SUCCESS || cloudTableSyncService.lastSyncAt <= 0) {
      return;
    }
    // 只有本次同步实际包含 songmeta + songfiles 时，缺失才代表云端确实没有该歌曲；
    // 表级同步（如 blockedstates）不能触发全库删除对齐。
    if (!cloudTableSyncService.didLastSyncInclude(TABLE_SONG_META) ||
      !cloudTableSyncService.didLastSyncInclude(TABLE_SONG_FILES)) {
      return;
    }
    this.reconcilingDeletedSongs = true;
    try {
      const metas: SongMetaRow[] = await cloudTableSyncService.tables.querySongMeta();
      const metaKeys: CloudMetaKeySets = partitionSongMetaKeys(metas);
      const cloudKeys: Set<string> = metaKeys.liveKeys;
      const deletedKeys: Set<string> = metaKeys.deletedKeys;

      const songs: Song[] = this.host.getSongs();
      const plan: DeletedSongsPlan = planDeletedSongsReconcile(songs, cloudKeys, deletedKeys);
      for (const song of plan.clearCloudPathSongs) {
        song.cloudPath = '';
      }
      const changed: boolean = plan.clearCloudPathSongs.length > 0;
      const staleIds: string[] = plan.staleIds;
      const staleKeys: string[] = plan.staleKeys;
      const keptLocalCount: number = plan.keptLocalCount;
      if (staleIds.length > 0) {
        Logger.info('CloudSync',
          `reconcile deleted songs: tombstone=${deletedKeys.size} keptLocal=${keptLocalCount} ` +
            `removed=${staleIds.length}`);
        await this.libraryMutation.removeRemoteSongs(staleIds);
      }
      if (changed) {
        this.songStore.saveSongs(this.host.getSongs());
        this.host.rebuildSongIndex();
        this.host.bumpLibraryVersion();
      }
      const context: common.UIAbilityContext | undefined = this.host.getContext();
      if (context !== undefined) {
        const files: SongFileRow[] = await cloudTableSyncService.tables.querySongFiles();
        const fileKeys: Set<string> = collectSongFileKeys(files);
        const cleanupKeys: string[] = collectCloudFileCleanupKeys(staleKeys, deletedKeys, fileKeys);
        if (cleanupKeys.length > 0) {
          await cloudTableSyncService.tables.deleteSongFiles(context, cleanupKeys);
        }
      }
    } finally {
      this.reconcilingDeletedSongs = false;
    }
  }

  /**
   * 其他设备清理云端音频/歌曲后的本机对齐：
   * - cloudOnly 条目失去音频行时移除；
   * - 已下载副本在 songmeta 也消失时移除（远端删除歌曲）；
   * - songmeta 仍存在但 songfiles 消失时只清 cloudPath（仅清理云端音频）；
   * - 本次未同步 songmeta 时保留 cloudPath，等待完整同步后再判断。
   */
  async reconcileCloudAudioEntriesFromCloud(): Promise<void> {
    if (this.cloudAudio.isBusy() || !this.host.cloudAccountLoggedIn() || !cloudTableSyncService.hasTables()) {
      return;
    }
    if (cloudTableSyncService.phase !== CloudSyncPhase.SUCCESS || cloudTableSyncService.lastSyncAt <= 0) {
      return;
    }
    if (!cloudTableSyncService.didLastSyncInclude(TABLE_SONG_FILES)) {
      return;
    }
    const files: SongFileRow[] = await cloudTableSyncService.tables.querySongFiles();
    const fileKeys: Set<string> = collectSongFileKeys(files);
    const metaSynced: boolean = cloudTableSyncService.didLastSyncInclude(TABLE_SONG_META);
    let metaKeys: Set<string> = new Set<string>();
    let deletedKeys: Set<string> = new Set<string>();
    if (metaSynced) {
      const metas: SongMetaRow[] = await cloudTableSyncService.tables.querySongMeta();
      const sets: CloudMetaKeySets = partitionSongMetaKeys(metas);
      metaKeys = sets.liveKeys;
      deletedKeys = sets.deletedKeys;
    }
    const songs: Song[] = this.host.getSongs();
    const plan: CloudAudioReconcilePlan = planCloudAudioReconcile(songs, fileKeys, metaSynced, deletedKeys);
    for (const song of plan.clearCloudPathSongs) {
      song.cloudPath = '';
    }
    let changed: boolean = plan.clearCloudPathSongs.length > 0;
    const cloudOnlyRemoveIds: string[] = plan.cloudOnlyRemoveIds;
    if (cloudOnlyRemoveIds.length > 0) {
      Logger.info('CloudSync', `reconcile cloud-only entries without audio: ${cloudOnlyRemoveIds.length}`);
      await this.host.removeCloudOnlyEntries(cloudOnlyRemoveIds);
    }
    if (metaSynced) {
      const remaining: Song[] = this.host.getSongs();
      const cleared: Song[] = selectMetaOnlyCloudPathClears(remaining, fileKeys, metaKeys);
      for (const song of cleared) {
        song.cloudPath = '';
        changed = true;
      }
    }
    if (changed) {
      this.songStore.saveSongs(this.host.getSongs());
      this.host.rebuildSongIndex();
      this.host.bumpLibraryVersion();
    }
  }
}
