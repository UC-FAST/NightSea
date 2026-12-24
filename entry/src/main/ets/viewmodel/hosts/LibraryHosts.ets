import { UIContext } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { CoverFileRow } from '../../model/CoverFileRow';
import { Playlist } from '../../model/Playlist';
import { Song } from '../../model/Song';
import { SongMetaRow } from '../../model/SongMetaRow';
import { BlocklistHost } from '../controllers/BlocklistController';
import { CoverHost } from '../controllers/CoverController';
import { MusicFolderAutoSyncHost } from '../controllers/MusicFolderAutoSyncScheduler';
import { ImportHost } from '../controllers/ImportController';
import { LibraryMutationHost } from '../controllers/LibraryMutationController';
import { MusicFolderListControllerHost } from '../controllers/MusicFolderListController';
import { MusicFolderSyncHost } from '../controllers/MusicFolderSyncController';
import { PlaylistHost } from '../controllers/PlaylistController';
import { SongShareExportHost } from '../controllers/SongShareExportController';
import { NasImportHost } from '../../service/nas/NasImportSession';

/** 曲库/歌单/文件夹/导入/封面/分享相关 Host 需要的最小宿主状态读写口。 */
export interface LibraryHostContext {
  getContext: () => common.UIAbilityContext | undefined;
  getUiContext: () => UIContext | undefined;
  showToast: (message: string, durationMs?: number) => void;
  isNasTabPageActive: () => boolean;
  cloudAccountLoggedIn: () => boolean;
  isInitialized: () => boolean;
  isImporting: () => boolean;
  isMusicFolderSyncing: () => boolean;
  isPlaying: () => boolean;
  isFavorite: (id: string) => boolean;
  getSongs: () => Song[];
  setSongs: (songs: Song[]) => void;
  getPlaylists: () => Playlist[];
  setPlaylists: (playlists: Playlist[]) => void;
  songById: (id: string) => Song | undefined;
  currentSong: () => Song | undefined;
  indexOfId: (id: string) => number;
  firstVisibleSongIndex: () => number;
  selectFirstVisibleSongIfNeeded: () => void;
  rebuildSongIndex: () => void;
  setSongIndexEntry: (id: string, index: number) => void;
  notifyMissingSongs: (count: number) => void;
  rebuildAndPersistPlaylistSongIds: () => void;
  removeIdsFromPlaylists: (ids: string[]) => void;
  removeSongs: (ids: string[]) => Promise<void>;
  removeSongsForMusicFolderSync: (ids: string[]) => Promise<void>;
  nextVisibleIndexIn: (songs: Song[], startIndex: number) => number;
  isCloudSyncEnabled: () => boolean;
  publishImportedSong: (song: Song) => void;
  applySort: (persist: boolean) => void;
  bumpLibraryVersion: () => void;
  getCurrentIndex: () => number;
  setCurrentIndex: (index: number) => void;
  getPlaylistVersion: () => number;
  bumpPlaylistVersion: () => void;
  applyBlocklistStatesToNewSongs: () => void;
  setAudioFavoriteState: (favorite: boolean) => void;
  getBlocklistIds: () => string[];
  setBlocklistIds: (ids: string[]) => void;
  setPlaying: (playing: boolean) => void;
  setSeeking: (seeking: boolean) => void;
  setPositionMs: (positionMs: number) => void;
  setDurationMs: (durationMs: number) => void;
  getPlayQueueIds: () => string[];
  setPlayQueueIds: (ids: string[]) => void;
  bumpQueueVersion: () => void;
  setQueueRemovedAt: (index: number) => void;
  rebuildShuffleOrder: () => void;
  playIndex: (index: number) => void;
  nextTrack: () => void;
  nextPlayableIndex: (index: number, step: number) => number;
  audioStop: () => Promise<void>;
  isBlocklisted: (id: string) => boolean;
  saveProgress: () => void;
  resetLyrics: () => void;
  loadLyricsFromCache: (song: Song) => void;
  recomputeLyricsSourceSignature: () => void;
  bumpCoverVersion: () => void;
  getCloudCoverForSong: (song: Song) => CoverFileRow | undefined;
  pushSongCovers: (force?: boolean) => void;
  pauseCloudCoverQueue: (paused: boolean) => void;
  onCoverRestoreResumed: () => void;
  uploadSongCoversAfterCoverFetch: (songs: Song[]) => Promise<void>;
  pushPlaylistToCloud: (playlist: Playlist) => Promise<void>;
  markPlaylistMembershipPending: (playlistId: string) => void;
  removePlaylistFromCloud: (id: string) => Promise<void>;
  localCloudPlaylists: () => Playlist[];
  reloadPlaylistsFromCloud: () => Promise<void>;
  forceUploadNasConnections: () => Promise<number>;
  buildSongMetaRows: () => SongMetaRow[];
  markNasConnectionsPending: (ids: string[]) => void;
  removeNasConnectionState: (id: string) => void;
  clearCloudStatusForKeys: (keys: string[]) => void;
  autoUploadImportedSongs: (songs: Song[]) => void;
  requestNotificationPermission: () => Promise<boolean>;
  setMusicFolderSyncing: (syncing: boolean) => void;
  getMusicFolderUris: () => string[];
  setMusicFolderUris: (uris: string[]) => void;
  setMusicFolderSyncUri: (uri: string) => void;
  getMusicFolderSyncIndex: () => number;
  setMusicFolderSyncIndex: (index: number) => void;
  getMusicFolderSyncTotal: () => number;
  setMusicFolderSyncTotal: (total: number) => void;
  setMusicFolderSyncProcessed: (processed: number) => void;
  setMusicFolderSyncScanned: (scanned: number) => void;
  getMusicFolderSyncBaseCount: () => number;
  setMusicFolderSyncBaseCount: (count: number) => void;
  getMusicFolderSyncAddedCount: () => number;
  setMusicFolderSyncAddedCount: (count: number) => void;
  getMusicFolderSyncStartedAt: () => number;
  setMusicFolderSyncStartedAt: (value: number) => void;
  getMusicFolderSyncProgressAt: () => number;
  setMusicFolderSyncProgressAt: (value: number) => void;
  getMusicFolderSyncSession: () => number;
  setMusicFolderSyncSession: (session: number) => void;
  syncMusicFolder: (uri: string, showToast: boolean) => Promise<void>;
  recoverStaleFolderState: (now: number) => void;
  setImporting: (importing: boolean) => void;
  getMusicFolderAutoSyncKeys: () => string[];
  setMusicFolderAutoSyncKeys: (keys: string[]) => void;
  setFolderAutoSyncing: (syncing: boolean) => void;
  syncMusicFoldersAuto: (uris: string[]) => Promise<void>;
  prepareLyricsForSave: (song: Song) => Promise<string>;
}

export interface LibraryHosts {
  playlist: PlaylistHost;
  musicFolderSync: MusicFolderSyncHost;
  musicFolderRegistry: MusicFolderListControllerHost;
  importHost: ImportHost;
  cover: CoverHost;
  blocklist: BlocklistHost;
  libraryMutation: LibraryMutationHost;
  nasImport: NasImportHost;
  musicFolderAutoSync: MusicFolderAutoSyncHost;
  songShareExport: SongShareExportHost;
}

function libraryToast(ctx: LibraryHostContext, message: string, durationMs?: number): void {
  ctx.showToast(message, durationMs);
}

export function buildLibraryHosts(ctx: LibraryHostContext): LibraryHosts {
  const playlist: PlaylistHost = {
    getContext: () => ctx.getContext(),
    cloudAccountLoggedIn: (): boolean => ctx.cloudAccountLoggedIn(),
    getSongs: (): Song[] => ctx.getSongs(),
    getCurrentIndex: (): number => ctx.getCurrentIndex(),
    getCurrentSong: (): Song | undefined => ctx.currentSong(),
    getPlaylists: (): Playlist[] => ctx.getPlaylists(),
    setPlaylists: (playlists: Playlist[]): void => ctx.setPlaylists(playlists),
    getPlaylistVersion: (): number => ctx.getPlaylistVersion(),
    bumpPlaylistVersion: (): void => ctx.bumpPlaylistVersion(),
    indexOfId: (id: string): number => ctx.indexOfId(id),
    songById: (id: string): Song | undefined => ctx.songById(id),
    pushPlaylistToCloud: (item: Playlist): Promise<void> => ctx.pushPlaylistToCloud(item),
    markPlaylistMembershipPending: (playlistId: string): void =>
      ctx.markPlaylistMembershipPending(playlistId),
    removePlaylistFromCloud: (id: string): Promise<void> => ctx.removePlaylistFromCloud(id),
    localCloudPlaylists: (): Playlist[] => ctx.localCloudPlaylists(),
    buildSongMetaRows: (): SongMetaRow[] => ctx.buildSongMetaRows(),
    reloadPlaylistsFromCloud: (): Promise<void> => ctx.reloadPlaylistsFromCloud(),
    forceUploadNasConnections: (): Promise<number> => ctx.forceUploadNasConnections(),
    setAudioFavoriteState: (favorite: boolean): void => ctx.setAudioFavoriteState(favorite)
  };

  const musicFolderSync: MusicFolderSyncHost = {
    getContext: () => ctx.getContext(),
    showToast: (message: string, durationMs?: number): void => libraryToast(ctx, message, durationMs),
    requestNotificationPermission: (): Promise<boolean> => ctx.requestNotificationPermission(),
    isImporting: (): boolean => ctx.isImporting(),
    isMusicFolderSyncing: (): boolean => ctx.isMusicFolderSyncing(),
    setMusicFolderSyncing: (syncing: boolean): void => ctx.setMusicFolderSyncing(syncing),
    getMusicFolderUris: (): string[] => ctx.getMusicFolderUris(),
    getSongs: (): Song[] => ctx.getSongs(),
    setSongs: (songs: Song[]): void => ctx.setSongs(songs),
    rebuildSongIndex: (): void => ctx.rebuildSongIndex(),
    getCurrentIndex: (): number => ctx.getCurrentIndex(),
    setCurrentIndex: (index: number): void => ctx.setCurrentIndex(index),
    setPlaying: (playing: boolean): void => ctx.setPlaying(playing),
    setPositionMs: (positionMs: number): void => ctx.setPositionMs(positionMs),
    setDurationMs: (durationMs: number): void => ctx.setDurationMs(durationMs),
    getPlayQueueIds: (): string[] => ctx.getPlayQueueIds(),
    setPlayQueueIds: (ids: string[]): void => ctx.setPlayQueueIds(ids),
    bumpQueueVersion: (): void => ctx.bumpQueueVersion(),
    removeIdsFromPlaylists: (ids: string[]): void => ctx.removeIdsFromPlaylists(ids),
    rebuildShuffleOrder: (): void => ctx.rebuildShuffleOrder(),
    applySort: (persist: boolean): void => ctx.applySort(persist),
    bumpLibraryVersion: (): void => ctx.bumpLibraryVersion(),
    selectFirstVisibleSongIfNeeded: (): void => ctx.selectFirstVisibleSongIfNeeded(),
    bumpCoverVersion: (): void => ctx.bumpCoverVersion(),
    indexOfId: (id: string): number => ctx.indexOfId(id),
    loadLyricsFromCache: (song: Song): void => ctx.loadLyricsFromCache(song),
    saveProgress: (): void => ctx.saveProgress(),
    audioStop: (): Promise<void> => ctx.audioStop(),
    isBlocklisted: (id: string): boolean => ctx.isBlocklisted(id),
    applyBlocklistStatesToNewSongs: (): void => ctx.applyBlocklistStatesToNewSongs(),
    uploadSongCoversAfterCoverFetch: (songs: Song[]): Promise<void> =>
      ctx.uploadSongCoversAfterCoverFetch(songs),
    autoUploadImportedSongs: (songs: Song[]): void => ctx.autoUploadImportedSongs(songs),
    recomputeLyricsSourceSignature: (): void => ctx.recomputeLyricsSourceSignature(),
    removeSongsForMusicFolderSync: (ids: string[]): Promise<void> => ctx.removeSongsForMusicFolderSync(ids),
    publishImportedSong: (song: Song): void => ctx.publishImportedSong(song),
    setMusicFolderSyncUri: (uri: string): void => ctx.setMusicFolderSyncUri(uri),
    getMusicFolderSyncIndex: (): number => ctx.getMusicFolderSyncIndex(),
    setMusicFolderSyncIndex: (index: number): void => ctx.setMusicFolderSyncIndex(index),
    getMusicFolderSyncTotal: (): number => ctx.getMusicFolderSyncTotal(),
    setMusicFolderSyncTotal: (total: number): void => ctx.setMusicFolderSyncTotal(total),
    setMusicFolderSyncProcessed: (processed: number): void => ctx.setMusicFolderSyncProcessed(processed),
    setMusicFolderSyncScanned: (scanned: number): void => ctx.setMusicFolderSyncScanned(scanned),
    getMusicFolderSyncBaseCount: (): number => ctx.getMusicFolderSyncBaseCount(),
    setMusicFolderSyncBaseCount: (count: number): void => ctx.setMusicFolderSyncBaseCount(count),
    getMusicFolderSyncAddedCount: (): number => ctx.getMusicFolderSyncAddedCount(),
    setMusicFolderSyncAddedCount: (count: number): void => ctx.setMusicFolderSyncAddedCount(count),
    getMusicFolderSyncStartedAt: (): number => ctx.getMusicFolderSyncStartedAt(),
    setMusicFolderSyncStartedAt: (value: number): void => ctx.setMusicFolderSyncStartedAt(value),
    getMusicFolderSyncProgressAt: (): number => ctx.getMusicFolderSyncProgressAt(),
    setMusicFolderSyncProgressAt: (value: number): void => ctx.setMusicFolderSyncProgressAt(value),
    getMusicFolderSyncSession: (): number => ctx.getMusicFolderSyncSession(),
    setMusicFolderSyncSession: (session: number): void => ctx.setMusicFolderSyncSession(session)
  };

  const musicFolderRegistry: MusicFolderListControllerHost = {
    getContext: () => ctx.getContext(),
    showToast: (message: string, durationMs?: number): void => libraryToast(ctx, message, durationMs),
    isImporting: (): boolean => ctx.isImporting(),
    isMusicFolderSyncing: (): boolean => ctx.isMusicFolderSyncing(),
    getMusicFolderUris: (): string[] => ctx.getMusicFolderUris(),
    setMusicFolderUris: (uris: string[]): void => ctx.setMusicFolderUris(uris),
    getSongs: (): Song[] => ctx.getSongs(),
    removeSongs: (ids: string[]): Promise<void> => ctx.removeSongs(ids),
    syncMusicFolder: (uri: string, showToast: boolean): Promise<void> => ctx.syncMusicFolder(uri, showToast)
  };

  const importHost: ImportHost = {
    getContext: () => ctx.getContext(),
    getUiContext: () => ctx.getUiContext(),
    showToast: (message: string, durationMs?: number): void => libraryToast(ctx, message, durationMs),
    requestNotificationPermission: (): Promise<boolean> => ctx.requestNotificationPermission(),
    isInitialized: (): boolean => ctx.isInitialized(),
    isImporting: (): boolean => ctx.isImporting(),
    setImporting: (importing: boolean): void => ctx.setImporting(importing),
    getSongs: (): Song[] => ctx.getSongs(),
    setSongs: (songs: Song[]): void => ctx.setSongs(songs),
    getCurrentIndex: (): number => ctx.getCurrentIndex(),
    setCurrentIndex: (index: number): void => ctx.setCurrentIndex(index),
    setDurationMs: (durationMs: number): void => ctx.setDurationMs(durationMs),
    applySort: (persist: boolean): void => ctx.applySort(persist),
    bumpLibraryVersion: (): void => ctx.bumpLibraryVersion(),
    selectFirstVisibleSongIfNeeded: (): void => ctx.selectFirstVisibleSongIfNeeded(),
    indexOfId: (id: string): number => ctx.indexOfId(id),
    firstVisibleSongIndex: (): number => ctx.firstVisibleSongIndex(),
    loadLyricsFromCache: (song: Song): void => ctx.loadLyricsFromCache(song),
    saveProgress: (): void => ctx.saveProgress(),
    playIndex: (index: number): void => ctx.playIndex(index),
    isBlocklisted: (id: string): boolean => ctx.isBlocklisted(id),
    uploadSongCoversAfterCoverFetch: (songs: Song[]): Promise<void> =>
      ctx.uploadSongCoversAfterCoverFetch(songs),
    autoUploadImportedSongs: (songs: Song[]): void => ctx.autoUploadImportedSongs(songs),
    rebuildAndPersistPlaylistSongIds: (): void => ctx.rebuildAndPersistPlaylistSongIds(),
    applyBlocklistStatesToNewSongs: (): void => ctx.applyBlocklistStatesToNewSongs(),
    getMusicFolderUris: (): string[] => ctx.getMusicFolderUris(),
    recoverStaleFolderState: (now: number): void => ctx.recoverStaleFolderState(now)
  };

  const cover: CoverHost = {
    getSongs: (): Song[] => ctx.getSongs(),
    getCurrentSong: (): Song | undefined => ctx.currentSong(),
    getContext: () => ctx.getContext(),
    isInitialized: (): boolean => ctx.isInitialized(),
    bumpCoverVersion: (): void => ctx.bumpCoverVersion(),
    getCloudCoverForSong: (song: Song): CoverFileRow | undefined => ctx.getCloudCoverForSong(song),
    pushSongCovers: (force: boolean = false): void => ctx.pushSongCovers(force),
    pauseCloudCoverQueue: (paused: boolean): void => ctx.pauseCloudCoverQueue(paused),
    onCoverRestoreResumed: (): void => ctx.onCoverRestoreResumed()
  };

  const blocklist: BlocklistHost = {
    getSongs: (): Song[] => ctx.getSongs(),
    getCurrentIndex: (): number => ctx.getCurrentIndex(),
    setCurrentIndex: (index: number): void => ctx.setCurrentIndex(index),
    getSongById: (id: string): Song | undefined => ctx.songById(id),
    getCurrentSong: (): Song | undefined => ctx.currentSong(),
    isFavorite: (id: string): boolean => ctx.isFavorite(id),
    isPlaying: (): boolean => ctx.isPlaying(),
    setPlaying: (playing: boolean): void => ctx.setPlaying(playing),
    setPositionMs: (positionMs: number): void => ctx.setPositionMs(positionMs),
    setDurationMs: (durationMs: number): void => ctx.setDurationMs(durationMs),
    getBlocklistIds: (): string[] => ctx.getBlocklistIds(),
    setBlocklistIds: (ids: string[]): void => ctx.setBlocklistIds(ids),
    loadLyricsFromCache: (song: Song): void => ctx.loadLyricsFromCache(song),
    saveProgress: (): void => ctx.saveProgress(),
    nextTrack: (): void => ctx.nextTrack(),
    nextPlayableIndex: (index: number, step: number): number => ctx.nextPlayableIndex(index, step),
    getPlayQueueIds: (): string[] => ctx.getPlayQueueIds(),
    setPlayQueueIds: (ids: string[]): void => ctx.setPlayQueueIds(ids),
    setQueueRemovedAt: (index: number): void => ctx.setQueueRemovedAt(index),
    bumpQueueVersion: (): void => ctx.bumpQueueVersion(),
    getContext: () => ctx.getContext(),
    cloudAccountLoggedIn: (): boolean => ctx.cloudAccountLoggedIn()
  };

  const libraryMutation: LibraryMutationHost = {
    getSongs: (): Song[] => ctx.getSongs(),
    setSongs: (songs: Song[]): void => ctx.setSongs(songs),
    getCurrentIndex: (): number => ctx.getCurrentIndex(),
    setCurrentIndex: (index: number): void => ctx.setCurrentIndex(index),
    nextVisibleIndexIn: (songs: Song[], startIndex: number): number =>
      ctx.nextVisibleIndexIn(songs, startIndex),
    isCloudSyncEnabled: (): boolean => ctx.isCloudSyncEnabled(),
    indexOfId: (id: string): number => ctx.indexOfId(id),
    setSongIndexEntry: (id: string, index: number): void => ctx.setSongIndexEntry(id, index),
    rebuildSongIndex: (): void => ctx.rebuildSongIndex(),
    bumpLibraryVersion: (): void => ctx.bumpLibraryVersion(),
    getPlayQueueIds: (): string[] => ctx.getPlayQueueIds(),
    setPlayQueueIds: (ids: string[]): void => ctx.setPlayQueueIds(ids),
    bumpQueueVersion: (): void => ctx.bumpQueueVersion(),
    setPlaying: (playing: boolean): void => ctx.setPlaying(playing),
    setSeeking: (seeking: boolean): void => ctx.setSeeking(seeking),
    setPositionMs: (positionMs: number): void => ctx.setPositionMs(positionMs),
    setDurationMs: (durationMs: number): void => ctx.setDurationMs(durationMs),
    resetLyrics: (): void => ctx.resetLyrics(),
    loadLyricsFromCache: (song: Song): void => ctx.loadLyricsFromCache(song),
    isFavorite: (id: string): boolean => ctx.isFavorite(id),
    saveProgress: (): void => ctx.saveProgress(),
    removeIdsFromPlaylists: (ids: string[]): void => ctx.removeIdsFromPlaylists(ids),
    clearCloudStatusForKeys: (keys: string[]): void => ctx.clearCloudStatusForKeys(keys),
    rebuildShuffleOrder: (): void => ctx.rebuildShuffleOrder(),
    notifyMissingSongs: (count: number): void => ctx.notifyMissingSongs(count),
    getContext: () => ctx.getContext()
  };

  const nasImport: NasImportHost = {
    getContext: () => ctx.getContext(),
    requestNotificationPermission: (): Promise<boolean> => ctx.requestNotificationPermission(),
    showToast: (message: string, durationMs?: number): void => libraryToast(ctx, message, durationMs),
    isNasTabPageActive: (): boolean => ctx.isNasTabPageActive(),
    isImporting: (): boolean => ctx.isImporting(),
    isMusicFolderSyncing: (): boolean => ctx.isMusicFolderSyncing(),
    getSongs: (): Song[] => ctx.getSongs(),
    markNasConnectionsPending: (ids: string[]): void => ctx.markNasConnectionsPending(ids),
    removeNasConnectionState: (id: string): void => ctx.removeNasConnectionState(id)
  };

  const musicFolderAutoSync: MusicFolderAutoSyncHost = {
    isInitialized: (): boolean => ctx.isInitialized(),
    isMusicFolderSyncing: (): boolean => ctx.isMusicFolderSyncing(),
    isImporting: (): boolean => ctx.isImporting(),
    getMusicFolderUris: (): string[] => ctx.getMusicFolderUris(),
    getMusicFolderAutoSyncKeys: (): string[] => ctx.getMusicFolderAutoSyncKeys(),
    setMusicFolderAutoSyncKeys: (keys: string[]): void => ctx.setMusicFolderAutoSyncKeys(keys),
    setFolderAutoSyncing: (syncing: boolean): void => ctx.setFolderAutoSyncing(syncing),
    syncMusicFoldersAuto: (uris: string[]): Promise<void> => ctx.syncMusicFoldersAuto(uris)
  };

  const songShareExport: SongShareExportHost = {
    isInitialized: (): boolean => ctx.isInitialized(),
    getContext: () => ctx.getContext(),
    showToast: (message: string, durationMs?: number): void => libraryToast(ctx, message, durationMs),
    prepareLyricsForSave: (song: Song): Promise<string> => ctx.prepareLyricsForSave(song)
  };

  const hosts: LibraryHosts = {
    playlist: playlist,
    musicFolderSync: musicFolderSync,
    musicFolderRegistry: musicFolderRegistry,
    importHost: importHost,
    cover: cover,
    blocklist: blocklist,
    libraryMutation: libraryMutation,
    nasImport: nasImport,
    musicFolderAutoSync: musicFolderAutoSync,
    songShareExport: songShareExport
  };
  return hosts;
}
