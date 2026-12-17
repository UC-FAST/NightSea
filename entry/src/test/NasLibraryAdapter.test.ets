import { describe, expect, it } from '@ohos/hypium';
import { NasLibraryAdapter } from '../main/ets/pages/index/NasLibraryAdapter';
import { WebDavBrowserItem } from '../main/ets/model/WebDavBrowserItem';
import { PROTOCOL_DLNA, WebDavConnection, WebDavEntry } from '../main/ets/model/WebDavConnection';
import { Song } from '../main/ets/model/Song';
import {
  WebDavOnlineMetadataResult, WebDavOnlineMetadataTarget
} from '../main/ets/service/webdav/WebDavOnlineMetadataController';

function makeConnection(id: string, name: string): WebDavConnection {
  const connection: WebDavConnection = new WebDavConnection();
  connection.id = id;
  connection.name = name;
  connection.host = '192.168.1.10';
  connection.rootPath = '/dav';
  connection.username = 'listener';
  return connection;
}

function makeItem(name: string, path: string, isDirectory: boolean, size: number): WebDavBrowserItem {
  const entry: WebDavEntry = new WebDavEntry();
  entry.name = name;
  entry.path = path;
  entry.isDirectory = isDirectory;
  entry.size = size;
  entry.modifiedAt = 1700000000000;
  return new WebDavBrowserItem(entry);
}

export default function nasLibraryAdapterTest() {
  describe('nas_library_adapter', () => {
    it('maps_connections_to_searchable_groups', 0, () => {
      const adapter: NasLibraryAdapter = new NasLibraryAdapter();
      const connections: WebDavConnection[] = [
        makeConnection('b', 'Beta NAS'),
        makeConnection('a', 'Alpha NAS')
      ];
      const groups = adapter.connectionGroups(connections, '', true);
      expect(groups.length).assertEqual(2);
      expect(groups[0].key).assertEqual('a');
      expect(groups[0].title).assertEqual('Alpha NAS');
      expect(groups[0].iconName).assertEqual('externaldrive-3');
      expect(groups[0].showCount).assertFalse();
      expect(groups[0].songs.length).assertEqual(0);

      const filtered = adapter.connectionGroups(connections, 'beta', true);
      expect(filtered.length).assertEqual(1);
      expect(filtered[0].key).assertEqual('b');

      const descending = adapter.connectionGroups(connections, '', false);
      expect(descending[0].key).assertEqual('b');
    });

    it('shows_protocol_prefix_in_connection_group_subtitles', 0, () => {
      const adapter: NasLibraryAdapter = new NasLibraryAdapter();
      const webdav: WebDavConnection = makeConnection('w', 'Alpha NAS');
      const dlna: WebDavConnection = new WebDavConnection();
      dlna.id = 'd';
      dlna.name = 'Living Room';
      dlna.protocol = PROTOCOL_DLNA;
      dlna.host = '192.168.3.14';
      dlna.port = 8200;
      dlna.protocolConfig = '{"controlUrl":"http://192.168.3.14:8200/ctl"}';
      const connections: WebDavConnection[] = [webdav, dlna];
      const groups = adapter.connectionGroups(connections, '', true);
      expect(groups.length).assertEqual(2);
      expect(groups[0].key).assertEqual('w');
      expect(groups[0].subtitle).assertEqual('WebDAV · http://192.168.1.10/dav');
      expect(groups[1].key).assertEqual('d');
      expect(groups[1].subtitle).assertEqual('DLNA · http://192.168.3.14:8200');

      const byWebDav = adapter.connectionGroups(connections, 'WebDAV', true);
      expect(byWebDav.length).assertEqual(1);
      expect(byWebDav[0].key).assertEqual('w');
      const byDlna = adapter.connectionGroups(connections, 'DLNA', true);
      expect(byDlna.length).assertEqual(1);
      expect(byDlna[0].key).assertEqual('d');
    });

    it('maps_entries_and_selection_back_to_remote_entries', 0, () => {
      const adapter: NasLibraryAdapter = new NasLibraryAdapter();
      const entries: WebDavBrowserItem[] = [
        makeItem('Album', '/Music/Album', true, 0),
        makeItem('song.mp3', '/Music/song.mp3', false, 2048)
      ];
      const group = adapter.currentGroup('a', 'Alpha NAS', '/Music', entries);
      expect(group.title).assertEqual('Music');
      expect(group.subtitle).assertEqual('/Music');
      expect(group.songs.length).assertEqual(2);

      const folder: Song = group.songs[0];
      const file: Song = group.songs[1];
      expect(folder.id).assertEqual('nas:a:/Music/Album');
      expect(file.id).assertEqual('nas:a:/Music/song.mp3');
      expect(adapter.isDirectorySong(folder)).assertTrue();
      expect(adapter.isDirectorySong(file)).assertFalse();
      expect(adapter.iconForSong(folder)).assertEqual('folder');
      expect(adapter.iconForSong(file)).assertEqual('');
      expect(file.onlineOnly).assertTrue();
      expect(file.remoteConnectionId).assertEqual('a');

      const selected = adapter.entriesForSelectedIds([folder.id, file.id]);
      expect(selected.length).assertEqual(1);
      expect(selected[0].path).assertEqual('/Music/song.mp3');
    });

    it('filters_directory_entries_for_play_all', 0, () => {
      const adapter: NasLibraryAdapter = new NasLibraryAdapter();
      const entries: WebDavBrowserItem[] = [
        makeItem('Album', '/Music/Album', true, 0),
        makeItem('first.mp3', '/Music/first.mp3', false, 1),
        makeItem('second.flac', '/Music/second.flac', false, 2)
      ];
      const group = adapter.currentGroup('a', 'Alpha NAS', '/Music', entries);
      const audio: Song[] = adapter.audioSongs(group.songs);
      expect(audio.length).assertEqual(2);
      expect(audio[0].id).assertEqual('nas:a:/Music/first.mp3');
      expect(audio[1].id).assertEqual('nas:a:/Music/second.flac');
    });

    it('reuses_current_group_until_entries_change', 0, () => {
      const adapter: NasLibraryAdapter = new NasLibraryAdapter();
      const entries: WebDavBrowserItem[] = [makeItem('song.mp3', '/song.mp3', false, 1)];
      const first = adapter.currentGroup('a', 'Alpha NAS', '/', entries);
      const second = adapter.currentGroup('a', 'Alpha NAS', '/', entries);
      expect(first === second).assertTrue();

      adapter.resetBrowsing();
      const next = [makeItem('other.mp3', '/other.mp3', false, 1)];
      const changed = adapter.currentGroup('a', 'Alpha NAS', '/', next);
      expect(changed.songs[0].title).assertEqual('other.mp3');
    });

    it('builds_and_applies_online_metadata_only_once', 0, () => {
      const adapter: NasLibraryAdapter = new NasLibraryAdapter();
      const entries: WebDavBrowserItem[] = [
        makeItem('Album', '/Music/Album', true, 0),
        makeItem('song.mp3', '/Music/song.mp3', false, 2048)
      ];
      const group = adapter.currentGroup('a', 'Alpha NAS', '/Music', entries);
      const folder: Song = group.songs[0];
      const file: Song = group.songs[1];
      expect(adapter.metadataTarget(folder) === undefined).assertTrue();

      const target: WebDavOnlineMetadataTarget | undefined = adapter.metadataTarget(file);
      expect(target !== undefined).assertTrue();
      if (target === undefined) {
        return;
      }
      expect(target.connectionId).assertEqual('a');
      expect(target.remotePath).assertEqual('/Music/song.mp3');
      expect(target.size).assertEqual(2048);
      expect(target.fallbackTitle).assertEqual('song.mp3');

      const result: WebDavOnlineMetadataResult = new WebDavOnlineMetadataResult();
      result.title = 'Neon Nocturne';
      result.artist = 'webdav';
      result.album = 'Demo Album';
      result.durationMs = 9500;
      result.coverPath = '/cache/cover.png';
      expect(adapter.applyMetadata(target, result)).assertTrue();
      expect(file.title).assertEqual('Neon Nocturne');
      expect(file.artist).assertEqual('webdav');
      expect(file.album).assertEqual('Demo Album');
      expect(file.durationMs).assertEqual(9500);
      expect(file.coverPath).assertEqual('/cache/cover.png');
      expect(adapter.metadataTarget(file) === undefined).assertTrue();
    });

    it('reapplies_cached_metadata_after_directory_rebuild', 0, () => {
      const adapter: NasLibraryAdapter = new NasLibraryAdapter();
      const entries: WebDavBrowserItem[] = [
        makeItem('song.mp3', '/Music/song.mp3', false, 2048)
      ];
      const group = adapter.currentGroup('a', 'Alpha NAS', '/Music', entries);
      const target: WebDavOnlineMetadataTarget | undefined = adapter.metadataTarget(group.songs[0]);
      expect(target !== undefined).assertTrue();
      if (target === undefined) {
        return;
      }
      const result: WebDavOnlineMetadataResult = new WebDavOnlineMetadataResult();
      result.title = 'Cached Title';
      result.coverPath = '/cache/cached.png';
      expect(adapter.applyMetadata(target, result)).assertTrue();

      const refreshedEntries: WebDavBrowserItem[] = [
        makeItem('song.mp3', '/Music/song.mp3', false, 2048)
      ];
      const rebuilt = adapter.currentGroup('a', 'Alpha NAS', '/Music', refreshedEntries);
      expect(rebuilt.songs[0].title).assertEqual('Cached Title');
      expect(rebuilt.songs[0].coverPath).assertEqual('/cache/cached.png');
      expect(adapter.metadataTarget(rebuilt.songs[0]) === undefined).assertTrue();
    });

    it('requests_metadata_for_dlna_entries_with_didl_metadata', 0, () => {
      const adapter: NasLibraryAdapter = new NasLibraryAdapter();
      const entry: WebDavEntry = new WebDavEntry();
      entry.name = 'DLNA Song';
      entry.path = '/oid/item%201';
      entry.isDirectory = false;
      entry.title = 'DLNA Song';
      entry.artist = 'DLNA Artist';
      entry.album = 'DLNA Album';
      entry.durationMs = 180000;
      entry.size = 0;
      entry.modifiedAt = 0;
      const entries: WebDavBrowserItem[] = [new WebDavBrowserItem(entry)];
      const group = adapter.currentGroup('d', 'LENOVO-P3-DLNA', '/oid/root', entries);
      const song: Song = group.songs[0];
      expect(song.title).assertEqual('DLNA Song');
      expect(song.artist).assertEqual('DLNA Artist');
      expect(song.album).assertEqual('DLNA Album');

      const target: WebDavOnlineMetadataTarget | undefined = adapter.metadataTarget(song);
      expect(target !== undefined).assertTrue();
      if (target === undefined) {
        return;
      }
      expect(target.connectionId).assertEqual('d');
      expect(target.remotePath).assertEqual('/oid/item%201');
      expect(target.fallbackTitle).assertEqual('DLNA Song');
      expect(target.fallbackArtist).assertEqual('DLNA Artist');
      expect(target.fallbackAlbum).assertEqual('DLNA Album');

      const result: WebDavOnlineMetadataResult = new WebDavOnlineMetadataResult();
      result.coverPath = '/cache/dlna-cover.png';
      result.durationMs = 181000;
      expect(adapter.applyMetadata(target, result)).assertTrue();
      expect(song.coverPath).assertEqual('/cache/dlna-cover.png');
      expect(song.durationMs).assertEqual(181000);
      expect(adapter.metadataTarget(song) === undefined).assertTrue();
    });

    it('rejects_metadata_for_changed_remote_entry', 0, () => {
      const adapter: NasLibraryAdapter = new NasLibraryAdapter();
      const oldEntries: WebDavBrowserItem[] = [
        makeItem('song.mp3', '/Music/song.mp3', false, 2048)
      ];
      adapter.currentGroup('a', 'Alpha NAS', '/Music', oldEntries);
      const target: WebDavOnlineMetadataTarget | undefined =
        adapter.metadataTarget(adapter.currentGroup('a', 'Alpha NAS', '/Music', oldEntries).songs[0]);
      expect(target !== undefined).assertTrue();
      if (target === undefined) {
        return;
      }

      const nextEntries: WebDavBrowserItem[] = [
        makeItem('song.mp3', '/Music/song.mp3', false, 4096)
      ];
      const nextGroup = adapter.currentGroup('a', 'Alpha NAS', '/Music', nextEntries);
      const result: WebDavOnlineMetadataResult = new WebDavOnlineMetadataResult();
      result.title = 'Stale Title';
      expect(adapter.applyMetadata(target, result)).assertFalse();
      expect(nextGroup.songs[0].title).assertEqual('song.mp3');
      expect(adapter.metadataTarget(nextGroup.songs[0]) !== undefined).assertTrue();
    });
  });
}
