import { systemTimerScheduler, TimerScheduler } from '../../common/TimerScheduler';
import { SongSortMode } from '../../model/Song';
import { statsSortApplies } from './PlayerPreferenceRules';

/** 播放统计排序合并间隔：避免每首歌开始都全库重排并触发列表重建。 */
const STATS_SORT_DEBOUNCE_MS: number = 1200;

export interface StatsSortHost {
  getSortMode: () => SongSortMode;
  applySort: (persist: boolean) => void;
  bumpLibraryVersion: () => void;
}

/**
 * 最近播放/播放次数排序时的统计重排调度：统计变化后合并重排，列表不可见时暂缓。
 *
 * 普通类（不加 @ObservedV2）：行渲染/滚动回调期间写入不得触发状态通知。
 */
export class StatsSortScheduler {
  private host: StatsSortHost;
  private timers: TimerScheduler;
  private statsSortTimer: number = -1;
  private statsSortPending: boolean = false;
  private libraryListVisible: boolean = true;

  constructor(host: StatsSortHost, timers: TimerScheduler = systemTimerScheduler) {
    this.host = host;
    this.timers = timers;
  }

  /** 最近播放/播放次数排序时，统计变化后合并重排，避免逐首切歌都全库排序。 */
  onStatsChanged(countChanged: boolean): void {
    if (!statsSortApplies(this.host.getSortMode(), countChanged)) {
      return;
    }
    this.statsSortPending = true;
    if (!this.libraryListVisible || this.statsSortTimer >= 0) {
      return;
    }
    this.statsSortTimer = this.timers.setTimeout(() => {
      this.statsSortTimer = -1;
      this.flushStatsSort();
    }, STATS_SORT_DEBOUNCE_MS);
  }

  /** 用户主动排序优先：取消待执行的统计重排，避免 1.2s 后又被旧统计顺序覆盖。 */
  cancelPending(): void {
    if (this.statsSortTimer >= 0) {
      this.timers.clearTimeout(this.statsSortTimer);
      this.statsSortTimer = -1;
    }
    this.statsSortPending = false;
  }

  /** release：取消待执行重排并恢复默认列表可见性。 */
  reset(): void {
    this.cancelPending();
    this.libraryListVisible = true;
  }

  /** 列表页是否可见：播放页/设置页停留时暂缓统计排序与列表重建。 */
  setLibraryListVisible(visible: boolean): void {
    if (this.libraryListVisible === visible) {
      return;
    }
    this.libraryListVisible = visible;
    if (visible && this.statsSortPending) {
      this.flushStatsSort();
    }
  }

  private flushStatsSort(): void {
    if (!this.statsSortPending || !this.libraryListVisible) {
      return;
    }
    this.statsSortPending = false;
    this.host.applySort(false);
    // 统计排序改变了可见顺序，需要让 Index 同步 LazyForEach 数据源。
    this.host.bumpLibraryVersion();
  }
}
