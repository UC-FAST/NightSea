import {
  TABLE_NAS_CONNECTIONS, TABLE_PLAYLIST_MEMBERS, TABLE_PLAYLISTS, TABLE_SONG_META
} from './CloudTableDefinitions';

/** 强制同步一次提交的表：歌单、歌单歌曲、歌曲信息与本机 NAS 连接。 */
export function forceUploadTables(): string[] {
  return [TABLE_PLAYLISTS, TABLE_PLAYLIST_MEMBERS, TABLE_SONG_META, TABLE_NAS_CONNECTIONS];
}
