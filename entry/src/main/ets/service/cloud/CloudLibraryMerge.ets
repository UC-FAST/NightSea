import { MS_PER_SECOND } from '../../common/Constants';
import { CLOUD_FILE_URI_PREFIX } from '../../common/CloudConstants';
import { CONTENT_HASH_PREFIX } from '../../common/ContentFingerprint';
import { Playlist } from '../../model/Playlist';
import { Song } from '../../model/Song';
import { SongFileRow } from '../../model/SongFileRow';
import { SongMetaRow } from '../../model/SongMetaRow';
import { applyCloudLoudnessToLocalSong } from './LoudnessCloudRules';

export class PlaylistMergeResult {
  merged: Playlist[] = [];
  cloudKeys: Set<string> = new Set<string>();
}

/** 本地歌单是否需要重推到云端；新建/待同步歌单不受 lastPlaylistSyncAt 截断。 */
export function playlistNeedsPush(playlistUpdatedAt: number, previousSyncAt: number,
  knownInCloud: boolean, pending: boolean): boolean {
  return pending || !knownInCloud || previousSyncAt <= 0 || playlistUpdatedAt >= previousSyncAt;
}

export function mergeCloudPlaylists(local: Playlist[], rows: Playlist[],
  previousSyncAt: number, favoriteId: string): PlaylistMergeResult {
  const result: PlaylistMergeResult = new PlaylistMergeResult();
  const cloudById: Map<string, Playlist> = new Map<string, Playlist>();
  for (let i = 0; i < rows.length; i++) {
    if (rows[i].id !== favoriteId) {
      cloudById.set(rows[i].id, rows[i]);
    }
  }
  let favorite: Playlist | undefined = undefined;
  for (let i = 0; i < local.length; i++) {
    if (local[i].id === favoriteId) {
      favorite = local[i];
      break;
    }
  }
  if (favorite !== undefined) {
    result.merged.push(favorite);
  }
  for (let i = 0; i < local.length; i++) {
    const current: Playlist = local[i];
    if (current.id === favoriteId) {
      continue;
    }
    const cloud: Playlist | undefined = cloudById.get(current.id);
    if (cloud !== undefined) {
      if (cloud.updatedAt > current.updatedAt) {
        current.name = cloud.name;
        current.updatedAt = cloud.updatedAt;
        if (current.createdAt <= 0) {
          current.createdAt = cloud.createdAt;
        }
      }
      result.merged.push(current);
      cloudById.delete(current.id);
    } else if (previousSyncAt <= 0 || current.updatedAt >= previousSyncAt) {
      result.merged.push(current);
    }
  }
  for (let i = 0; i < rows.length; i++) {
    const row: Playlist = rows[i];
    if (row.id !== favoriteId && cloudById.has(row.id)) {
      const created: Playlist = new Playlist();
      created.id = row.id;
      created.name = row.name;
      created.createdAt = row.createdAt;
      created.updatedAt = row.updatedAt;
      result.merged.push(created);
      cloudById.delete(row.id);
    }
  }
  for (let i = 0; i < rows.length; i++) {
    const row: Playlist = rows[i];
    if (row.id.length > 0 && row.id !== favoriteId) {
      result.cloudKeys.add(row.id);
    }
  }
  return result;
}

export function buildCloudOnlySong(meta: SongMetaRow, row: SongFileRow, now: number): Song {
  const cloudUpdatedAt: number = meta.updatedAt > 0 ? meta.updatedAt
    : (row.updatedAt > 0 ? row.updatedAt : now);
  const song: Song = new Song();
  song.title = meta.title;
  song.artist = meta.artist;
  song.album = meta.album;
  song.durationMs = meta.durationSec * MS_PER_SECOND;
  song.filePath = `${CLOUD_FILE_URI_PREFIX}${row.cloudPath}`;
  song.coverPath = '';
  song.addedAt = cloudUpdatedAt;
  song.folder = meta.folder.length > 0 ? meta.folder : 'Music';
  song.size = row.sizeBytes;
  song.modifiedAt = cloudUpdatedAt;
  song.contentHash = row.songKey.startsWith(CONTENT_HASH_PREFIX) ? row.songKey : meta.contentHash;
  song.cloudOnly = true;
  song.cloudPath = row.cloudPath;
  applyCloudLoudnessToLocalSong(song, meta);
  return song;
}
