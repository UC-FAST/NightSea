/**
 * 上传到云端的歌曲元数据行。
 * songKey 优先使用 contentHash，缺失时使用 SongKey.meta(...)，用于跨设备去重。
 */
export class SongMetaRow {
  songKey: string = '';
  title: string = '';
  artist: string = '';
  album: string = '';
  durationSec: number = 0;
  /** 文件大小（字节）。 */
  sizeBytes: number = 0;
  playCount: number = 0;
  contentHash: string = '';
  folder: string = '';
  updatedAt: number = 0;
  /** 综合响度（LUFS）；仅 loudnessReady 为 true 时有效，写云为 Double。 */
  loudnessLufs: number = 0;
  /** 线性采样峰值；仅 loudnessReady 为 true 时有效，写云为 Double。 */
  loudnessPeak: number = 0;
  /** 非云列：云端响度两列是否有值（false 时写 SQL NULL）。 */
  loudnessReady: boolean = false;
}
