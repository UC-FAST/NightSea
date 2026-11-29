import { MS_PER_SECOND } from './Constants';
import { Song } from '../model/Song';

const META_PREFIX: string = 'meta:';

/**
 * 本机歌曲稳定键：优先内容指纹，缺失时退回元数据键。
 * 用于播放统计、屏蔽名单与歌词来源偏好的持久化索引，保证删除后重新导入仍能对上同内容歌曲。
 */
export class SongKey {
  static of(song: Song): string {
    if (song.contentHash.length > 0) {
      return song.contentHash;
    }
    return SongKey.meta(song.title, song.artist, song.album, song.durationMs);
  }

  /** 元数据键：标题|歌手|专辑|时长秒，全部规范化后拼接。 */
  static meta(title: string, artist: string, album: string, durationMs: number): string {
    return SongKey.metaSec(title, artist, album, Math.round(durationMs / MS_PER_SECOND));
  }

  /** 元数据键（已有时长秒），避免调用方重复换算。 */
  static metaSec(title: string, artist: string, album: string, durationSec: number): string {
    return `${META_PREFIX}${SongKey.normalize(title)}|${SongKey.normalize(artist)}|` +
      `${SongKey.normalize(album)}|${Math.round(durationSec)}`;
  }

  private static normalize(text: string): string {
    return text.trim().toLowerCase();
  }
}
