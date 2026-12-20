import { PlayStat } from '../../model/PlayStat';

/** 播放统计读写；由 LibraryStorageService 暴露的领域访问对象实现。 */
export interface PlayStatsStore {
  didPlayStatsLoadFail(): boolean;
  loadPlayStats(): PlayStat[];
  savePlayStats(stats: PlayStat[]): void;
  /** 单行写入播放统计；RDB 不可用时返回 false，由调用方回退到整表保存。 */
  savePlayStat(stat: PlayStat): boolean;
  loadPlayStatsFromPrefs(): PlayStat[];
  savePlayStatsToPrefs(stats: PlayStat[]): void;
}
