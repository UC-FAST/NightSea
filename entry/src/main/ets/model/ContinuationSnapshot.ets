import { DEFAULT_PLAYBACK_SPEED, isPlaybackSpeedSupported } from './PlaybackSpeed';

/** 应用接续快照的 Want 参数键。 */
export const CONTINUE_SNAPSHOT_KEY: string = 'nightsea.extra.param.continueSnapshot';
/** 快照结构版本；仅破坏性字段变更时递增，新增可选字段保持版本以兼容旧目标端。 */
export const CONTINUE_SCHEMA_VERSION: number = 1;

/**
 * 跨设备接续时传递的播放状态。
 * 只包含原始类型，可直接 JSON 序列化写入 Want 参数。
 */
export class ContinuationSnapshot {
  schemaVersion: number = CONTINUE_SCHEMA_VERSION;
  songId: string = '';
  /** 内容指纹；旧快照可能没有该字段，目标端按空串处理。 */
  contentHash: string = '';
  sourcePath: string = '';
  title: string = '';
  artist: string = '';
  album: string = '';
  durationMs: number = 0;
  /** 源文件大小：跨设备文件改名/标题不一致时用于兜底匹配同一音频。 */
  size: number = 0;
  positionMs: number = 0;
  playing: boolean = false;
  /** 源端播放倍速；旧快照可能没有该字段，目标端按默认 1.0x 处理。 */
  playbackSpeed: number = DEFAULT_PLAYBACK_SPEED;
  /** true 表示源端为远端流在线播放（NAS 在线/后续远端源），目标端走远端连接匹配与流恢复。 */
  remoteOnly: boolean = false;
  /** 旧跨端兼容字段：与 remoteOnly 双写/双读，旧目标端仍读取该字段；待旧客户端退役后移除。 */
  onlineOnly: boolean = false;
  /** 源端 NAS 连接标识；两端云同步同一连接时可直接按 id 匹配。 */
  remoteConnectionId: string = '';
  /** 源端 NAS 连接协议：webdav、smb 或 dlna。 */
  remoteProtocol: string = '';
  remoteHost: string = '';
  remotePort: number = 0;
  remoteRootPath: string = '/';
  remoteUsername: string = '';
  remoteUseTls: boolean = false;
  /** DLNA 服务器 UDN；用于跨设备匹配同一 DLNA 服务器。 */
  remoteUdn: string = '';
}

/** 旧快照缺少 NAS 可选字段或字段类型异常时归一化为默认值（不改变 schemaVersion）。 */
export function ensureContinuationSnapshotDefaults(snapshot: ContinuationSnapshot): ContinuationSnapshot {
  // 版本兼容保留（后续删除）：旧快照只有 onlineOnly，缺失 remoteOnly 时回退并同步两字段。
  const legacyOnlineOnly: boolean = typeof snapshot.onlineOnly === 'boolean' ? snapshot.onlineOnly : false;
  const nextRemoteOnly: boolean = typeof snapshot.remoteOnly === 'boolean'
    ? snapshot.remoteOnly : legacyOnlineOnly;
  snapshot.remoteOnly = nextRemoteOnly;
  snapshot.onlineOnly = nextRemoteOnly;
  if (typeof snapshot.album !== 'string') {
    snapshot.album = '';
  }
  if (typeof snapshot.remoteConnectionId !== 'string') {
    snapshot.remoteConnectionId = '';
  }
  if (typeof snapshot.remoteProtocol !== 'string') {
    snapshot.remoteProtocol = '';
  }
  if (typeof snapshot.remoteHost !== 'string') {
    snapshot.remoteHost = '';
  }
  if (typeof snapshot.remotePort !== 'number' || !Number.isFinite(snapshot.remotePort)) {
    snapshot.remotePort = 0;
  }
  if (typeof snapshot.remoteRootPath !== 'string') {
    snapshot.remoteRootPath = '/';
  }
  if (typeof snapshot.remoteUsername !== 'string') {
    snapshot.remoteUsername = '';
  }
  if (typeof snapshot.remoteUseTls !== 'boolean') {
    snapshot.remoteUseTls = false;
  }
  if (typeof snapshot.remoteUdn !== 'string') {
    snapshot.remoteUdn = '';
  }
  return snapshot;
}

/** 接续倍速归一化：只接受七档合法值，其余回落默认 1.0x。 */
export function normalizeContinuationPlaybackSpeed(speed: number): number {
  return isPlaybackSpeedSupported(speed) ? speed : DEFAULT_PLAYBACK_SPEED;
}
