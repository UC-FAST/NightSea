import { relationalStore } from '@kit.ArkData';
import { PlaylistMemberRow } from '../../model/PlaylistMemberRow';
import { SongFileRow } from '../../model/SongFileRow';
import { CoverFileRow } from '../../model/CoverFileRow';
import { SongMetaRow } from '../../model/SongMetaRow';

const SONG_FILE_SIGNATURE_VERSION: string = 'v9';
const COVER_FILE_SIGNATURE_VERSION: string = 'v1';
const SIGNATURE_FIELD_SEPARATOR: string = '\u0001';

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
    return [SONG_FILE_SIGNATURE_VERSION, fileName, `${sizeBytes}`, cloudPath]
      .join(SIGNATURE_FIELD_SEPARATOR);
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
    return [COVER_FILE_SIGNATURE_VERSION, cloudPath, `${sizeBytes}`, `${updatedAt}`]
      .join(SIGNATURE_FIELD_SEPARATOR);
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
      'updatedAt': row.updatedAt,
      'loudnessLufs': row.loudnessReady ? row.loudnessLufs : null,
      'loudnessPeak': row.loudnessReady ? row.loudnessPeak : null
    };
  }

  static songMetaSignatureOf(row: SongMetaRow): string {
    return CloudSyncRows.songMetaSignature(row.title, row.artist, row.album, row.durationSec,
      row.sizeBytes, row.playCount, row.contentHash, row.folder, row.updatedAt,
      row.loudnessReady, row.loudnessLufs, row.loudnessPeak);
  }

  static songMetaSignature(title: string, artist: string, album: string, durationSec: number,
    sizeBytes: number, playCount: number, contentHash: string, folder: string,
    updatedAt: number, loudnessReady: boolean = false, loudnessLufs: number = 0,
    loudnessPeak: number = 0): string {
    const loudness: string = loudnessReady ? `1:${loudnessLufs}:${loudnessPeak}` : '0';
    return [title, artist, album, `${durationSec}`, `${sizeBytes}`, `${playCount}`,
      contentHash, folder, `${updatedAt}`, loudness].join(SIGNATURE_FIELD_SEPARATOR);
  }
}
