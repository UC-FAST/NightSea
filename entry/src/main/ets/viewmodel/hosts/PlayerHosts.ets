import { BlocklistHost } from '../controllers/BlocklistController';
import { CloudAudioHost } from '../controllers/CloudAudioController';
import { CloudCoverHost } from '../controllers/CloudCoverController';
import { CloudLibraryHost } from '../controllers/CloudLibraryController';
import { CloudUiBridgeHost } from '../controllers/CloudUiBridgeController';
import { ContinuationHost } from '../controllers/ContinuationController';
import { CoverHost } from '../controllers/CoverController';
import { FolderAutoSyncHost } from '../controllers/FolderAutoSyncScheduler';
import { FolderSyncHost } from '../controllers/MusicFolderSyncController';
import { FolderRegistryHost } from '../controllers/MusicFolderRegistry';
import { ImportHost } from '../controllers/ImportController';
import { LibraryMutationHost } from '../controllers/LibraryMutationController';
import { LyricsHost } from '../controllers/LyricsController';
import { LyricsUiSignalHost } from '../controllers/LyricsUiSignalController';
import { OnlinePlaybackHost } from '../controllers/OnlinePlaybackController';
import { PlaybackNavigatorHost } from '../controllers/PlaybackNavigator';
import { PlaybackPreferencesHost } from '../controllers/PlaybackPreferencesController';
import { PlaylistHost } from '../controllers/PlaylistController';
import { SongShareHost } from '../controllers/SongShareController';
import { StatsSortHost } from '../controllers/StatsSortScheduler';
import { WebDavImportHost } from '../../service/webdav/WebDavImportController';
import { buildCloudHosts, CloudHostContext, CloudUiHostContext } from './CloudHosts';
import { buildLibraryHosts, LibraryHostContext } from './LibraryHosts';
import { buildLyricsHosts, LyricsHostContext } from './LyricsHosts';
import { buildPlaybackHosts, PlaybackHostContext } from './PlaybackHosts';

/** 20 个 controller Host 聚合接口；具体构建按领域拆在相邻文件。 */
export interface PlayerHosts {
  continuation: ContinuationHost;
  playbackNavigator: PlaybackNavigatorHost;
  cloudLibrary: CloudLibraryHost;
  cloudCover: CloudCoverHost;
  cloudAudio: CloudAudioHost;
  cloudUiBridge: CloudUiBridgeHost;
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
    folderSync: library.folderSync,
    folderRegistry: library.folderRegistry,
    importHost: library.importHost,
    cover: library.cover,
    blocklist: library.blocklist,
    libraryMutation: library.libraryMutation,
    lyrics: lyrics.lyrics,
    webdavImport: library.webdavImport,
    playbackPreferences: playback.playbackPreferences,
    statsSort: playback.statsSort,
    folderAutoSync: library.folderAutoSync,
    lyricsUiSignals: lyrics.lyricsUiSignals,
    onlinePlayback: playback.onlinePlayback,
    songShare: library.songShare
  };
  return hosts;
}
