import { CoverFileRow } from '../../model/CoverFileRow';
import { CloudBadgeUiState } from '../../model/CloudBadgeUiState';
import { LyricsLine } from '../../model/Lyrics';
import { Playlist } from '../../model/Playlist';
import { Song, SongSortMode } from '../../model/Song';
import { PlayModeType } from '../../model/PlayMode';
import { SongFileRow } from '../../model/SongFileRow';
import { SongMetaRow } from '../../model/SongMetaRow';
import { BlocklistHost } from '../controllers/BlocklistController';
import { CloudAudioHost } from '../controllers/CloudAudioController';
import { CloudCoverHost } from '../controllers/CloudCoverController';
import { CloudLibraryHost } from '../controllers/CloudLibraryController';
import { ContinuationHost } from '../controllers/ContinuationController';
import { CoverHost } from '../controllers/CoverController';
import { FolderSyncHost } from '../controllers/MusicFolderSyncController';
import { FolderRegistryHost } from '../controllers/MusicFolderRegistry';
import { ImportHost } from '../controllers/ImportController';
import { LibraryMutationHost } from '../controllers/LibraryMutationController';
import { LyricsHost } from '../controllers/LyricsController';
import { PlaybackNavigatorHost } from '../controllers/PlaybackNavigator';
import { PlaylistHost } from '../controllers/PlaylistController';
import { PlaybackPreferencesHost } from '../controllers/PlaybackPreferencesController';
import { StatsSortHost } from '../controllers/StatsSortScheduler';
import { FolderAutoSyncHost } from '../controllers/FolderAutoSyncScheduler';
import { LyricsUiSignalHost } from '../controllers/LyricsUiSignalController';
import { OnlinePlaybackHost } from '../controllers/OnlinePlaybackController';
import { SongShareHost } from '../controllers/SongShareController';
import { WebDavStreamSource } from '../../service/webdav/WebDavStreamSource';
import { WebDavImportHost } from '../../service/webdav/WebDavImportController';
import { PlayerHostContext } from './PlayerHostContext';

export interface PlayerHosts {
  continuation: ContinuationHost;
  playbackNavigator: PlaybackNavigatorHost;
  cloudLibrary: CloudLibraryHost;
  cloudCover: CloudCoverHost;
  cloudAudio: CloudAudioHost;
  playlist: PlaylistHost;
  folderSync: FolderSyncHost;
  folderRegistry: FolderRegistryHost;
  importHost: ImportHost;
  cover: CoverHost;
  blocklist: BlocklistHost;
  libraryMutation: LibraryMutationHost;
  lyrics: LyricsHost;
  webdavImport: WebDavImportHost;
  playbackPreferences: PlaybackPreferencesHost;
  statsSort: StatsSortHost;
  folderAutoSync: FolderAutoSyncHost;
  lyricsUiSignals: LyricsUiSignalHost;
  onlinePlayback: OnlinePlaybackHost;
  songShare: SongShareHost;
}

function toast(ctx: PlayerHostContext, message: string, durationMs?: number): void {
  ctx.showToast(message, durationMs);
}

/** 把 13 个 controller host 的构造从 PlayerViewModel 搬出；只做委托，不改语义。 */
export function buildPlayerHosts(ctx: PlayerHostContext): PlayerHosts {
  const continuation: ContinuationHost = {
    isInitialized: (): boolean => ctx.isInitialized(),
    currentSong: (): Song | undefined => ctx.currentSong(),
    getPositionMs: (): number => ctx.getPositionMs(),
    getPlaybackSpeed: (): number => ctx.getPlaybackSpeed(),
    isPlaying: (): boolean => ctx.isPlaying(),
    pause: (): void => ctx.pause(),
    saveProgress: (): void => ctx.saveProgress(),
    indexOfId: (id: string): number => ctx.indexOfId(id),
    songAt: (index: number): Song => ctx.songAt(index),
    restorePlayback: (index: number, song: Song, positionMs: number, playing: boolean,
      speed: number): void => {
      ctx.restorePlayback(index, song, positionMs, playing, speed);
    },
    hasUiContext: (): boolean => ctx.hasUiContext(),
    showToast: (message: string, durationMs: number): void => toast(ctx, message, durationMs)
  };

  const playbackNavigator: PlaybackNavigatorHost = {
    getSongs: (): Song[] => ctx.getSongs(),
    getCurrentIndex: (): number => ctx.getCurrentIndex(),
    getPlayMode: () => ctx.getPlayMode(),
    getPositionMs: (): number => ctx.getPositionMs(),
    indexOfId: (id: string): number => ctx.indexOfId(id),
    getQueueSignature: (): string => ctx.getQueueSignature(),
    bumpQueueVersion: (): void => ctx.bumpQueueVersion(),
    playIndex: (index: number): void => ctx.playIndex(index),
    seekTo: (positionMs: number): void => ctx.seekTo(positionMs),
    isBlocked: (id: string): boolean => ctx.isBlocked(id)
  };

  const cloudLibrary: CloudLibraryHost = {
    getContext: () => ctx.getContext(),
    cloudAccountLoggedIn: (): boolean => ctx.cloudAccountLoggedIn(),
    getSongs: (): Song[] => ctx.getSongs(),
    setSongs: (songs: Song[]): void => ctx.setSongs(songs),
    getPlaylists: (): Playlist[] => ctx.getPlaylists(),
    setPlaylists: (playlists: Playlist[]): void => ctx.setPlaylists(playlists),
    getNasConnectionIds: (): string[] => ctx.getNasConnectionIds(),
    getCurrentIndex: (): number => ctx.getCurrentIndex(),
    setCurrentIndex: (index: number): void => ctx.setCurrentIndex(index),
    setPlaying: (playing: boolean): void => ctx.setPlaying(playing),
    setSeeking: (seeking: boolean): void => ctx.setSeeking(seeking),
    setPositionMs: (positionMs: number): void => ctx.setPositionMs(positionMs),
    setDurationMs: (durationMs: number): void => ctx.setDurationMs(durationMs),
    getPlayQueueIds: (): string[] => ctx.getPlayQueueIds(),
    setPlayQueueIds: (ids: string[]): void => ctx.setPlayQueueIds(ids),
    bumpQueueVersion: (): void => ctx.bumpQueueVersion(),
    getCloudSourceFilterAvailable: (): boolean => ctx.getCloudSourceFilterAvailable(),
    setCloudSourceFilterAvailable: (available: boolean): void => ctx.setCloudSourceFilterAvailable(available),
    getCloudBadge: (): CloudBadgeUiState => ctx.getCloudBadge(),
    setCloudBadge: (state: CloudBadgeUiState): void => ctx.setCloudBadge(state),
    getCloudAudioCount: (): number => ctx.getCloudAudioCount(),
    setCloudAudioCount: (count: number): void => ctx.setCloudAudioCount(count),
    getCloudAudioBytes: (): number => ctx.getCloudAudioBytes(),
    setCloudAudioBytes: (bytes: number): void => ctx.setCloudAudioBytes(bytes),
    bumpLibraryVersion: (): void => ctx.bumpLibraryVersion(),
    selectHighlightedSongIfNeeded: (): void => ctx.selectHighlightedSongIfNeeded(),
    bumpPlaylistVersion: (): void => ctx.bumpPlaylistVersion(),
    songById: (id: string): Song | undefined => ctx.songById(id),
    currentSong: (): Song | undefined => ctx.currentSong(),
    indexOfId: (id: string): number => ctx.indexOfId(id),
    isFavorite: (id: string): boolean => ctx.isFavorite(id),
    saveProgress: (): void => ctx.saveProgress(),
    rebuildSongIndex: (): void => ctx.rebuildSongIndex(),
    playIndex: (index: number): void => ctx.playIndex(index),
    mergeCloudPlayCounts: (metas: SongMetaRow[]): boolean => ctx.mergeCloudPlayCounts(metas),
    removeCloudOnlyEntries: (ids: string[]): Promise<void> => ctx.removeCloudOnlyEntries(ids),
    invalidateAccountCache: (): void => ctx.invalidateAccountCache(),
    showToast: (message: string, durationMs?: number): void => toast(ctx, message, durationMs)
  };

  const cloudCover: CloudCoverHost = {
    getContext: () => ctx.getContext(),
    getSongs: (): Song[] => ctx.getSongs(),
    songById: (id: string): Song | undefined => ctx.songById(id),
    getCurrentSong: (): Song | undefined => ctx.getCurrentSong(),
    bumpCoverVersionNow: (): void => ctx.bumpCoverVersionNow(),
    cloudAccountLoggedIn: (): boolean => ctx.cloudAccountLoggedIn()
  };

  const cloudAudio: CloudAudioHost = {
    getContext: () => ctx.getContext(),
    getSongs: (): Song[] => ctx.getSongs(),
    setSongs: (songs: Song[]): void => ctx.setSongs(songs),
    indexOfId: (id: string): number => ctx.indexOfId(id),
    songById: (id: string): Song | undefined => ctx.songById(id),
    getCloudAudioBusy: (): boolean => ctx.getCloudAudioBusy(),
    setCloudAudioBusy: (busy: boolean): void => ctx.setCloudAudioBusy(busy),
    getCloudAudioUploadingSongId: (): string => ctx.getCloudAudioUploadingSongId(),
    setCloudAudioUploadingSongId: (id: string): void => ctx.setCloudAudioUploadingSongId(id),
    getCloudAudioDownloadingIds: (): string[] => ctx.getCloudAudioDownloadingIds(),
    setCloudAudioDownloadingIds: (ids: string[]): void => ctx.setCloudAudioDownloadingIds(ids),
    getAudioWifiOnlyEnabled: (): boolean => ctx.getAudioWifiOnlyEnabled(),
    setAudioWifiOnlyEnabled: (enabled: boolean): void => ctx.setAudioWifiOnlyEnabled(enabled),
    getAutoUploadImportedEnabled: (): boolean => ctx.getAutoUploadImportedEnabled(),
    setAutoUploadImportedEnabled: (enabled: boolean): void => ctx.setAutoUploadImportedEnabled(enabled),
    cloudAccountLoggedIn: (): boolean => ctx.cloudAccountLoggedIn(),
    refreshCloudFileStatusFromDb: (): Promise<void> => ctx.refreshCloudFileStatusFromDb(),
    markCloudUploading: (rows: SongFileRow[]): void => ctx.markCloudUploading(rows),
    clearCloudUploadingForSongs: (songs: Song[]): void => ctx.clearCloudUploadingForSongs(songs),
    buildSongMetaRows: (): SongMetaRow[] => ctx.buildSongMetaRows(),
    buildSongMetaRowsForSongs: (songs: Song[]): SongMetaRow[] => ctx.buildSongMetaRowsForSongs(songs),
    prepareCoversForPublish: (songs: Song[]): Promise<CoverFileRow[]> =>
      ctx.prepareCoversForPublish(songs),
    commitCoversForPublish: (rows: CoverFileRow[]): Promise<boolean> =>
      ctx.commitCoversForPublish(rows),
    pushSongCovers: (force: boolean): void => ctx.pushSongCovers(force),
    bumpLibraryVersion: (): void => ctx.bumpLibraryVersion(),
    rebuildSongIndex: (): void => ctx.rebuildSongIndex(),
    removeCloudOnlyEntries: (ids: string[]): Promise<void> => ctx.removeCloudOnlyEntries(ids),
    showToast: (message: string, durationMs?: number): void => toast(ctx, message, durationMs)
  };

  const playlist: PlaylistHost = {
    getContext: () => ctx.getContext(),
    cloudAccountLoggedIn: (): boolean => ctx.cloudAccountLoggedIn(),
    getSongs: (): Song[] => ctx.getSongs(),
    getCurrentIndex: (): number => ctx.getCurrentIndex(),
    getCurrentSong: (): Song | undefined => ctx.getCurrentSong(),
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
    showToast: (message: string, durationMs?: number): void => toast(ctx, message, durationMs),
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
    showToast: (message: string, durationMs?: number): void => toast(ctx, message, durationMs),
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
    showToast: (message: string, durationMs?: number): void => toast(ctx, message, durationMs),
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
    getCurrentSong: (): Song | undefined => ctx.getCurrentSong(),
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
    getSongById: (id: string): Song | undefined => ctx.getSongById(id),
    getCurrentSong: (): Song | undefined => ctx.getCurrentSong(),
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

  const lyrics: LyricsHost = {
    getSongs: (): Song[] => ctx.getSongs(),
    getCurrentIndex: (): number => ctx.getCurrentIndex(),
    getCurrentSong: (): Song | undefined => ctx.getCurrentSong(),
    getPositionMs: (): number => ctx.getPositionMs(),
    getDurationMs: (): number => ctx.getDurationMs(),
    getContext: () => ctx.getContext(),
    getLyricsLines: (): LyricsLine[] => ctx.getLyricsLines(),
    getCurrentLyricIndex: (): number => ctx.getCurrentLyricIndex(),
    indexOfId: (songId: string): number => ctx.indexOfId(songId),
    setLyricsLines: (lines: LyricsLine[]): void => ctx.setLyricsLines(lines),
    setCurrentLyricIndex: (index: number): void => ctx.setCurrentLyricIndex(index),
    setLyricsLoading: (loading: boolean): void => ctx.setLyricsLoading(loading),
    setLyricsFailed: (failed: boolean): void => ctx.setLyricsFailed(failed),
    setLyricsNoTimeline: (noTimeline: boolean): void => ctx.setLyricsNoTimeline(noTimeline),
    setLyricsCleared: (cleared: boolean): void => ctx.setLyricsCleared(cleared),
    setSaveAsPreparingLyrics: (value: boolean): void => ctx.setSaveAsPreparingLyrics(value),
    bumpLyricsSourceVersion: (): void => ctx.bumpLyricsSourceVersion(),
    markCloudLyricsApplied: (songId: string): void => ctx.markCloudLyricsApplied(songId),
    clearCloudLyricsApplied: (songId: string): void => ctx.clearCloudLyricsApplied(songId),
    isCloudLyricsApplied: (songId: string): boolean => ctx.isCloudLyricsApplied(songId),
    showToast: (message: string, durationMs?: number): void => toast(ctx, message, durationMs)
  };

  const webdavImport: WebDavImportHost = {
    getContext: () => ctx.getContext(),
    showToast: (message: string, durationMs?: number): void => toast(ctx, message, durationMs),
    isImporting: (): boolean => ctx.isImporting(),
    isFolderSyncing: (): boolean => ctx.isFolderSyncing(),
    getSongs: (): Song[] => ctx.getSongs(),
    markNasConnectionsPending: (ids: string[]): void => ctx.markNasConnectionsPending(ids),
    removeNasConnectionState: (id: string): void => ctx.removeNasConnectionState(id)
  };

  const playbackPreferences: PlaybackPreferencesHost = {
    currentSong: (): Song | undefined => ctx.currentSong(),
    showToast: (message: string, durationMs?: number): void => toast(ctx, message, durationMs),
    rebuildShuffleOrder: (): void => ctx.rebuildShuffleOrder(),
    getPlayMode: (): PlayModeType => ctx.getPlayMode(),
    setPlayModeState: (mode: PlayModeType): void => ctx.setPlayModeState(mode),
    getPlaybackSpeed: (): number => ctx.getPlaybackSpeed(),
    setPlaybackSpeedState: (speed: number): void => ctx.setPlaybackSpeedState(speed),
    getVolumeBalance: (): boolean => ctx.getVolumeBalance(),
    setVolumeBalanceState: (enabled: boolean): void => ctx.setVolumeBalanceState(enabled),
    getVolumeBalanceTarget: (): number => ctx.getVolumeBalanceTarget(),
    setVolumeBalanceTargetState: (target: number): void => ctx.setVolumeBalanceTargetState(target),
    getPlayWithOtherApps: (): boolean => ctx.getPlayWithOtherApps(),
    setPlayWithOtherAppsState: (enabled: boolean): void => ctx.setPlayWithOtherAppsState(enabled),
    getDesktopLyricEnabled: (): boolean => ctx.getDesktopLyricEnabled(),
    setDesktopLyricEnabledState: (enabled: boolean): void => ctx.setDesktopLyricEnabledState(enabled),
    setDesktopLyricSupportedState: (supported: boolean): void => ctx.setDesktopLyricSupportedState(supported)
  };

  const statsSort: StatsSortHost = {
    getSortMode: (): SongSortMode => ctx.getSortMode(),
    applySort: (persist: boolean): void => ctx.applySort(persist),
    bumpLibraryVersion: (): void => ctx.bumpLibraryVersion()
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

  const lyricsUiSignals: LyricsUiSignalHost = {
    setExternalLyricsUri: (uri: string): void => ctx.setExternalLyricsUri(uri),
    setExternalLyricsFileName: (fileName: string): void => ctx.setExternalLyricsFileName(fileName),
    bumpExternalLyricsSeq: (): void => ctx.bumpExternalLyricsSeq(),
    bumpLyricsRecenterSeq: (): void => ctx.bumpLyricsRecenterSeq(),
    bumpLyricsRebuildSeq: (): void => ctx.bumpLyricsRebuildSeq()
  };

  const onlinePlayback: OnlinePlaybackHost = {
    showToast: (message: string, durationMs?: number): void => toast(ctx, message, durationMs),
    getPlayMode: (): PlayModeType => ctx.getPlayMode(),
    getOnlineSong: (): Song | undefined => ctx.getOnlineSong(),
    setOnlineSongState: (song: Song | undefined): void => ctx.setOnlineSongState(song),
    bumpOnlineQueueVersion: (): void => ctx.bumpOnlineQueueVersion(),
    bumpBackgroundSongVersion: (): void => ctx.bumpBackgroundSongVersion(),
    setCurrentIndex: (index: number): void => ctx.setCurrentIndex(index),
    setPlaying: (playing: boolean): void => ctx.setPlaying(playing),
    setPositionMs: (positionMs: number): void => ctx.setPositionMs(positionMs),
    setDurationMs: (durationMs: number): void => ctx.setDurationMs(durationMs),
    setSeeking: (seeking: boolean): void => ctx.setSeeking(seeking),
    bumpCloudPlayRequestId: (): void => ctx.bumpCloudPlayRequestId(),
    setQueueRemovedAt: (index: number): void => ctx.setQueueRemovedAt(index),
    resetPlayFailures: (): void => ctx.resetPlayFailures(),
    resetLyrics: (): void => ctx.resetLyrics(),
    loadLyrics: (song: Song, force: boolean): Promise<void> => ctx.loadLyrics(song, force),
    bumpCoverVersionNow: (): void => ctx.bumpCoverVersionNow(),
    isNasSelfSignedTls: (connectionId: string): boolean => ctx.isNasSelfSignedTls(connectionId),
    resolveNasStreamSource: (connectionId: string, remotePath: string): Promise<WebDavStreamSource | undefined> =>
      ctx.resolveNasStreamSource(connectionId, remotePath)
  };

  const songShare: SongShareHost = {
    isInitialized: (): boolean => ctx.isInitialized(),
    getContext: () => ctx.getContext(),
    showToast: (message: string, durationMs?: number): void => toast(ctx, message, durationMs),
    ensureLyricsForSave: (song: Song): Promise<string> => ctx.ensureLyricsForSave(song)
  };

  const hosts: PlayerHosts = {
    continuation: continuation,
    playbackNavigator: playbackNavigator,
    cloudLibrary: cloudLibrary,
    cloudCover: cloudCover,
    cloudAudio: cloudAudio,
    playlist: playlist,
    folderSync: folderSync,
    folderRegistry: folderRegistry,
    importHost: importHost,
    cover: cover,
    blocklist: blocklist,
    libraryMutation: libraryMutation,
    lyrics: lyrics,
    webdavImport: webdavImport,
    playbackPreferences: playbackPreferences,
    statsSort: statsSort,
    folderAutoSync: folderAutoSync,
    lyricsUiSignals: lyricsUiSignals,
    onlinePlayback: onlinePlayback,
    songShare: songShare
  };
  return hosts;
}
