import { relationalStore } from '@kit.ArkData';
import { PlaylistMemberRow } from '../../model/PlaylistMemberRow';
import { SongFileRow } from '../../model/SongFileRow';
import { CoverFileRow } from '../../model/CoverFileRow';
import { SongMetaRow } from '../../model/SongMetaRow';

/** 云表 ValuesBucket 构造与内容签名比较。 */
export class CloudSyncRows {
  static playlistMemberValues(row: PlaylistMemberRow): relationalStore.ValuesBucket {
    return {
      'id': row.id,
      'playlistId': row.playlistId,
      'songKey': row.songKey,
      'member': row.member,
      'updatedAt': row.updatedAt
    };
  }

  static playlistMemberSignature(member: number, updatedAt: number): string {
    return [member, updatedAt].join('|');
  }

  static songFileValues(row: SongFileRow): relationalStore.ValuesBucket {
    return {
      'songKey': row.songKey,
      'cloudPath': row.cloudPath,
      'fileName': row.fileName,
      'sizeBytes': row.sizeBytes,
      'updatedAt': row.updatedAt
    };
  }

  static songFileSignature(fileName: string, sizeBytes: number, cloudPath: string): string {
    return ['v9', fileName, `${sizeBytes}`, cloudPath].join('\u0001');
  }

  static coverFileValues(row: CoverFileRow): relationalStore.ValuesBucket {
    return {
      'songKey': row.songKey,
      'cloudPath': row.cloudPath,
      'sizeBytes': row.sizeBytes,
      'updatedAt': row.updatedAt
    };
  }

  static coverFileSignature(cloudPath: string, sizeBytes: number, updatedAt: number): string {
    return ['v1', cloudPath, `${sizeBytes}`, `${updatedAt}`].join('\u0001');
  }

  static songMetaValues(row: SongMetaRow): relationalStore.ValuesBucket {
    return {
      'songKey': row.songKey,
      'title': row.title,
      'artist': row.artist,
      'album': row.album,
      'durationSec': row.durationSec,
      'sizeBytes': row.sizeBytes,
      'playCount': row.playCount,
      'contentHash': row.contentHash,
      'folder': row.folder,
      'updatedAt': row.updatedAt
    };
  }

  static songMetaSignatureOf(row: SongMetaRow): string {
    return CloudSyncRows.songMetaSignature(row.title, row.artist, row.album, row.durationSec,
      row.sizeBytes, row.playCount, row.contentHash, row.folder, row.updatedAt);
  }

  static songMetaSignature(title: string, artist: string, album: string, durationSec: number,
    sizeBytes: number, playCount: number, contentHash: string, folder: string,
    updatedAt: number): string {
    return [title, artist, album, `${durationSec}`, `${sizeBytes}`, `${playCount}`,
      contentHash, folder, `${updatedAt}`].join('\u0001');
  }
}
