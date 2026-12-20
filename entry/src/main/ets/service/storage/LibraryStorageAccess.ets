import { fileExists, removeFile } from '../../common/FileUtil';
import { Song } from '../../model/Song';
import { SongSourceService } from '../SongSourceService';
import { BlockedState } from '../../model/BlockedState';
import { PlayStat } from '../../model/PlayStat';
import { Playlist } from '../../model/Playlist';
import { PlaylistMemberRow } from '../../model/PlaylistMemberRow';
import { BlockedRepository } from './BlockedRepository';
import { BlockedSongsStore } from './BlockedSongsStore';
import { LibraryStatusAccess } from './LibraryDataAccess';
import { LibraryLoadStatus } from './LibraryLoadStatus';
import { PlayStatsRepository } from './PlayStatsRepository';
import { PlayStatsStore } from './PlayStatsStore';
import { PlaylistRepository } from './PlaylistRepository';
import { PlaylistStore } from './PlaylistStore';
import { SongCoverPathUpdate, SongRepository, SongTrackNumberUpdate } from './SongRepository';
import { SongLibraryStore } from './SongLibraryStore';

/**
 * 歌曲库 / 歌单 / 播放统计 / 屏蔽名单的读写访问。
 * repo 在 LibraryStorageService.init 前后通过 provider 解析，保持原有空状态回退语义。
 */
export class LibraryStorageAccess implements SongLibraryStore, PlaylistStore, PlayStatsStore,
  BlockedSongsStore, LibraryStatusAccess {
  private getSongRepo: () => SongRepository;
  private getPlaylistRepo: () => PlaylistRepository;
  private getStatsRepo: () => PlayStatsRepository | undefined;
  private getBlockedRepo: () => BlockedRepository | undefined;
  private getMusicDir: () => string;
  private getCloudLibraryDownloadDir: () => string;
  private getLegacyCloudAudioCacheDir: () => string;
  private removeCoverIfUnused: (path: string, exceptSongId: string, songsInUse: Song[]) => void;
  private deleteLyricsById: (id: string) => void;
  private clearCoverMissedById: (id: string) => void;
  private removeCoverSourceById: (id: string) => void;

  constructor(getSongRepo: () => SongRepository, getPlaylistRepo: () => PlaylistRepository,
    getStatsRepo: () => PlayStatsRepository | undefined,
    getBlockedRepo: () => BlockedRepository | undefined,
    getMusicDir: () => string, getCloudLibraryDownloadDir: () => string,
    getLegacyCloudAudioCacheDir: () => string,
    removeCoverIfUnused: (path: string, exceptSongId: string, songsInUse: Song[]) => void,
    deleteLyricsById: (id: string) => void, clearCoverMissedById: (id: string) => void,
    removeCoverSourceById: (id: string) => void) {
    this.getSongRepo = getSongRepo;
    this.getPlaylistRepo = getPlaylistRepo;
    this.getStatsRepo = getStatsRepo;
    this.getBlockedRepo = getBlockedRepo;
    this.getMusicDir = getMusicDir;
    this.getCloudLibraryDownloadDir = getCloudLibraryDownloadDir;
    this.getLegacyCloudAudioCacheDir = getLegacyCloudAudioCacheDir;
    this.removeCoverIfUnused = removeCoverIfUnused;
    this.deleteLyricsById = deleteLyricsById;
    this.clearCoverMissedById = clearCoverMissedById;
    this.removeCoverSourceById = removeCoverSourceById;
  }

  // ---------------- 歌曲库 ----------------

  setSongsChangedListener(listener: (() => void) | undefined): void {
    this.getSongRepo().setSongsChangedListener(listener);
  }

  didSongsLoadFail(): boolean {
    return this.getSongRepo().didLoadFail();
  }

  loadSongsFromPrefs(): Song[] {
    return this.getSongRepo().loadFromPrefs();
  }

  saveSongsToPrefs(songs: Song[]): void {
    this.getSongRepo().saveToPrefs(songs);
  }

  loadSongs(): Song[] {
    return this.getSongRepo().load();
  }

  saveSongs(songs: Song[]): void {
    this.getSongRepo().save(songs);
  }

  saveFolderDeltaAsync(added: Song[], updated: Song[], removedIds: string[]): Promise<boolean> {
    return this.getSongRepo().saveFolderDeltaAsync(added, updated, removedIds);
  }

  updateSongCoverPaths(updates: SongCoverPathUpdate[]): boolean {
    return this.getSongRepo().updateCoverPaths(updates);
  }

  updateSongTrackNumbers(updates: SongTrackNumberUpdate[]): boolean {
    return this.getSongRepo().updateTrackNumbers(updates);
  }

  updateSongLoudness(id: string, gainDb: number, peak: number, ready: boolean, source: string): boolean {
    return this.getSongRepo().updateLoudness(id, gainDb, peak, ready, source);
  }

  hasFile(path: string): boolean {
    return fileExists(path);
  }

  isOwnedAudioPath(path: string): boolean {
    if (path.length === 0) {
      return false;
    }
    const musicDir: string = this.getMusicDir();
    const cloudLibraryDownloadDir: string = this.getCloudLibraryDownloadDir();
    const legacyCloudAudioCacheDir: string = this.getLegacyCloudAudioCacheDir();
    return (musicDir.length > 0 && path.startsWith(`${musicDir}/`)) ||
      (cloudLibraryDownloadDir.length > 0 && path.startsWith(`${cloudLibraryDownloadDir}/`)) ||
      (legacyCloudAudioCacheDir.length > 0 && path.startsWith(`${legacyCloudAudioCacheDir}/`));
  }

  deleteSong(song: Song, songsInUse: Song[] = []): void {
    if (this.isOwnedAudioPath(song.filePath)) {
      removeFile(song.filePath);
    } else {
      SongSourceService.release(song);
    }
    this.removeCoverIfUnused(song.coverPath, song.id, songsInUse);
    this.deleteLyricsById(song.id);
    this.clearCoverMissedById(song.id);
    this.removeCoverSourceById(song.id);
  }

  // ---------------- 自建歌单 ----------------

  didPlaylistsLoadFail(): boolean {
    return this.getPlaylistRepo().didLoadFail();
  }

  loadPlaylists(): Playlist[] {
    return this.getPlaylistRepo().load();
  }

  savePlaylists(playlists: Playlist[]): void {
    this.getPlaylistRepo().save(playlists);
  }

  loadPlaylistMemberships(): PlaylistMemberRow[] {
    return this.getPlaylistRepo().loadMemberships();
  }

  upsertPlaylistMemberships(rows: PlaylistMemberRow[]): void {
    this.getPlaylistRepo().upsertMemberships(rows);
  }

  deletePlaylistMemberships(playlistId: string): void {
    this.getPlaylistRepo().deleteMemberships(playlistId);
  }

  loadPlaylistsFromPrefs(): Playlist[] {
    return this.getPlaylistRepo().loadFromPrefs();
  }

  savePlaylistsToPrefs(playlists: Playlist[]): void {
    this.getPlaylistRepo().saveToPrefs(playlists);
  }

  // ---------------- 播放统计 ----------------

  didPlayStatsLoadFail(): boolean {
    const repo: PlayStatsRepository | undefined = this.getStatsRepo();
    return repo !== undefined ? repo.didLoadFail() : true;
  }

  loadPlayStats(): PlayStat[] {
    const repo: PlayStatsRepository | undefined = this.getStatsRepo();
    return repo !== undefined ? repo.load() : [];
  }

  savePlayStats(stats: PlayStat[]): void {
    const repo: PlayStatsRepository | undefined = this.getStatsRepo();
    if (repo !== undefined) {
      repo.save(stats);
    }
  }

  savePlayStat(stat: PlayStat): boolean {
    const repo: PlayStatsRepository | undefined = this.getStatsRepo();
    return repo !== undefined ? repo.saveOne(stat) : false;
  }

  loadPlayStatsFromPrefs(): PlayStat[] {
    const repo: PlayStatsRepository | undefined = this.getStatsRepo();
    return repo !== undefined ? repo.loadFromPrefs() : [];
  }

  savePlayStatsToPrefs(stats: PlayStat[]): void {
    const repo: PlayStatsRepository | undefined = this.getStatsRepo();
    if (repo !== undefined) {
      repo.saveToPrefs(stats);
    }
  }

  // ---------------- 屏蔽名单 ----------------

  didBlockedStatesLoadFail(): boolean {
    const repo: BlockedRepository | undefined = this.getBlockedRepo();
    return repo !== undefined ? repo.didStatesLoadFail() : true;
  }

  didBlockedIdsLoadFail(): boolean {
    const repo: BlockedRepository | undefined = this.getBlockedRepo();
    return repo !== undefined ? repo.didIdsLoadFail() : true;
  }

  loadBlockedStates(): BlockedState[] {
    const repo: BlockedRepository | undefined = this.getBlockedRepo();
    return repo !== undefined ? repo.loadStates() : [];
  }

  saveBlockedStates(states: BlockedState[]): void {
    const repo: BlockedRepository | undefined = this.getBlockedRepo();
    if (repo !== undefined) {
      repo.saveStates(states);
    }
  }

  loadBlockedIds(): string[] {
    const repo: BlockedRepository | undefined = this.getBlockedRepo();
    return repo !== undefined ? repo.loadIds() : [];
  }

  saveBlockedIds(ids: string[]): void {
    const repo: BlockedRepository | undefined = this.getBlockedRepo();
    if (repo !== undefined) {
      repo.saveIds(ids);
    }
  }

  loadBlockedStatesFromPrefs(): BlockedState[] {
    const repo: BlockedRepository | undefined = this.getBlockedRepo();
    return repo !== undefined ? repo.loadStatesFromPrefs() : [];
  }

  saveBlockedStatesToPrefs(states: BlockedState[]): void {
    const repo: BlockedRepository | undefined = this.getBlockedRepo();
    if (repo !== undefined) {
      repo.saveStatesToPrefs(states);
    }
  }

  // ---------------- 加载状态 ----------------

  getLoadStatus(): LibraryLoadStatus {
    const status: LibraryLoadStatus = new LibraryLoadStatus();
    const statsRepo: PlayStatsRepository | undefined = this.getStatsRepo();
    const blockedRepo: BlockedRepository | undefined = this.getBlockedRepo();
    status.songsFailed = this.getSongRepo().didLoadFail();
    status.playlistsFailed = this.getPlaylistRepo().didLoadFail();
    status.membershipsFailed = this.getPlaylistRepo().didMembershipsLoadFail();
    status.playStatsFailed = statsRepo !== undefined ? statsRepo.didLoadFail() : true;
    status.blockedStatesFailed = blockedRepo !== undefined ? blockedRepo.didStatesLoadFail() : true;
    status.blockedIdsFailed = blockedRepo !== undefined ? blockedRepo.didIdsLoadFail() : true;
    return status;
  }
}
