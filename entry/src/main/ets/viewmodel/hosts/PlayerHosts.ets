import { BlocklistHost } from '../controllers/BlocklistController';
import { CloudAudioHost } from '../controllers/CloudAudioController';
import { CloudCoverHost } from '../controllers/CloudCoverController';
import { CloudLibraryHost } from '../controllers/CloudLibraryHost';
import { CloudUiBridgeHost } from '../controllers/CloudUiBridgeController';
import { ContinuationHost } from '../controllers/ContinuationController';
import { CoverHost } from '../controllers/CoverController';
import { MusicFolderAutoSyncHost } from '../controllers/MusicFolderAutoSyncScheduler';
import { MusicFolderSyncHost } from '../controllers/MusicFolderSyncController';
import { MusicFolderListControllerHost } from '../controllers/MusicFolderListController';
import { ImportHost } from '../controllers/ImportController';
import { LibraryMutationHost } from '../controllers/LibraryMutationController';
import { LyricsHost } from '../controllers/LyricsHost';
import { LyricsUiSignalHost } from '../controllers/LyricsUiSignalController';
import { NasPlaybackHost } from '../controllers/NasPlaybackController';
import { PlaybackNavigatorHost } from '../controllers/PlaybackNavigator';
import { PlaybackPreferencesHost } from '../controllers/PlaybackPreferencesController';
import { PlaylistHost } from '../controllers/PlaylistController';
import { SongShareExportHost } from '../controllers/SongShareExportController';
import { StatsSortHost } from '../controllers/StatsSortScheduler';
import { NasImportHost } from '../../service/nas/NasImportSession';
import { buildCloudHosts, CloudHostContext, CloudUiHostContext } from './CloudHosts';
import { buildLibraryHosts, LibraryHostContext } from './LibraryHosts';
import { buildLyricsHosts, LyricsHostContext } from './LyricsHosts';
import { buildPlaybackHosts, PlaybackHostContext } from './PlaybackHosts';

/** 21 个 controller Host 聚合接口；具体构建按领域拆在相邻文件。 */
export interface PlayerHosts {
  continuation: ContinuationHost;
  playbackNavigator: PlaybackNavigatorHost;
  cloudLibrary: CloudLibraryHost;
  cloudCover: CloudCoverHost;
  cloudAudio: CloudAudioHost;
  cloudUiBridge: CloudUiBridgeHost;
  playlist: PlaylistHost;
  musicFolderSync: MusicFolderSyncHost;
  musicFolderRegistry: MusicFolderListControllerHost;
  importHost: ImportHost;
  cover: CoverHost;
  blocklist: BlocklistHost;
  libraryMutation: LibraryMutationHost;
  lyrics: LyricsHost;
  nasImport: NasImportHost;
  playbackPreferences: PlaybackPreferencesHost;
  statsSort: StatsSortHost;
  musicFolderAutoSync: MusicFolderAutoSyncHost;
  lyricsUiSignals: LyricsUiSignalHost;
  nasPlayback: NasPlaybackHost;
  songShareExport: SongShareExportHost;
}

export function buildPlayerHosts(playbackContext: PlaybackHostContext,
  libraryContext: LibraryHostContext, cloudContext: CloudHostContext,
  cloudUiContext: CloudUiHostContext, lyricsContext: LyricsHostContext): PlayerHosts {
  const playback = buildPlaybackHosts(playbackContext);
  const library = buildLibraryHosts(libraryContext);
  const cloud = buildCloudHosts(cloudContext, cloudUiContext);
  const lyrics = buildLyricsHosts(lyricsContext);
  const hosts: PlayerHosts = {
    continuation: playback.continuation,
    playbackNavigator: playback.playbackNavigator,
    cloudLibrary: cloud.cloudLibrary,
    cloudCover: cloud.cloudCover,
    cloudAudio: cloud.cloudAudio,
    cloudUiBridge: cloud.cloudUiBridge,
    playlist: library.playlist,
    musicFolderSync: library.musicFolderSync,
    musicFolderRegistry: library.musicFolderRegistry,
    importHost: library.importHost,
    cover: library.cover,
    blocklist: library.blocklist,
    libraryMutation: library.libraryMutation,
    lyrics: lyrics.lyrics,
    nasImport: library.nasImport,
    playbackPreferences: playback.playbackPreferences,
    statsSort: playback.statsSort,
    musicFolderAutoSync: library.musicFolderAutoSync,
    lyricsUiSignals: lyrics.lyricsUiSignals,
    nasPlayback: playback.nasPlayback,
    songShareExport: library.songShareExport
  };
  return hosts;
}
