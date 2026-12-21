import { Song } from '../../model/Song';
import { hasTrustedLoudness } from './AudioLoudnessMath';

/** 可直接在本地解码扫描的曲库歌曲（排除云下载占位与 NAS 在线流）。 */
export function isLocalLibrarySong(song: Song): boolean {
  return !song.remoteOnly && !song.cloudOnly && song.filePath.length > 0;
}

/** 本地歌曲是否缺少可信响度（未就绪、measured-v2 或历史 legacy）。 */
export function needsPlaybackLoudnessScan(song: Song): boolean {
  return isLocalLibrarySong(song) &&
    !hasTrustedLoudness(song.loudnessReady, song.loudnessGainDb, song.loudnessPeak, song.loudnessSource);
}

/** 播放补扫去重与过期校验键：文件元数据变化后允许重新扫描。 */
export function playbackLoudnessScanKey(song: Song): string {
  return `${song.id}:${song.filePath}:${song.size}:${song.modifiedAt}`;
}
