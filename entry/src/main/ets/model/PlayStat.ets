/**
 * 单曲播放统计：最近播放时间与累计次数，持久化在本地曲库（RDB play_stats 表，迁移前为 Preferences）。
 * 只用于「最近播放」排序和展示，损坏时按空统计处理。
 */
export class PlayStat {
  id: string = '';
  lastPlayedAt: number = 0;
  count: number = 0;
}
