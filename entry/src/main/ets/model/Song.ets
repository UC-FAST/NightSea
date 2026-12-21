import { BYTES_PER_KB, BYTES_PER_MB, MS_PER_SECOND, SECONDS_PER_MINUTE } from '../common/Constants';

/**
 * 歌曲实体。
 * filePath 指向可直接播放的音频：新导入直连源文件路径，历史歌曲为应用沙箱副本。
 * sourcePath 保存 Picker 原始 URI，用于文件夹同步/去重与授权激活。
 */
export class Song {
  id: string = '';
  title: string = '';
  artist: string = '';
  album: string = '';
  durationMs: number = 0;
  filePath: string = '';
  coverPath: string = '';
  addedAt: number = 0;
  /** 来源文件夹（配置的默认音乐文件夹 URI 或沙箱路径），用于启动同步时判断归属。 */
  sourceFolder: string = '';
  /** 来源文件的原始路径/URI，用于文件夹扫描时匹配同一文件。 */
  sourcePath: string = '';
  /** 相对来源文件夹的分类名，根目录显示为「音乐」。 */
  folder: string = '';
  /** 文件大小与修改时间，用于跳过未变化文件的元数据重复解析。 */
  size: number = 0;
  modifiedAt: number = 0;
  /** 内容采样指纹（大小 + 多点采样 SHA-256，格式 `v1:<size>:<hex>`）；空串表示尚未计算。 */
  contentHash: string = '';
  /** 响度平衡增益（dB）；loudnessReady 为 true 时有效。 */
  loudnessGainDb: number = 0;
  /** 线性峰值（0 表示未知），用于正增益限幅。 */
  loudnessPeak: number = 0;
  /** 是否已通过响度标签或播放采样得到增益。 */
  loudnessReady: boolean = false;
  /** 增益来源：replaygain-track / replaygain-album / r128-track / r128-album / measured-v3；历史 measured-v2 视为未校准。 */
  loudnessSource: string = '';
  /** 仅存在于云端、尚未下载音频；列表显示云端标记，用户点击后才下载。 */
  cloudOnly: boolean = false;
  /** 云端音频相对路径（例如 audio/xxx.mp3），cloudOnly 为 true 时用于按需下载。 */
  cloudPath: string = '';
  /** 内嵌标签中的音轨号；0 表示未知，排序时始终排在最后。 */
  trackNo: number = 0;
  /** 仅内存：NAS 远端在线播放条目，不写入本地曲库。 */
  remoteOnly: boolean = false;
  /** 仅内存：在线条目的连接 ID，用于解析流地址。 */
  remoteConnectionId: string = '';
}

/** 歌曲排序方式；数值沿用现有持久化配置。 */
export enum SongSortMode {
  TITLE = 1,
  ADDED_AT = 5,
  RECENT = 6,
  PLAY_COUNT = 7,
  TRACK_NO = 8,
  /** NAS 专用：保持 NAS 返回的远端条目顺序。 */
  REMOTE_ORDER = 9
}

export function sortModeFromNumber(value: number): SongSortMode {
  switch (value) {
    case SongSortMode.TITLE:
      return SongSortMode.TITLE;
    case SongSortMode.ADDED_AT:
      return SongSortMode.ADDED_AT;
    case SongSortMode.RECENT:
      return SongSortMode.RECENT;
    case SongSortMode.PLAY_COUNT:
      return SongSortMode.PLAY_COUNT;
    case SongSortMode.TRACK_NO:
      return SongSortMode.TRACK_NO;
    case SongSortMode.REMOTE_ORDER:
      return SongSortMode.REMOTE_ORDER;
    default:
      return SongSortMode.ADDED_AT;
  }
}

export function formatDuration(ms: number): string {
  const totalSeconds: number = Math.max(0, Math.floor(ms / MS_PER_SECOND));
  const minutes: number = Math.floor(totalSeconds / SECONDS_PER_MINUTE);
  const seconds: number = totalSeconds % SECONDS_PER_MINUTE;
  return `${minutes}:${seconds < 10 ? '0' : ''}${seconds}`;
}

export function formatBytes(bytes: number): string {
  if (bytes <= 0) {
    return '0 KB';
  }
  if (bytes < BYTES_PER_MB) {
    return `${(bytes / BYTES_PER_KB).toFixed(1)} KB`;
  }
  return `${(bytes / BYTES_PER_MB).toFixed(1)} MB`;
}
