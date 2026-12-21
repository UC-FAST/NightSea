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
  getCloudLibraryAvailable: () => boolean;
  setCloudLibraryAvailable: (available: boolean) => void;
  getCloudBadge: () => CloudBadgeUiState;
  setCloudBadge: (state: CloudBadgeUiState) => void;
  setCloudAudioCount: (count: number) => void;
  setCloudAudioBytes: (bytes: number) => void;
  bumpLibraryVersion: () => void;
  selectFirstVisibleSongIfNeeded: () => void;
  bumpPlaylistVersion: () => void;
  songById: (id: string) => Song | undefined;
  rebuildSongIndex: () => void;
  mergeCloudPlayCounts: (metas: SongMetaRow[]) => boolean;
  mergeCloudLoudness: (metas: SongMetaRow[]) => boolean;
  removeCloudOnlyEntries: (ids: string[]) => Promise<void>;
  invalidateAccountCache: () => void;
  showToast: (message: string, durationMs?: number) => void;
}
