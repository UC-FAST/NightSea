import { shuffledCopy } from '../common/ArrayUtils';
import { Song } from '../model/Song';
import { PlayModeType } from '../model/PlayMode';

/** 在线播放队列：只保存在内存中，不进入本地曲库或持久化层。 */
export class NasPlaybackQueue {
  private songs: Song[] = [];
  private index: number = -1;
  /** 当前歌曲被移出列表后仍继续播放：保留引用并从 detachedAt 位置继续导航。 */
  private detachedCurrent: Song | undefined = undefined;
  private detachedAt: number = -1;
  private shuffleOrder: string[] = [];
  private shuffleDirty: boolean = true;

  setSongs(songs: Song[], startId: string): boolean {
    this.songs = songs.filter((song: Song): boolean => song.remoteOnly);
    this.index = -1;
    this.detachedCurrent = undefined;
    this.detachedAt = -1;
    this.invalidateShuffle();
    for (let i = 0; i < this.songs.length; i++) {
      if (this.songs[i].id === startId) {
        this.index = i;
        break;
      }
    }
    if (this.index < 0) {
      this.songs = [];
      return false;
    }
    return true;
  }

  clear(): void {
    this.songs = [];
    this.index = -1;
    this.detachedCurrent = undefined;
    this.detachedAt = -1;
    this.invalidateShuffle();
  }

  private invalidateShuffle(): void {
    this.shuffleOrder = [];
    this.shuffleDirty = true;
  }

  private ensureShuffle(): void {
    if (!this.shuffleDirty && this.shuffleOrder.length === this.songs.length) {
      return;
    }
    const order: string[] = [];
    for (let i = 0; i < this.songs.length; i++) {
      order.push(this.songs[i].id);
    }
    this.shuffleOrder = shuffledCopy(order, Math.random);
    this.shuffleDirty = false;
  }

  private shuffleTarget(step: number): Song | undefined {
    if (this.songs.length === 0) {
      return undefined;
    }
    this.ensureShuffle();
    const current: Song | undefined = this.detachedCurrent !== undefined ? this.detachedCurrent : this.current();
    const currentId: string = current !== undefined ? current.id : '';
    let cursor: number = this.shuffleOrder.indexOf(currentId);
    if (cursor < 0) {
      cursor = step > 0 ? -1 : 0;
    }
    const size: number = this.shuffleOrder.length;
    for (let i = 0; i < size; i++) {
      cursor = (cursor + step + size) % size;
      const candidateId: string = this.shuffleOrder[cursor];
      if (size === 1) {
        return this.songs[0];
      }
      if (candidateId === currentId) {
        continue;
      }
      const targetIndex: number = this.indexOf(candidateId);
      if (targetIndex >= 0) {
        return this.songs[targetIndex];
      }
    }
    return undefined;
  }

  count(): number {
    return this.songs.length;
  }

  current(): Song | undefined {
    if (this.detachedCurrent !== undefined) {
      return this.detachedCurrent;
    }
    if (this.index < 0 || this.index >= this.songs.length) {
      return undefined;
    }
    return this.songs[this.index];
  }

  indexOf(songId: string): number {
    for (let i = 0; i < this.songs.length; i++) {
      if (this.songs[i].id === songId) {
        return i;
      }
    }
    return -1;
  }

  setIndex(index: number): Song | undefined {
    if (index < 0 || index >= this.songs.length) {
      return undefined;
    }
    this.detachedCurrent = undefined;
    this.detachedAt = -1;
    this.index = index;
    return this.songs[index];
  }

  /** 从在线队列移除一首；删除当前曲时仍保留播放，仅从列表脱离。 */
  remove(songId: string): boolean {
    const removeAt: number = this.indexOf(songId);
    if (removeAt < 0) {
      return false;
    }
    const removed: Song = this.songs[removeAt];
    const nextSongs: Song[] = this.songs.slice();
    nextSongs.splice(removeAt, 1);
    this.songs = nextSongs;
    this.invalidateShuffle();
    if (this.detachedCurrent !== undefined) {
      if (removeAt < this.detachedAt) {
        this.detachedAt--;
      }
      return true;
    }
    if (removeAt === this.index) {
      this.detachedCurrent = removed;
      this.detachedAt = removeAt;
      return true;
    }
    if (removeAt < this.index) {
      this.index--;
    }
    return true;
  }

  all(): Song[] {
    return this.songs;
  }

  /** 预览相对当前歌曲 offset 步的歌曲（只读，不移动队列下标）；LIST 越界回绕，其他模式返回 undefined。 */
  peekOffset(offset: number, mode: PlayModeType): Song | undefined {
    if (!Number.isFinite(offset)) {
      return undefined;
    }
    const step: number = Math.trunc(offset);
    if (this.songs.length === 0) {
      return undefined;
    }
    if (step === 0) {
      return this.current();
    }
    if (mode === PlayModeType.SHUFFLE) {
      this.ensureShuffle();
      const size: number = this.shuffleOrder.length;
      if (size === 0) {
        return undefined;
      }
      const current: Song | undefined = this.detachedCurrent !== undefined
        ? this.detachedCurrent : this.current();
      const currentId: string = current !== undefined ? current.id : '';
      let cursor: number = this.shuffleOrder.indexOf(currentId);
      if (cursor < 0) {
        cursor = step > 0 ? -1 : 0;
      }
      const targetPos: number = ((cursor + step) % size + size) % size;
      const targetIndex: number = this.indexOf(this.shuffleOrder[targetPos]);
      return targetIndex >= 0 ? this.songs[targetIndex] : undefined;
    }
    let target: number;
    if (this.detachedCurrent !== undefined) {
      target = step > 0 ? this.detachedAt + step - 1 : this.detachedAt + step;
    } else {
      target = this.index + step;
    }
    if (target < 0 || target >= this.songs.length) {
      if (mode !== PlayModeType.LIST) {
        return undefined;
      }
      target = ((target % this.songs.length) + this.songs.length) % this.songs.length;
    }
    return this.songs[target];
  }

  /** 预览前后歌曲；LIST 越界时回绕到另一端，其他模式返回 undefined。 */
  peek(step: number, mode: PlayModeType): Song | undefined {
    return this.peekOffset(step, mode);
  }

  /** 下一首；LIST 到末尾回绕到第一首，SEQUENCE 到末尾返回 undefined。 */
  next(mode: PlayModeType): Song | undefined {
    if (this.songs.length === 0) {
      return undefined;
    }
    if (mode === PlayModeType.SINGLE) {
      return this.current();
    }
    if (mode === PlayModeType.SHUFFLE) {
      const target: Song | undefined = this.shuffleTarget(1);
      if (target === undefined) {
        return undefined;
      }
      this.detachedCurrent = undefined;
      this.detachedAt = -1;
      this.index = this.indexOf(target.id);
      return target;
    }
    if (this.detachedCurrent !== undefined) {
      let targetIndex: number = this.detachedAt;
      if (targetIndex >= this.songs.length) {
        if (mode !== PlayModeType.LIST) {
          return undefined;
        }
        targetIndex = 0;
      }
      if (targetIndex < 0) {
        return undefined;
      }
      const song: Song = this.songs[targetIndex];
      this.detachedCurrent = undefined;
      this.detachedAt = -1;
      this.index = targetIndex;
      return song;
    }
    if (this.index < 0) {
      return undefined;
    }
    if (this.index >= this.songs.length - 1) {
      if (mode !== PlayModeType.LIST) {
        return undefined;
      }
      this.index = 0;
      return this.current();
    }
    this.index++;
    return this.current();
  }

  /** 上一首；LIST 到队首回绕到最后一首，SEQUENCE 到队首返回 undefined。 */
  previous(mode: PlayModeType): Song | undefined {
    if (this.songs.length === 0) {
      return undefined;
    }
    if (mode === PlayModeType.SINGLE) {
      return this.current();
    }
    if (mode === PlayModeType.SHUFFLE) {
      const target: Song | undefined = this.shuffleTarget(-1);
      if (target === undefined) {
        return undefined;
      }
      this.detachedCurrent = undefined;
      this.detachedAt = -1;
      this.index = this.indexOf(target.id);
      return target;
    }
    if (this.detachedCurrent !== undefined) {
      let targetIndex: number = this.detachedAt - 1;
      if (targetIndex < 0) {
        if (mode !== PlayModeType.LIST) {
          return undefined;
        }
        targetIndex = this.songs.length - 1;
      }
      if (targetIndex >= this.songs.length) {
        return undefined;
      }
      const song: Song = this.songs[targetIndex];
      this.detachedCurrent = undefined;
      this.detachedAt = -1;
      this.index = targetIndex;
      return song;
    }
    if (this.index <= 0) {
      if (this.index < 0 || mode !== PlayModeType.LIST) {
        return undefined;
      }
      this.index = this.songs.length - 1;
      return this.current();
    }
    this.index--;
    return this.current();
  }
}
