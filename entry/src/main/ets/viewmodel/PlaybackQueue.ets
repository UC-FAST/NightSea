export class PlaybackQueue {
  ids: string[] = [];
  clearedByUser: boolean = false;
  removedAt: number = -1;
  shuffleOrder: string[] = [];
  shuffleVersion: string = '';

  clear(): void {
    this.ids = [];
    this.clearedByUser = false;
    this.removedAt = -1;
    this.invalidateShuffle();
  }

  clearByUser(): void {
    this.ids = [];
    this.clearedByUser = true;
    this.removedAt = -1;
    this.invalidateShuffle();
  }

  setIds(ids: string[]): void {
    this.ids = ids;
    this.clearedByUser = false;
    this.invalidateShuffle();
  }

  invalidateShuffle(): void {
    this.shuffleOrder = [];
    this.shuffleVersion = '';
  }

  ensure(materializedIds: string[]): boolean {
    if (this.ids.length > 0) {
      return false;
    }
    if (this.clearedByUser) {
      this.clearedByUser = false;
      return false;
    }
    this.ids = materializedIds;
    this.clearedByUser = false;
    return true;
  }

  remove(songId: string, currentId: string): boolean {
    const index: number = this.ids.indexOf(songId);
    if (index < 0) {
      return false;
    }
    this.ids.splice(index, 1);
    if (currentId.length > 0 && currentId === songId) {
      this.removedAt = index;
    }
    if (this.ids.length === 0) {
      this.clearedByUser = true;
    }
    return true;
  }

  insertNext(songId: string, currentId: string): void {
    const ids: string[] = this.ids.filter((id: string) => id !== songId);
    let pos: number = ids.indexOf(currentId);
    if (pos < 0) {
      pos = -1;
    }
    ids.splice(pos + 1, 0, songId);
    this.ids = ids;
    this.clearedByUser = false;
    this.removedAt = -1;
  }

  addEnd(songId: string): boolean {
    if (this.ids.indexOf(songId) >= 0) {
      return false;
    }
    this.ids = this.ids.concat([songId]);
    this.clearedByUser = false;
    this.removedAt = -1;
    return true;
  }

  contains(songId: string): boolean {
    return this.ids.indexOf(songId) >= 0;
  }

  releaseCleared(): boolean {
    if (!this.clearedByUser) {
      return false;
    }
    this.clearedByUser = false;
    return true;
  }

  nextId(step: number, currentId: string, sequenceMode: boolean,
    isPlayable: (id: string) => boolean): string | undefined {
    if (this.ids.length === 0) {
      return undefined;
    }
    let pos: number = this.ids.indexOf(currentId);
    if (pos < 0) {
      pos = this.removedAt >= 0 ? this.removedAt - step : (step > 0 ? -1 : 0);
    }
    if (step < 0 && pos === 0 && sequenceMode) {
      return isPlayable(this.ids[0]) ? this.ids[0] : undefined;
    }
    for (let i = 1; i <= this.ids.length; i++) {
      let nextPos: number = pos + step * i;
      while (nextPos < 0) {
        nextPos += this.ids.length;
      }
      nextPos = nextPos % this.ids.length;
      if (isPlayable(this.ids[nextPos])) {
        return this.ids[nextPos];
      }
    }
    return undefined;
  }

  prefetchNextId(currentId: string, sequenceMode: boolean, shuffle: boolean, version: string,
    isPlayable: (id: string) => boolean): string | undefined {
    if (this.ids.length === 0) {
      return undefined;
    }
    if (shuffle) {
      if (!this.shuffleReady(version)) {
        this.rebuildShuffle(version);
      }
      const order: string[] = this.shuffleOrder;
      let cursor: number = order.indexOf(currentId);
      for (let i = 0; i < order.length; i++) {
        cursor = (cursor + 1) % order.length;
        const id: string = order[cursor];
        if (id !== currentId && isPlayable(id)) {
          return id;
        }
      }
      return undefined;
    }
    const pos: number = this.ids.indexOf(currentId);
    if (pos < 0) {
      return undefined;
    }
    for (let i = 1; i <= this.ids.length; i++) {
      let nextPos: number = pos + i;
      if (nextPos >= this.ids.length) {
        if (sequenceMode) {
          return undefined;
        }
        nextPos = nextPos % this.ids.length;
      }
      const id: string = this.ids[nextPos];
      if (id !== currentId && isPlayable(id)) {
        return id;
      }
    }
    return undefined;
  }

  nextShuffleId(step: number, currentId: string, version: string,
    isPlayable: (id: string) => boolean): string | undefined {
    if (this.ids.length === 0) {
      return undefined;
    }
    if (!this.shuffleReady(version)) {
      this.rebuildShuffle(version);
    }
    let cursor: number = this.shuffleOrder.indexOf(currentId);
    if (cursor < 0) {
      cursor = step > 0 ? -1 : 0;
    }
    const size: number = this.shuffleOrder.length;
    for (let i = 0; i < size; i++) {
      cursor = (cursor + step + size) % size;
      const id: string = this.shuffleOrder[cursor];
      if (isPlayable(id)) {
        return id;
      }
    }
    return undefined;
  }

  shuffleReady(version: string): boolean {
    return this.shuffleVersion === version && this.shuffleOrder.length === this.ids.length;
  }

  rebuildShuffle(version: string): void {
    const order: string[] = this.ids.slice();
    for (let i = order.length - 1; i > 0; i--) {
      const j: number = Math.floor(Math.random() * (i + 1));
      const temp: string = order[i];
      order[i] = order[j];
      order[j] = temp;
    }
    this.shuffleOrder = order;
    this.shuffleVersion = version;
  }
}
