import { relationalStore } from '@kit.ArkData';

export {
  CREATE_BLOCKED_STATES_SQL, CREATE_NAS_CONNECTIONS_SQL, CREATE_PLAYLISTS_MIGRATE_SQL,
  CREATE_PLAYLISTS_SQL, CREATE_PLAYLIST_MEMBERS_SQL, CREATE_SONG_COVERS_SQL, CREATE_SONG_FILES_SQL,
  CREATE_SONG_LYRICS_SQL, CREATE_SONG_META_SQL, NAS_CONNECTION_COLUMNS, PLAYLIST_COLUMNS
} from '../SchemaSql';

export const PLAYLIST_TABLE_VERSION: number = 1;
export const TABLE_PLAYLISTS: string = 'playlists';
export const TABLE_SONG_META: string = 'songmeta';
export const TABLE_SONG_FILES: string = 'songfiles';
export const TABLE_SONG_COVERS: string = 'songcovers';
export const TABLE_PLAYLIST_MEMBERS: string = 'playlistmembers';
export const TABLE_BLOCKED_STATES: string = 'blockedstates';
export const TABLE_SONG_LYRICS: string = 'songlyrics';
export const TABLE_NAS_CONNECTIONS: string = 'nasconnections';
export const PLAYLIST_SYNC_RETRY_COUNT: number = 2;
export const PLAYLIST_SYNC_RETRY_DELAY_MS: number = 1000;
export const AUDIO_SYNC_CONFIG: relationalStore.DistributedConfig = {
  autoSync: false,
  enableCloud: true,
  tableType: relationalStore.DistributedTableType.SINGLE_VERSION
};
