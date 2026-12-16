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
    const order: number[] = [];
    for (let i = 0; i < total; i++) {
      order.push(i);
    }
    for (let i = order.length - 1; i > 0; i--) {
      const j: number = Math.floor(Math.random() * (i + 1));
      const temp: number = order[i];
      order[i] = order[j];
      order[j] = temp;
    }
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
}
