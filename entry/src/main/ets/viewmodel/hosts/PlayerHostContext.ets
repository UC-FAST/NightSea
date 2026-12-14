import { UIContext } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { CoverFileRow } from '../../model/CoverFileRow';
import { LyricsLine } from '../../model/Lyrics';
import { PlayModeType } from '../../model/PlayMode';
import { Playlist } from '../../model/Playlist';
import { Song, SongSortMode } from '../../model/Song';
import { SongFileRow } from '../../model/SongFileRow';
import { SongMetaRow } from '../../model/SongMetaRow';
import { CloudBadgeUiState } from '../../model/CloudBadgeUiState';
import { WebDavStreamSource } from '../../service/webdav/WebDavStreamSource';

/**
 * PlayerViewModel 与 13 个 Host 之间的过渡性上下文。
 *
 * 只在 host 工厂内使用：所有成员都是对 VM 现有私有状态的委托，
 * 不改变任何业务语义。后续拆 PlayerState/PlayerServices 时再按域收窄。
 */
export interface PlayerHostContext {
  // 基础/播放
  getContext: () => common.UIAbilityContext | undefined;
  getUiContext: () => UIContext | undefined;
  hasUiContext: () => boolean;
  isInitialized: () => boolean;
  isImporting: () => boolean;
  isFolderSyncing: () => boolean;
  isPlaying: () => boolean;
  isFavorite: (id: string) => boolean;
  cloudAccountLoggedIn: () => boolean;
  showToast: (message: string, durationMs?: number) => void;

  // 曲库
  getSongs: () => Song[];
  setSongs: (songs: Song[]) => void;
  getPlaylists: () => Playlist[];
  setPlaylists: (playlists: Playlist[]) => void;
  songById: (id: string) => Song | undefined;
  getSongById: (id: string) => Song | undefined;
  currentSong: () => Song | undefined;
  getCurrentSong: () => Song | undefined;
  songAt: (index: number) => Song;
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
  removeCloudOnlyEntries: (ids: string[]) => Promise<void>;
  nextVisibleIndexIn: (songs: Song[], startIndex: number) => number;
  isCloudSyncEnabled: () => boolean;
  publishImportedSong: (song: Song) => void;
  applySort: (persist: boolean) => void;
  bumpLibraryVersion: () => void;
  getLibraryVersion: () => number;

  // 队列/播放控制
  getCurrentIndex: () => number;
  setCurrentIndex: (index: number) => void;
  getPlayMode: () => PlayModeType;
  getPlaybackSpeed: () => number;
  getPositionMs: () => number;
  getDurationMs: () => number;
  setPlaying: (playing: boolean) => void;
  setSeeking: (seeking: boolean) => void;
  setPositionMs: (positionMs: number) => void;
  setDurationMs: (durationMs: number) => void;
  getPlayQueueIds: () => string[];
  setPlayQueueIds: (ids: string[]) => void;
  getQueueSignature: () => string;
  bumpQueueVersion: () => void;
  setQueueRemovedAt: (index: number) => void;
  rebuildShuffleOrder: () => void;
  playIndex: (index: number) => void;
  pause: () => void;
  seekTo: (positionMs: number) => void;
  next: () => void;
  nextPlayableIndex: (index: number, step: number) => number;
  audioStop: () => Promise<void>;
  isBlocked: (id: string) => boolean;
  saveProgress: () => void;
  restorePlayback: (index: number, song: Song, positionMs: number, playing: boolean,
    speed: number) => void;

  // 屏蔽/歌单
  getBlockedIds: () => string[];
  setBlockedIds: (ids: string[]) => void;
  getPlaylistVersion: () => number;
  bumpPlaylistVersion: () => void;
  applyBlockedStatesToNewSongs: () => void;
  setAudioFavoriteState: (favorite: boolean) => void;

  // 歌词
  getLyricsLines: () => LyricsLine[];
  getCurrentLyricIndex: () => number;
  setLyricsLines: (lines: LyricsLine[]) => void;
  setCurrentLyricIndex: (index: number) => void;
  setLyricsLoading: (loading: boolean) => void;
  setLyricsFailed: (failed: boolean) => void;
  setLyricsNoTimeline: (noTimeline: boolean) => void;
  setLyricsCleared: (cleared: boolean) => void;
  setSaveAsPreparingLyrics: (value: boolean) => void;
  resetLyrics: () => void;
  loadLyricsFromCache: (song: Song) => void;
  bumpLyricsSourceVersion: () => void;
  markCloudLyricsApplied: (songId: string) => void;
  clearCloudLyricsApplied: (songId: string) => void;
  isCloudLyricsApplied: (songId: string) => boolean;

  // 封面
  bumpCoverVersion: () => void;
  bumpCoverVersionNow: () => void;
  getCloudCoverForSong: (song: Song) => CoverFileRow | undefined;
  prepareCoversForPublish: (songs: Song[]) => Promise<CoverFileRow[]>;
  commitCoversForPublish: (rows: CoverFileRow[]) => Promise<boolean>;
  pushSongCovers: (force?: boolean) => void;
  pauseCloudCoverQueue: (paused: boolean) => void;
  onCoverRestoreResumed: () => void;
  uploadSongCoversAfterCoverFetch: (songs: Song[]) => Promise<void>;

  // 云同步
  getCloudSourceFilterAvailable: () => boolean;
  setCloudSourceFilterAvailable: (available: boolean) => void;
  getCloudBadge: () => CloudBadgeUiState;
  setCloudBadge: (state: CloudBadgeUiState) => void;
  getCloudAudioCount: () => number;
  setCloudAudioCount: (count: number) => void;
  getCloudAudioBytes: () => number;
  setCloudAudioBytes: (bytes: number) => void;
  getCloudAudioBusy: () => boolean;
  setCloudAudioBusy: (busy: boolean) => void;
  getCloudAudioUploadingSongId: () => string;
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
  buildSongMetaRows: () => SongMetaRow[];
  buildSongMetaRowsForSongs: (songs: Song[]) => SongMetaRow[];
  mergeCloudPlayCounts: (metas: SongMetaRow[]) => boolean;
  invalidateAccountCache: () => void;
  pushPlaylistToCloud: (playlist: Playlist) => Promise<void>;
  markPlaylistMembershipPending: (playlistId: string) => void;
  removePlaylistFromCloud: (id: string) => Promise<void>;
  getNasConnectionIds: () => string[];
  markNasConnectionsPending: (ids: string[]) => void;
  removeNasConnectionState: (id: string) => void;
  localCloudPlaylists: () => Playlist[];
  reloadPlaylistsFromCloud: () => Promise<void>;
  forceUploadNasConnections: () => Promise<number>;
  clearCloudStatusForKeys: (keys: string[]) => void;
  autoUploadImportedSongs: (songs: Song[]) => void;

  // 文件夹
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

  // 导入
  setImporting: (importing: boolean) => void;

  // 设置/播放偏好（字段原样写入，副作用由 PlaybackPreferencesController 负责）
  setPlayModeState: (mode: PlayModeType) => void;
  setPlaybackSpeedState: (speed: number) => void;
  getVolumeBalance: () => boolean;
  setVolumeBalanceState: (enabled: boolean) => void;
  getVolumeBalanceTarget: () => number;
  setVolumeBalanceTargetState: (target: number) => void;
  getPlayWithOtherApps: () => boolean;
  setPlayWithOtherAppsState: (enabled: boolean) => void;
  getDesktopLyricEnabled: () => boolean;
  setDesktopLyricEnabledState: (enabled: boolean) => void;
  setDesktopLyricSupportedState: (supported: boolean) => void;

  // 统计排序
  getSortMode: () => SongSortMode;

  // 文件夹自动同步
  getAutoSyncFolderKeys: () => string[];
  setAutoSyncFolderKeys: (keys: string[]) => void;
  setFolderAutoSyncing: (syncing: boolean) => void;
  syncMusicFoldersAuto: (uris: string[]) => Promise<void>;

  // 歌词 UI 信号
  setExternalLyricsUri: (uri: string) => void;
  setExternalLyricsFileName: (fileName: string) => void;
  bumpExternalLyricsSeq: () => void;
  bumpLyricsRecenterSeq: () => void;
  bumpLyricsRebuildSeq: () => void;

  // NAS 在线播放（字段原样写入，会话代际与队列导航由 OnlinePlaybackController 负责）
  getOnlineSong: () => Song | undefined;
  setOnlineSongState: (song: Song | undefined) => void;
  bumpOnlineQueueVersion: () => void;
  bumpBackgroundSongVersion: () => void;
  bumpCloudPlayRequestId: () => void;
  resetPlayFailures: () => void;
  loadLyrics: (song: Song, force: boolean) => Promise<void>;
  isNasSelfSignedTls: (connectionId: string) => boolean;
  resolveNasStreamSource: (connectionId: string, remotePath: string) => Promise<WebDavStreamSource | undefined>;

  // 分享/另存为
  ensureLyricsForSave: (song: Song) => Promise<string>;
}
