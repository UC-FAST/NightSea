/** 应用接续快照的 Want 参数键。 */
export const CONTINUE_SNAPSHOT_KEY: string = 'nightsea.extra.param.continueSnapshot';
/** 快照结构版本；字段变更时递增，目标端按版本拒绝不兼容数据。 */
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
}
