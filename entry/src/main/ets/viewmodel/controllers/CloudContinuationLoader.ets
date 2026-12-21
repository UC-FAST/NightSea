import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { SongKey } from '../../common/SongKey';
import { Song } from '../../model/Song';
import { SongMetaRow } from '../../model/SongMetaRow';
import { SongFileRow } from '../../model/SongFileRow';
import { AccountService } from '../../service/AccountService';
import { generateSongId } from '../../common/IdUtil';
import { SongLibraryStore } from '../../service/storage/SongLibraryStore';
import { cloudTableSyncService } from '../../service/CloudTableSyncService';
import { CloudLibraryHost } from './CloudLibraryHost';
import { buildContinuationCandidates } from './CloudLibraryRules';
import { adoptTrustedLoudnessFromSong } from '../../service/cloud/LoudnessCloudRules';

/** 接续查找云端歌曲时最多等待一次云端同步的时间。 */
const CONTINUATION_CLOUD_SYNC_TIMEOUT_MS: number = 8000;

/** 接续回退的云端候选查询与本地 cloudOnly 条目落地。 */
export class CloudContinuationLoader {
  private songStore: SongLibraryStore;
  private host: CloudLibraryHost;

  constructor(songStore: SongLibraryStore, host: CloudLibraryHost) {
    this.songStore = songStore;
    this.host = host;
  }

  /** 接续回退：账号已登录时读取云端候选；云同步开启才先刷新云端表。 */
  async loadContinuationCandidates(): Promise<Song[]> {
    const context: common.UIAbilityContext | undefined = this.host.getContext();
    if (context === undefined || !AccountService.load().isLoggedIn() || !cloudTableSyncService.isEnabled()) {
      return [];
    }
    try {
      const ready: boolean = await cloudTableSyncService.init(context);
      if (!ready) {
        return [];
      }
      if (cloudTableSyncService.isEnabled()) {
        try {
          await cloudTableSyncService.syncNowAndWait(context, CONTINUATION_CLOUD_SYNC_TIMEOUT_MS);
        } catch (error) {
          const err = error as BusinessError;
          Logger.warn('Continue', `cloud sync before continuation failed: ${err.code} ${err.message}`);
        }
      }
      const metas: SongMetaRow[] = await cloudTableSyncService.tables.querySongMeta();
      const files: SongFileRow[] = await cloudTableSyncService.tables.querySongFiles();
      const candidates: Song[] = buildContinuationCandidates(metas, files, (): number => Date.now());
      Logger.info('Continue', `cloud continuation candidates=${candidates.length}`);
      return candidates;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('Continue', `load cloud candidates failed: ${err.code} ${err.message}`);
      return [];
    }
  }

  /** 把接续匹配到的云端候选落为本地 cloudOnly 条目，按 SongKey 去重。 */
  getOrInsertContinuationSongEntry(candidate: Song): Song {
    const candidateKey: string = SongKey.of(candidate);
    const songs: Song[] = this.host.getSongs();
    for (let i = 0; i < songs.length; i++) {
      const song: Song = songs[i];
      if (SongKey.of(song) !== candidateKey) {
        continue;
      }
      let changed: boolean = false;
      if (song.cloudOnly && song.cloudPath.length === 0 && candidate.cloudPath.length > 0) {
        song.cloudPath = candidate.cloudPath;
        changed = true;
      }
      if (adoptTrustedLoudnessFromSong(song, candidate)) {
        changed = true;
      }
      if (changed) {
        this.songStore.saveSongs(songs);
        this.host.rebuildSongIndex();
        this.host.bumpLibraryVersion();
      }
      return song;
    }
    candidate.id = generateSongId();
    this.host.setSongs(songs.concat([candidate]));
    this.songStore.saveSongs(this.host.getSongs());
    this.host.bumpLibraryVersion();
    this.host.rebuildSongIndex();
    Logger.info('Continue', `cloud candidate inserted: ${candidate.id} ${candidate.title}`);
    return candidate;
  }
}
