import { shuffledCopy } from '../common/ArrayUtils';

/** 在 [0,total) 的随机起点向后循环查找第一首可播歌曲；空列表或全不可播返回 -1。 */
export function pickShuffleStartIndex(playable: boolean[], roll: number): number {
  const total: number = playable.length;
  if (total === 0) {
    return -1;
  }
  const normalized: number = roll >= 0 ? roll : 0;
  const start: number = Math.floor(normalized * total) % total;
  for (let i = 0; i < total; i++) {
    const index: number = (start + i) % total;
    if (playable[index]) {
      return index;
    }
  }
  return -1;
}

export class LibraryShuffle {
  private order: number[] = [];
  private cursor: number = -1;
  private dirty: boolean = true;

  invalidate(): void {
    this.dirty = true;
  }

  ensure(total: number, currentIndex: number): void {
    if (this.dirty || this.order.length !== total) {
      this.rebuild(total, currentIndex);
    }
  }

  rebuild(total: number, currentIndex: number): void {
    const indices: number[] = [];
    for (let i = 0; i < total; i++) {
      indices.push(i);
    }
    const order: number[] = shuffledCopy(indices, Math.random);
    this.order = order;
    this.cursor = currentIndex >= 0 && currentIndex < total ? order.indexOf(currentIndex) : -1;
    this.dirty = false;
  }

  updateCursorFromIndex(index: number): void {
    const pos: number = this.order.indexOf(index);
    if (pos >= 0) {
      this.cursor = pos;
    }
  }

  stepIndex(step: number, total: number, currentIndex: number,
    isPlayable: (index: number) => boolean): number {
    this.ensure(total, currentIndex);
    if (this.order.length === 0) {
      return -1;
    }
    let start: number;
    if (currentIndex < 0) {
      start = step >= 0 ? -1 : 0;
    } else {
      start = this.cursor;
      if (start < 0) {
        start = this.order.indexOf(currentIndex);
        if (start < 0) {
          this.rebuild(total, currentIndex);
          start = step >= 0 ? -1 : 0;
        }
      }
    }
    const size: number = this.order.length;
    for (let i = 0; i < size; i++) {
      start = (start + step + size) % size;
      const candidate: number = this.order[start];
      if (isPlayable(candidate)) {
        this.cursor = start;
        return candidate;
      }
    }
    return -1;
  }

  peekIndex(step: number, total: number, currentIndex: number,
    isPlayable: (index: number) => boolean): number {
    this.ensure(total, currentIndex);
    if (this.order.length === 0) {
      return -1;
    }
    if (currentIndex < 0) {
      let start: number = step >= 0 ? -1 : 0;
      const size: number = this.order.length;
      for (let i = 0; i < size; i++) {
        start = (start + step + size) % size;
        const candidate: number = this.order[start];
        if (isPlayable(candidate)) {
          return candidate;
        }
      }
      return -1;
    }
    let cursor: number = this.cursor;
    if (cursor < 0) {
      cursor = this.order.indexOf(currentIndex);
      if (cursor < 0) {
        this.rebuild(total, currentIndex);
        cursor = 0;
      }
    }
    const size: number = this.order.length;
    for (let i = 0; i < size; i++) {
      cursor = (cursor + step + size) % size;
      const candidate: number = this.order[cursor];
      if (isPlayable(candidate)) {
        return candidate;
      }
    }
    return -1;
  }

  /**
   * 从 currentIndex 出发只读前进/后退若干“可播步”，返回最终歌曲下标（不修改游标）。
   * 每一步与 peekIndex(±1) 口径一致：在随机顺序上移到下一个可播项；不可播或空返回 -1。
   */
  peekRelativeIndex(currentIndex: number, step: number, total: number,
    isPlayable: (index: number) => boolean): number {
    if (!Number.isFinite(step) || step === 0 || total <= 0) {
      return -1;
    }
    this.ensure(total, currentIndex);
    const size: number = this.order.length;
    if (size === 0) {
      return -1;
    }
    let pos: number;
    if (currentIndex >= 0 && currentIndex < total) {
      pos = this.order.indexOf(currentIndex);
      if (pos < 0) {
        pos = this.cursor;
      }
    } else {
      pos = step > 0 ? -1 : 0;
    }
    if (pos < 0 || pos >= size) {
      pos = step > 0 ? -1 : 0;
    }
    const dir: number = step > 0 ? 1 : -1;
    const count: number = Math.min(Math.abs(Math.trunc(step)), 10000);
    let result: number = -1;
    for (let n = 0; n < count; n++) {
      let found: number = -1;
      for (let i = 0; i < size; i++) {
        pos = (pos + dir + size) % size;
        const candidate: number = this.order[pos];
        if (isPlayable(candidate)) {
          found = candidate;
          break;
        }
      }
      if (found < 0) {
        return -1;
      }
      result = found;
    }
    return result;
  }
}
