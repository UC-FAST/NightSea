import { describe, expect, it } from '@ohos/hypium';
import {
  buildCloudOnlySong, mergeCloudPlaylists, playlistNeedsPush, PlaylistMergeResult
} from '../main/ets/service/cloud/CloudLibraryMerge';
import { buildDeletedSongMeta, isDeletedSongMeta } from '../main/ets/service/cloud/CloudSongTombstone';
import { resolveFavoriteBadgeState, resolvePlaylistBadgeState } from '../main/ets/model/CloudBadgeUiState';
import { CloudSyncBadgeState } from '../main/ets/model/CloudSyncBadgeState';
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

  describe('resolvePlaylistBadgeState', () => {
    it('loading_when_not_ready', 0, () => {
      expect(resolvePlaylistBadgeState(false, false, false, true, false, false))
        .assertEqual(CloudSyncBadgeState.LOADING);
    });

    it('uploading_when_row_pending', 0, () => {
      expect(resolvePlaylistBadgeState(true, true, false, false, false, false))
        .assertEqual(CloudSyncBadgeState.UPLOADING);
    });

    it('uploading_when_member_pending', 0, () => {
      expect(resolvePlaylistBadgeState(true, false, true, true, false, false))
        .assertEqual(CloudSyncBadgeState.UPLOADING);
    });

    it('uploading_when_song_uploading', 0, () => {
      expect(resolvePlaylistBadgeState(true, false, false, true, true, false))
        .assertEqual(CloudSyncBadgeState.UPLOADING);
    });

    it('uploaded_when_all_complete', 0, () => {
      expect(resolvePlaylistBadgeState(true, false, false, true, false, false))
        .assertEqual(CloudSyncBadgeState.UPLOADED);
    });

    it('not_uploaded_when_song_missing', 0, () => {
      expect(resolvePlaylistBadgeState(true, false, false, true, false, true))
        .assertEqual(CloudSyncBadgeState.NOT_UPLOADED);
    });

    it('not_uploaded_when_row_missing', 0, () => {
      expect(resolvePlaylistBadgeState(true, false, false, false, false, false))
        .assertEqual(CloudSyncBadgeState.NOT_UPLOADED);
    });
  });

  describe('resolveFavoriteBadgeState', () => {
    it('loading_when_not_ready', 0, () => {
      expect(resolveFavoriteBadgeState(false, false, false, false))
        .assertEqual(CloudSyncBadgeState.LOADING);
    });

    it('uploading_when_member_pending', 0, () => {
      expect(resolveFavoriteBadgeState(true, true, false, false))
        .assertEqual(CloudSyncBadgeState.UPLOADING);
    });

    it('uploading_when_song_uploading', 0, () => {
      expect(resolveFavoriteBadgeState(true, false, true, false))
        .assertEqual(CloudSyncBadgeState.UPLOADING);
    });

    it('uploaded_without_cloud_playlist_row', 0, () => {
      expect(resolveFavoriteBadgeState(true, false, false, false))
        .assertEqual(CloudSyncBadgeState.UPLOADED);
    });

    it('not_uploaded_when_song_missing', 0, () => {
      expect(resolveFavoriteBadgeState(true, false, false, true))
        .assertEqual(CloudSyncBadgeState.NOT_UPLOADED);
    });
  });

  describe('playlistNeedsPush', () => {
    it('pushes_new_playlist_even_when_timestamp_old', 0, () => {
      expect(playlistNeedsPush(100, 200, false, false)).assertTrue();
    });

    it('pushes_pending_playlist', 0, () => {
      expect(playlistNeedsPush(100, 200, true, true)).assertTrue();
    });

    it('pushes_first_sync_playlist', 0, () => {
      expect(playlistNeedsPush(100, 0, true, false)).assertTrue();
    });

    it('pushes_updated_playlist', 0, () => {
      expect(playlistNeedsPush(200, 200, true, false)).assertTrue();
    });

    it('skips_known_unchanged_playlist', 0, () => {
      expect(playlistNeedsPush(100, 200, true, false)).assertFalse();
    });
  });

  describe('songMetaTombstone', () => {
    it('marks_and_detects_tombstone', 0, () => {
      const meta: SongMetaRow = buildDeletedSongMeta('v1:gone', 123);
      expect(meta.songKey).assertEqual('v1:gone');
      expect(meta.updatedAt).assertEqual(123);
      expect(isDeletedSongMeta(meta)).assertTrue();
    });

    it('treats_live_meta_as_not_deleted', 0, () => {
      const meta: SongMetaRow = new SongMetaRow();
      meta.songKey = 'v1:live';
      meta.contentHash = 'v1:live';
      expect(isDeletedSongMeta(meta)).assertFalse();
    });
  });
}
