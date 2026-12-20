import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Song } from '../../model/Song';
import { normalizeSongFields } from '../../model/SongNormalize';

/** songs 表列顺序；与 NightSeaDatabase.CREATE_SONGS_SQL 保持一致。 */
const SONG_COLUMNS: string[] = [
  'id', 'title', 'artist', 'album', 'durationMs', 'filePath', 'coverPath', 'addedAt',
  'sourceFolder', 'sourcePath', 'folder', 'size', 'modifiedAt', 'contentHash',
  'loudnessGainDb', 'loudnessPeak', 'loudnessReady', 'loudnessSource', 'cloudOnly',
  'cloudPath', 'trackNo'
];

/** 一次性缓存 ResultSet 列下标，避免逐行 getColumnIndex。 */
export class SongColumnIndices {
  id: number = -1;
  title: number = -1;
  artist: number = -1;
  album: number = -1;
  durationMs: number = -1;
  filePath: number = -1;
  coverPath: number = -1;
  addedAt: number = -1;
  sourceFolder: number = -1;
  sourcePath: number = -1;
  folder: number = -1;
  size: number = -1;
  modifiedAt: number = -1;
  contentHash: number = -1;
  loudnessGainDb: number = -1;
  loudnessPeak: number = -1;
  loudnessReady: number = -1;
  loudnessSource: number = -1;
  cloudOnly: number = -1;
  cloudPath: number = -1;
  trackNo: number = -1;

  constructor(resultSet: relationalStore.ResultSet) {
    this.id = resultSet.getColumnIndex('id');
    this.title = resultSet.getColumnIndex('title');
    this.artist = resultSet.getColumnIndex('artist');
    this.album = resultSet.getColumnIndex('album');
    this.durationMs = resultSet.getColumnIndex('durationMs');
    this.filePath = resultSet.getColumnIndex('filePath');
    this.coverPath = resultSet.getColumnIndex('coverPath');
    this.addedAt = resultSet.getColumnIndex('addedAt');
    this.sourceFolder = resultSet.getColumnIndex('sourceFolder');
    this.sourcePath = resultSet.getColumnIndex('sourcePath');
    this.folder = resultSet.getColumnIndex('folder');
    this.size = resultSet.getColumnIndex('size');
    this.modifiedAt = resultSet.getColumnIndex('modifiedAt');
    this.contentHash = resultSet.getColumnIndex('contentHash');
    this.loudnessGainDb = resultSet.getColumnIndex('loudnessGainDb');
    this.loudnessPeak = resultSet.getColumnIndex('loudnessPeak');
    this.loudnessReady = resultSet.getColumnIndex('loudnessReady');
    this.loudnessSource = resultSet.getColumnIndex('loudnessSource');
    this.cloudOnly = resultSet.getColumnIndex('cloudOnly');
    this.cloudPath = resultSet.getColumnIndex('cloudPath');
    this.trackNo = resultSet.getColumnIndex('trackNo');
  }
}

/** Song 与 songs 表行之间的编解码。 */
export class SongRowCodec {
  static selectColumns(): string {
    return SONG_COLUMNS.join(',');
  }

  static fromResultSet(resultSet: relationalStore.ResultSet, indices: SongColumnIndices): Song {
    try {
      const song: Song = new Song();
      song.id = resultSet.getString(indices.id);
      song.title = resultSet.getString(indices.title);
      song.artist = resultSet.getString(indices.artist);
      song.album = resultSet.getString(indices.album);
      song.durationMs = resultSet.getLong(indices.durationMs);
      song.filePath = resultSet.getString(indices.filePath);
      song.coverPath = resultSet.getString(indices.coverPath);
      song.addedAt = resultSet.getLong(indices.addedAt);
      song.sourceFolder = resultSet.getString(indices.sourceFolder);
      song.sourcePath = resultSet.getString(indices.sourcePath);
      song.folder = resultSet.getString(indices.folder);
      song.size = resultSet.getLong(indices.size);
      song.modifiedAt = resultSet.getLong(indices.modifiedAt);
      song.contentHash = resultSet.getString(indices.contentHash);
      song.loudnessGainDb = resultSet.getDouble(indices.loudnessGainDb);
      song.loudnessPeak = resultSet.getDouble(indices.loudnessPeak);
      song.loudnessReady = resultSet.getLong(indices.loudnessReady) === 1;
      song.loudnessSource = resultSet.getString(indices.loudnessSource);
      song.cloudOnly = resultSet.getLong(indices.cloudOnly) === 1;
      song.cloudPath = resultSet.getString(indices.cloudPath);
      song.trackNo = resultSet.isColumnNull(indices.trackNo) ? 0
        : Math.max(0, Math.floor(resultSet.getLong(indices.trackNo)));
      normalizeSongFields(song);
      return song;
    } catch (error) {
      throw new Error((error as BusinessError).message);
    }
  }

  static toValues(song: Song): relationalStore.ValuesBucket {
    const values: relationalStore.ValuesBucket = {
      'id': song.id,
      'title': song.title,
      'artist': song.artist,
      'album': song.album,
      'durationMs': song.durationMs,
      'filePath': song.filePath,
      'coverPath': song.coverPath,
      'addedAt': song.addedAt,
      'sourceFolder': song.sourceFolder,
      'sourcePath': song.sourcePath,
      'folder': song.folder,
      'size': song.size,
      'modifiedAt': song.modifiedAt,
      'contentHash': song.contentHash,
      'loudnessGainDb': song.loudnessGainDb,
      'loudnessPeak': song.loudnessPeak,
      'loudnessReady': song.loudnessReady ? 1 : 0,
      'loudnessSource': song.loudnessSource,
      'cloudOnly': song.cloudOnly ? 1 : 0,
      'cloudPath': song.cloudPath,
      'trackNo': song.trackNo > 0 ? Math.floor(song.trackNo) : 0
    };
    return values;
  }
}
