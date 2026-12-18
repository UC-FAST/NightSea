import { SongLyricRow } from '../model/SongLyricRow';

/** 云端歌词记录的来源分类，用于歌词来源菜单的“云同步”标注。 */
export enum CloudLyricsRecordSource {
  NONE = 0,
  NETEASE = 1,
  QQ = 2,
  LRCLIB = 3,
  IMPORTED = 4,
  UNKNOWN = 5
}

/** 把云端歌词行映射为来源分类；无行、清除墓碑均视为无记录。 */
export function cloudLyricsRecordSource(row: SongLyricRow | undefined): CloudLyricsRecordSource {
  if (row === undefined || row.cleared) {
    return CloudLyricsRecordSource.NONE;
  }
  if (row.sourceType === 'api') {
    if (row.sourceDetail === 'netease') {
      return CloudLyricsRecordSource.NETEASE;
    }
    if (row.sourceDetail === 'qq') {
      return CloudLyricsRecordSource.QQ;
    }
    if (row.sourceDetail === 'lrclib') {
      return CloudLyricsRecordSource.LRCLIB;
    }
    return CloudLyricsRecordSource.UNKNOWN;
  }
  if (row.sourceType === 'local') {
    return CloudLyricsRecordSource.IMPORTED;
  }
  return CloudLyricsRecordSource.UNKNOWN;
}

/** 来源分类对应的标注资源 key（含括号，按语言资源本地化）。 */
export function cloudLyricsSourceAnnotationKey(source: CloudLyricsRecordSource): string {
  if (source === CloudLyricsRecordSource.NETEASE) {
    return 'lyrics_cloud_source_netease';
  }
  if (source === CloudLyricsRecordSource.QQ) {
    return 'lyrics_cloud_source_qq';
  }
  if (source === CloudLyricsRecordSource.LRCLIB) {
    return 'lyrics_cloud_source_lrclib';
  }
  if (source === CloudLyricsRecordSource.IMPORTED) {
    return 'lyrics_cloud_source_imported';
  }
  if (source === CloudLyricsRecordSource.UNKNOWN) {
    return 'lyrics_cloud_source_unknown';
  }
  return 'lyrics_cloud_source_none';
}
