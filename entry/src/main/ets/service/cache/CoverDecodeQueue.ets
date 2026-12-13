/** 封面解码队列项：只暴露调度需要的字段，便于 host 单测。 */
export class CoverDecodeCandidate {
  key: string = '';
  priority: number = 0;
  seq: number = 0;
  cancelled: boolean = false;
}

/**
 * 纯调度队列：高优先级先出；同优先级按 seq 先进先出；取消项直接跳过。
 * 不持有 PixelMap / Promise，避免把 TaskPool 依赖带进单测。
 */
export class CoverDecodeQueue<T extends CoverDecodeCandidate> {
  private items: T[] = [];

  size(): number {
    return this.items.length;
  }

  enqueue(item: T): void {
    this.items.push(item);
  }

  remove(key: string): T | undefined {
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].key === key) {
        const removed: T[] = this.items.splice(i, 1);
        if (removed.length > 0) {
          return removed[0];
        }
        return undefined;
      }
    }
    return undefined;
  }

  takeNext(): T | undefined {
    let bestIndex: number = -1;
    for (let i = 0; i < this.items.length; i++) {
      const item: T = this.items[i];
      if (item.cancelled) {
        continue;
      }
      if (bestIndex < 0) {
        bestIndex = i;
        continue;
      }
      const best: T = this.items[bestIndex];
      if (item.priority > best.priority ||
        (item.priority === best.priority && item.seq < best.seq)) {
        bestIndex = i;
      }
    }
    if (bestIndex < 0) {
      this.purgeCancelled();
      return undefined;
    }
    const removed: T[] = this.items.splice(bestIndex, 1);
    return removed.length > 0 ? removed[0] : undefined;
  }

  clear(): void {
    this.items = [];
  }

  private purgeCancelled(): void {
    const next: T[] = [];
    for (let i = 0; i < this.items.length; i++) {
      if (!this.items[i].cancelled) {
        next.push(this.items[i]);
      }
    }
    this.items = next;
  }
}

/** 一条解码请求的 owner 集合：同一 owner 重复 acquire 不重复计数。 */
export class CoverRequestOwners {
  private ownerSet: Set<number> = new Set<number>();

  add(owner: number): boolean {
    if (this.ownerSet.has(owner)) {
      return false;
    }
    this.ownerSet.add(owner);
    return true;
  }

  remove(owner: number): boolean {
    return this.ownerSet.delete(owner);
  }

  count(): number {
    return this.ownerSet.size;
  }

  forEach(callback: (owner: number) => void): void {
    this.ownerSet.forEach((owner: number) => {
      callback(owner);
    });
  }

  clear(): void {
    this.ownerSet.clear();
  }
}

/** owner -> 当前持有的封面 key；用于按组件实例释放请求。 */
export class CoverOwnerLedger {
  private keysByOwner: Map<number, Set<string>> = new Map<number, Set<string>>();

  add(owner: number, key: string): void {
    let keys: Set<string> | undefined = this.keysByOwner.get(owner);
    if (keys === undefined) {
      keys = new Set<string>();
      this.keysByOwner.set(owner, keys);
    }
    keys.add(key);
  }

  remove(owner: number, key: string): void {
    const keys: Set<string> | undefined = this.keysByOwner.get(owner);
    if (keys === undefined) {
      return;
    }
    keys.delete(key);
    if (keys.size === 0) {
      this.keysByOwner.delete(owner);
    }
  }

  /** 取出并清空 owner 的全部 key。 */
  take(owner: number): string[] {
    const keys: Set<string> | undefined = this.keysByOwner.get(owner);
    if (keys === undefined) {
      return [];
    }
    const result: string[] = [];
    keys.forEach((key: string) => {
      result.push(key);
    });
    this.keysByOwner.delete(owner);
    return result;
  }

  clear(): void {
    this.keysByOwner.clear();
  }
}
