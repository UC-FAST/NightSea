import { PlayModeType } from '../../model/PlayMode';
import { Song, SongSortMode } from '../../model/Song';
import { NasConnection } from '../../model/NasConnection';
import { NasProbeOutcome } from '../../service/nas/NasConnectionProbe';
import { NasStreamSource } from '../../service/nas/NasStreamSource';
import { ContinuationHost } from '../controllers/ContinuationController';
import { NasPlaybackHost } from '../controllers/NasPlaybackController';
import { PlaybackNavigatorHost } from '../controllers/PlaybackNavigator';
import { PlaybackPreferencesHost } from '../controllers/PlaybackPreferencesController';
import { StatsSortHost } from '../controllers/StatsSortScheduler';

/** 播放/队列/投播/偏好相关 Host 需要的最小宿主状态读写口。 */
export interface PlaybackHostContext {
  hasUiContext: () => boolean;
  isInitialized: () => boolean;
  isPlaying: () => boolean;
  showToast: (message: string, durationMs?: number) => void;
  currentSong: () => Song | undefined;
  getSongs: () => Song[];
  songAt: (index: number) => Song;
  indexOfId: (id: string) => number;
  getCurrentIndex: () => number;
  setCurrentIndex: (index: number) => void;
  getPlayMode: () => PlayModeType;
  getPlaybackSpeed: () => number;
  getPositionMs: () => number;
  getQueueSignature: () => string;
  bumpQueueVersion: () => void;
  playIndex: (index: number) => void;
  seekTo: (positionMs: number) => void;
  isBlocklisted: (id: string) => boolean;
  pause: () => void;
  saveProgress: () => void;
  restorePlayback: (index: number, song: Song, positionMs: number, playing: boolean,
    speed: number) => void;
  nasConnections: () => NasConnection[];
  refreshNasBrowseConnections: () => NasConnection[];
  probeNasConnection: (connectionId: string) => Promise<NasProbeOutcome>;
  saveNasCredential: (connection: NasConnection, username: string,
    password: string) => Promise<NasConnection | undefined>;
  restoreNasPlayback: (song: Song, positionMs: number, playing: boolean, speed: number) => void;
  rebuildShuffleOrder: () => void;
  invalidateQueueShuffle: () => void;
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
  getSortMode: () => SongSortMode;
  applySort: (persist: boolean) => void;
  bumpLibraryVersion: () => void;
  getNasSong: () => Song | undefined;
  setNasSongState: (song: Song | undefined) => void;
  bumpNasQueueVersion: () => void;
  bumpBackgroundSongVersion: () => void;
  setPlaying: (playing: boolean) => void;
  setPositionMs: (positionMs: number) => void;
  setDurationMs: (durationMs: number) => void;
  setSeeking: (seeking: boolean) => void;
  bumpPlayRequestGeneration: () => void;
  setQueueRemovedAt: (index: number) => void;
  resetPlayFailures: () => void;
  resetLyrics: () => void;
  loadLyrics: (song: Song, force: boolean) => Promise<void>;
  bumpCoverVersionNow: () => void;
  isNasSelfSignedTls: (connectionId: string) => boolean;
  resolveNasStreamSource: (connectionId: string, remotePath: string) => Promise<NasStreamSource | undefined>;
  isNonWifiConnected: () => Promise<boolean>;
}

export interface PlaybackHosts {
  continuation: ContinuationHost;
  playbackNavigator: PlaybackNavigatorHost;
  playbackPreferences: PlaybackPreferencesHost;
  statsSort: StatsSortHost;
  nasPlayback: NasPlaybackHost;
}

function playbackToast(ctx: PlaybackHostContext, message: string, durationMs?: number): void {
  ctx.showToast(message, durationMs);
}

export function buildPlaybackHosts(ctx: PlaybackHostContext): PlaybackHosts {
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
    showToast: (message: string, durationMs: number): void => playbackToast(ctx, message, durationMs),
    nasConnections: (): NasConnection[] => ctx.nasConnections(),
    refreshNasBrowseConnections: (): NasConnection[] => ctx.refreshNasBrowseConnections(),
    probeNasConnection: (connectionId: string): Promise<NasProbeOutcome> => ctx.probeNasConnection(connectionId),
    saveNasCredential: (connection: NasConnection, username: string, password: string):
      Promise<NasConnection | undefined> => ctx.saveNasCredential(connection, username, password),
    restoreNasPlayback: (song: Song, positionMs: number, playing: boolean, speed: number): void => {
      ctx.restoreNasPlayback(song, positionMs, playing, speed);
    }
  };

  const playbackNavigator: PlaybackNavigatorHost = {
    getSongs: (): Song[] => ctx.getSongs(),
    getCurrentIndex: (): number => ctx.getCurrentIndex(),
    getPlayMode: (): PlayModeType => ctx.getPlayMode(),
    getPositionMs: (): number => ctx.getPositionMs(),
    indexOfId: (id: string): number => ctx.indexOfId(id),
    getQueueSignature: (): string => ctx.getQueueSignature(),
    bumpQueueVersion: (): void => ctx.bumpQueueVersion(),
    playIndex: (index: number): void => ctx.playIndex(index),
    seekTo: (positionMs: number): void => ctx.seekTo(positionMs),
    isBlocklisted: (id: string): boolean => ctx.isBlocklisted(id)
  };

  const playbackPreferences: PlaybackPreferencesHost = {
    currentSong: (): Song | undefined => ctx.currentSong(),
    showToast: (message: string, durationMs?: number): void => playbackToast(ctx, message, durationMs),
    rebuildShuffleOrder: (): void => ctx.rebuildShuffleOrder(),
    invalidateQueueShuffle: (): void => ctx.invalidateQueueShuffle(),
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

  const nasPlayback: NasPlaybackHost = {
    showToast: (message: string, durationMs?: number): void => playbackToast(ctx, message, durationMs),
    getPlayMode: (): PlayModeType => ctx.getPlayMode(),
    getNasSong: (): Song | undefined => ctx.getNasSong(),
    setNasSongState: (song: Song | undefined): void => ctx.setNasSongState(song),
    bumpNasQueueVersion: (): void => ctx.bumpNasQueueVersion(),
    bumpBackgroundSongVersion: (): void => ctx.bumpBackgroundSongVersion(),
    setCurrentIndex: (index: number): void => ctx.setCurrentIndex(index),
    setPlaying: (playing: boolean): void => ctx.setPlaying(playing),
    setPositionMs: (positionMs: number): void => ctx.setPositionMs(positionMs),
    setDurationMs: (durationMs: number): void => ctx.setDurationMs(durationMs),
    setSeeking: (seeking: boolean): void => ctx.setSeeking(seeking),
    bumpPlayRequestGeneration: (): void => ctx.bumpPlayRequestGeneration(),
    setQueueRemovedAt: (index: number): void => ctx.setQueueRemovedAt(index),
    resetPlayFailures: (): void => ctx.resetPlayFailures(),
    resetLyrics: (): void => ctx.resetLyrics(),
    loadLyrics: (song: Song, force: boolean): Promise<void> => ctx.loadLyrics(song, force),
    bumpCoverVersionNow: (): void => ctx.bumpCoverVersionNow(),
    isNasSelfSignedTls: (connectionId: string): boolean => ctx.isNasSelfSignedTls(connectionId),
    resolveNasStreamSource: (connectionId: string, remotePath: string): Promise<NasStreamSource | undefined> =>
      ctx.resolveNasStreamSource(connectionId, remotePath),
    isNonWifiConnected: (): Promise<boolean> => ctx.isNonWifiConnected()
  };

  const hosts: PlaybackHosts = {
    continuation: continuation,
    playbackNavigator: playbackNavigator,
    playbackPreferences: playbackPreferences,
    statsSort: statsSort,
    nasPlayback: nasPlayback
  };
  return hosts;
}
