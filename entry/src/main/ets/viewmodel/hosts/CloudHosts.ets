import { common } from '@kit.AbilityKit';
import { CloudBadgeUiState } from '../../model/CloudBadgeUiState';
import { CoverFileRow } from '../../model/CoverFileRow';
import { Playlist } from '../../model/Playlist';
import { Song } from '../../model/Song';
import { SongFileRow } from '../../model/SongFileRow';
import { SongMetaRow } from '../../model/SongMetaRow';
import { CloudAudioHost } from '../controllers/CloudAudioController';
import { CloudCoverHost } from '../controllers/CloudCoverController';
import { CloudLibraryHost } from '../controllers/CloudLibraryController';
import { CloudUiBridgeHost } from '../controllers/CloudUiBridgeController';

/** 云同步/云音频/云封面相关 Host 需要的最小宿主状态读写口。 */
export interface CloudHostContext {
  getContext: () => common.UIAbilityContext | undefined;
  cloudAccountLoggedIn: () => boolean;
  showToast: (message: string, durationMs?: number) => void;
  getSongs: () => Song[];
  setSongs: (songs: Song[]) => void;
  getPlaylists: () => Playlist[];
  setPlaylists: (playlists: Playlist[]) => void;
  getNasConnectionIds: () => string[];
  getCloudSourceFilterAvailable: () => boolean;
  setCloudSourceFilterAvailable: (available: boolean) => void;
  getCloudBadge: () => CloudBadgeUiState;
  setCloudBadge: (state: CloudBadgeUiState) => void;
  setCloudAudioCount: (count: number) => void;
  setCloudAudioBytes: (bytes: number) => void;
  bumpLibraryVersion: () => void;
  selectHighlightedSongIfNeeded: () => void;
  bumpPlaylistVersion: () => void;
  songById: (id: string) => Song | undefined;
  currentSong: () => Song | undefined;
  indexOfId: (id: string) => number;
  rebuildSongIndex: () => void;
  mergeCloudPlayCounts: (metas: SongMetaRow[]) => boolean;
  removeCloudOnlyEntries: (ids: string[]) => Promise<void>;
  invalidateAccountCache: () => void;
  bumpCoverVersionNow: () => void;
  getCloudAudioBusy: () => boolean;
  setCloudAudioBusy: (busy: boolean) => void;
  setCloudAudioUploadingSongId: (id: string) => void;
  getCloudAudioDownloadingIds: () => string[];
  setCloudAudioDownloadingIds: (ids: string[]) => void;
  getAudioWifiOnlyEnabled: () => boolean;
  setAudioWifiOnlyEnabled: (enabled: boolean) => void;
  getAutoUploadImportedEnabled: () => boolean;
  setAutoUploadImportedEnabled: (enabled: boolean) => void;
  refreshCloudFileStatusFromDb: () => Promise<void>;
  markCloudUploading: (rows: SongFileRow[]) => void;
  clearCloudUploadingForSongs: (songs: Song[]) => void;
  buildSongMetaRowsForSongs: (songs: Song[]) => SongMetaRow[];
  prepareCoversForPublish: (songs: Song[]) => Promise<CoverFileRow[]>;
  commitCoversForPublish: (rows: CoverFileRow[]) => Promise<boolean>;
  pushSongCovers: (force?: boolean) => void;
}

/** 云同步监听桥接需要的最小宿主口。 */
export interface CloudUiHostContext {
  scheduleCloudSyncChanged: () => void;
  onCloudSyncCompleted: () => void;
  refreshWebDavConnections: () => void;
  getNasConnectionCount: () => number;
  refreshNasConnections: () => void;
  bumpNasConnectionsSeq: () => void;
  onCloudSyncSucceeded: (syncedTables: string[]) => void;
  onCloudSyncFailed: (failedTables: string[]) => void;
  updateSyncBadge: () => void;
  setAudioWifiOnlyEnabled: (enabled: boolean) => void;
  setAutoUploadImportedEnabled: (enabled: boolean) => void;
  refreshSourceFilterAvailable: () => void;
  pullPlaylistsFromCloud: () => Promise<void>;
  pullCloudAudioFromCloud: () => Promise<void>;
  cloudAccountLoggedIn: () => boolean;
  refreshCloudFileStatusFromDb: () => Promise<void>;
  isRestoringLibrary: () => boolean;
  pushSongMeta: () => void;
  pushSongCovers: (force?: boolean) => void;
}

export interface CloudHosts {
  cloudLibrary: CloudLibraryHost;
  cloudCover: CloudCoverHost;
  cloudAudio: CloudAudioHost;
  cloudUiBridge: CloudUiBridgeHost;
}

function cloudToast(ctx: CloudHostContext, message: string, durationMs?: number): void {
  ctx.showToast(message, durationMs);
}

export function buildCloudHosts(ctx: CloudHostContext, uiCtx: CloudUiHostContext): CloudHosts {
  const cloudLibrary: CloudLibraryHost = {
    getContext: () => ctx.getContext(),
    cloudAccountLoggedIn: (): boolean => ctx.cloudAccountLoggedIn(),
    getSongs: (): Song[] => ctx.getSongs(),
    setSongs: (songs: Song[]): void => ctx.setSongs(songs),
    getPlaylists: (): Playlist[] => ctx.getPlaylists(),
    setPlaylists: (playlists: Playlist[]): void => ctx.setPlaylists(playlists),
    getNasConnectionIds: (): string[] => ctx.getNasConnectionIds(),
    getCloudSourceFilterAvailable: (): boolean => ctx.getCloudSourceFilterAvailable(),
    setCloudSourceFilterAvailable: (available: boolean): void => ctx.setCloudSourceFilterAvailable(available),
    getCloudBadge: (): CloudBadgeUiState => ctx.getCloudBadge(),
    setCloudBadge: (state: CloudBadgeUiState): void => ctx.setCloudBadge(state),
    setCloudAudioCount: (count: number): void => ctx.setCloudAudioCount(count),
    setCloudAudioBytes: (bytes: number): void => ctx.setCloudAudioBytes(bytes),
    bumpLibraryVersion: (): void => ctx.bumpLibraryVersion(),
    selectHighlightedSongIfNeeded: (): void => ctx.selectHighlightedSongIfNeeded(),
    bumpPlaylistVersion: (): void => ctx.bumpPlaylistVersion(),
    songById: (id: string): Song | undefined => ctx.songById(id),
    rebuildSongIndex: (): void => ctx.rebuildSongIndex(),
    mergeCloudPlayCounts: (metas: SongMetaRow[]): boolean => ctx.mergeCloudPlayCounts(metas),
    removeCloudOnlyEntries: (ids: string[]): Promise<void> => ctx.removeCloudOnlyEntries(ids),
    invalidateAccountCache: (): void => ctx.invalidateAccountCache(),
    showToast: (message: string, durationMs?: number): void => cloudToast(ctx, message, durationMs)
  };

  const cloudCover: CloudCoverHost = {
    getContext: () => ctx.getContext(),
    getSongs: (): Song[] => ctx.getSongs(),
    songById: (id: string): Song | undefined => ctx.songById(id),
    getCurrentSong: (): Song | undefined => ctx.currentSong(),
    bumpCoverVersionNow: (): void => ctx.bumpCoverVersionNow(),
    cloudAccountLoggedIn: (): boolean => ctx.cloudAccountLoggedIn()
  };

  const cloudAudio: CloudAudioHost = {
    getContext: () => ctx.getContext(),
    getSongs: (): Song[] => ctx.getSongs(),
    indexOfId: (id: string): number => ctx.indexOfId(id),
    songById: (id: string): Song | undefined => ctx.songById(id),
    getCloudAudioBusy: (): boolean => ctx.getCloudAudioBusy(),
    setCloudAudioBusy: (busy: boolean): void => ctx.setCloudAudioBusy(busy),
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
    buildSongMetaRowsForSongs: (songs: Song[]): SongMetaRow[] => ctx.buildSongMetaRowsForSongs(songs),
    prepareCoversForPublish: (songs: Song[]): Promise<CoverFileRow[]> =>
      ctx.prepareCoversForPublish(songs),
    commitCoversForPublish: (rows: CoverFileRow[]): Promise<boolean> =>
      ctx.commitCoversForPublish(rows),
    pushSongCovers: (force: boolean): void => ctx.pushSongCovers(force),
    bumpLibraryVersion: (): void => ctx.bumpLibraryVersion(),
    rebuildSongIndex: (): void => ctx.rebuildSongIndex(),
    removeCloudOnlyEntries: (ids: string[]): Promise<void> => ctx.removeCloudOnlyEntries(ids),
    showToast: (message: string, durationMs?: number): void => cloudToast(ctx, message, durationMs)
  };

  const cloudUiBridge: CloudUiBridgeHost = {
    scheduleCloudSyncChanged: (): void => {
      uiCtx.scheduleCloudSyncChanged();
    },
    onCloudSyncCompleted: (): void => {
      uiCtx.onCloudSyncCompleted();
    },
    refreshWebDavConnections: (): void => {
      uiCtx.refreshWebDavConnections();
    },
    getNasConnectionCount: (): number => uiCtx.getNasConnectionCount(),
    refreshNasConnections: (): void => {
      uiCtx.refreshNasConnections();
    },
    bumpNasConnectionsSeq: (): void => {
      uiCtx.bumpNasConnectionsSeq();
    },
    onCloudSyncSucceeded: (syncedTables: string[]): void => {
      uiCtx.onCloudSyncSucceeded(syncedTables);
    },
    onCloudSyncFailed: (failedTables: string[]): void => {
      uiCtx.onCloudSyncFailed(failedTables);
    },
    updateSyncBadge: (): void => {
      uiCtx.updateSyncBadge();
    },
    setAudioWifiOnlyEnabled: (enabled: boolean): void => {
      uiCtx.setAudioWifiOnlyEnabled(enabled);
    },
    setAutoUploadImportedEnabled: (enabled: boolean): void => {
      uiCtx.setAutoUploadImportedEnabled(enabled);
    },
    refreshSourceFilterAvailable: (): void => {
      uiCtx.refreshSourceFilterAvailable();
    },
    pullPlaylistsFromCloud: (): Promise<void> => uiCtx.pullPlaylistsFromCloud(),
    pullCloudAudioFromCloud: (): Promise<void> => uiCtx.pullCloudAudioFromCloud(),
    cloudAccountLoggedIn: (): boolean => uiCtx.cloudAccountLoggedIn(),
    refreshCloudFileStatusFromDb: (): Promise<void> => uiCtx.refreshCloudFileStatusFromDb(),
    isRestoringLibrary: (): boolean => uiCtx.isRestoringLibrary(),
    pushSongMeta: (): void => {
      uiCtx.pushSongMeta();
    },
    pushSongCovers: (force: boolean = false): void => {
      uiCtx.pushSongCovers(force);
    }
  };

  const hosts: CloudHosts = {
    cloudLibrary: cloudLibrary,
    cloudCover: cloudCover,
    cloudAudio: cloudAudio,
    cloudUiBridge: cloudUiBridge
  };
  return hosts;
}
