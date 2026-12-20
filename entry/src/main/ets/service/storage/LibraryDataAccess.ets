import { AudioImportAccess } from './AudioImportAccess';
import { BlocklistSongsStore } from './BlocklistSongsStore';
import { CloudAudioFileAccess } from './CloudAudioFileAccess';
import { CoverCacheAccess } from './CoverCacheAccess';
import { LibraryLoadStatus } from './LibraryLoadStatus';
import { LyricsCacheAccess } from './LyricsCacheAccess';
import { PlayStatsStore } from './PlayStatsStore';
import { PlaylistStore } from './PlaylistStore';
import { SongLibraryStore } from './SongLibraryStore';

/** 曲库加载状态汇总（跨歌曲/歌单/统计/屏蔽仓库）。 */
export interface LibraryStatusAccess {
  getLoadStatus(): LibraryLoadStatus;
}

/** 需要主动落盘的缓存生命周期操作。 */
export interface LibraryStorageLifecycle {
  flushSync(): void;
}

/**
 * LibraryStorageService 暴露的领域访问集合：每个字段都是控制器可直接依赖的窄接口。
 * 组合根 LibraryStorageService 自身只保留设置读写与 init/flush/clearLyricsAndCoverCaches 等生命周期职责。
 */
export class LibraryDataAccess {
  readonly songs: SongLibraryStore;
  readonly playlists: PlaylistStore;
  readonly stats: PlayStatsStore;
  readonly blocklist: BlocklistSongsStore;
  readonly status: LibraryStatusAccess;
  readonly lyrics: LyricsCacheAccess;
  readonly cover: CoverCacheAccess;
  readonly cloudAudio: CloudAudioFileAccess;
  readonly imports: AudioImportAccess;

  constructor(songs: SongLibraryStore, playlists: PlaylistStore, stats: PlayStatsStore,
    blocklist: BlocklistSongsStore, status: LibraryStatusAccess, lyrics: LyricsCacheAccess,
    cover: CoverCacheAccess, cloudAudio: CloudAudioFileAccess, imports: AudioImportAccess) {
    this.songs = songs;
    this.playlists = playlists;
    this.stats = stats;
    this.blocklist = blocklist;
    this.status = status;
    this.lyrics = lyrics;
    this.cover = cover;
    this.cloudAudio = cloudAudio;
    this.imports = imports;
  }
}
