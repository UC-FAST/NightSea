import { common } from '@kit.AbilityKit';
import { Song } from '../../model/Song';
import { Playlist } from '../../model/Playlist';
import { SongMetaRow } from '../../model/SongMetaRow';
import { CloudBadgeUiState } from '../../model/CloudBadgeUiState';

/** 云同步编排/状态控制器需要宿主提供的观察状态与曲库联动口。 */
export interface CloudLibraryHost {
  getContext: () => common.UIAbilityContext | undefined;
  cloudAccountLoggedIn: () => boolean;
  getSongs: () => Song[];
  setSongs: (songs: Song[]) => void;
  getPlaylists: () => Playlist[];
  setPlaylists: (playlists: Playlist[]) => void;
  getNasConnectionIds: () => string[];
  getCurrentIndex: () => number;
  setCurrentIndex: (index: number) => void;
  setPlaying: (playing: boolean) => void;
  setSeeking: (seeking: boolean) => void;
  setPositionMs: (positionMs: number) => void;
  setDurationMs: (durationMs: number) => void;
  getPlayQueueIds: () => string[];
  setPlayQueueIds: (ids: string[]) => void;
  bumpQueueVersion: () => void;
  getCloudSourceFilterAvailable: () => boolean;
  setCloudSourceFilterAvailable: (available: boolean) => void;
  getCloudBadge: () => CloudBadgeUiState;
  setCloudBadge: (state: CloudBadgeUiState) => void;
  getCloudAudioCount: () => number;
  setCloudAudioCount: (count: number) => void;
  getCloudAudioBytes: () => number;
  setCloudAudioBytes: (bytes: number) => void;
  bumpLibraryVersion: () => void;
  selectHighlightedSongIfNeeded: () => void;
  bumpPlaylistVersion: () => void;
  songById: (id: string) => Song | undefined;
  currentSong: () => Song | undefined;
  indexOfId: (id: string) => number;
  isFavorite: (id: string) => boolean;
  saveProgress: () => void;
  rebuildSongIndex: () => void;
  playIndex: (index: number) => void;
  mergeCloudPlayCounts: (metas: SongMetaRow[]) => boolean;
  removeCloudOnlyEntries: (ids: string[]) => Promise<void>;
  invalidateAccountCache: () => void;
  showToast: (message: string, durationMs?: number) => void;
}
