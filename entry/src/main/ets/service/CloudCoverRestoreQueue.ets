import { Logger } from '../common/Logger';
import { settleBackground } from '../common/BackgroundFailure';

/** 一张待恢复的云端封面。 */
export class CloudCoverRestoreItem {
  songId: string = '';
  songKey: string = '';
  cloudPath: string = '';
}

/**
 * 云端封面恢复队列。
 *
 * 恢复一张封面涉及文件 IO；首装同步大曲库时如果逐张同步处理，会明显阻塞
 * 歌曲列表滚动和分类标签切换。这里按小批量 + 定时让出主线程处理，并支持
 * 滚动/切标签期间暂停；失败项延迟重试，避免 3 秒一轮的全量扫描。
 */
export class CloudCoverRestoreQueue {
  private static readonly BATCH_SIZE: number = 4;
  private static readonly BATCH_INTERVAL_MS: number = 50;
  private static readonly RETRY_DELAY_MS: number = 3000;
  private static readonly MAX_RETRY_ROUNDS: number = 3;
  private static readonly RESUME_DELAY_MS: number = 300;

  private pending: CloudCoverRestoreItem[] = [];
  private retry: CloudCoverRestoreItem[] = [];
  private pendingIds: Set<string> = new Set<string>();
  private running: boolean = false;
  private paused: boolean = false;
  private retryRound: number = 0;
  private timer: number = -1;
  /** 清空时递增；用于丢弃清空前仍在 await 的恢复结果。 */
  private generation: number = 0;

  private restoreFn: (item: CloudCoverRestoreItem) => Promise<string>;
  private restoredFn: (item: CloudCoverRestoreItem, path: string) => void;
  private batchDoneFn: () => void;
  private drainedFn: () => void;
  private failedFn: (item: CloudCoverRestoreItem) => void;

  constructor(restoreFn: (item: CloudCoverRestoreItem) => Promise<string>,
    restoredFn: (item: CloudCoverRestoreItem, path: string) => void,
    batchDoneFn: () => void,
    drainedFn: () => void,
    failedFn: (item: CloudCoverRestoreItem) => void) {
    this.restoreFn = restoreFn;
    this.restoredFn = restoredFn;
    this.batchDoneFn = batchDoneFn;
    this.drainedFn = drainedFn;
    this.failedFn = failedFn;
  }

  /** 入队；同一首歌只保留一个待处理项。 */
  enqueue(items: CloudCoverRestoreItem[]): void {
    let added: number = 0;
    for (let i = 0; i < items.length; i++) {
      const item: CloudCoverRestoreItem = items[i];
      const key: string = item.songId.length > 0 ? item.songId : item.songKey;
      if (key.length === 0 || this.pendingIds.has(key)) {
        continue;
      }
      this.pendingIds.add(key);
      this.pending.push(item);
      added++;
    }
    if (added > 0) {
      this.schedule(0);
    }
  }

  /** 滚动/切标签时暂停；恢复后延迟 300ms 再继续，避免插队到跟手动画里。 */
  setPaused(paused: boolean): void {
    if (this.paused === paused) {
      return;
    }
    this.paused = paused;
    if (paused) {
      if (this.timer >= 0) {
        clearTimeout(this.timer);
        this.timer = -1;
      }
      return;
    }
    this.schedule(CloudCoverRestoreQueue.RESUME_DELAY_MS);
  }

  isPaused(): boolean {
    return this.paused;
  }

  /** 退出登录/关闭云同步时清空，避免继续恢复旧账号封面。 */
  clear(): void {
    if (this.timer >= 0) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
    this.generation++;
    this.pending = [];
    this.retry = [];
    this.pendingIds.clear();
    this.retryRound = 0;
    this.running = false;
  }

  private keyOf(item: CloudCoverRestoreItem): string {
    return item.songId.length > 0 ? item.songId : item.songKey;
  }

  private schedule(delayMs: number): void {
    if (this.paused || this.running || this.timer >= 0) {
      return;
    }
    if (this.pending.length === 0 && this.retry.length === 0) {
      return;
    }
    this.timer = setTimeout(() => {
      this.timer = -1;
      settleBackground('CloudCoverRestoreQueue', 'pump', this.pump());
    }, delayMs);
  }

  private async pump(): Promise<void> {
    if (this.paused || this.running) {
      return;
    }
    if (this.pending.length === 0) {
      if (this.retry.length === 0) {
        this.retryRound = 0;
        this.drainedFn();
        return;
      }
      if (this.retryRound >= CloudCoverRestoreQueue.MAX_RETRY_ROUNDS) {
        const failed: CloudCoverRestoreItem[] = this.retry;
        this.retry = [];
        for (let i = 0; i < failed.length; i++) {
          this.pendingIds.delete(this.keyOf(failed[i]));
          this.failedFn(failed[i]);
        }
        this.retryRound = 0;
        this.drainedFn();
        return;
      }
      this.retryRound++;
      this.pending = this.retry;
      this.retry = [];
      // 上一轮失败后已经等待过 RETRY_DELAY_MS，这里立即重试。
      this.schedule(0);
      return;
    }

    this.running = true;
    const generation: number = this.generation;
    const startedAt: number = Date.now();
    const batch: CloudCoverRestoreItem[] = [];
    while (batch.length < CloudCoverRestoreQueue.BATCH_SIZE && this.pending.length > 0) {
      const item: CloudCoverRestoreItem | undefined = this.pending.shift();
      if (item === undefined) {
        break;
      }
      batch.push(item);
    }
    const paths: string[] = await Promise.all(batch.map(async (item: CloudCoverRestoreItem): Promise<string> => {
      try {
        return await this.restoreFn(item);
      } catch (err) {
        return '';
      }
    }));
    if (generation !== this.generation) {
      this.running = false;
      return;
    }
    let restored: number = 0;
    for (let i = 0; i < batch.length; i++) {
      const item: CloudCoverRestoreItem = batch[i];
      const path: string = paths[i];
      if (path.length > 0) {
        restored++;
        this.pendingIds.delete(this.keyOf(item));
        this.restoredFn(item, path);
      } else {
        this.retry.push(item);
      }
    }
    this.running = false;
    if (restored > 0) {
      this.batchDoneFn();
    }
    Logger.info('CloudCover',
      `batch=${batch.length} restored=${restored} took=${Date.now() - startedAt}ms ` +
        `pending=${this.pending.length} retry=${this.retry.length}`);
    if (this.pending.length > 0) {
      this.schedule(CloudCoverRestoreQueue.BATCH_INTERVAL_MS);
    } else if (this.retry.length > 0) {
      this.schedule(CloudCoverRestoreQueue.RETRY_DELAY_MS);
    } else {
      this.retryRound = 0;
      this.drainedFn();
    }
  }
}
