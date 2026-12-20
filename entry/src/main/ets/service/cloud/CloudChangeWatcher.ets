import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { systemTimerScheduler, TimerScheduler } from '../../common/TimerScheduler';
import { CLOUD_AUTO_PULL_THROTTLE_MS, CLOUD_CHANGE_DEBOUNCE_MS, CLOUD_SUPPRESS_TRAILING_COOLDOWN_MS } from '../../common/CloudSyncTiming';

export interface CloudChangeWatcherDeps<TContext> {
  getStore: () => relationalStore.RdbStore | undefined;
  isSyncing: () => boolean;
  isEnabled: () => boolean;
  getContext: () => TContext | undefined;
  autoPull: (context: TContext, tables: string[]) => void;
}

/** 订阅云端数据变化，节流/防抖后触发一次云端优先拉取。 */
export class CloudChangeWatcher<TContext> {
  private subscribed: boolean = false;
  private timer: number = 0;
  private lastAutoPullAt: number = 0;
  private suppressUntil: number = 0;
  private pendingChangedTables: Set<string> = new Set<string>();
  /** 本次抑制窗口是否为本地变更同步；true 时允许窗口结束后补一次拉取。 */
  private suppressTrailingAllowed: boolean = false;
  private lastSuppressTrailingAt: number = 0;
  private deps: CloudChangeWatcherDeps<TContext>;
  private timers: TimerScheduler;

  constructor(deps: CloudChangeWatcherDeps<TContext>, timers: TimerScheduler = systemTimerScheduler) {
    this.deps = deps;
    this.timers = timers;
  }

  subscribe(): void {
    const store: relationalStore.RdbStore | undefined = this.deps.getStore();
    if (store === undefined || this.subscribed) {
      return;
    }
    try {
      store.on('dataChange', relationalStore.SubscribeType.SUBSCRIBE_TYPE_CLOUD,
        (changed: Array<string>) => {
          this.onTablesChanged(changed);
        });
      this.subscribed = true;
    } catch (error) {
      const err = error as BusinessError;
      Logger.warn('CloudSync', `subscribe cloud change failed: ${err.code} ${err.message}`);
    }
  }

  /**
   * 同步成功后抑制自身写入引起的云端变更回声。
   * @param allowTrailingPull 抑制窗口内出现变更时是否允许安排一次尾随拉取；
   *   cloud-first 拉取自身的回声必须传 false，避免拉取→回声→再拉取循环。
   */
  suppressFor(durationMs: number, allowTrailingPull: boolean = false): void {
    this.suppressUntil = Date.now() + durationMs;
    this.suppressTrailingAllowed = allowTrailingPull;
  }

  dispose(): void {
    if (this.timer !== 0) {
      this.timers.clearTimeout(this.timer);
      this.timer = 0;
    }
    this.pendingChangedTables.clear();
  }

  /** 记录一次云端表变更；同步进行中也保留，待本轮结束后再补拉。 */
  onTablesChanged(changed: Array<string>): void {
    Logger.info('CloudSync', `cloud data changed: ${changed.length} table(s)`);
    for (const table of changed) {
      if (table.length > 0) {
        this.pendingChangedTables.add(table);
      }
    }
    if (this.pendingChangedTables.size === 0) {
      return;
    }
    if (this.deps.isSyncing()) {
      this.schedulePull(CLOUD_CHANGE_DEBOUNCE_MS);
      return;
    }
    const now: number = Date.now();
    if (now < this.suppressUntil) {
      // 刚完成的同步会在本地写入同源数据：忽略回声，但本地变更同步允许窗口结束后补拉一次。
      if (this.suppressTrailingAllowed) {
        this.scheduleSuppressedTrailing(now);
      } else {
        this.pendingChangedTables.clear();
      }
      return;
    }
    this.scheduleOrPull(now);
  }

  /**
   * 抑制窗口内收到云端变更：只有本地变更触发的同步才允许尾随拉取，
   * 且受冷却时间限制。尾随拉取自身是 cloud-first，不会再触发下一次尾随。
   */
  private scheduleSuppressedTrailing(now: number): void {
    if (!this.suppressTrailingAllowed) {
      return;
    }
    if (this.timer !== 0) {
      // 已有 timer 会在触发时重新进入 autoPull，由那里决定是否补拉。
      return;
    }
    if (now - this.lastSuppressTrailingAt < CLOUD_SUPPRESS_TRAILING_COOLDOWN_MS) {
      return;
    }
    this.lastSuppressTrailingAt = now;
    this.schedulePull(this.suppressUntil - now + CLOUD_CHANGE_DEBOUNCE_MS);
  }

  private scheduleOrPull(now: number): void {
    const throttleLeft: number =
      this.lastAutoPullAt + CLOUD_AUTO_PULL_THROTTLE_MS - now;
    if (throttleLeft > 0) {
      // 节流窗口内的远端变更不能直接丢：窗口结束补一次拉取。
      this.schedulePull(throttleLeft + CLOUD_CHANGE_DEBOUNCE_MS);
      return;
    }
    this.schedulePull(CLOUD_CHANGE_DEBOUNCE_MS);
  }

  private schedulePull(delayMs: number): void {
    if (this.timer !== 0) {
      return;
    }
    this.timer = this.timers.setTimeout(() => {
      this.timer = 0;
      this.flushPendingPull();
    }, Math.max(0, delayMs));
  }

  private flushPendingPull(): void {
    if (this.pendingChangedTables.size === 0) {
      return;
    }
    if (this.deps.isSyncing()) {
      this.schedulePull(CLOUD_CHANGE_DEBOUNCE_MS);
      return;
    }
    const context: TContext | undefined = this.deps.getContext();
    if (context === undefined || !this.deps.isEnabled()) {
      this.pendingChangedTables.clear();
      return;
    }
    const now: number = Date.now();
    if (now < this.suppressUntil) {
      if (this.suppressTrailingAllowed) {
        this.scheduleSuppressedTrailing(now);
      } else {
        this.pendingChangedTables.clear();
      }
      return;
    }
    const throttleLeft: number =
      this.lastAutoPullAt + CLOUD_AUTO_PULL_THROTTLE_MS - now;
    if (throttleLeft > 0) {
      this.schedulePull(throttleLeft + CLOUD_CHANGE_DEBOUNCE_MS);
      return;
    }
    const tables: string[] = [];
    this.pendingChangedTables.forEach((table: string) => {
      tables.push(table);
    });
    this.pendingChangedTables.clear();
    this.lastAutoPullAt = now;
    this.deps.autoPull(context, tables);
  }
}
