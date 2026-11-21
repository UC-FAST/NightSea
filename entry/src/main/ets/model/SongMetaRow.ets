/**
 * 上传到云端的歌曲元数据行。
 * songKey 优先使用 contentHash，缺失时使用 SongKey.meta(...)，用于跨设备去重。
 */
import { relationalStore } from '@kit.ArkData';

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
  cover?: relationalStore.Asset;
}
