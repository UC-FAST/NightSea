import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../../common/Logger';
import { CLOUD_AUTO_PULL_THROTTLE_MS, CLOUD_CHANGE_DEBOUNCE_MS } from '../../common/Timing';

interface CloudChangeWatcherDeps {
  getStore: () => relationalStore.RdbStore | undefined;
  isSyncing: () => boolean;
  isEnabled: () => boolean;
  getContext: () => common.UIAbilityContext | undefined;
  autoPull: (context: common.UIAbilityContext) => void;
}

/** 订阅云端数据变化，节流/防抖后触发一次云端优先拉取。 */
export class CloudChangeWatcher {
  private subscribed: boolean = false;
  private timer: number = 0;
  private lastAutoPullAt: number = 0;
  private suppressUntil: number = 0;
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

  /** 同步成功后抑制自身写入引起的云端变更回声。 */
  suppressFor(durationMs: number): void {
    this.suppressUntil = Date.now() + durationMs;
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
    if (Date.now() < this.suppressUntil) {
      // 刚完成的同步会在本地写入同源数据，忽略其回声，避免振荡。
      return;
    }
    if (Date.now() - this.lastAutoPullAt < CLOUD_AUTO_PULL_THROTTLE_MS) {
      return;
    }
    if (this.timer !== 0) {
      return;
    }
    this.timer = setTimeout(() => {
      this.timer = 0;
      this.autoPull();
    }, CLOUD_CHANGE_DEBOUNCE_MS);
  }

  private autoPull(): void {
    const context: common.UIAbilityContext | undefined = this.deps.getContext();
    if (context === undefined || this.deps.isSyncing() || !this.deps.isEnabled()) {
      return;
    }
    this.lastAutoPullAt = Date.now();
    this.deps.autoPull(context);
  }
}
