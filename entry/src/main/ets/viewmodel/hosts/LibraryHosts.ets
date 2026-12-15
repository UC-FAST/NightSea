import { UIContext } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { CoverFileRow } from '../../model/CoverFileRow';
import { Playlist } from '../../model/Playlist';
import { Song } from '../../model/Song';
import { SongMetaRow } from '../../model/SongMetaRow';
import { BlocklistHost } from '../controllers/BlocklistController';
import { CoverHost } from '../controllers/CoverController';
import { FolderAutoSyncHost } from '../controllers/FolderAutoSyncScheduler';
import { ImportHost } from '../controllers/ImportController';
import { LibraryMutationHost } from '../controllers/LibraryMutationController';
import { FolderRegistryHost } from '../controllers/MusicFolderRegistry';
import { FolderSyncHost } from '../controllers/MusicFolderSyncController';
import { PlaylistHost } from '../controllers/PlaylistController';
import { SongShareHost } from '../controllers/SongShareController';
import { WebDavImportHost } from '../../service/webdav/WebDavImportController';

/** 曲库/歌单/文件夹/导入/封面/分享相关 Host 需要的最小宿主状态读写口。 */
export interface LibraryHostContext {
  getContext: () => common.UIAbilityContext | undefined;
  getUiContext: () => UIContext | undefined;
  showToast: (message: string, durationMs?: number) => void;
  cloudAccountLoggedIn: () => boolean;
  isInitialized: () => boolean;
  isImporting: () => boolean;
  isFolderSyncing: () => boolean;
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
  selectHighlightedSongIfNeeded: () => void;
  rebuildSongIndex: () => void;
  setSongIndexEntry: (id: string, index: number) => void;
  notifyMissingSongs: (count: number) => void;
  rebuildPlaylistSongIds: () => void;
  removeIdsFromPlaylists: (ids: string[]) => void;
  removeSongs: (ids: string[]) => Promise<void>;
  removeSongsForFolderSync: (ids: string[]) => Promise<void>;
  nextVisibleIndexIn: (songs: Song[], startIndex: number) => number;
  isCloudSyncEnabled: () => boolean;
  publishImportedSong: (song: Song) => void;
  applySort: (persist: boolean) => void;
  bumpLibraryVersion: () => void;
  getLibraryVersion: () => number;
  getCurrentIndex: () => number;
  setCurrentIndex: (index: number) => void;
  getPlaylistVersion: () => number;
  bumpPlaylistVersion: () => void;
  applyBlockedStatesToNewSongs: () => void;
  setAudioFavoriteState: (favorite: boolean) => void;
  getBlockedIds: () => string[];
  setBlockedIds: (ids: string[]) => void;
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
  next: () => void;
  nextPlayableIndex: (index: number, step: number) => number;
  audioStop: () => Promise<void>;
  isBlocked: (id: string) => boolean;
  saveProgress: () => void;
  resetLyrics: () => void;
  loadLyricsFromCache: (song: Song) => void;
  bumpLyricsSourceVersion: () => void;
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
  ensureNotificationPermission: () => Promise<boolean>;
  setFolderSyncing: (syncing: boolean) => void;
  getFolderUris: () => string[];
  setFolderUris: (uris: string[]) => void;
  getFolderSyncUri: () => string;
  setFolderSyncUri: (uri: string) => void;
  getFolderSyncIndex: () => number;
  setFolderSyncIndex: (index: number) => void;
  getFolderSyncTotal: () => number;
  setFolderSyncTotal: (total: number) => void;
  getFolderSyncProcessed: () => number;
  setFolderSyncProcessed: (processed: number) => void;
  getFolderSyncScanned: () => number;
  setFolderSyncScanned: (scanned: number) => void;
  getFolderSyncBaseCount: () => number;
  setFolderSyncBaseCount: (count: number) => void;
  getFolderSyncAddedCount: () => number;
  setFolderSyncAddedCount: (count: number) => void;
  getFolderSyncStartedAt: () => number;
  setFolderSyncStartedAt: (value: number) => void;
  getFolderSyncProgressAt: () => number;
  setFolderSyncProgressAt: (value: number) => void;
  getFolderSyncSession: () => number;
  setFolderSyncSession: (session: number) => void;
  syncMusicFolder: (uri: string, showToast: boolean) => Promise<void>;
  recoverStaleFolderState: (now: number) => void;
  setImporting: (importing: boolean) => void;
  getAutoSyncFolderKeys: () => string[];
  setAutoSyncFolderKeys: (keys: string[]) => void;
  setFolderAutoSyncing: (syncing: boolean) => void;
  syncMusicFoldersAuto: (uris: string[]) => Promise<void>;
  ensureLyricsForSave: (song: Song) => Promise<string>;
}

export interface LibraryHosts {
  playlist: PlaylistHost;
  folderSync: FolderSyncHost;
  folderRegistry: FolderRegistryHost;
  importHost: ImportHost;
  cover: CoverHost;
  blocklist: BlocklistHost;
  libraryMutation: LibraryMutationHost;
  webdavImport: WebDavImportHost;
  folderAutoSync: FolderAutoSyncHost;
  songShare: SongShareHost;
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

  const folderSync: FolderSyncHost = {
    getContext: () => ctx.getContext(),
    showToast: (message: string, durationMs?: number): void => libraryToast(ctx, message, durationMs),
    ensureNotificationPermission: (): Promise<boolean> => ctx.ensureNotificationPermission(),
    isImporting: (): boolean => ctx.isImporting(),
    isFolderSyncing: (): boolean => ctx.isFolderSyncing(),
    setFolderSyncing: (syncing: boolean): void => ctx.setFolderSyncing(syncing),
    getFolderUris: (): string[] => ctx.getFolderUris(),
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
    selectHighlightedSongIfNeeded: (): void => ctx.selectHighlightedSongIfNeeded(),
    bumpCoverVersion: (): void => ctx.bumpCoverVersion(),
    indexOfId: (id: string): number => ctx.indexOfId(id),
    firstVisibleSongIndex: (): number => ctx.firstVisibleSongIndex(),
    loadLyricsFromCache: (song: Song): void => ctx.loadLyricsFromCache(song),
    saveProgress: (): void => ctx.saveProgress(),
    audioStop: (): Promise<void> => ctx.audioStop(),
    isBlocked: (id: string): boolean => ctx.isBlocked(id),
    applyBlockedStatesToNewSongs: (): void => ctx.applyBlockedStatesToNewSongs(),
    uploadSongCoversAfterCoverFetch: (songs: Song[]): Promise<void> =>
      ctx.uploadSongCoversAfterCoverFetch(songs),
    autoUploadImportedSongs: (songs: Song[]): void => ctx.autoUploadImportedSongs(songs),
    bumpLyricsSourceVersion: (): void => ctx.bumpLyricsSourceVersion(),
    removeSongsForFolderSync: (ids: string[]): Promise<void> => ctx.removeSongsForFolderSync(ids),
    publishImportedSong: (song: Song): void => ctx.publishImportedSong(song),
    getFolderSyncUri: (): string => ctx.getFolderSyncUri(),
    setFolderSyncUri: (uri: string): void => ctx.setFolderSyncUri(uri),
    getFolderSyncIndex: (): number => ctx.getFolderSyncIndex(),
    setFolderSyncIndex: (index: number): void => ctx.setFolderSyncIndex(index),
    getFolderSyncTotal: (): number => ctx.getFolderSyncTotal(),
    setFolderSyncTotal: (total: number): void => ctx.setFolderSyncTotal(total),
    getFolderSyncProcessed: (): number => ctx.getFolderSyncProcessed(),
    setFolderSyncProcessed: (processed: number): void => ctx.setFolderSyncProcessed(processed),
    getFolderSyncScanned: (): number => ctx.getFolderSyncScanned(),
    setFolderSyncScanned: (scanned: number): void => ctx.setFolderSyncScanned(scanned),
    getFolderSyncBaseCount: (): number => ctx.getFolderSyncBaseCount(),
    setFolderSyncBaseCount: (count: number): void => ctx.setFolderSyncBaseCount(count),
    getFolderSyncAddedCount: (): number => ctx.getFolderSyncAddedCount(),
    setFolderSyncAddedCount: (count: number): void => ctx.setFolderSyncAddedCount(count),
    getFolderSyncStartedAt: (): number => ctx.getFolderSyncStartedAt(),
    setFolderSyncStartedAt: (value: number): void => ctx.setFolderSyncStartedAt(value),
    getFolderSyncProgressAt: (): number => ctx.getFolderSyncProgressAt(),
    setFolderSyncProgressAt: (value: number): void => ctx.setFolderSyncProgressAt(value),
    getFolderSyncSession: (): number => ctx.getFolderSyncSession(),
    setFolderSyncSession: (session: number): void => ctx.setFolderSyncSession(session)
  };

  const folderRegistry: FolderRegistryHost = {
    getContext: () => ctx.getContext(),
    showToast: (message: string, durationMs?: number): void => libraryToast(ctx, message, durationMs),
    isImporting: (): boolean => ctx.isImporting(),
    isFolderSyncing: (): boolean => ctx.isFolderSyncing(),
    getFolderUris: (): string[] => ctx.getFolderUris(),
    setFolderUris: (uris: string[]): void => ctx.setFolderUris(uris),
    getSongs: (): Song[] => ctx.getSongs(),
    getLibraryVersion: (): number => ctx.getLibraryVersion(),
    removeSongs: (ids: string[]): Promise<void> => ctx.removeSongs(ids),
    syncMusicFolder: (uri: string, showToast: boolean): Promise<void> => ctx.syncMusicFolder(uri, showToast)
  };

  const importHost: ImportHost = {
    getContext: () => ctx.getContext(),
    getUiContext: () => ctx.getUiContext(),
    showToast: (message: string, durationMs?: number): void => libraryToast(ctx, message, durationMs),
    ensureNotificationPermission: (): Promise<boolean> => ctx.ensureNotificationPermission(),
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
    selectHighlightedSongIfNeeded: (): void => ctx.selectHighlightedSongIfNeeded(),
    indexOfId: (id: string): number => ctx.indexOfId(id),
    firstVisibleSongIndex: (): number => ctx.firstVisibleSongIndex(),
    loadLyricsFromCache: (song: Song): void => ctx.loadLyricsFromCache(song),
    saveProgress: (): void => ctx.saveProgress(),
    playIndex: (index: number): void => ctx.playIndex(index),
    isBlocked: (id: string): boolean => ctx.isBlocked(id),
    uploadSongCoversAfterCoverFetch: (songs: Song[]): Promise<void> =>
      ctx.uploadSongCoversAfterCoverFetch(songs),
    autoUploadImportedSongs: (songs: Song[]): void => ctx.autoUploadImportedSongs(songs),
    rebuildPlaylistSongIds: (): void => ctx.rebuildPlaylistSongIds(),
    applyBlockedStatesToNewSongs: (): void => ctx.applyBlockedStatesToNewSongs(),
    getFolderUris: (): string[] => ctx.getFolderUris(),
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
    getBlockedIds: (): string[] => ctx.getBlockedIds(),
    setBlockedIds: (ids: string[]): void => ctx.setBlockedIds(ids),
    getLibraryVersion: (): number => ctx.getLibraryVersion(),
    loadLyricsFromCache: (song: Song): void => ctx.loadLyricsFromCache(song),
    saveProgress: (): void => ctx.saveProgress(),
    next: (): void => ctx.next(),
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

  const webdavImport: WebDavImportHost = {
    getContext: () => ctx.getContext(),
    showToast: (message: string, durationMs?: number): void => libraryToast(ctx, message, durationMs),
    isImporting: (): boolean => ctx.isImporting(),
    isFolderSyncing: (): boolean => ctx.isFolderSyncing(),
    getSongs: (): Song[] => ctx.getSongs(),
    markNasConnectionsPending: (ids: string[]): void => ctx.markNasConnectionsPending(ids),
    removeNasConnectionState: (id: string): void => ctx.removeNasConnectionState(id)
  };

  const folderAutoSync: FolderAutoSyncHost = {
    isInitialized: (): boolean => ctx.isInitialized(),
    isFolderSyncing: (): boolean => ctx.isFolderSyncing(),
    isImporting: (): boolean => ctx.isImporting(),
    getFolderUris: (): string[] => ctx.getFolderUris(),
    getAutoSyncFolderKeys: (): string[] => ctx.getAutoSyncFolderKeys(),
    setAutoSyncFolderKeys: (keys: string[]): void => ctx.setAutoSyncFolderKeys(keys),
    setFolderAutoSyncing: (syncing: boolean): void => ctx.setFolderAutoSyncing(syncing),
    syncMusicFoldersAuto: (uris: string[]): Promise<void> => ctx.syncMusicFoldersAuto(uris)
  };

  const songShare: SongShareHost = {
    isInitialized: (): boolean => ctx.isInitialized(),
    getContext: () => ctx.getContext(),
    showToast: (message: string, durationMs?: number): void => libraryToast(ctx, message, durationMs),
    ensureLyricsForSave: (song: Song): Promise<string> => ctx.ensureLyricsForSave(song)
  };

  const hosts: LibraryHosts = {
    playlist: playlist,
    folderSync: folderSync,
    folderRegistry: folderRegistry,
    importHost: importHost,
    cover: cover,
    blocklist: blocklist,
    libraryMutation: libraryMutation,
    webdavImport: webdavImport,
    folderAutoSync: folderAutoSync,
    songShare: songShare
  };
  return hosts;
}
