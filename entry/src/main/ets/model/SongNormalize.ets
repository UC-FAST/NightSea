import { Song } from './Song';

/**
 * Song JSON 兼容字段归一化。
 *
 * 旧版 Preferences 数据可能缺字段、类型错误或包含 NaN；统一在这里兜底，
 * 避免 SongRepository、云端合并与导入流程各写一套默认值。
 */
export function normalizeSongFields(song: Song): void {
  if (typeof song.title !== 'string') {
    song.title = '';
  }
  if (typeof song.artist !== 'string') {
    song.artist = '';
  }
  if (typeof song.album !== 'string') {
    song.album = '';
  }
  if (typeof song.coverPath !== 'string') {
    song.coverPath = '';
  }
  if (typeof song.sourcePath !== 'string') {
    song.sourcePath = '';
  }
  if (typeof song.sourceFolder !== 'string') {
    song.sourceFolder = '';
  }
  if (typeof song.folder !== 'string') {
    song.folder = '';
  }
  if (typeof song.contentHash !== 'string') {
    song.contentHash = '';
  }
  if (typeof song.loudnessSource !== 'string') {
    song.loudnessSource = '';
  }
  if (typeof song.cloudPath !== 'string') {
    song.cloudPath = '';
  }
  if (typeof song.loudnessGainDb !== 'number' || Number.isNaN(song.loudnessGainDb)) {
    song.loudnessGainDb = 0;
  }
  if (typeof song.loudnessPeak !== 'number' || Number.isNaN(song.loudnessPeak) ||
    song.loudnessPeak < 0) {
    song.loudnessPeak = 0;
  }
  if (typeof song.loudnessReady !== 'boolean') {
    song.loudnessReady = false;
  }
  if (typeof song.cloudOnly !== 'boolean') {
    song.cloudOnly = false;
  }
  song.trackNo = typeof song.trackNo === 'number' && Number.isFinite(song.trackNo)
    ? Math.max(0, Math.floor(song.trackNo)) : 0;
  song.durationMs = typeof song.durationMs === 'number' && !Number.isNaN(song.durationMs)
    ? song.durationMs : 0;
  song.addedAt = typeof song.addedAt === 'number' && !Number.isNaN(song.addedAt)
    ? song.addedAt : 0;
  song.size = typeof song.size === 'number' && !Number.isNaN(song.size) ? song.size : 0;
  song.modifiedAt = typeof song.modifiedAt === 'number' && !Number.isNaN(song.modifiedAt)
    ? song.modifiedAt : 0;
}
