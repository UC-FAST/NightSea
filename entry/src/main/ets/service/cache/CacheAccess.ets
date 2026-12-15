import { AudioImportAccess } from './AudioImportAccess';
import { BlockedSongsStore } from './BlockedSongsStore';
import { CloudAudioFileStore } from './CloudAudioFileStore';
import { CoverCacheAccess } from './CoverCacheAccess';
import { LibraryLoadStatus } from './LoadStatus';
import { LyricsCacheAccess } from './LyricsCacheAccess';
import { PlayStatsStore } from './PlayStatsStore';
import { PlaylistStore } from './PlaylistStore';
import { SongLibraryStore } from './SongLibraryStore';

/** 曲库加载状态汇总（跨歌曲/歌单/统计/屏蔽仓库）。 */
export interface LibraryStatusAccess {
  getLoadStatus(): LibraryLoadStatus;
}

/** 需要主动落盘的缓存生命周期操作。 */
export interface CacheLifecycleAccess {
  flushSync(): void;
}

/**
 * CacheService 暴露的领域访问集合：每个字段都是控制器可直接依赖的窄接口。
 * 组合根 CacheService 自身只保留设置读写与 init/flush/clearAll 等生命周期职责。
 */
export class CacheAccess {
  readonly songs: SongLibraryStore;
  readonly playlists: PlaylistStore;
  readonly stats: PlayStatsStore;
  readonly blocked: BlockedSongsStore;
  readonly status: LibraryStatusAccess;
  readonly lyrics: LyricsCacheAccess;
  readonly cover: CoverCacheAccess;
  readonly cloudAudio: CloudAudioFileStore;
  readonly imports: AudioImportAccess;

  constructor(songs: SongLibraryStore, playlists: PlaylistStore, stats: PlayStatsStore,
    blocked: BlockedSongsStore, status: LibraryStatusAccess, lyrics: LyricsCacheAccess,
    cover: CoverCacheAccess, cloudAudio: CloudAudioFileStore, imports: AudioImportAccess) {
    this.songs = songs;
    this.playlists = playlists;
    this.stats = stats;
    this.blocked = blocked;
    this.status = status;
    this.lyrics = lyrics;
    this.cover = cover;
    this.cloudAudio = cloudAudio;
    this.imports = imports;
  }
}
