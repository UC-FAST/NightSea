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
  durationMs: number = 0;
  /** 源文件大小：跨设备文件改名/标题不一致时用于兜底匹配同一音频。 */
  size: number = 0;
  positionMs: number = 0;
  playing: boolean = false;
  /** 源端播放倍速；旧快照可能没有该字段，目标端按默认 1.0x 处理。 */
  playbackSpeed: number = DEFAULT_PLAYBACK_SPEED;
}

/** 接续倍速归一化：只接受七档合法值，其余回落默认 1.0x。 */
export function normalizeContinuationPlaybackSpeed(speed: number): number {
  return isPlaybackSpeedSupported(speed) ? speed : DEFAULT_PLAYBACK_SPEED;
}
