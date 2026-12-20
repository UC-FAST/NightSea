import { Playlist } from '../../model/Playlist';
import { PlaylistMemberRow } from '../../model/PlaylistMemberRow';

/** 自建歌单与成员关系读写；由 LibraryStorageService 暴露的领域访问对象实现。 */
export interface PlaylistStore {
  didPlaylistsLoadFail(): boolean;
  loadPlaylists(): Playlist[];
  savePlaylists(playlists: Playlist[]): void;
  loadPlaylistMemberships(): PlaylistMemberRow[];
  upsertPlaylistMemberships(rows: PlaylistMemberRow[]): void;
  deletePlaylistMemberships(playlistId: string): void;
  loadPlaylistsFromPrefs(): Playlist[];
  savePlaylistsToPrefs(playlists: Playlist[]): void;
}
