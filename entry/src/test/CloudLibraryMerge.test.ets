import { describe, expect, it } from '@ohos/hypium';
import {
  buildCloudOnlySong, mergeCloudPlaylists, playlistNeedsPush, PlaylistMergeResult
} from '../main/ets/service/cloud/CloudLibraryMerge';
import { buildDeletedSongMeta, isDeletedSongMeta } from '../main/ets/service/cloud/CloudSongTombstone';
import { Playlist } from '../main/ets/model/Playlist';
import { Song } from '../main/ets/model/Song';
import { SongFileRow } from '../main/ets/model/SongFileRow';
import { SongMetaRow } from '../main/ets/model/SongMetaRow';

const FAVORITE_ID: string = 'favorites';

function playlist(id: string, name: string, updatedAt: number): Playlist {
  const value: Playlist = new Playlist();
  value.id = id;
  value.name = name;
  value.updatedAt = updatedAt;
  value.createdAt = 1;
  return value;
}

function playlistIds(playlists: Playlist[]): string {
  const ids: string[] = [];
  for (let i = 0; i < playlists.length; i++) {
    ids.push(playlists[i].id);
  }
  return ids.join(',');
}

export default function cloudLibraryMergeTest() {
  describe('mergeCloudPlaylists', () => {
    it('keeps_favorite_first_and_merges_cloud_newer', 0, () => {
      const favorite: Playlist = playlist(FAVORITE_ID, 'Favorites', 1);
      const local1: Playlist = playlist('p1', 'Local1', 10);
      const local2: Playlist = playlist('p2', 'Local2', 5);
      const cloud1: Playlist = playlist('p1', 'Cloud1', 20);
      const cloud2: Playlist = playlist('p2', 'Cloud2', 4);
      const cloudNew: Playlist = playlist('p3', 'Cloud3', 30);
      const result: PlaylistMergeResult =
        mergeCloudPlaylists([favorite, local1, local2], [cloud1, cloud2, cloudNew], 5, FAVORITE_ID);
      expect(playlistIds(result.merged)).assertEqual('favorites,p1,p2,p3');
      expect(result.merged[1].name).assertEqual('Cloud1');
      expect(result.merged[2].name).assertEqual('Local2');
      expect(result.cloudKeys.has('p1')).assertTrue();
      expect(result.cloudKeys.has('p2')).assertTrue();
      expect(result.cloudKeys.has('p3')).assertTrue();
      expect(result.cloudKeys.has(FAVORITE_ID)).assertFalse();
    });

    it('keeps_local_newer_playlist', 0, () => {
      const local: Playlist = playlist('p1', 'Local1', 10);
      const cloud: Playlist = playlist('p1', 'Cloud1', 5);
      const result: PlaylistMergeResult = mergeCloudPlaylists([local], [cloud], 0, FAVORITE_ID);
      expect(result.merged.length).assertEqual(1);
      expect(result.merged[0].name).assertEqual('Local1');
    });

    it('drops_local_playlist_deleted_before_previous_sync', 0, () => {
      const local: Playlist = playlist('p1', 'Local1', 3);
      const result: PlaylistMergeResult = mergeCloudPlaylists([local], [], 5, FAVORITE_ID);
      expect(result.merged.length).assertEqual(0);
    });
  });

  describe('buildCloudOnlySong', () => {
    it('maps_meta_and_file_fields', 0, () => {
      const meta: SongMetaRow = new SongMetaRow();
      meta.songKey = 'v1:abc';
      meta.title = 'Title';
      meta.artist = 'Artist';
      meta.album = 'Album';
      meta.durationSec = 61;
      meta.sizeBytes = 1024;
      meta.folder = 'Rock';
      meta.contentHash = 'meta-hash';
      meta.updatedAt = 100;
      const row: SongFileRow = new SongFileRow();
      row.songKey = 'v1:abc';
      row.cloudPath = 'audio/a.mp3';
      row.sizeBytes = 2048;
      row.updatedAt = 200;
      const song: Song = buildCloudOnlySong(meta, row, 999);
      expect(song.filePath).assertEqual('cloud://audio/a.mp3');
      expect(song.durationMs).assertEqual(61000);
      expect(song.folder).assertEqual('Rock');
      expect(song.addedAt).assertEqual(100);
      expect(song.size).assertEqual(2048);
      expect(song.contentHash).assertEqual('v1:abc');
      expect(song.cloudOnly).assertTrue();
      expect(song.cloudPath).assertEqual('audio/a.mp3');
    });

    it('falls_back_to_now_when_cloud_times_missing', 0, () => {
      const meta: SongMetaRow = new SongMetaRow();
      meta.contentHash = 'meta-hash';
      const row: SongFileRow = new SongFileRow();
      row.songKey = 'meta:key';
      const song: Song = buildCloudOnlySong(meta, row, 999);
      expect(song.addedAt).assertEqual(999);
      expect(song.modifiedAt).assertEqual(999);
      expect(song.folder).assertEqual('Music');
      expect(song.contentHash).assertEqual('meta-hash');
    });
  });

  describe('playlistNeedsPush', () => {
    it('pushes_or_skips_playlist_by_timestamps_row_and_pending', 0, () => {
      const localUpdated: number[] = [100, 100, 100, 200, 100];
      const cloudUpdated: number[] = [200, 200, 0, 200, 200];
      const hasRow: boolean[] = [false, true, true, true, true];
      const pending: boolean[] = [false, true, false, false, false];
      const expected: boolean[] = [true, true, true, true, false];
      for (let i = 0; i < localUpdated.length; i++) {
        expect(playlistNeedsPush(localUpdated[i], cloudUpdated[i], hasRow[i], pending[i]))
          .assertEqual(expected[i]);
      }
    });
  });

  describe('songMetaTombstone', () => {
    it('marks_and_detects_tombstones_only_for_deleted_marker', 0, () => {
      const deleted: SongMetaRow = buildDeletedSongMeta('v1:gone', 123);
      expect(deleted.songKey).assertEqual('v1:gone');
      expect(deleted.updatedAt).assertEqual(123);
      expect(isDeletedSongMeta(deleted)).assertTrue();

      const live: SongMetaRow = new SongMetaRow();
      live.songKey = 'v1:live';
      live.contentHash = 'v1:live';
      expect(isDeletedSongMeta(live)).assertFalse();
    });
  });
}
