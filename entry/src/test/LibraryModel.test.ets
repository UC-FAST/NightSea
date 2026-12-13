import { describe, expect, it } from '@ohos/hypium';
import { formatBytes, formatDuration, Song, SongSortMode, sortModeFromNumber } from '../main/ets/model/Song';
import { modeFromNumber, nextPlayMode, PlayModeType } from '../main/ets/model/PlayMode';
import { filterSongs, flattenSongGroups, groupKeyOfSong } from '../main/ets/common/library/LibraryData';
import { LibraryView, SongGroup, songRootActionsDisabled } from '../main/ets/common/library/LibraryTypes';
import { localPathOrEmpty, normalizePathKey } from '../main/ets/common/PathKey';
import { UNKNOWN_ALBUM, UNKNOWN_ARTIST } from '../main/ets/common/Constants';

export default function libraryModelTest() {
  describe('formatDuration', () => {
    it('formats_zero', 0, () => {
      expect(formatDuration(0)).assertEqual('0:00');
    });

    it('pads_seconds', 0, () => {
      expect(formatDuration(61000)).assertEqual('1:01');
      expect(formatDuration(3599000)).assertEqual('59:59');
    });

    it('clamps_negative', 0, () => {
      expect(formatDuration(-1000)).assertEqual('0:00');
    });
  });

  describe('formatBytes', () => {
    it('formats_kb_and_mb', 0, () => {
      expect(formatBytes(0)).assertEqual('0 KB');
      expect(formatBytes(1024)).assertEqual('1.0 KB');
      expect(formatBytes(1024 * 1024)).assertEqual('1.0 MB');
    });
  });

  describe('sortModeFromNumber', () => {
    it('maps_persisted_values', 0, () => {
      expect(sortModeFromNumber(1)).assertEqual(SongSortMode.TITLE);
      expect(sortModeFromNumber(5)).assertEqual(SongSortMode.ADDED_AT);
      expect(sortModeFromNumber(6)).assertEqual(SongSortMode.RECENT);
      expect(sortModeFromNumber(7)).assertEqual(SongSortMode.PLAY_COUNT);
      expect(sortModeFromNumber(8)).assertEqual(SongSortMode.TRACK_NO);
      expect(sortModeFromNumber(9)).assertEqual(SongSortMode.REMOTE_ORDER);
    });

    it('falls_back_to_added_at', 0, () => {
      expect(sortModeFromNumber(0)).assertEqual(SongSortMode.ADDED_AT);
      expect(sortModeFromNumber(99)).assertEqual(SongSortMode.ADDED_AT);
    });
  });

  describe('playMode', () => {
    it('cycles_through_all_modes', 0, () => {
      expect(nextPlayMode(PlayModeType.SEQUENCE)).assertEqual(PlayModeType.SINGLE);
      expect(nextPlayMode(PlayModeType.SINGLE)).assertEqual(PlayModeType.LIST);
      expect(nextPlayMode(PlayModeType.LIST)).assertEqual(PlayModeType.SHUFFLE);
      expect(nextPlayMode(PlayModeType.SHUFFLE)).assertEqual(PlayModeType.SEQUENCE);
    });

    it('maps_persisted_numbers', 0, () => {
      expect(modeFromNumber(0)).assertEqual(PlayModeType.SEQUENCE);
      expect(modeFromNumber(1)).assertEqual(PlayModeType.SINGLE);
      expect(modeFromNumber(2)).assertEqual(PlayModeType.LIST);
      expect(modeFromNumber(3)).assertEqual(PlayModeType.SHUFFLE);
      expect(modeFromNumber(42)).assertEqual(PlayModeType.LIST);
    });
  });

  describe('filterSongs', () => {
    it('removes_blocked_ids', 0, () => {
      const songs: Song[] = [buildSong('a', 'Alpha'), buildSong('b', 'Beta')];
      const visible: Song[] = filterSongs(songs, '', ['b']);
      expect(visible.length).assertEqual(1);
      expect(visible[0].id).assertEqual('a');
    });

    it('keeps_everything_without_blocklist', 0, () => {
      const songs: Song[] = [buildSong('a', 'Alpha'), buildSong('b', 'Beta')];
      expect(filterSongs(songs, '', []).length).assertEqual(2);
    });
  });

  describe('groupKeyOfSong', () => {
    it('uses_unknown_fallbacks', 0, () => {
      const song: Song = buildSong('a', 'Alpha');
      song.artist = '';
      song.album = '';
      expect(groupKeyOfSong(song, LibraryView.ARTISTS)).assertEqual(UNKNOWN_ARTIST);
      expect(groupKeyOfSong(song, LibraryView.ALBUMS)).assertEqual(UNKNOWN_ALBUM);
    });

    it('keeps_known_values', 0, () => {
      const song: Song = buildSong('b', 'Beta');
      song.artist = 'Night Artist';
      song.album = 'Night Album';
      song.folder = 'Night Folder';
      expect(groupKeyOfSong(song, LibraryView.ARTISTS)).assertEqual('Night Artist');
      expect(groupKeyOfSong(song, LibraryView.ALBUMS)).assertEqual('Night Album');
      expect(groupKeyOfSong(song, LibraryView.FOLDERS)).assertEqual('Night Folder');
    });
  });

  describe('flattenSongGroups', () => {
    it('concatenates_group_songs_in_order', 0, () => {
      const first = new SongGroup();
      first.songs = [buildSong('a', 'A'), buildSong('b', 'B')];
      const second = new SongGroup();
      second.songs = [buildSong('c', 'C')];
      const flat: Song[] = flattenSongGroups([first, second]);
      expect(flat.length).assertEqual(3);
      expect(flat[0].id).assertEqual('a');
      expect(flat[2].id).assertEqual('c');
    });
  });

  describe('normalizePathKey', () => {
    it('collapses_duplicate_slashes', 0, () => {
      expect(normalizePathKey('/storage//music///a.mp3')).assertEqual('/storage/music/a.mp3');
    });

    it('drops_query_and_fragment', 0, () => {
      expect(normalizePathKey('/storage/music/a.mp3?x=1')).assertEqual('/storage/music/a.mp3');
      expect(normalizePathKey('/storage/music/a.mp3#part')).assertEqual('/storage/music/a.mp3');
    });

    it('drops_trailing_slash', 0, () => {
      expect(normalizePathKey('/storage/music/')).assertEqual('/storage/music');
      expect(normalizePathKey('/')).assertEqual('/');
    });

    it('keeps_plain_path_untouched', 0, () => {
      expect(normalizePathKey('/storage/music/a.mp3')).assertEqual('/storage/music/a.mp3');
    });

    it('resolves_local_path_or_empty', 0, () => {
      expect(localPathOrEmpty('/storage/music/a.mp3')).assertEqual('');
      expect(localPathOrEmpty('cloud://audio/a.mp3')).assertEqual('');
    });
  });

  describe('songRootActionsDisabled', () => {
    it('disables_song_dependent_roots_when_empty', 0, () => {
      expect(songRootActionsDisabled(LibraryView.SONGS, false, true)).assertTrue();
      expect(songRootActionsDisabled(LibraryView.FOLDERS, false, true)).assertTrue();
      expect(songRootActionsDisabled(LibraryView.ARTISTS, false, true)).assertTrue();
      expect(songRootActionsDisabled(LibraryView.ALBUMS, false, true)).assertTrue();
    });

    it('keeps_playlists_and_nas_enabled', 0, () => {
      expect(songRootActionsDisabled(LibraryView.PLAYLISTS, false, true)).assertFalse();
      expect(songRootActionsDisabled(LibraryView.NAS, false, true)).assertFalse();
    });

    it('ignores_non_empty_library_and_detail_views', 0, () => {
      expect(songRootActionsDisabled(LibraryView.SONGS, false, false)).assertFalse();
      expect(songRootActionsDisabled(LibraryView.SONGS, true, true)).assertFalse();
    });
  });
}

function buildSong(id: string, title: string): Song {
  const song = new Song();
  song.id = id;
  song.title = title;
  song.filePath = `/storage/music/${id}.mp3`;
  return song;
}
