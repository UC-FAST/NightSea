export const SONG_META_COLUMNS: string[] = [
  'songKey', 'title', 'artist', 'album', 'durationSec', 'sizeBytes',
  'playCount', 'contentHash', 'folder', 'updatedAt'
];
export const CREATE_SONG_META_SQL: string =
  'CREATE TABLE IF NOT EXISTS songmeta (songKey TEXT PRIMARY KEY, title TEXT, artist TEXT, album TEXT, ' +
    'durationSec INTEGER, sizeBytes INTEGER, playCount INTEGER, contentHash TEXT, folder TEXT, updatedAt INTEGER)';
export const SONG_FILE_COLUMNS: string[] = ['songKey', 'cloudPath', 'fileName', 'sizeBytes', 'updatedAt'];
export const CREATE_SONG_FILES_SQL: string =
  'CREATE TABLE IF NOT EXISTS songfiles (songKey TEXT PRIMARY KEY, cloudPath TEXT, fileName TEXT, ' +
    'sizeBytes INTEGER, updatedAt INTEGER)';
export const SONG_COVER_COLUMNS: string[] = ['songKey', 'cloudPath', 'sizeBytes', 'updatedAt'];
export const CREATE_SONG_COVERS_SQL: string =
  'CREATE TABLE IF NOT EXISTS songcovers (songKey TEXT PRIMARY KEY, cloudPath TEXT, sizeBytes INTEGER, ' +
    'updatedAt INTEGER)';
export const CREATE_SONG_COVERS_MIGRATE_SQL: string =
  'CREATE TABLE IF NOT EXISTS songcovers_migrate (songKey TEXT PRIMARY KEY, cloudPath TEXT, ' +
    'sizeBytes INTEGER, updatedAt INTEGER)';
export const PLAYLIST_MEMBER_COLUMNS: string[] = ['id', 'playlistId', 'songKey', 'member', 'updatedAt'];
export const CREATE_PLAYLIST_MEMBERS_SQL: string =
  'CREATE TABLE IF NOT EXISTS playlistmembers (id TEXT PRIMARY KEY, playlistId TEXT, songKey TEXT, ' +
    'member INTEGER, updatedAt INTEGER)';
export const CREATE_PLAYLIST_MEMBERS_MIGRATE_SQL: string =
  'CREATE TABLE IF NOT EXISTS playlistmembers_migrate (id TEXT PRIMARY KEY, playlistId TEXT, ' +
    'songKey TEXT, member INTEGER, updatedAt INTEGER)';
export const BLOCKED_STATE_COLUMNS: string[] =
  ['songKey', 'title', 'artist', 'album', 'durationSec', 'blocked', 'updatedAt'];
export const CREATE_BLOCKED_STATES_SQL: string =
  'CREATE TABLE IF NOT EXISTS blockedstates (songKey TEXT PRIMARY KEY, title TEXT, artist TEXT, album TEXT, ' +
    'durationSec INTEGER, blocked INTEGER, updatedAt INTEGER)';
export const CREATE_PLAYLISTS_SQL: string =
  'CREATE TABLE IF NOT EXISTS playlists (id TEXT PRIMARY KEY, name TEXT, createdAt INTEGER, updatedAt INTEGER)';
export const CREATE_PLAYLISTS_MIGRATE_SQL: string =
  'CREATE TABLE IF NOT EXISTS playlists_migrate (id TEXT PRIMARY KEY, name TEXT, createdAt INTEGER, updatedAt INTEGER)';
export const PLAYLIST_COLUMNS: string[] = ['id', 'name', 'createdAt', 'updatedAt'];
export const SONG_LYRIC_COLUMNS: string[] =
  ['songKey', 'content', 'sourceType', 'sourceDetail', 'cleared', 'updatedAt'];
export const CREATE_SONG_LYRICS_SQL: string =
  'CREATE TABLE IF NOT EXISTS songlyrics (songKey TEXT PRIMARY KEY, content TEXT, ' +
    'sourceType TEXT, sourceDetail TEXT, cleared INTEGER, updatedAt INTEGER)';
