import { relationalStore } from '@kit.ArkData';

export const PLAYLIST_TABLE_VERSION: number = 1;
export const TABLE_PLAYLISTS: string = 'playlists';
export const TABLE_SONG_META: string = 'songmeta';
export const TABLE_SONG_FILES: string = 'songfiles';
export const TABLE_SONG_COVERS: string = 'songcovers';
export const TABLE_PLAYLIST_MEMBERS: string = 'playlistmembers';
export const TABLE_BLOCKED_STATES: string = 'blockedstates';
export const CREATE_PLAYLISTS_SQL: string =
  'CREATE TABLE IF NOT EXISTS playlists (id TEXT PRIMARY KEY, name TEXT, createdAt INTEGER, updatedAt INTEGER)';
export const CREATE_PLAYLISTS_MIGRATE_SQL: string =
  'CREATE TABLE IF NOT EXISTS playlists_migrate (id TEXT PRIMARY KEY, name TEXT, createdAt INTEGER, updatedAt INTEGER)';
export const PLAYLIST_COLUMNS: string[] = ['id', 'name', 'createdAt', 'updatedAt'];
export const PLAYLIST_SYNC_RETRY_COUNT: number = 2;
export const PLAYLIST_SYNC_RETRY_DELAY_MS: number = 1000;
export const CREATE_SONG_META_SQL: string =
  'CREATE TABLE IF NOT EXISTS songmeta (songKey TEXT PRIMARY KEY, title TEXT, artist TEXT, album TEXT, ' +
    'durationSec INTEGER, sizeBytes INTEGER, playCount INTEGER, contentHash TEXT, folder TEXT, updatedAt INTEGER)';
export const CREATE_SONG_FILES_SQL: string =
  'CREATE TABLE IF NOT EXISTS songfiles (songKey TEXT PRIMARY KEY, cloudPath TEXT, fileName TEXT, ' +
    'sizeBytes INTEGER, updatedAt INTEGER)';
export const CREATE_SONG_COVERS_SQL: string =
  'CREATE TABLE IF NOT EXISTS songcovers (songKey TEXT PRIMARY KEY, cloudPath TEXT, sizeBytes INTEGER, ' +
    'updatedAt INTEGER)';
export const CREATE_PLAYLIST_MEMBERS_SQL: string =
  'CREATE TABLE IF NOT EXISTS playlistmembers (id TEXT PRIMARY KEY, playlistId TEXT, songKey TEXT, ' +
    'member INTEGER, updatedAt INTEGER)';
export const CREATE_BLOCKED_STATES_SQL: string =
  'CREATE TABLE IF NOT EXISTS blockedstates (songKey TEXT PRIMARY KEY, title TEXT, artist TEXT, album TEXT, ' +
    'durationSec INTEGER, blocked INTEGER, updatedAt INTEGER)';
export const AUDIO_SYNC_CONFIG: relationalStore.DistributedConfig = {
  autoSync: false,
  enableCloud: true,
  tableType: relationalStore.DistributedTableType.SINGLE_VERSION
};
