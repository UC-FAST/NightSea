import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import {
  CLOUD_AUTO_PULL_THROTTLE_MS,
  CLOUD_CHANGE_DEBOUNCE_MS,
  CLOUD_SUPPRESS_TRAILING_COOLDOWN_MS
} from '../../common/Timing';

interface CloudChangeWatcherDeps {
  getStore: () => relationalStore.RdbStore | undefined;
  isSyncing: () => boolean;
  isEnabled: () => boolean;
  getContext: () => common.UIAbilityContext | undefined;
  autoPull: (context: common.UIAbilityContext, tables: string[]) => void;
}

/** 订阅云端数据变化，节流/防抖后触发一次云端优先拉取。 */
export class CloudChangeWatcher {
  private subscribed: boolean = false;
  private timer: number = 0;
  private lastAutoPullAt: number = 0;
  private suppressUntil: number = 0;
  private pendingChangedTables: Set<string> = new Set<string>();
  /** 本次抑制窗口是否为本地变更同步；true 时允许窗口结束后补一次拉取。 */
  private suppressTrailingAllowed: boolean = false;
  private lastSuppressTrailingAt: number = 0;
  private deps: CloudChangeWatcherDeps;

  constructor(deps: CloudChangeWatcherDeps) {
    this.deps = deps;
  }

  subscribe(): void {
    const store: relationalStore.RdbStore | undefined = this.deps.getStore();
    if (store === undefined || this.subscribed) {
      return;
    }
    try {
      store.on('dataChange', relationalStore.SubscribeType.SUBSCRIBE_TYPE_CLOUD,
        (changed: Array<string>) => {
          this.handleChanged(changed);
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
      clearTimeout(this.timer);
      this.timer = 0;
    }
  }

  private handleChanged(changed: Array<string>): void {
    Logger.info('CloudSync', `cloud data changed: ${changed.length} table(s)`);
    if (this.deps.isSyncing()) {
      // 自身同步引起的变更，忽略，避免循环。
      return;
    }
    for (const table of changed) {
      if (table.length > 0) {
        this.pendingChangedTables.add(table);
      }
    }
    const now: number = Date.now();
    if (now < this.suppressUntil) {
      // 刚完成的同步会在本地写入同源数据：忽略回声，但本地变更同步允许窗口结束后补拉一次。
      this.scheduleSuppressedTrailing(now);
      return;
    }
    const throttleLeft: number =
      this.lastAutoPullAt + CLOUD_AUTO_PULL_THROTTLE_MS - now;
    if (throttleLeft > 0) {
      // 节流窗口内的远端变更不能直接丢：窗口结束补一次拉取。
      this.schedulePull(throttleLeft + CLOUD_CHANGE_DEBOUNCE_MS);
      return;
    }
    this.schedulePull(CLOUD_CHANGE_DEBOUNCE_MS);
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

  private schedulePull(delayMs: number): void {
    if (this.timer !== 0) {
      return;
    }
    this.timer = setTimeout(() => {
      this.timer = 0;
      const tables: string[] = [];
      this.pendingChangedTables.forEach((table: string) => {
        tables.push(table);
      });
      this.pendingChangedTables.clear();
      this.autoPull(tables);
    }, Math.max(0, delayMs));
  }

  private autoPull(tables: string[]): void {
    const context: common.UIAbilityContext | undefined = this.deps.getContext();
    if (context === undefined || !this.deps.isEnabled()) {
      return;
    }
    if (this.deps.isSyncing()) {
      return;
    }
    const now: number = Date.now();
    if (now < this.suppressUntil) {
      this.scheduleSuppressedTrailing(now);
      return;
    }
    if (now - this.lastAutoPullAt < CLOUD_AUTO_PULL_THROTTLE_MS) {
      this.schedulePull(this.lastAutoPullAt + CLOUD_AUTO_PULL_THROTTLE_MS - now +
        CLOUD_CHANGE_DEBOUNCE_MS);
      return;
    }
    this.lastAutoPullAt = now;
    this.deps.autoPull(context, tables);
  }
}
