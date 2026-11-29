import { describe, expect, it } from '@ohos/hypium';
import { Song } from '../main/ets/model/Song';
import {
  collectAlbums,
  collectArtists,
  collectFolders,
  filterUnblockedSongs,
  songsForIds
} from '../main/ets/common/SongCollections';

function makeSong(folder: string, artist: string, album: string): Song {
  const song: Song = new Song();
  song.folder = folder;
  song.artist = artist;
  song.album = album;
  return song;
}

function makeSongWithId(id: string): Song {
  const song: Song = new Song();
  song.id = id;
  return song;
}

export default function songCollectionsTest() {
  describe('SongCollections', () => {
    it('collects_folders_with_root_fallback', 0, () => {
      const songs: Song[] = [
        makeSong('Rock', '', 'A'),
        makeSong('', '', 'B'),
        makeSong('Rock', '', 'C')
      ];
      const folders: string[] = collectFolders(songs, 'Music');
      expect(folders.length).assertEqual(2);
      expect(folders[0]).assertEqual('Music');
      expect(folders[1]).assertEqual('Rock');
    });

    it('collects_artists_with_unknown_fallback', 0, () => {
      const songs: Song[] = [
        makeSong('', 'B', ''),
        makeSong('', '', ''),
        makeSong('', 'A', '')
      ];
      const artists: string[] = collectArtists(songs, 'Unknown');
      expect(artists.length).assertEqual(3);
      expect(artists[0]).assertEqual('A');
      expect(artists[1]).assertEqual('B');
      expect(artists[2]).assertEqual('Unknown');
    });

    it('collects_albums_sorted', 0, () => {
      const songs: Song[] = [
        makeSong('', '', 'Z'),
        makeSong('', '', 'A'),
        makeSong('', '', 'Z')
      ];
      const albums: string[] = collectAlbums(songs, 'Unknown');
      expect(albums.length).assertEqual(2);
      expect(albums[0]).assertEqual('A');
      expect(albums[1]).assertEqual('Z');
    });

    it('returns_empty_for_empty_library', 0, () => {
      expect(collectFolders([], 'Music').length).assertEqual(0);
      expect(collectArtists([], 'Unknown').length).assertEqual(0);
      expect(collectAlbums([], 'Unknown').length).assertEqual(0);
    });

    it('filters_blocked_songs_in_order', 0, () => {
      const songs: Song[] = [makeSongWithId('a'), makeSongWithId('b'), makeSongWithId('c')];
      const visible: Song[] = filterUnblockedSongs(songs,
        (id: string): boolean => id === 'b');
      expect(visible.length).assertEqual(2);
      expect(visible[0].id).assertEqual('a');
      expect(visible[1].id).assertEqual('c');
    });

    it('resolves_ids_in_order_and_skips_missing_or_blocked', 0, () => {
      const songs: Map<string, Song> = new Map<string, Song>();
      songs.set('a', makeSongWithId('a'));
      songs.set('b', makeSongWithId('b'));
      const result: Song[] = songsForIds(['b', 'x', 'a'],
        (id: string): Song | undefined => songs.get(id),
        (id: string): boolean => id === 'a');
      expect(result.length).assertEqual(1);
      expect(result[0].id).assertEqual('b');
    });
  });
}
